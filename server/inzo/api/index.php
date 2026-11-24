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
 *   POST   /ai/use         {n}                → {left}   (402 when not enough)
 *   POST   /auth/logout
 *   DELETE /account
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
        $u = user_get_or_create($phone);
        if (!empty($u['suspended'])) fail(403, 'suspended', 'حسابت معلق شده؛ با پشتیبانی Inzo تماس بگیر');
        out(200, ['token' => session_create((int)$u['id']), 'user' => user_json($u)]);
    }

    if ($method === 'POST' && $path === '/auth/logout') {
        $t = bearer();
        if ($t) q('DELETE FROM sessions WHERE token_hash = ?', [hash('sha256', $t)]);
        out(200, ['ok' => true]);
    }

    // ───────────── app config (no login needed) ─────────────
    if ($method === 'GET' && $path === '/config') {
        out(200, [
            'review_demo' => flag('review_demo', '1') === '1',
            'min_version' => flag('min_version', '0.20'),
            'notice' => flag('notice', ''),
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
        if (!$it) fail(422, 'bad_item', 'این مورد برای خرید وجود ندارد');
        if ($it['ai'] > 0 && !sub_active($u)) fail(409, 'need_subscription', 'بسته‌ی پیام فقط با اشتراک فعال خریدنی است');
        $token = random_token(18);
        q('INSERT INTO checkouts (token, user_id, item, amount, status, created_at) VALUES (?, ?, ?, ?, ?, ?)',
            [$token, $u['id'], $it['id'], $it['price'], 'pending', now()]);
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
        $n = max(1, min(50, (int)(body()['n'] ?? 1)));
        $left = use_ai((int)$u['id'], $n);
        if ($left < 0) fail(402, 'no_ai_left', 'پیام‌های هوش مصنوعی‌ات تموم شده');
        out(200, ['left' => $left]);
    }

    if ($path === '/' || $path === '') out(200, ['name' => 'Inzo API', 'ok' => true]);
    fail(404, 'not_found', 'not found');
} catch (Throwable $e) {
    error_log('inzo api: ' . $e->getMessage());
    fail(500, 'server_error', 'خطای سرور؛ کمی بعد دوباره امتحان کن');
}
