<?php
declare(strict_types=1);

/*
 * Card-to-card on the website (0.51): the buyer sees Inzo's card and an exact amount, pays from their
 * bank app and uploads the receipt; an admin approves it in the panel and the purchase is applied.
 * Only on the website — never in the Telegram bot (Telegram's rules).
 */

/** Settings from the panel: {on, card, holder, bank}. */
function c2c_cfg(): array
{
    $c = json_decode(flag('c2c', '{}'), true);
    return (is_array($c) ? $c : []) + ['on' => false, 'card' => '', 'holder' => '', 'bank' => ''];
}

function c2c_ready(): bool
{
    $c = c2c_cfg();
    return !empty($c['on']) && preg_match('/^\d{16}$/', (string)$c['card']) && trim((string)$c['holder']) !== '';
}

/** The exact amount for this checkout: a little under the price, so it's easy to find in the bank app. */
function c2c_amount(array $c): int
{
    $off = 100 + hexdec(substr(hash('sha256', (string)$c['token']), 0, 4)) % 890; // 100…989 toman
    return max(1000, (int)$c['amount'] - $off);
}

function c2c_dir(): string
{
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/receipts';
    if (!is_dir($d)) {
        @mkdir($d, 0700, true);
        @file_put_contents($d . '/.htaccess', "Require all denied\nDeny from all\n");
    }
    return $d;
}

/** Saves an uploaded receipt; returns null or a Persian error. */
function c2c_submit(array $c, array $file, string $last4, string $time): ?string
{
    if (!c2c_ready()) return 'کارت‌به‌کارت الان فعال نیست.';
    if (!in_array($c['status'], ['pending', 'failed'], true)) return 'این خرید قبلاً ثبت شده.';
    $last4 = preg_replace('/\D/', '', strtr($last4, ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']));
    if (strlen($last4) !== 4) return '۴ رقم آخر کارتی که ازش پرداخت کردی رو بنویس.';
    if (($file['error'] ?? 1) !== UPLOAD_ERR_OK || !is_uploaded_file((string)$file['tmp_name'])) return 'عکس رسید رو انتخاب کن.';
    if ((int)$file['size'] > 6 * 1048576) return 'عکس رسید خیلی بزرگه (حداکثر ۶ مگ).';
    $info = @getimagesize((string)$file['tmp_name']);
    $ext = [IMAGETYPE_JPEG => 'jpg', IMAGETYPE_PNG => 'png', IMAGETYPE_WEBP => 'webp'][$info[2] ?? 0] ?? null;
    if (!$ext) return 'رسید باید عکس باشه (jpg، png یا webp).';
    // one waiting receipt per account at a time (no flooding the panel)
    if ((int)val("SELECT COUNT(*) FROM c2c_receipts WHERE user_id = ? AND status = 'open'", [$c['user_id']]) >= 2) return 'رسید قبلی‌ت هنوز در حال بررسیه؛ کمی صبر کن.';
    $name = bin2hex(random_bytes(12)) . '.' . $ext;
    if (!move_uploaded_file((string)$file['tmp_name'], c2c_dir() . '/' . $name)) return 'ذخیره‌ی عکس انجام نشد؛ دوباره امتحان کن.';
    q('INSERT INTO c2c_receipts (token, user_id, amount, last4, paid_time, file, status, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [$c['token'], $c['user_id'], c2c_amount($c), $last4, mb_substr(trim($time), 0, 20), $name, 'open', now()]);
    q("UPDATE checkouts SET status = 'review', gateway = 'c2c' WHERE token = ?", [$c['token']]);
    try {
        require_once __DIR__ . '/jobs.php';
        $it = item((string)$c['item']);
        send_report("🧾 رسید کارت‌به‌کارت جدید\n" . ($it['title'] ?? $c['item']) . ' — ' . number_format(c2c_amount($c)) . " تومان\nکارت: ****" . $last4 . "\nبرای تأیید: پنل › رسیدهای کارت‌به‌کارت");
    } catch (Throwable $e) {
    }
    return null;
}

/** Approve or reject a receipt (panel). Approving applies the purchase exactly once. */
function c2c_decide(int $id, bool $ok, string $reason, string $by): ?string
{
    $r = row('SELECT * FROM c2c_receipts WHERE id = ?', [$id]);
    if (!$r) return 'پیدا نشد.';
    if ($r['status'] !== 'open') return 'این رسید قبلاً بررسی شده.';
    $c = row('SELECT * FROM checkouts WHERE token = ?', [$r['token']]);
    if (!$c) return 'خریدش پیدا نشد.';
    $it = item((string)$c['item']);
    q('UPDATE c2c_receipts SET status = ?, reason = ?, decided_by = ?, decided_at = ? WHERE id = ?', [$ok ? 'approved' : 'rejected', $reason !== '' ? mb_substr($reason, 0, 300) : null, $by, now(), $id]);
    if ($ok) {
        // the amount actually paid is what the books show
        q("UPDATE checkouts SET amount = ?, status = 'pending' WHERE token = ? AND status <> 'paid'", [(int)$r['amount'], $c['token']]);
        checkout_mark_paid((string)$c['token'], 'C2C-' . $id);
        $msg = '✅ رسید کارت‌به‌کارتت تأیید شد و ' . ($it['title'] ?? 'خریدت') . ' روی حسابت فعال شد.';
    } else {
        q("UPDATE checkouts SET status = 'failed' WHERE token = ? AND status <> 'paid'", [$c['token']]);
        $msg = '❌ رسید کارت‌به‌کارتت تأیید نشد.' . ($reason !== '' ? "\nدلیل: " . $reason : '') . "\nاگه پولی واریز کردی، از بخش پشتیبانی بهمون پیام بده.";
    }
    // tell them: the bot when linked, and always in the app's INZO chat
    try {
        tg_send_user((int)$r['user_id'], $msg);
        q('INSERT INTO messages (title, body, link, audience, user_id, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, NULL, ?, ?, ?, ?, 1, ?, ?)',
            [$ok ? 'پرداخت تأیید شد' : 'رسید تأیید نشد', $msg, 'user', $r['user_id'], now(), date('Y-m-d H:i:s', time() + 30 * 86400), $by, now()]);
    } catch (Throwable $e) {
    }
    return null;
}
