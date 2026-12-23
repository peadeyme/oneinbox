<?php
declare(strict_types=1);

/* pay.inzochat.ir/checkout?t=TOKEN — the order summary, then off to the bank gateway (Zibal or ZarinPal). */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/page.php';
require __DIR__ . '/view.php';

$token = (string)($_GET['t'] ?? $_POST['t'] ?? '');
$c = preg_match('/^[A-Za-z0-9_-]{10,64}$/', $token) ? row('SELECT * FROM checkouts WHERE token = ?', [$token]) : null;
if (!$c) {
    pay_message('لینک پرداخت معتبر نیست', 'از داخل برنامه‌ی Inzo دوباره روی خرید بزن.', 'red');
    exit;
}
$it = item((string)$c['item']);
$u = user_by_id((int)$c['user_id']);
if (!$it || !$u) {
    pay_message('این خرید پیدا نشد', 'از داخل برنامه‌ی Inzo دوباره امتحان کن.', 'red');
    exit;
}
if ($c['status'] === 'paid') {
    pay_done($c, $it);
    exit;
}
// card-to-card: the receipt is with Inzo, waiting for a look
if ($c['status'] === 'review') {
    c2c_wait_page($c, $it);
    exit;
}
// links older than 2 hours: start again from the app
if (strtotime((string)$c['created_at']) < time() - 7200) {
    pay_message('این لینک منقضی شده', 'از داخل برنامه‌ی Inzo دوباره روی خرید بزن.', 'amber', back_link($c, 'failed'));
    exit;
}

$error = null;
$notice = null;
// discount code: re-prices this checkout (always from the list price, never stacked)
if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST' && isset($_POST['coupon'])) {
    $raw = trim((string)$_POST['coupon']);
    if ($raw === '') {
        q('UPDATE checkouts SET coupon = NULL, amount = ?, list_price = NULL, partner_id = NULL WHERE token = ?', [$it['price'], $token]);
    } elseif ($cp = discount_code($raw, $u, (string)$it['id'])) {
        $price = (int)round($it['price'] * (100 - (int)$cp['percent']) / 100 / 1000) * 1000;
        q('UPDATE checkouts SET coupon = ?, amount = ?, list_price = ?, partner_id = ? WHERE token = ?', [$cp['code'], max(1000, $price), $it['price'], $cp['partner_id'], $token]);
        $notice = $cp['percent'] > 0 ? 'کد تخفیف اعمال شد.' : 'کد معرف ثبت شد.';
    } else {
        $error = 'این کد تخفیف معتبر نیست یا تمام شده.';
    }
    $c = row('SELECT * FROM checkouts WHERE token = ?', [$token]);
} elseif (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST') {
    // a coupon may have run out since it was applied
    if (!empty($c['coupon']) && !discount_code((string)$c['coupon'], $u, (string)$it['id'])) {
        q('UPDATE checkouts SET coupon = NULL, amount = ?, list_price = NULL, partner_id = NULL WHERE token = ?', [$it['price'], $token]);
        $c = row('SELECT * FROM checkouts WHERE token = ?', [$token]);
        pay_summary($c, $it, $u, 'کد تخفیف دیگه معتبر نیست؛ مبلغ به قیمت اصلی برگشت.', null);
        exit;
    }
    // card-to-card: Inzo's card and the exact amount; then the receipt
    if (($_POST['gw'] ?? '') === 'c2c' && c2c_ready()) {
        c2c_page($c, $it, null);
        exit;
    }
    if (($_POST['do'] ?? '') === 'c2c_send' && c2c_ready()) {
        $e = c2c_submit($c, (array)($_FILES['receipt'] ?? []), (string)($_POST['last4'] ?? ''), (string)($_POST['time'] ?? ''));
        if ($e) {
            c2c_page($c, $it, $e);
            exit;
        }
        c2c_wait_page(row('SELECT * FROM checkouts WHERE token = ?', [$token]), $it);
        exit;
    }
    $gwNow = ($_POST['gw'] ?? '') === 'bale' ? 'bale' : pay_gateway();
    if (!pay_test_ok($gwNow, (string)$u['phone'])) {
        pay_summary($c, $it, $u, 'این روش پرداخت هنوز آزمایشیه و باز نشده؛ روش دیگه‌ای رو انتخاب کن یا به پشتیبانی پیام بده.', null);
        exit;
    }
    // Bale Pay: off to Inzo's bot in Bale, which sends the money request there
    if (($_POST['gw'] ?? '') === 'bale' && bale_ready()) {
        q("UPDATE checkouts SET gateway = 'bale', status = 'pending' WHERE token = ?", [$token]);
        // Inzo's mini app in Bale opens Bale's payment sheet right away, like a gateway
        // (Android: the Bale app opens it; Bale's web version — computers and every iPhone — doesn't)
        // iPhones have Bale only as a web app (no App Store app), so only Android gets the mini app
        $mobile = (bool)preg_match('/Android/i', (string)($_SERVER['HTTP_USER_AGENT'] ?? ''));
        if (cfg('bale_miniapp', false) && $mobile) {
            header('Location: https://ble.ir/' . rawurlencode((string)cfg('bale_bot_username')) . '?startapp=p' . $token, true, 303);
            exit;
        }
        // without the mini app: the bot's chat, and a code to send there if Bale drops the link's code
        bale_code_page($c, bale_pay_link($token));
        exit;
    }
    try {
        $callback = rtrim((string)cfg('pay_url'), '/') . '/callback?t=' . rawurlencode($token);
        $gw = pay_gateway();
        [$authority, $url] = $gw === 'zibal'
            ? zb_request((int)$c['amount'], $callback, 'Inzo — ' . $it['title'], (string)$u['phone'], $token . '-' . time())
            : zp_request((int)$c['amount'], $callback, 'Inzo — ' . $it['title'], (string)$u['phone']);
        q("UPDATE checkouts SET authority = ?, status = ?, gateway = ? WHERE token = ?", [$authority, 'pending', $gw, $token]);
        header('Location: ' . $url, true, 303);
        exit;
    } catch (Throwable $e) {
        error_log('inzo pay: ' . $e->getMessage());
        $error = 'اتصال به درگاه انجام نشد. چند لحظه بعد دوباره امتحان کن.';
        if (str_contains($e->getMessage(), 'مرچنت') || str_contains($e->getMessage(), 'IP')) $error = $e->getMessage();
    }
}

pay_summary($c, $it, $u, $error, $notice);
