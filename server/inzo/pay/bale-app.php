<?php
declare(strict_types=1);

/* pay.inzochat.ir/bale-app — Inzo's Bale mini app (registered as the bot's main mini app in @botfather).
   Opened with ble.ir/<bot>?startapp=p<TOKEN>: it asks the server for the money request and opens
   Bale's own payment sheet right away (openInvoice) — like a payment gateway, no chat in between.
     ?do=link   (POST t)  → { link, title, amount }   the invoice for this checkout
     ?do=status (GET t)   → { paid }                  after paying, until the webhook has confirmed it */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/page.php';
require __DIR__ . '/view.php';

$do = (string)($_GET['do'] ?? '');
if ($do === 'link' || $do === 'status') {
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    $in = json_decode((string)file_get_contents('php://input'), true) ?: [];
    $token = (string)($in['t'] ?? $_GET['t'] ?? '');
    $c = bale_ready() ? bale_checkout($token) : null;
    // opened from the bot's mini app button: the 6-digit code from the payment page
    $code = strtr((string)($in['code'] ?? ''), ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']);
    if (!$c && bale_ready() && preg_match('/^\d{6}$/', $code)) {
        $c = bale_checkout_by_code($code);
    }
    if (!$c) {
        echo json_encode(['ok' => false, 'error' => $code !== '' ? 'این کد پیدا نشد یا منقضی شده.' : 'این پرداخت پیدا نشد. از داخل Inzo دوباره روی خرید بزن.'], JSON_UNESCAPED_UNICODE);
        exit;
    }
    if ($do === 'status') {
        echo json_encode(['ok' => true, 'paid' => $c['status'] === 'paid', 'back' => rtrim((string)cfg('pay_url'), '/') . '/checkout?t=' . rawurlencode((string)$c['token'])]);
        exit;
    }
    if ($c['status'] === 'paid') {
        echo json_encode(['ok' => true, 'paid' => true, 'back' => rtrim((string)cfg('pay_url'), '/') . '/checkout?t=' . rawurlencode((string)$c['token'])]);
        exit;
    }
    if (!bale_open($c)) {
        echo json_encode(['ok' => false, 'error' => 'این لینک منقضی شده. از داخل Inzo دوباره روی خرید بزن.'], JSON_UNESCAPED_UNICODE);
        exit;
    }
    if (!pay_test_ok('bale', (string)val('SELECT phone FROM users WHERE id = ?', [$c['user_id']]))) {
        echo json_encode(['ok' => false, 'error' => 'پرداخت با بله هنوز آزمایشیه و باز نشده.'], JSON_UNESCAPED_UNICODE);
        exit;
    }
    try {
        $r = bale_api('createInvoiceLink', bale_invoice_params($c));
        $link = is_string($r) ? $r : (string)($r['url'] ?? $r['link'] ?? $r['invoice_link'] ?? '');
        q("UPDATE checkouts SET gateway = 'bale', authority = 'bale:app', status = 'pending' WHERE token = ? AND status <> 'paid'", [$c['token']]);
        $it = item((string)$c['item']);
        echo json_encode(['ok' => true, 't' => $c['token'], 'link' => $link, 'title' => $it['title'] ?? '', 'amount' => money_fa((int)$c['amount']), 'code' => fa_digits(bale_short_code((string)$c['token']))], JSON_UNESCAPED_UNICODE);
    } catch (Throwable $e) {
        error_log('inzo bale app: ' . $e->getMessage());
        set_flag('bale_last_error', mb_substr($e->getMessage(), 0, 200));
        echo json_encode(['ok' => false, 'error' => 'الان نشد صفحه‌ی پرداخت رو باز کنم. چند لحظه بعد دوباره امتحان کن.', 'code' => fa_digits(bale_short_code((string)$c['token']))], JSON_UNESCAPED_UNICODE);
    }
    exit;
}

$bot = (string)cfg('bale_bot_username', '');
page_head('پرداخت · Inzo', pay_css() . '.wrap{padding-top:28px}.spin{width:42px;height:42px;border-radius:50%;border:4px solid var(--accent-soft);border-top-color:var(--accent);margin:8px auto 14px;animation:s 0.9s linear infinite}@keyframes s{to{transform:rotate(360deg)}}.big{font:800 30px Vazirmatn,sans-serif;letter-spacing:5px;direction:ltr;text-align:center;margin:8px 0 12px}.hide{display:none}');
// Bale's mini app script (Bale.WebApp)
echo '<script src="https://tapi.bale.ai/miniapp.js"></script>';
?>

<div class="wrap">
  <?php pay_brand(); ?>
  <div class="card" id="card">
    <div class="spin" id="spin"></div>
    <h1 id="title">در حال آماده کردن پرداخت…</h1>
    <p class="center muted" id="text">صفحه‌ی پرداخت کیف پول بله خودش باز می‌شه.</p>
    <div class="big hide" id="code"></div>
    <form id="codeform" class="hide" style="margin-top:6px"><input id="codein" inputmode="numeric" maxlength="6" placeholder="کد ۶ رقمی" style="direction:ltr;text-align:center;font-size:22px;letter-spacing:4px;width:100%"><button class="btn bale" type="submit" style="margin-top:10px">باز کردن صفحه‌ی پرداخت</button></form>
    <button class="btn bale hide" id="again" type="button">باز کردن صفحه‌ی پرداخت</button>
    <button class="btn hide" id="back" type="button" style="margin-top:10px">برگشت به Inzo</button>
  </div>
</div>
<script>
(function () {
  var app = window.Bale && window.Bale.WebApp ? window.Bale.WebApp : null;
  try { app && app.ready && app.ready(); app && app.expand && app.expand(); } catch (e) {}
  var $ = function (id) { return document.getElementById(id); };
  var bot = <?= json_encode($bot) ?>;

  // the checkout: «p<TOKEN>» from startapp
  function startParam() {
    var p = '';
    try { p = (app && app.initDataUnsafe && app.initDataUnsafe.start_param) || ''; } catch (e) {}
    if (!p) {
      var src = location.search + '&' + location.hash.replace(/^#/, '');
      var m = src.match(/tgWebAppStartParam=([^&]+)/);
      if (m) p = decodeURIComponent(m[1]);
    }
    return p;
  }
  var sp = startParam();
  var token = /^p[A-Za-z0-9_-]{10,64}$/.test(sp) ? sp.slice(1) : '';
  var back = '';

  function show(title, text, opts) {
    opts = opts || {};
    $('spin').classList.toggle('hide', !opts.spin);
    $('title').textContent = title;
    $('text').textContent = text;
    $('code').classList.toggle('hide', !opts.code);
    if (opts.code) $('code').textContent = opts.code;
    $('again').classList.toggle('hide', !opts.again);
    $('back').classList.toggle('hide', !opts.back);
    $('codeform').classList.toggle('hide', !opts.ask);
  }

  function goBack() {
    // to the payment page in the browser, which takes people back into the Inzo app
    if (back && app && app.openLink) { try { app.openLink(back); } catch (e) { location.href = back; } }
    else if (back) location.href = back;
    try { app && app.close && setTimeout(function () { app.close(); }, 800); } catch (e) {}
  }
  $('back').onclick = goBack;

  function waitPaid(tries) {
    fetch('?do=status&t=' + encodeURIComponent(token), { cache: 'no-store' }).then(function (r) { return r.json(); }).then(function (d) {
      if (d.back) back = d.back;
      if (d.paid) {
        try { app && app.HapticFeedback && app.HapticFeedback.notificationOccurred('success'); } catch (e) {}
        show('✅ پرداخت انجام شد', 'اشتراکت روی حساب Inzo فعال شد. برگرد به Inzo.', { back: true });
      } else if (tries > 0) {
        setTimeout(function () { waitPaid(tries - 1); }, 1500);
      } else {
        show('پرداخت در حال تأییده', 'چند لحظه دیگه اشتراکت فعال می‌شه؛ ربات Inzo هم خبرت می‌کنه.', { back: true });
      }
    }).catch(function () { if (tries > 0) setTimeout(function () { waitPaid(tries - 1); }, 2000); });
  }

  var code = '';
  function pay() {
    show('در حال آماده کردن پرداخت…', 'صفحه‌ی پرداخت کیف پول بله خودش باز می‌شه.', { spin: true });
    fetch('?do=link', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ t: token, code: code }) })
      .then(function (r) { return r.json(); })
      .then(function (d) {
        if (d.back) back = d.back;
        if (d.t) token = d.t;
        if (!d.ok && code && !token) { show('کد پیدا نشد', d.error || 'کد رو دوباره وارد کن.', { ask: true }); return; }
        if (d.paid) { waitPaid(0); return; }
        if (!d.ok || !d.link) {
          show('صفحه‌ی پرداخت باز نشد', (d.error || '') + (d.code ? ' یا این کد رو توی چت ربات بفرست:' : ''), { code: d.code, again: true });
          return;
        }
        if (!app || typeof app.openInvoice !== 'function') {
          show('این نسخه‌ی بله صفحه‌ی پرداخت رو باز نمی‌کنه', 'بله رو به‌روز کن، یا این کد رو توی چت ربات بفرست:', { code: d.code });
          return;
        }
        show(d.title || 'پرداخت', 'مبلغ: ' + (d.amount || ''), { spin: true });
        app.openInvoice(d.link, function (res) {
          var st = res && (res.status || res);
          if (st === 'paid' || st === 'pending') {
            show('در حال تأیید پرداخت…', 'یه لحظه صبر کن.', { spin: true });
            waitPaid(20);
          } else if (st === 'cancelled') {
            show('پرداخت لغو شد', 'هر وقت خواستی دوباره بزن.', { again: true });
          } else {
            show('پرداخت انجام نشد', 'اگه پولی کم شده، خودکار برمی‌گرده. دوباره امتحان کن.', { again: true });
          }
        });
      })
      .catch(function () { show('اتصال برقرار نشد', 'اینترنتت رو چک کن و دوباره بزن.', { again: true }); });
  }
  $('again').onclick = pay;

  $('codeform').onsubmit = function (e) {
    e.preventDefault();
    code = $('codein').value.trim();
    if (!/^[0-9۰-۹]{6}$/.test(code)) { $('codein').focus(); return; }
    pay();
  };
  if (!app || !app.initData) {
    // a normal browser, not inside Bale: Bale's payment sheet isn't available here
    show('این صفحه داخل بله باز می‌شه', 'برای پرداخت، از داخل اپ یا سایت Inzo روی «پرداخت با کیف پول بله» بزن.', {});
  } else if (!token) {
    show('پرداخت Inzo', 'کد ۶ رقمیِ صفحه‌ی پرداخت Inzo رو بزن:', { ask: true });
  } else {
    pay();
  }
})();
</script>
<?php page_foot();
