<?php
declare(strict_types=1);

/*
 * api.inzochat.ir — what the app talks to.
 *
 *   POST   /auth/code      {phone}           → sends a login code
 *   POST   /auth/verify    {phone, code}     → {token, user}
 *   GET    /me                                → {user}
 *   GET    /config                            → {review_demo, min_version, notice}
 *   POST   /checkout       {item}             → {token, url}
 *   GET    /checkout/{t}                      → {status, item, user}
 *   POST   /ai/use         {n, feature, model, tokens_in, tokens_out} → {left}  (402 when not enough)
 *   POST   /replies/use    {n} → {left}  ready replies; 402 when the free personal tier ran out
 *   GET    /messages                          → {list}   in-app messages for this user
 *   POST   /messages/{id}/seen
 *   GET    /inzo  ·  POST /inzo/reply {text}  ·  POST /inzo/seen {ids}  ·  GET /inzo/media/{name}  ·  POST /stories/{id}/seen|click
 *   POST   /usage          {channels, msgs_in, msgs_out, auto_replies, ai_replies, features}   once a day
 *   GET    /tickets  ·  POST /tickets {subject, text}  ·  GET /tickets/{id}  ·  POST /tickets/{id} {text}
 *   POST   /crash          {message, stack, platform, version, model}
 *   POST   /auth/replace   {pending, drop:[id]} → {token, user}   after a 409 too_many_devices (limit per number, 3 by default)
 *   GET    /sessions  ·  DELETE /sessions/{id}   devices signed in with this number
 *   POST   /auth/logout
 *   DELETE /account
 *
 *   /social/…  ·  POST /hooks/zernio   Instagram & WhatsApp — see lib/social.php
 *   /tools/…   ·  GET /f/{token}       voice→text, remove-bg, upscale, translate — see lib/tools.php
 *
 * The app sends X-Inzo-Platform, X-Inzo-Version, X-Inzo-Device, X-Inzo-Model on every request.
 */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/social.php';
require __DIR__ . '/../lib/tools.php';
require_once __DIR__ . '/../lib/crypto.php';   // the AI key is stored encrypted
require __DIR__ . '/../lib/ai.php';
require __DIR__ . '/../lib/assistant.php';
require __DIR__ . '/../lib/inzo_chat.php';
require __DIR__ . '/../lib/sync.php';
require __DIR__ . '/../lib/shop.php';
require __DIR__ . '/../lib/ops.php';
require __DIR__ . '/../lib/net.php';
require_once __DIR__ . '/../lib/mode.php';

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');

function out(int $status, array $data): void
{
    http_response_code($status);
    echo json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

function fail(int $status, string $error, string $fa): void
{
    out($status, ['error' => $error, 'message' => $fa]);
}

function body(): array
{
    $j = json_decode((string)file_get_contents('php://input'), true);
    return is_array($j) ? $j : $_POST;
}

function bearer(): ?string
{
    $h = $_SERVER['HTTP_AUTHORIZATION'] ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? '';
    if ($h === '' && function_exists('getallheaders')) {
        foreach (getallheaders() as $k => $v) {
            if (strtolower($k) === 'authorization') $h = $v;
        }
    }
    return preg_match('/^Bearer\s+(\S+)$/i', $h, $m) ? $m[1] : null;
}

/** 409 with the devices to choose from; the app shows them and calls /auth/replace. */
function too_many_devices(array $got): void
{
    out(409, ['error' => 'too_many_devices', 'message' => 'این شماره روی ' . fa_digits($got['limit']) . ' دستگاه وارد شده؛ از یکی از اون‌ها خارج شو یا با پشتیبانی تماس بگیر', 'pending' => $got['pending'], 'limit' => $got['limit'], 'locked' => true, 'devices' => $got['devices']]);
}

function need_user(): array
{
    $u = session_user(bearer());
    if (!$u) fail(401, 'unauthorized', 'دوباره وارد حسابت شو');
    if (!empty($u['suspended'])) fail(403, 'suspended', 'حسابت معلق شده؛ با پشتیبانی Inzo تماس بگیر');
    return $u;
}

/** The shop this session works on: for a team member, its owner's account (with '_member'). */
function need_shop(): array
{
    return team_shop_of(need_user());
}

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$path = '/' . trim((string)parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH), '/');
$path = preg_replace('#^/(api/)?(v1/)?#', '/', $path);

