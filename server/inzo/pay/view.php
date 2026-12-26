<?php
declare(strict_types=1);

/* The three screens of the payment page: summary, done, message. */

function pay_css(): string
{
    return <<<CSS
body{min-height:100vh;display:flex;align-items:center;justify-content:center;padding:24px 16px}
.wrap{width:100%;max-width:420px}
.brand{display:flex;align-items:center;gap:10px;justify-content:center;margin-bottom:18px}
.brand img{width:44px;height:44px;border-radius:12px}
.brand b{font-size:22px}
.row{display:flex;justify-content:space-between;align-items:center;padding:12px 0;border-bottom:1px solid var(--line)}
.row:last-child{border-bottom:0}
.total{font-size:22px;font-weight:700}
.icon{width:72px;height:72px;border-radius:50%;display:flex;align-items:center;justify-content:center;margin:4px auto 14px;font-size:36px}
.icon.green{background:var(--green-bg);color:var(--green)}.icon.red{background:var(--red-bg);color:var(--red)}.icon.amber{background:var(--amber-bg);color:var(--amber)}
.secure{display:flex;gap:6px;align-items:center;justify-content:center;font-size:12.5px;margin-top:12px}
.err{background:var(--red-bg);color:var(--red);border-radius:12px;padding:10px 12px;font-size:14px;margin-bottom:12px}
h1{font-size:20px;margin:0 0 6px;text-align:center}
.ok{background:var(--green-bg);color:var(--green);border-radius:12px;padding:10px 12px;font-size:14px;margin-bottom:12px}
.btn.bale{background:#00a884;box-shadow:none}.coupon{display:flex;gap:8px;margin-top:14px}.coupon input{flex:1;direction:ltr;text-align:center;text-transform:uppercase}.coupon .btn{width:auto;padding:0 18px}
.pill-ok{background:var(--green-bg);color:var(--green);padding:3px 10px;border-radius:20px;font-weight:700;font-size:13px}
p.center{text-align:center;margin:0 0 18px;line-height:1.9}
.steps{background:var(--bg);border-radius:16px;padding:14px 16px;margin:0 0 16px;font-size:14.5px}.steps ol{margin:8px 0 0;padding-inline-start:20px;line-height:2}
.plan{display:flex;justify-content:space-between;align-items:flex-start;gap:10px;padding-bottom:14px;margin-bottom:6px;border-bottom:1px solid var(--line)}
.plan b{font-size:18px}.plan .p{font-size:20px;font-weight:700;white-space:nowrap}.plan small{display:block;color:var(--sub);font-size:13px;margin-top:3px}
.code{direction:ltr;text-align:center;font-size:24px;letter-spacing:10px;font-weight:700}
.hint{font-size:13px;color:var(--sub);margin-top:10px;text-align:center;line-height:1.8}
.linkbtn{background:none;border:0;color:var(--accent);font:600 14px Vazirmatn,sans-serif;cursor:pointer;padding:6px;display:block;margin:8px auto 0}
CSS;
}

function pay_brand(): void
{
    echo '<div class="brand"><img src="assets/icon.png" alt=""><b class="ltr">Inzo</b></div>';
}

function mask_phone(string $p): string
{
    return strlen($p) === 11 ? substr($p, 0, 4) . '***' . substr($p, 8) : $p;
}

/** inzo://paid?item=m6&ref=...&status=ok — what the app listens for. */
function back_link(array $c, string $status): string
{
    // bought on the website: back to the purchase page instead of the app
    if (($c['via'] ?? '') === 'web') return rtrim((string)cfg('pay_url'), '/') . '/buy?plan=' . rawurlencode((string)$c['item']);
    return cfg('app_scheme', 'inzo') . '://paid?' . http_build_query(['item' => $c['item'], 'ref' => (string)($c['ref_id'] ?? ''), 'status' => $status, 't' => $c['token']]);
}

function pay_summary(array $c, array $it, array $u, ?string $error, ?string $notice = null): void
{
    page_head('پرداخت · Inzo', pay_css());
    echo '<div class="wrap">';
    pay_brand();
    echo '<div class="card">';
    if ($error) echo '<div class="err">' . h($error) . '</div>';
    if ($notice) echo '<div class="ok">' . h($notice) . '</div>';
    echo '<div class="row"><span class="muted">خرید</span><b>' . h($it['title']) . '</b></div>';
    if ($it['months'] > 0) {
        echo '<div class="row"><span class="muted">هوش مصنوعی</span><span>' . h(ai_tokens_fa((int)$it['ai_month'], true)) . ' در ماه</span></div>';
    }
    if ($it['site_months'] > 0 && $it['months'] > 0) {
        require_once __DIR__ . '/../lib/sync.php'; // jdate_short
        [$sub, $site] = pack_dates($u, $it);
        foreach ([['اشتراک تا', $sub], ['سایت فروشگاه تا', $site]] as [$k, $v]) echo '<div class="row"><span class="muted">' . $k . '</span><span>' . h(fa_digits(jdate_short(date('Y-m-d', $v)))) . '</span></div>';
    }
    echo '<div class="row"><span class="muted">حساب</span><span class="ltr">' . h(fa_digits(mask_phone((string)$u['phone']))) . '</span></div>';
    if (empty($c['coupon']) && ($it['list'] ?? $it['price']) > $c['amount']) {
        echo '<div class="row"><span class="muted">قیمت</span><s class="muted">' . money_fa((int)$it['list']) . '</s></div>';
        echo '<div class="row"><span class="muted">تخفیف ویژه</span><span class="pill-ok">' . fa_digits((string)round(100 - $c['amount'] * 100 / $it['list'])) . '٪</span></div>';
    }
    if (!empty($c['coupon'])) {
        echo '<div class="row"><span class="muted">قیمت</span><s class="muted">' . money_fa((int)($c['list_price'] ?: $it['price'])) . '</s></div>';
        echo '<div class="row"><span class="muted">کد تخفیف</span><span class="pill-ok ltr">' . h((string)$c['coupon']) . '</span></div>';
    }
    echo '<div class="row"><span class="muted">مبلغ</span><span class="total">' . money_fa((int)$c['amount']) . '</span></div>';
    echo '<form method="post" class="coupon"><input type="hidden" name="t" value="' . h($c['token']) . '">';
    echo '<input name="coupon" placeholder="کد تخفیف داری؟" value="' . h((string)($c['coupon'] ?? '')) . '" class="ltr-input" autocomplete="off"><button type="submit" class="btn ghost">اعمال</button></form>';
    echo '<form method="post" style="margin-top:16px"><input type="hidden" name="t" value="' . h($c['token']) . '">';
    echo '<button class="btn" type="submit">پرداخت با ' . pay_gateway_fa() . '</button></form>';
    if (c2c_ready()) {
        echo '<form method="post" style="margin-top:10px"><input type="hidden" name="t" value="' . h($c['token']) . '"><input type="hidden" name="gw" value="c2c">';
        echo '<button class="btn ghost" type="submit">کارت‌به‌کارت (با آپلود رسید)</button></form>';
    }
    if (bale_ready()) {
        // Bale Pay: the money request opens in Inzo's bot in Bale
        echo '<form method="post" style="margin-top:10px"><input type="hidden" name="t" value="' . h($c['token']) . '"><input type="hidden" name="gw" value="bale">';
        echo '<button class="btn bale" type="submit">پرداخت با کیف پول بله</button></form>';
        echo '<p class="hint" style="margin:6px 0 0">درخواست پرداخت توی بله باز می‌شه؛ با کیف پولت پرداخت کن و بعد برگرد به Inzo.</p>';
        if (cfg('bale_test', true)) echo '<p class="secure" style="color:var(--amber)">بله: حالت آزمایشی — پولی کم نمی‌شود</p>';
    }
    if (pay_sandbox()) echo '<p class="secure" style="color:var(--amber)">حالت آزمایشی — پولی کم نمی‌شود</p>';
    echo '<div class="secure muted">🔒 پرداخت امن با درگاه شاپرکی ' . pay_gateway_fa() . (bale_ready() ? ' یا کیف پول بله' : '') . '</div>';
    echo '</div></div>';
    page_foot();
}

/** Card-to-card: Inzo's card, the exact amount, then the receipt form. */
function c2c_page(array $c, array $it, ?string $error): void
{
    $cfg = c2c_cfg();
    $card = (string)$cfg['card'];
    $amount = c2c_amount($c);
    page_head('کارت‌به‌کارت · Inzo', pay_css() . '.cardno{direction:ltr;text-align:center;font:700 22px Vazirmatn,monospace;letter-spacing:2px;margin:6px 0}.copy{display:block;margin:0 auto 10px;width:auto;padding:6px 16px}');
    echo '<div class="wrap">';
    pay_brand();
    echo '<div class="card"><h1>کارت‌به‌کارت</h1>';
    if ($error) echo '<div class="err">' . h($error) . '</div>';
    echo '<div class="row"><span class="muted">خرید</span><b>' . h($it['title']) . '</b></div>';
    echo '<div class="row"><span class="muted">مبلغ دقیق</span><span class="total">' . money_fa($amount) . '</span></div>';
    echo '<p class="hint" style="margin-top:4px">لطفاً دقیقاً همین مبلغ رو واریز کن (کمی کمتر از قیمت، که واریزت سریع پیدا بشه).</p>';
    echo '<div class="steps"><b>به این کارت واریز کن</b><div class="cardno">' . h(trim(chunk_split($card, 4, ' '))) . '</div>';
    echo '<button type="button" class="btn ghost copy" onclick="navigator.clipboard&&navigator.clipboard.writeText(\'' . h($card) . '\').then(()=>{this.textContent=\'کپی شد ✓\'})">کپی شماره کارت</button>';
    echo '<div class="center muted" style="text-align:center">به نام <b>' . h((string)$cfg['holder']) . '</b>' . ($cfg['bank'] ? ' · ' . h((string)$cfg['bank']) : '') . '</div></div>';
    echo '<form method="post" enctype="multipart/form-data"><input type="hidden" name="t" value="' . h($c['token']) . '"><input type="hidden" name="do" value="c2c_send">';
    echo '<label for="receipt">عکس رسید</label><input id="receipt" name="receipt" type="file" accept="image/*" required>';
    echo '<label for="last4">۴ رقم آخر کارتی که ازش پرداخت کردی</label><input id="last4" name="last4" inputmode="numeric" maxlength="4" required style="direction:ltr;text-align:center">';
    echo '<label for="time">ساعت واریز (اختیاری)</label><input id="time" name="time" placeholder="مثلاً ۱۴:۳۰" style="direction:ltr;text-align:center">';
    echo '<button class="btn" type="submit" style="margin-top:16px">ارسال رسید</button></form>';
    echo '<p class="hint">بعد از بررسی رسید (معمولاً چند ساعت)، خریدت خودکار روی حسابت فعال می‌شه و خبرش رو توی اپ' . (tg_ready() ? ' و ربات تلگرام اینزو' : '') . ' می‌گیری.</p>';
    echo '</div></div>';
    page_foot();
}

/** Card-to-card: the receipt is in; waiting for Inzo to look at it. */
function c2c_wait_page(array $c, array $it): void
{
    $r = row('SELECT * FROM c2c_receipts WHERE token = ? ORDER BY id DESC LIMIT 1', [$c['token']]);
    page_head('در انتظار تأیید · Inzo', pay_css());
    echo '<div class="wrap">';
    pay_brand();
    echo '<div class="card"><div class="icon amber">⏳</div><h1>رسیدت ثبت شد</h1>';
    echo '<p class="center muted">' . h($it['title']) . ($r ? ' — ' . money_fa((int)$r['amount']) : '') . '<br>رسید در حال بررسیه؛ بعد از تأیید، خریدت خودکار فعال می‌شه و خبرش رو توی اپ' . (tg_ready() ? ' و ربات تلگرام اینزو (<span class="ltr">@' . h(tg_username()) . '</span>)' : '') . ' می‌گیری.</p>';
    if (($c['via'] ?? '') !== 'web') echo '<a class="btn" href="' . h(cfg('app_scheme', 'inzo') . '://paid?' . http_build_query(['item' => $c['item'], 'status' => 'review', 't' => $c['token']])) . '">برگشت به Inzo</a>';
    else echo '<a class="btn" href="https://inzo.chat">برگشت به سایت</a>';
    echo '</div></div>';
    page_foot();
}

/** Bale Pay without a direct link: open the bot; if no money request comes, send this code there. */
function bale_code_page(array $c, string $link): void
{
    $code = bale_short_code((string)$c['token']);
    page_head('پرداخت با بله · Inzo', pay_css());
    echo '<div class="wrap">';
    pay_brand();
    echo '<div class="card"><h1>پرداخت با کیف پول بله</h1>';
    echo '<p class="center muted">۱. ربات Inzo رو توی بله باز کن.<br>۲. اگه درخواست پرداخت خودش نیومد، این کد رو براش بفرست:</p>';
    echo '<div style="text-align:center;font:800 34px Vazirmatn,sans-serif;letter-spacing:6px;direction:ltr;margin:10px 0 6px">' . h(fa_digits($code)) . '</div>';
    echo '<button type="button" class="btn ghost small" style="display:block;margin:0 auto 14px" onclick="navigator.clipboard&&navigator.clipboard.writeText(\'' . h($code) . '\').then(()=>{this.textContent=\'کپی شد ✓\'})">کپی کد</button>';
    echo '<a class="btn bale" href="' . h($link) . '" target="_blank" rel="noopener">باز کردن ربات Inzo در بله</a>';
    if (cfg('bale_miniapp', false)) {
        $app = 'https://ble.ir/' . rawurlencode((string)cfg('bale_bot_username')) . '?startapp=p' . $c['token'];
        echo '<p class="hint" style="margin-top:10px">اندروید با اپ بله؟ <a href="' . h($app) . '">صفحه‌ی پرداخت مستقیم</a></p>';
    }
    echo '<p class="hint" style="margin-top:10px">بعد از پرداخت برگرد به Inzo؛ اشتراکت خودکار فعال می‌شه. کد تا ۲ ساعت معتبره.</p>';
    echo '</div></div>';
    page_foot();
}

function pay_done(array $c, array $it): void
{
    if (($c['via'] ?? '') === 'web') {
        $u = user_by_id((int)$c['user_id']);
        page_head('پرداخت موفق · Inzo', pay_css());
        echo '<div class="wrap">';
        pay_brand();
        echo '<div class="card"><div class="icon green">✓</div><h1>پرداخت انجام شد</h1>';
        echo '<p class="center muted">' . h($it['title']) . ' روی حسابت فعال شد.';
        if (!empty($c['ref_id'])) echo '<br>کد پیگیری: <span class="ltr">' . h(fa_digits((string)$c['ref_id'])) . '</span>';
        echo '</p><div class="steps"><b>قدم بعدی</b><ol><li>اپ Inzo رو نصب کن.</li><li>با همین شماره وارد شو: <span class="ltr">' . h(fa_digits((string)($u['phone'] ?? ''))) . '</span></li><li>اشتراکت خودکار فعاله.</li></ol></div>';
        echo '<a class="btn" href="https://inzo.chat/#join">دریافت اپ Inzo</a></div></div>';
        page_foot();
        return;
    }
    $link = back_link($c, 'ok');
    page_head('پرداخت موفق · Inzo', pay_css());
    echo '<div class="wrap">';
    pay_brand();
    echo '<div class="card"><div class="icon green">✓</div><h1>پرداخت انجام شد</h1>';
    echo '<p class="center muted">' . h($it['title']) . ' روی حسابت فعال شد.';
    if (!empty($c['ref_id'])) echo '<br>کد پیگیری: <span class="ltr">' . h(fa_digits((string)$c['ref_id'])) . '</span>';
    echo '</p><a class="btn" href="' . h($link) . '">برگشت به Inzo</a></div></div>';
    // back to the app by itself
    echo '<script>setTimeout(function(){location.href=' . json_encode($link) . '},1200)</script>';
    page_foot();
}

function pay_message(string $title, string $text, string $tone, ?string $link = null, string $label = 'برگشت به Inzo'): void
{
    page_head($title . ' · Inzo', pay_css());
    echo '<div class="wrap">';
    pay_brand();
    $icon = $tone === 'green' ? '✓' : ($tone === 'amber' ? '!' : '✕');
    echo '<div class="card"><div class="icon ' . h($tone) . '">' . $icon . '</div><h1>' . h($title) . '</h1>';
    echo '<p class="center muted">' . h($text) . '</p>';
    if ($link) echo '<a class="btn" href="' . h($link) . '">' . h(str_starts_with($link, 'http') && $label === 'برگشت به Inzo' ? 'دوباره امتحان کن' : $label) . '</a>';
    echo '</div></div>';
    // success: back to the app by itself (the button stays for browsers that block it)
    if ($link && $tone === 'green' && !str_starts_with($link, 'http')) {
        echo '<script>setTimeout(function(){location.href=' . json_encode($link, JSON_UNESCAPED_SLASHES | JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT) . ';},600);</script>';
    }
    page_foot();
}
