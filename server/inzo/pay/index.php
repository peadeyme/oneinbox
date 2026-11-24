<?php
declare(strict_types=1);

/* pay.inzochat.ir/checkout?t=TOKEN — the order summary, then off to ZarinPal. */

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
// links older than 2 hours: start again from the app
if (strtotime((string)$c['created_at']) < time() - 7200) {
    pay_message('این لینک منقضی شده', 'از داخل برنامه‌ی Inzo دوباره روی خرید بزن.', 'amber', back_link($c, 'failed'));
    exit;
}

$error = null;
if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST') {
    try {
        $callback = rtrim((string)cfg('pay_url'), '/') . '/callback?t=' . rawurlencode($token);
        [$authority, $url] = zp_request((int)$c['amount'], $callback, 'Inzo — ' . $it['title'], (string)$u['phone']);
        q('UPDATE checkouts SET authority = ?, status = ? WHERE token = ?', [$authority, 'pending', $token]);
        header('Location: ' . $url, true, 303);
        exit;
    } catch (Throwable $e) {
        error_log('inzo pay: ' . $e->getMessage());
        $error = 'اتصال به درگاه انجام نشد. چند لحظه بعد دوباره امتحان کن.';
        if (str_contains($e->getMessage(), 'مرچنت')) $error = $e->getMessage();
    }
}

pay_summary($c, $it, $u, $error);
