<?php
declare(strict_types=1);

/*
 * pay.inzochat.ir/social?s=STATE — where Instagram / WhatsApp sends people back
 * after they allowed Inzo. The page must really be in this person's own profile, and whoever
 * holds it confirms the Inzo account it goes to; then it's saved and back to the app.
 */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/page.php';
require_once __DIR__ . '/../lib/social.php';
require_once __DIR__ . '/../lib/crypto.php';
require __DIR__ . '/view.php';

header('X-Frame-Options: DENY');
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

// ── «yes» or «no» on the page below ──
if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST') {
    $i = json_decode((string)decrypt_secret((string)($st['pending'] ?? '')), true);
    if (!is_array($i) || !$u || !hash_equals(social_confirm_key($st), (string)($_POST['k'] ?? ''))) {
        pay_message('این لینک معتبر نیست', 'از داخل Inzo دوباره «اتصال» رو بزن.', 'red', $back(false, 'bad_state'));
        exit;
    }
    if (($_POST['ok'] ?? '') !== '1') {
        social_connect_drop($st);
        pay_message('وصل نشد', 'هیچی وصل نشد و دسترسی اینزو برداشته شد. اگه یکی دیگه این لینک رو برات فرستاده بود، بهش اعتماد نکن.', 'amber', $back(false, 'declined'));
        exit;
    }
    // once: two taps don't do it twice
    if (q('DELETE FROM social_states WHERE state = ?', [$state])->rowCount() === 1) social_connect_save($u, $platform, $i);
    pay_message("$label وصل شد", ($i['username'] !== '' ? '@' . $i['username'] . ' — ' : '') . 'حالا برگرد به Inzo؛ پیام‌ها همون‌جا میان.', 'green', $back(true), 'برگشت به Inzo');
    exit;
}

$error = (string)($_GET['error'] ?? '');
$accountId = (string)($_GET['accountId'] ?? '');
if ($error !== '' || $accountId === '' || !$u) {
    $why = match ($error) {
        'oauth_denied' => 'اجازه‌ی دسترسی داده نشد. اگه نظرت عوض شد، دوباره «اتصال» رو بزن.',
        'no_facebook_pages' => 'این حساب پیج فیسبوک نداره؛ با «ورود با اینستاگرام» وصل شو.',
        'no_instagram' => 'حساب اینستاگرام حرفه‌ای (Business یا Creator) پیدا نشد. توی صفحه‌ی متا، پیج اینستاگرامت رو انتخاب کن و دوباره امتحان کن.',
        'bad_state' => 'این لینک منقضی شده؛ از داخل Inzo دوباره «اتصال» رو بزن.',
        default => 'اتصال کامل نشد. دوباره امتحان کن.',
    };
    q('DELETE FROM social_states WHERE state = ?', [$state]);
    pay_message("اتصال $label انجام نشد", $why, 'red', $back(false, $error ?: 'failed'));
    exit;
}

if (($_GET['provider'] ?? '') === 'meta') {
    // through Meta (Inzo's own app): /meta/callback already proved it and is holding it
    $info = json_decode((string)decrypt_secret((string)($st['pending'] ?? '')), true);
    if (!is_array($info) || (string)$info['id'] !== $accountId) $info = null;
} else {
    // through Zernio: the address only NAMES a page. It counts only when Zernio itself lists it
    // under this person's own profile — otherwise anyone could write another shop's page here.
    $info = null;
    $pid = (string)$u['zernio_profile_id'];
    if ($pid !== '') {
        [$zs, $j] = zernio('GET', '/accounts', ['profileId' => $pid, 'platform' => $platform]);
        if ($zs >= 400) {
            pay_message('یه لحظه صبر کن', 'ارتباط با اینستاگرام چند لحظه قطع شد. همین صفحه رو دوباره باز کن.', 'amber');
            exit;
        }
        foreach (zlist($j, ['accounts', 'data']) as $a) {
            if (!is_array($a) || (string)zpick($a, '_id', 'id', 'accountId') !== $accountId) continue;
            $owner = (string)(zpick($a, 'profileId._id', 'profileId.id', 'profileId', 'profile._id', 'profile.id') ?? '');
            $kind = strtolower((string)(zpick($a, 'platform') ?? $platform));
            if (($owner !== '' && $owner !== $pid) || $kind !== $platform) continue;
            $info = ['provider' => 'zernio', 'id' => $accountId,
                'username' => (string)(zpick($a, 'username', 'displayPhoneNumber', 'phoneNumber') ?? ''),
                'name' => (string)(zpick($a, 'displayName', 'name', 'verifiedName', 'username') ?? ''),
                'picture' => zpick($a, 'profilePicture', 'profilePictureUrl', 'avatar', 'picture')];
        }
    }
    if ($info) social_connect_hold($state, $info);
}
if (!$info) {
    social_problem('connect refused: the page in the address is not in this account', $platform . ' ' . mb_substr($accountId, 0, 64) . ' user ' . $u['id']);
    q('DELETE FROM social_states WHERE state = ?', [$state]);
    pay_message("اتصال $label انجام نشد", 'اتصال کامل نشد. از داخل Inzo دوباره امتحان کن.', 'red', $back(false, 'failed'));
    exit;
}

// ── which Inzo account it goes to: whoever holds the page sees it and says yes ──
page_head("اتصال $label · Inzo", pay_css());
echo '<div class="wrap">';
pay_brand();
echo '<div class="card"><h1>' . h($label) . ' به این حساب وصل بشه؟</h1>';
echo '<p class="center">پیام‌ها و کامنت‌ها می‌رن توی این حساب اینزو. اگه شماره‌ی زیر مال تو نیست، «نه» رو بزن.</p>';
if ($info['username'] !== '') echo '<div class="row"><span>' . h($platform === 'whatsapp' ? 'شماره' : 'پیج') . '</span><b class="ltr">' . h(($platform === 'whatsapp' ? '' : '@') . $info['username']) . '</b></div>';
echo '<div class="row"><span>حساب اینزو</span><b class="ltr">' . h(fa_digits(mask_phone((string)$u['phone']))) . '</b></div>';
$k = h(social_confirm_key($st));
echo '<form method="post" action="?s=' . h(rawurlencode($state)) . '" style="margin-top:16px"><input type="hidden" name="k" value="' . $k . '"><input type="hidden" name="ok" value="1"><button class="btn" type="submit">آره، وصل کن</button></form>';
echo '<form method="post" action="?s=' . h(rawurlencode($state)) . '"><input type="hidden" name="k" value="' . $k . '"><input type="hidden" name="ok" value="0"><button class="linkbtn" type="submit">نه، این شماره‌ی من نیست</button></form>';
echo '</div></div>';
page_foot();