try {
    // ───────────── login ─────────────
    if ($method === 'POST' && $path === '/auth/code') {
        $phone = normalize_phone((string)(body()['phone'] ?? ''));
        if (!$phone) fail(422, 'bad_phone', 'شماره موبایل درست نیست');
        $e = login_code_send($phone);
        if ($e !== null) fail(str_contains($e, 'بسته') ? 403 : (str_contains($e, 'پیامک') ? 502 : 429), 'code_failed', $e);
        $n = $phone === cfg('review_phone') ? strlen((string)cfg('review_code')) : (version_ok(device_headers()['version'], '0.83') ? 6 : 5);
        out(200, ['ok' => true, 'expires_in' => 300, 'digits' => max(4, min(8, $n))]);
    }

    if ($method === 'POST' && $path === '/auth/verify') {
        $b = body();
        $phone = normalize_phone((string)($b['phone'] ?? ''));
        if (!$phone) fail(422, 'bad_input', 'شماره یا کد درست نیست');
        $e = login_code_check($phone, (string)($b['code'] ?? ''));
        if ($e !== null) fail($e[0] === 'too_many' ? 429 : ($e[0] === 'bad_input' ? 422 : 401), $e[0], $e[1]);
        $u = user_sign_in($phone, (string)($b['ref'] ?? ''));
        if (!empty($u['suspended'])) fail(403, 'suspended', 'حسابت معلق شده؛ با پشتیبانی Inzo تماس بگیر');
        $got = session_for_device($u, device_headers());
        if (isset($got['pending'])) too_many_devices($got);
        out(200, ['token' => $got['token'], 'user' => user_json($u)]);
    }

    // the account was on its device limit: the app chose which device(s) to sign out, then signs in here
    if ($method === 'POST' && $path === '/auth/replace') {
        $b = body();
        $p = row('SELECT * FROM login_pending WHERE token_hash = ? AND expires_at > ?', [hash('sha256', (string)($b['pending'] ?? '')), now()]);
        if (!$p) fail(401, 'expired', 'زمانش گذشت؛ دوباره کد بگیر');
        $u = user_by_id((int)$p['user_id']);
        if (!$u || $u['deleted_at'] !== null) fail(401, 'expired', 'زمانش گذشت؛ دوباره کد بگیر');
        if (!empty($u['suspended'])) fail(403, 'suspended', 'حسابت معلق شده؛ با پشتیبانی Inzo تماس بگیر');
        // a device that isn't signed in yet may not sign others out (14-day rule): only an
        // older device, or support from the panel, can free a place
        fail(403, 'new_device', 'دستگاه جدید نمی‌تونه بقیه رو خارج کنه؛ از یکی از دستگاه‌های قبلی خارج شو یا با پشتیبانی تماس بگیر');
        $got = session_for_device($u, ['platform' => $p['platform'], 'version' => $p['app_version'], 'device' => $p['device_id'], 'model' => $p['device_model']]);
        if (isset($got['pending'])) too_many_devices($got);
        q('DELETE FROM login_pending WHERE token_hash = ?', [$p['token_hash']]);
        out(200, ['token' => $got['token'], 'user' => user_json($u)]);
    }

    // the devices this number is signed in on; sign one out
    if ($method === 'GET' && $path === '/sessions') {
        $u = need_user();
        $cur = hash('sha256', (string)bearer());
        $me = row('SELECT created_at FROM sessions WHERE token_hash = ?', [$cur]);
        $settleAt = strtotime((string)($me['created_at'] ?? 'now')) + DEVICE_SETTLE_DAYS * 86400;
        out(200, [
            'limit' => device_limit($u),
            // until then this device may sign out only itself and newer devices
            'settleAt' => $settleAt > time() ? $settleAt * 1000 : null,
            'list' => array_map(fn($s) => device_json($s, $cur), device_sessions((int)$u['id'])),
        ]);
    }
    if ($method === 'DELETE' && preg_match('#^/sessions/([0-9a-f]{16})$#', $path, $m)) {
        $u = need_user();
        $r = device_drop((int)$u['id'], $m[1], hash('sha256', (string)bearer()));
        if ($r === false) fail(404, 'not_found', 'این دستگاه دیگه وارد نیست');
        if (is_string($r)) fail(403, 'too_new', 'این دستگاه تازه وارد شده؛ تا ' . fa_digits(jdate_short($r)) . ' نمی‌تونه دستگاه‌های قبلی رو خارج کنه. اگه فوریه با پشتیبانی تماس بگیر');
        out(200, ['ok' => true]);
    }

    if ($method === 'POST' && $path === '/auth/logout') {
        $t = bearer();
        if ($t) q('DELETE FROM sessions WHERE token_hash = ?', [hash('sha256', $t)]);
        out(200, ['ok' => true]);
    }

    // ───────────── website (inzo.chat): live prices and whether it sells ─────────────
    if ($method === 'GET' && $path === '/site') {
        $origin = (string)($_SERVER['HTTP_ORIGIN'] ?? '');
        if (preg_match('#^https://(www\.)?(inzo\.chat|inzochat\.ir)$#', $origin)) {
            header('Access-Control-Allow-Origin: ' . $origin);
            header('Vary: Origin');
        }
        header('Cache-Control: public, max-age=120');
        out(200, [
            'sales' => flag('web_sales', '0') === '1',
            'sitePlans' => site_catalog(),
            'packs' => pack_catalog(),
            'apk' => flag('apk_url', '') !== '' ? ['url' => flag('apk_url', ''), 'version' => flag('apk_version', '')] : null,
            'bot' => tg_ready() ? tg_username() : null,
            'buy' => rtrim((string)cfg('pay_url'), '/') . '/buy',
            'plans' => catalog(),
            'trial_days' => (int)cfg('trial_days', 15),
            'trial_ai' => (int)cfg('trial_ai', 50),
        ]);
    }

    // ───────────── app config (no login needed) ─────────────
    if ($method === 'GET' && $path === '/config') {
        $dev = device_headers();
        // the lowest version that may still run: the general one, or this platform's own when it's higher
        $minv = flag('min_version', '0.20');
        if ($dev['platform'] && ($pv = flag('min_version_' . $dev['platform'], '')) !== '' && !version_ok($minv, $pv)) $minv = $pv;
        out(200, [
            'review_demo' => flag('review_demo', '1') === '1',
            'min_version' => $minv,
            'notice' => flag('notice', ''),
            'notice_level' => flag('notice_level', 'info'),
            'plans' => catalog(),
            'sitePlans' => site_catalog(),
            'packs' => pack_catalog(),
            'bot' => tg_ready() ? tg_username() : null,
            'apk' => flag('apk_url', '') !== '' ? ['url' => flag('apk_url', ''), 'version' => flag('apk_version', '')] : null,
            'trial_days' => (int)cfg('trial_days', 15),
            'features' => features_for($dev['platform'], $dev['version'], $dev['device']),
            'nps_days' => (int)flag('nps_days', '90'),
            'shenava_ver' => (int)flag('shenava_ver', '1'),
            // the on-phone voice model, from this server when it's here (api/stt/): Hugging Face isn't reachable from Iran
            // on-phone Persian voice model (Shenava), served from api/stt/
            // W2: a CDN in front of api/stt/ (config stt_cdn_url, e.g. https://cdn.inzochat.ir/stt/) downloads much faster
            'shenava_url' => is_file(__DIR__ . '/stt/shenava-koochik-int8.onnx') && is_file(__DIR__ . '/stt/shenava-tokens.txt')
                ? ((string)cfg('stt_cdn_url', '') !== '' ? rtrim((string)cfg('stt_cdn_url'), '/') . '/' : rtrim((string)cfg('api_url', ''), '/') . '/stt/') : null,
            // X6: words the voice model keeps getting wrong → the phone fixes them right away (panel › صدا › اشتباه‌ها)
            'stt_fixes' => json_decode(flag('stt_fixes', '[]'), true) ?: [],
            // v74: the assistant's own voice (three files beside Shenava's), and words it reads wrong
            'asst_voice' => asst_voice_config(),
            'tiny_asr' => tiny_asr_config(),
        ]);
    }

    // ───────────── Instagram & WhatsApp (lib/social.php) ─────────────
    social_routes($method, $path);
    seller_routes($method, $path);

    // ───────────── extra tools via Nest API (lib/tools.php) ─────────────
    tools_routes($method, $path);

    // ───────────── the assistant's smart answers (lib/assistant.php) ─────────────
    assistant_routes($method, $path);

    // ───────────── the INZO chat and stories (lib/inzo_chat.php) ─────────────
    inzo_routes($method, $path);
    sync_routes($method, $path);
    team_routes($method, $path);
    shop_routes($method, $path);
    ops_routes($method, $path);
    net_routes($method, $path);

    // ───────────── account ─────────────
    if ($method === 'GET' && $path === '/me') {
        $me = need_user();
        $shop = team_shop_of($me);
        // a member works under the shop's subscription; the number shown is their own
        $j = user_json($shop);
        $j['phone'] = $me['phone'];
        $j['team'] = isset($shop['_member']) || (int)val("SELECT COUNT(*) FROM team_members WHERE owner_id = ? AND status IN ('invited', 'active')", [$shop['id']]) > 0 ? team_json($shop) : null;
        $j['invites'] = team_invites($me);
        out(200, ['user' => $j]);
    }

    if ($method === 'DELETE' && $path === '/account') {
        $u = need_user();
        // an open phone isn't enough for this: the number itself says yes (a fresh SMS code)
        $code = (string)(body()['code'] ?? '');
        if ($code === '') fail(428, 'code_needed', 'برای حذف حساب باید کد پیامکی رو وارد کنی؛ نسخه‌ی جدید اینزو رو نصب کن');
        $e = login_code_check((string)$u['phone'], $code);
        if ($e !== null) fail($e[0] === 'too_many' ? 429 : ($e[0] === 'bad_input' ? 422 : 403), $e[0], $e[1]);
        try { tg_send_user((int)$u['id'], "🗑 حساب اینزو حذف شد\nاگه این کار تو نبود، همین الان به پشتیبانی پیام بده؛ تا ۱۵ روز می‌شه پیگیریش کرد."); } catch (Throwable $e) {}
        // keeps paid records for accounting; the phone is freed for a fresh sign-up (and kept
        // aside 6 months, as the law asks); the shop's sealed copy is erased by the cron in 15 days
        q('UPDATE users SET deleted_at = ?, del_phone = phone, phone = ?, sync_off = 1 WHERE id = ?', [now(), 'x' . $u['id'], $u['id']]);
        q('DELETE FROM sessions WHERE user_id = ?', [$u['id']]);
        try {
            q('DELETE FROM sync_pair WHERE user_id = ?', [$u['id']]);
            // a team member's place goes too
            q("UPDATE team_members SET status = 'left' WHERE user_id = ?", [$u['id']]);
            // gone from Inzo to Inzo: no ID, nobody can find or write to it (the messages stay locked as they are)
            q('DELETE FROM net_profiles WHERE user_id = ?', [$u['id']]);
            q("UPDATE net_links SET status = 'blocked', blocked_by = ? WHERE a_id = ? OR b_id = ?", [$u['id'], $u['id'], $u['id']]);
        } catch (Throwable $e) {
        }
        // Instagram / WhatsApp: access removed and what we kept about them erased (Meta data deletion)
        foreach (q("SELECT DISTINCT platform FROM social_accounts WHERE user_id = ? AND status <> 'removed'", [$u['id']])->fetchAll() as $r) {
            try { social_forget($u, (string)$r['platform']); } catch (Throwable $e) {}
        }
        out(200, ['ok' => true]);
    }

    // ───────────── Inzo's Telegram bot (lib/tgbot.php) ─────────────
    if ($method === 'POST' && $path === '/tg/hook') {
        if (!tg_ready() || !hash_equals(tg_secret(), (string)($_SERVER['HTTP_X_TELEGRAM_BOT_API_SECRET_TOKEN'] ?? ''))) fail(403, 'forbidden', 'no');
        $up = json_decode((string)file_get_contents('php://input'), true);
        try {
            if (is_array($up)) tg_handle($up);
        } catch (Throwable $e) {
            error_log('inzo tg: ' . $e->getMessage());
        }
        out(200, ['ok' => true]); // always 200, or Telegram keeps resending
    }
    if ($method === 'GET' && $path === '/bot') {
        $u = need_user();
        out(200, ['ready' => tg_ready(), 'username' => tg_ready() ? tg_username() : null, 'linked' => tg_linked((int)$u['id'])]);
    }
    if ($method === 'POST' && $path === '/bot/link') {
        $u = need_user();
        if (!tg_ready()) fail(503, 'no_bot', 'ربات تلگرام اینزو هنوز راه نیفتاده');
        out(200, ['url' => tg_link_url((int)$u['id'])]);
    }

    // ───────────── payments ─────────────
    if ($method === 'POST' && $path === '/checkout') {
        $u = need_user();
        $it = item((string)(body()['item'] ?? ''));
        if (!$it || !$it['active']) fail(422, 'bad_item', 'این مورد برای خرید وجود ندارد');
        if ($it['ai'] > 0 && !can_use($u)) fail(409, 'need_subscription', 'بسته‌ی پیام فقط با اشتراک فعال خریدنی است');
        if ($it['site_months'] > 0 && $it['months'] > 0 && ($u['mode'] ?? 'business') !== 'business') fail(409, 'business_only', '«اشتراک + سایت» برای حالت کسب‌وکاره');
        if ($it['site_months'] > 0 && $it['months'] <= 0 && (!sub_active($u) || ($u['mode'] ?? 'business') !== 'business')) fail(409, 'need_subscription', 'پلن سایت فقط با اشتراک فعال کسب‌وکار خریدنیه');
        if ($it['replies'] > 0 && ($u['mode'] ?? '') !== 'personal') fail(409, 'personal_only', 'بسته‌ی پاسخ آماده برای حالت شخصیه؛ پکیج‌های کسب‌وکار محدودیت ندارن');
        $token = checkout_create($u, $it, (string)(body()['coupon'] ?? ''), 'app');
        out(200, ['token' => $token, 'url' => rtrim((string)cfg('pay_url'), '/') . '/checkout?t=' . rawurlencode($token) . '&item=' . rawurlencode($it['id'])]);
    }

    if ($method === 'GET' && preg_match('#^/checkout/([A-Za-z0-9_-]{10,64})$#', $path, $m)) {
        $u = need_user();
        $c = row('SELECT * FROM checkouts WHERE token = ? AND user_id = ?', [$m[1], $u['id']]);
        if (!$c) fail(404, 'not_found', 'پرداخت پیدا نشد');
        out(200, ['status' => $c['status'], 'item' => $c['item'], 'ref' => $c['ref_id'], 'user' => user_json(user_by_id((int)$u['id']))]);
    }

    // ───────────── ready replies (limited on the free personal tier) ─────────────
    if ($method === 'POST' && $path === '/replies/use') {
        $u = need_shop();
        $n = max(1, min(50, (int)(body()['n'] ?? 1)));
        $left = use_replies((int)$u['id'], $n);
        if ($left < 0) fail(402, 'no_replies_left', 'پاسخ‌های آماده‌ی این ماهت تموم شده');
        out(200, ['left' => $left]);
    }

    // ───────────── AI usage ─────────────
    if ($method === 'POST' && $path === '/ai/use') {
        $u = need_shop(); // a team member uses the shop's AI messages
        $b = body();
        $n = max(1, min(50, (int)($b['n'] ?? 1)));
        ai_check_cap($u);
        $left = use_ai((int)$u['id'], $n);
        if ($left < 0) fail(402, 'no_ai_left', 'پیام‌های هوش مصنوعی‌ات تموم شده');
        $feature = preg_match('/^[a-zA-Z]{2,20}$/', (string)($b['feature'] ?? '')) ? (string)$b['feature'] : 'assistant';
        ai_feature_cap((int)$u['id'], $feature);
        q('INSERT INTO ai_log (user_id, at, feature, model, tokens_in, tokens_out, n) VALUES (?, ?, ?, ?, ?, ?, ?)', [
            $u['id'], now(), $feature, mb_substr((string)($b['model'] ?? ''), 0, 60) ?: null, max(0, (int)($b['tokens_in'] ?? 0)), max(0, (int)($b['tokens_out'] ?? 0)), $n,
        ]);
        out(200, ['left' => $left]);
    }

    // ───────────── in-app messages ─────────────
    if ($method === 'GET' && $path === '/messages') {
        $u = need_user();
        $list = [];
        foreach (q('SELECT m.*, s.at AS seen FROM messages m LEFT JOIN message_seen s ON s.message_id = m.id AND s.user_id = ?
                    WHERE m.active = 1 AND m.starts_at <= ? AND (m.ends_at IS NULL OR m.ends_at > ?) ORDER BY m.starts_at DESC LIMIT 30', [$u['id'], now(), now()]) as $m) {
            if (!audience_has($m, $u)) continue;
            $list[] = ['id' => (int)$m['id'], 'title' => $m['title'], 'body' => $m['body'], 'link' => $m['link'], 'at' => date('c', strtotime((string)$m['starts_at'])), 'seen' => $m['seen'] !== null];
        }
        out(200, ['list' => $list]);
    }
    if ($method === 'POST' && preg_match('#^/messages/(\d+)/seen$#', $path, $m)) {
        $u = need_user();
        q('INSERT IGNORE INTO message_seen (message_id, user_id, at) VALUES (?, ?, ?)', [(int)$m[1], $u['id'], now()]);
        out(200, ['ok' => true]);
    }

    // personal ⇄ business, right away (the free personal tier depends on it)
    if ($method === 'POST' && $path === '/me/mode') {
        $u = need_user();
        $mode = (string)(body()['mode'] ?? '');
        if (!in_array($mode, ['business', 'personal'], true)) fail(422, 'bad_mode', 'حالت درست نیست');
        // a team member can't change the shop's mode
        if ((int)(val("SELECT COUNT(*) FROM team_members WHERE user_id = ? AND status = 'active'", [$u['id']]) ?? 0) > 0 && $mode === 'personal') {
            fail(403, 'member', 'عضو تیم یه فروشگاه نمی‌تونه حالت رو عوض کنه');
        }
        out(200, ['user' => user_json(mode_switch($u, $mode))]);
    }

    // ───────────── daily usage snapshot (counts only, no message content) ─────────────
    if ($method === 'POST' && $path === '/usage') {
        $u = need_user();
        $b = body();
        $clean = [
            'channels' => array_values(array_filter(array_map(fn($c) => preg_replace('/[^a-z_]/', '', strtolower((string)$c)), (array)($b['channels'] ?? [])))),
            'msgs_in' => max(0, (int)($b['msgs_in'] ?? 0)), 'msgs_out' => max(0, (int)($b['msgs_out'] ?? 0)),
            'auto_replies' => max(0, (int)($b['auto_replies'] ?? 0)), 'ai_replies' => max(0, (int)($b['ai_replies'] ?? 0)),
            'chats' => max(0, (int)($b['chats'] ?? 0)), 'orders' => max(0, (int)($b['orders'] ?? 0)), 'products' => max(0, (int)($b['products'] ?? 0)),
            'features' => array_slice(array_map('intval', (array)($b['features'] ?? [])), 0, 30, true),
        ];
        // (the mode changes only through /me/mode: it freezes days and schedules the business's erase)
        q('INSERT INTO usage_daily (user_id, day, data, updated_at) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE data = VALUES(data), updated_at = VALUES(updated_at)',
            [$u['id'], date('Y-m-d'), json_encode($clean, JSON_UNESCAPED_UNICODE), now()]);
        out(200, ['ok' => true]);
    }

    // ───────────── support tickets ─────────────
    if ($method === 'GET' && $path === '/tickets') {
        $u = need_user();
        $list = q('SELECT id, subject, status, updated_at FROM tickets WHERE user_id = ? ORDER BY updated_at DESC LIMIT 50', [$u['id']])->fetchAll();
        out(200, ['list' => array_map(fn($t) => ['id' => (int)$t['id'], 'subject' => $t['subject'], 'status' => $t['status'], 'updatedAt' => date('c', strtotime((string)$t['updated_at']))], $list)]);
    }
    if ($method === 'POST' && $path === '/tickets') {
        $u = need_user();
        $b = body();
        $subject = mb_substr(trim((string)($b['subject'] ?? '')), 0, 150);
        $text = mb_substr(trim((string)($b['text'] ?? '')), 0, 4000);
        if ($subject === '' || $text === '') fail(422, 'bad_input', 'موضوع و متن لازمه');
        if ((int)val("SELECT COUNT(*) FROM tickets WHERE user_id = ? AND created_at > ?", [$u['id'], date('Y-m-d H:i:s', time() - 3600)]) >= 5) fail(429, 'too_many', 'کمی بعد دوباره امتحان کن');
        q('INSERT INTO tickets (user_id, subject, status, created_at, updated_at) VALUES (?, ?, ?, ?, ?)', [$u['id'], $subject, 'open', now(), now()]);
        $id = (int)db()->lastInsertId();
        q('INSERT INTO ticket_msgs (ticket_id, from_admin, text, at) VALUES (?, 0, ?, ?)', [$id, $text, now()]);
        out(200, ['id' => $id]);
    }
    // after a ticket is answered: 1–5 stars
    if ($method === 'POST' && preg_match('#^/tickets/(\d+)/rate$#', $path, $m)) {
        $u = need_user();
        $t = row('SELECT * FROM tickets WHERE id = ? AND user_id = ?', [(int)$m[1], $u['id']]);
        if (!$t) fail(404, 'not_found', 'پیدا نشد');
        $stars = (int)(body()['stars'] ?? 0);
        if ($stars < 1 || $stars > 5) fail(422, 'bad_input', 'امتیاز بین ۱ تا ۵');
        q('UPDATE tickets SET rating = ?, rated_at = ? WHERE id = ?', [$stars, now(), $t['id']]);
        out(200, ['ok' => true]);
    }

    if (preg_match('#^/tickets/(\d+)$#', $path, $m)) {
        $u = need_user();
        $t = row('SELECT * FROM tickets WHERE id = ? AND user_id = ?', [(int)$m[1], $u['id']]);
        if (!$t) fail(404, 'not_found', 'پیدا نشد');
        if ($method === 'POST') {
            $text = mb_substr(trim((string)(body()['text'] ?? '')), 0, 4000);
            if ($text === '') fail(422, 'bad_input', 'متن لازمه');
            q('INSERT INTO ticket_msgs (ticket_id, from_admin, text, at) VALUES (?, 0, ?, ?)', [$t['id'], $text, now()]);
            q("UPDATE tickets SET status = 'open', updated_at = ? WHERE id = ?", [now(), $t['id']]);
            $t['status'] = 'open';
        }
        $msgs = q('SELECT from_admin, by_admin, text, at FROM ticket_msgs WHERE ticket_id = ? ORDER BY id', [$t['id']])->fetchAll();
        out(200, ['id' => (int)$t['id'], 'subject' => $t['subject'], 'status' => $t['status'], 'rating' => isset($t['rating']) ? (int)$t['rating'] : null,
            'msgs' => array_map(fn($x) => ['fromSupport' => (bool)$x['from_admin'], 'text' => $x['text'], 'at' => date('c', strtotime((string)$x['at']))], $msgs)]);
    }

    // ───────────── crash reports (login not required) ─────────────
    if ($method === 'POST' && $path === '/crash') {
        $b = body();
        $msg = mb_substr(trim((string)($b['message'] ?? '')), 0, 500);
        if ($msg === '') fail(422, 'bad_input', 'empty');
        $hourly = (int)val('SELECT COUNT(*) FROM crashes WHERE last_at > ?', [date('Y-m-d H:i:s', time() - 3600)]);
        if ($hourly > 500) out(200, ['ok' => true]);
        $stack = mb_substr((string)($b['stack'] ?? ''), 0, 8000);
        $dh = device_headers();
        $platform = in_array($b['platform'] ?? '', ['ios', 'android', 'windows', 'web'], true) ? $b['platform'] : $dh['platform'];
        $version = preg_match('/^[0-9][0-9.]{0,14}$/', (string)($b['version'] ?? '')) ? (string)$b['version'] : (string)($dh['version'] ?? '');
        $model = mb_substr(preg_replace('/[,]/', ' ', (string)($b['model'] ?? '') ?: (string)($dh['model'] ?? '')), 0, 40);
        // same error + same top of the stack = one entry with a counter
        $hash = sha1($platform . '|' . preg_replace('/\d+/', '#', $msg) . '|' . implode("\n", array_slice(explode("\n", $stack), 0, 4)));
        $c = row('SELECT * FROM crashes WHERE hash = ?', [$hash]);
        if ($c) {
            $vers = array_unique(array_filter(array_merge(explode(',', (string)$c['versions']), [$version])));
            $devs = array_slice(array_unique(array_filter(array_merge(explode(',', (string)$c['devices']), [$model]))), 0, 12);
            q('UPDATE crashes SET count = count + 1, last_at = ?, versions = ?, devices = ?, resolved = 0 WHERE id = ?', [now(), mb_substr(implode(',', $vers), 0, 200), mb_substr(implode(',', $devs), 0, 400), $c['id']]);
        } else {
            q('INSERT INTO crashes (hash, message, stack, platform, versions, devices, first_at, last_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)', [$hash, $msg, $stack, $platform, $version, $model, now(), now()]);
        }
        out(200, ['ok' => true]);
    }

    // cron from a web address (only with the secret key from config.php)
    if ($path === '/cron' && cfg('cron_key') && hash_equals((string)cfg('cron_key'), (string)($_GET['key'] ?? ''))) {
        define('INZO_WEB_CRON', true);
        ob_start();
        require __DIR__ . '/../cron.php';
        ob_end_clean();
        out(200, ['ok' => true]);
    }

    if ($path === '/' || $path === '') out(200, ['name' => 'Inzo API', 'ok' => true]);
    fail(404, 'not_found', 'not found');
} catch (Throwable $e) {
    error_log('inzo api: ' . $e->getMessage());
    fail(500, 'server_error', 'خطای سرور؛ کمی بعد دوباره امتحان کن');
}
