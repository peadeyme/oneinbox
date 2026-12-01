<?php
declare(strict_types=1);

/*
 * pay.inzochat.ir/social?s=STATE — where Instagram / WhatsApp sends people back
 * after they allowed Inzo. Saves the connected page / number, then back to the app.
 */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/page.php';
require __DIR__ . '/../lib/zernio.php';
require __DIR__ . '/view.php';

$state = (string)($_GET['s'] ?? '');
$st = preg_match('/^[A-Za-z0-9_-]{10,64}$/', $state) ? row('SELECT * FROM social_states WHERE state = ?', [$state]) : null;
$scheme = cfg('app_scheme', 'inzo');
if (!$st || strtotime((string)$st['created_at']) < time() - 3600) {
    pay_message('این لینک معتبر نیست', 'از داخل Inzo دوباره «اتصال» رو بزن.', 'red', $scheme . '://social?ok=0');
    exit;
}
$platform = (string)$st['platform'];
$label = $platform === 'whatsapp' ? 'واتس‌اپ' : 'اینستاگرام';
$back = fn(bool $ok, string $why = '') => $scheme . '://social?' . http_build_query(['platform' => $platform, 'ok' => $ok ? 1 : 0, 'why' => $why]);
$u = user_by_id((int)$st['user_id']);

$error = (string)($_GET['error'] ?? '');
$accountId = (string)($_GET['accountId'] ?? '');
if ($error !== '' || $accountId === '' || !$u) {
    $why = match ($error) {
        'oauth_denied' => 'اجازه‌ی دسترسی داده نشد. اگه نظرت عوض شد، دوباره «اتصال» رو بزن.',
        'no_facebook_pages' => 'این حساب پیج فیسبوک نداره؛ با «ورود با اینستاگرام» وصل شو.',
        'no_instagram' => 'حساب اینستاگرام حرفه‌ای (Business یا Creator) پیدا نشد. توی صفحه‌ی متا، پیج اینستاگرامت رو انتخاب کن و دوباره امتحان کن.',
        'bad_state' => 'این لینک منقضی شده؛ از داخل Inzo دوباره «اتصال» رو بزن.',
        default => (string)($_GET['error_message'] ?? '') ?: 'اتصال کامل نشد. دوباره امتحان کن.',
    };
    q('DELETE FROM social_states WHERE state = ?', [$state]);
    pay_message("اتصال $label انجام نشد", $why, 'red', $back(false, $error ?: 'failed'));
    exit;
}

// through Meta (Inzo's own app): /meta/callback already saved the page
if (($_GET['provider'] ?? '') === 'meta') {
    $acc = row("SELECT * FROM social_accounts WHERE user_id = ? AND platform = 'instagram' AND zernio_account_id = ? AND status = 'active'", [$u['id'], $accountId]);
    q('DELETE FROM social_states WHERE state = ?', [$state]);
    if (!$acc) {
        pay_message("اتصال $label انجام نشد", 'اتصال کامل نشد. دوباره امتحان کن.', 'red', $back(false, 'failed'));
        exit;
    }
    $username = (string)$acc['username'];
    pay_message("$label وصل شد", ($username !== '' ? "@$username" . ' — ' : '') . 'حالا برگرد به Inzo؛ پیام‌ها همون‌جا میان.', 'green', $back(true), 'برگشت به Inzo');
    exit;
}

// details of the connected account (username, name, photo)
$info = null;
if ($u['zernio_profile_id']) {
    [, $j] = zernio('GET', '/accounts', ['profileId' => $u['zernio_profile_id'], 'platform' => $platform]);
    foreach (zlist($j, ['accounts', 'data']) as $a) {
        if (is_array($a) && (string)zpick($a, '_id', 'id', 'accountId') === $accountId) $info = $a;
    }
}
$username = (string)(zpick($info, 'username', 'displayPhoneNumber', 'phoneNumber') ?? ($_GET['username'] ?? ''));
$name = (string)(zpick($info, 'displayName', 'name', 'verifiedName') ?? $username);
$picture = zpick($info, 'profilePicture', 'profilePictureUrl', 'avatar', 'picture');

// one page / number per subscription: a new connection replaces the old one
foreach (q("SELECT * FROM social_accounts WHERE user_id = ? AND platform = ? AND status = 'active' AND zernio_account_id <> ?", [$u['id'], $platform, $accountId])->fetchAll() as $old) {
    zernio('DELETE', '/accounts/' . rawurlencode((string)$old['zernio_account_id']));
    q("UPDATE social_accounts SET status = 'removed' WHERE id = ?", [$old['id']]);
}
q("INSERT INTO social_accounts (user_id, platform, zernio_account_id, username, name, picture, status, connected_at)
   VALUES (?, ?, ?, ?, ?, ?, 'active', ?)
   ON DUPLICATE KEY UPDATE user_id = VALUES(user_id), username = VALUES(username), name = VALUES(name), picture = VALUES(picture), status = 'active', connected_at = VALUES(connected_at)",
    [$u['id'], $platform, $accountId, mb_substr($username, 0, 80), mb_substr($name, 0, 120), is_string($picture) ? mb_substr($picture, 0, 1000) : null, now()]);
q('DELETE FROM social_states WHERE state = ?', [$state]);

pay_message("$label وصل شد", ($username !== '' ? "@$username" . ' — ' : '') . 'حالا برگرد به Inzo؛ پیام‌ها همون‌جا میان.', 'green', $back(true), 'برگشت به Inzo');
