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
 *   GET    /messages                          → {list}   in-app messages for this user
 *   POST   /messages/{id}/seen
 *   POST   /usage          {channels, msgs_in, msgs_out, auto_replies, ai_replies, features}   once a day
 *   GET    /tickets  ·  POST /tickets {subject, text}  ·  GET /tickets/{id}  ·  POST /tickets/{id} {text}
 *   POST   /crash          {message, stack, platform, version, model}
 *   POST   /auth/logout
 *   DELETE /account
 *
 * The app sends X-Inzo-Platform, X-Inzo-Version, X-Inzo-Device, X-Inzo-Model on every request.
 */

require __DIR__ . '/../lib/bootstrap.php';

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

function need_user(): array
{
    $u = session_user(bearer());
    if (!$u) fail(401, 'unauthorized', 'دوباره وارد حسابت شو');
    if (!empty($u['suspended'])) fail(403, 'suspended', 'حسابت معلق شده؛ با پشتیبانی Inzo تماس بگیر');
    return $u;
}

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$path = '/' . trim((string)parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH), '/');
$path = preg_replace('#^/(api/)?(v1/)?#', '/', $path);

try {
    // ───────────── login ─────────────
    if ($method === 'POST' && $path === '/auth/code') {
        $phone = normalize_phone((string)(body()['phone'] ?? ''));
        if (!$phone) fail(422, 'bad_phone', 'شماره موبایل درست نیست');
        if ($phone === cfg('review_phone')) out(200, ['ok' => true]);
        if (flag('signups_open', '1') !== '1' && !user_by_phone($phone)) fail(403, 'closed', 'ثبت‌نام فعلاً بسته است');

        // limits: one code per 60 s per phone, 5 per hour per phone, 20 per hour per IP
        $last = val('SELECT created_at FROM login_codes WHERE phone = ? ORDER BY id DESC LIMIT 1', [$phone]);
        if ($last && strtotime((string)$last) > time() - 60) fail(429, 'wait', 'یک دقیقه صبر کن و دوباره امتحان کن');
        $hour = date('Y-m-d H:i:s', time() - 3600);
        if ((int)val('SELECT COUNT(*) FROM login_codes WHERE phone = ? AND created_at > ?', [$phone, $hour]) >= 5
            || (int)val('SELECT COUNT(*) FROM login_codes WHERE ip = ? AND created_at > ?', [client_ip(), $hour]) >= 20) {
            fail(429, 'too_many', 'تعداد درخواست زیاد بود؛ کمی بعد دوباره امتحان کن');
        }

        $code = (string)random_int(10000, 99999);
        $logMode = cfg('sms_provider', 'log') === 'log';
        q('INSERT INTO login_codes (phone, code_hash, code_hint, created_at, expires_at, ip) VALUES (?, ?, ?, ?, ?, ?)', [
            $phone, hash('sha256', $phone . '|' . $code), $logMode ? $code : null, now(), date('Y-m-d H:i:s', time() + 300), client_ip(),
        ]);
        if (!send_login_code($phone, $code)) fail(502, 'sms_failed', 'ارسال پیامک انجام نشد؛ کمی بعد دوباره امتحان کن');
        out(200, ['ok' => true, 'expires_in' => 300]);
    }

    if ($method === 'POST' && $path === '/auth/verify') {
        $b = body();
        $phone = normalize_phone((string)($b['phone'] ?? ''));
        $code = preg_replace('/\D/', '', strtr((string)($b['code'] ?? ''), ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']));
        if (!$phone || $code === '') fail(422, 'bad_input', 'شماره یا کد درست نیست');

        if ($phone === cfg('review_phone')) {
            if (!hash_equals((string)cfg('review_code'), $code)) fail(401, 'wrong_code', 'کد اشتباه است');
        } else {
            $c = row('SELECT * FROM login_codes WHERE phone = ? AND used = 0 AND expires_at > ? ORDER BY id DESC LIMIT 1', [$phone, now()]);
            if (!$c) fail(401, 'expired', 'کد منقضی شده؛ دوباره کد بگیر');
            if ((int)$c['attempts'] >= 5) fail(429, 'too_many', 'تلاش زیاد بود؛ دوباره کد بگیر');
            if (!hash_equals((string)$c['code_hash'], hash('sha256', $phone . '|' . $code))) {
                q('UPDATE login_codes SET attempts = attempts + 1 WHERE id = ?', [$c['id']]);
                fail(401, 'wrong_code', 'کد اشتباه است');
            }
            q('UPDATE login_codes SET used = 1, code_hint = NULL WHERE id = ?', [$c['id']]);
        }
        $isNew = !user_by_phone($phone);
        $u = user_get_or_create($phone);
        // a partner's code entered at sign-up: that partner earns on this user's purchases
        if ($isNew && !empty($b['ref'])) {
            $p = row('SELECT id FROM partners WHERE code = ? AND active = 1', [strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string)$b['ref']))]);
            if ($p) q('UPDATE users SET ref_partner = ? WHERE id = ?', [$p['id'], $u['id']]);
        }
        if (!empty($u['suspended'])) fail(403, 'suspended', 'حسابت معلق شده؛ با پشتیبانی Inzo تماس بگیر');
        $token = session_create((int)$u['id']);
        $dev = device_headers();
        q('UPDATE sessions SET platform = ?, app_version = ?, device_id = ?, device_model = ? WHERE token_hash = ?',
            [$dev['platform'], $dev['version'], $dev['device'], $dev['model'], hash('sha256', $token)]);
        out(200, ['token' => $token, 'user' => user_json($u)]);
    }

    if ($method === 'POST' && $path === '/auth/logout') {
        $t = bearer();
        if ($t) q('DELETE FROM sessions WHERE token_hash = ?', [hash('sha256', $t)]);
        out(200, ['ok' => true]);
    }

    // ───────────── app config (no login needed) ─────────────
    if ($method === 'GET' && $path === '/config') {
        $dev = device_headers();
        out(200, [
            'review_demo' => flag('review_demo', '1') === '1',
            'min_version' => flag('min_version', '0.20'),
            'notice' => flag('notice', ''),
            'plans' => catalog(),
            'trial_days' => (int)cfg('trial_days', 15),
            'features' => features_for($dev['platform'], $dev['version']),
        ]);
    }

    // ───────────── account ─────────────
    if ($method === 'GET' && $path === '/me') {
        out(200, ['user' => user_json(need_user())]);
    }

    if ($method === 'DELETE' && $path === '/account') {
        $u = need_user();
        // keeps paid records for accounting; the phone is freed for a fresh sign-up
        q('UPDATE users SET deleted_at = ?, phone = ? WHERE id = ?', [now(), 'x' . $u['id'], $u['id']]);
        q('DELETE FROM sessions WHERE user_id = ?', [$u['id']]);
        out(200, ['ok' => true]);
    }

    // ───────────── payments ─────────────
    if ($method === 'POST' && $path === '/checkout') {
        $u = need_user();
        $it = item((string)(body()['item'] ?? ''));
        if (!$it || !$it['active']) fail(422, 'bad_item', 'این مورد برای خرید وجود ندارد');
        if ($it['ai'] > 0 && !sub_active($u)) fail(409, 'need_subscription', 'بسته‌ی پیام فقط با اشتراک فعال خریدنی است');
        $token = random_token(18);
        q('INSERT INTO checkouts (token, user_id, item, amount, status, created_at) VALUES (?, ?, ?, ?, ?, ?)',
            [$token, $u['id'], $it['id'], $it['price'], 'pending', now()]);
        // a code typed in the app is applied right away (the pay page can still change it)
        // someone who signed up with a partner's code gets that discount on their first purchase
        $code = (string)(body()['coupon'] ?? '');
        if ($code === '' && !empty($u['ref_partner']) && !val("SELECT 1 FROM checkouts WHERE user_id = ? AND status = 'paid' LIMIT 1", [$u['id']])) {
            $code = (string)val('SELECT code FROM partners WHERE id = ? AND active = 1', [$u['ref_partner']]);
        }
        if ($code !== '' && ($cp = discount_code($code))) {
            $price = (int)round($it['price'] * (100 - $cp['percent']) / 100 / 1000) * 1000;
            q('UPDATE checkouts SET coupon = ?, amount = ?, list_price = ?, partner_id = ? WHERE token = ?', [$cp['code'], max(1000, $price), $it['price'], $cp['partner_id'], $token]);
        }
        out(200, ['token' => $token, 'url' => rtrim((string)cfg('pay_url'), '/') . '/checkout?t=' . rawurlencode($token) . '&item=' . rawurlencode($it['id'])]);
    }

    if ($method === 'GET' && preg_match('#^/checkout/([A-Za-z0-9_-]{10,64})$#', $path, $m)) {
        $u = need_user();
        $c = row('SELECT * FROM checkouts WHERE token = ? AND user_id = ?', [$m[1], $u['id']]);
        if (!$c) fail(404, 'not_found', 'پرداخت پیدا نشد');
        out(200, ['status' => $c['status'], 'item' => $c['item'], 'ref' => $c['ref_id'], 'user' => user_json(user_by_id((int)$u['id']))]);
    }

    // ───────────── AI usage ─────────────
    if ($method === 'POST' && $path === '/ai/use') {
        $u = need_user();
        $b = body();
        $n = max(1, min(50, (int)($b['n'] ?? 1)));
        $left = use_ai((int)$u['id'], $n);
        if ($left < 0) fail(402, 'no_ai_left', 'پیام‌های هوش مصنوعی‌ات تموم شده');
        $feature = preg_match('/^[a-zA-Z]{2,20}$/', (string)($b['feature'] ?? '')) ? (string)$b['feature'] : 'assistant';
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
        if (!empty($b['mode']) && in_array($b['mode'], ['business', 'personal'], true)) q('UPDATE users SET mode = ? WHERE id = ?', [$b['mode'], $u['id']]);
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
        out(200, ['id' => (int)$t['id'], 'subject' => $t['subject'], 'status' => $t['status'],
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
