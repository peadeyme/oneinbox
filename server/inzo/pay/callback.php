<?php
declare(strict_types=1);

/* The bank gateway sends people back here:
   ZarinPal: /callback?t=TOKEN&Authority=...&Status=OK|NOK
   Zibal:    /callback?t=TOKEN&success=1|0&trackId=...&orderId=...&status=... */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/page.php';
require __DIR__ . '/view.php';

$token = (string)($_GET['t'] ?? '');
$zibal = isset($_GET['trackId']);
$authority = (string)($zibal ? $_GET['trackId'] : ($_GET['Authority'] ?? ''));
$status = $zibal ? (($_GET['success'] ?? '') === '1' ? 'OK' : 'NOK') : (string)($_GET['Status'] ?? '');

$c = preg_match('/^[A-Za-z0-9_-]{10,64}$/', $token) ? row('SELECT * FROM checkouts WHERE token = ?', [$token]) : null;
$it = $c ? item((string)$c['item']) : null;
if (!$c || !$it) {
    pay_message('این پرداخت پیدا نشد', 'اگه از حسابت پول کم شده، تا ۷۲ ساعت خودکار برمی‌گرده.', 'red');
    exit;
}
if ($c['status'] === 'paid') {
    pay_done($c, $it);
    exit;
}
// The authority must be the one we started; never trust the address alone.
if ($status !== 'OK' || $authority === '' || !hash_equals((string)$c['authority'], $authority)) {
    q("UPDATE checkouts SET status = 'failed' WHERE token = ? AND status = 'pending'", [$token]);
    pay_message('پرداخت انجام نشد', 'پرداخت لغو شد یا ناموفق بود. اگه پولی کم شده، تا ۷۲ ساعت خودکار برمی‌گرده.', 'red', back_link($c, 'failed'));
    exit;
}

try {
    $ref = ($c['gateway'] ?? '') === 'zibal'
        ? zb_verify((int)$c['amount'], $authority)
        : zp_verify((int)$c['amount'], $authority);
} catch (Throwable $e) {
    error_log('inzo verify: ' . $e->getMessage());
    $ref = null;
    pay_message('تأیید پرداخت انجام نشد', 'ارتباط با درگاه قطع شد. این صفحه رو چند لحظه بعد تازه کن.', 'amber');
    exit;
}
if ($ref === null) {
    q("UPDATE checkouts SET status = 'failed' WHERE token = ? AND status = 'pending'", [$token]);
    pay_message('پرداخت تأیید نشد', 'اگه از حسابت پول کم شده، تا ۷۲ ساعت خودکار برمی‌گرده.', 'red', back_link($c, 'failed'));
    exit;
}

checkout_mark_paid($token, $ref);
if ((string)val('SELECT status FROM checkouts WHERE token = ?', [$token]) !== 'paid') {
    pay_message('درگاه هنوز آزمایشیه', 'این پرداخت آزمایشی بود و پولی از حسابت کم نشده؛ برای خرید به پشتیبانی پیام بده.', 'amber', back_link($c, 'failed'));
    exit;
}
pay_done(row('SELECT * FROM checkouts WHERE token = ?', [$token]), $it);
