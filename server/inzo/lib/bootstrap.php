<?php
declare(strict_types=1);

/* Shared by api/, pay/ and admin/. Lives outside the public folders. */

$cfgFile = __DIR__ . '/../config.php';
if (!is_file($cfgFile)) {
    http_response_code(500);
    exit('config.php is missing — copy config.sample.php to config.php and fill it in.');
}
$GLOBALS['CFG'] = require $cfgFile;
storage_lock();
date_default_timezone_set(cfg('timezone', 'Asia/Tehran'));
ini_set('display_errors', '0');
mb_internal_encoding('UTF-8');

require __DIR__ . '/plans.php';
require __DIR__ . '/db.php';
require __DIR__ . '/sms.php';
require __DIR__ . '/zarinpal.php';
require __DIR__ . '/zibal.php';
require __DIR__ . '/bale.php';
require __DIR__ . '/accounts.php';
require __DIR__ . '/team.php';
require __DIR__ . '/shield.php';
require __DIR__ . '/devices.php';
require __DIR__ . '/migrate.php';
require __DIR__ . '/tgbot.php';
require __DIR__ . '/c2c.php';

// W13 (19-12): a fatal error is counted (file:line and kind only — no request data); cron tells the admin bot
register_shutdown_function(function () {
    $e = error_get_last();
    if (!$e || !in_array($e['type'], [E_ERROR, E_PARSE, E_CORE_ERROR, E_COMPILE_ERROR, E_USER_ERROR], true)) return;
    server_error_note(basename((string)$e['file']) . ':' . $e['line'], (string)$e['message']);
});
set_exception_handler(function (Throwable $e) {
    server_error_note(basename($e->getFile()) . ':' . $e->getLine(), get_class($e) . ': ' . $e->getMessage());
    error_log('inzo uncaught: ' . $e->getMessage() . ' @ ' . $e->getFile() . ':' . $e->getLine());
    if (!headers_sent()) http_response_code(500);
});

function server_error_note(string $where, string $what): void
{
    try {
        $list = json_decode(flag('err_recent', '[]'), true) ?: [];
        $k = $where;
        $list[$k] = ['n' => ($list[$k]['n'] ?? 0) + 1, 'm' => mb_substr(preg_replace('/\d{6,}/', '…', $what), 0, 140), 'at' => time()];
        if (count($list) > 30) $list = array_slice($list, -30, null, true);
        set_flag('err_recent', json_encode($list, JSON_UNESCAPED_UNICODE));
    } catch (Throwable $_) {
    }
}

/** W13: once an hour, the new fatal errors to the admin's report bot. */
function server_errors_report(): int
{
    $list = json_decode(flag('err_recent', '[]'), true) ?: [];
    $since = (int)flag('err_reported_at', '0');
    $new = array_filter($list, fn($r) => ($r['at'] ?? 0) > $since);
    set_flag('err_reported_at', (string)time());
    if (!$new) return 0;
    $lines = [];
    foreach ($new as $where => $r) $lines[] = "• $where ×{$r['n']}\n  {$r['m']}";
    if (function_exists('send_report')) send_report("🐞 خطای سرور اینزو (ساعت گذشته)\n" . implode("\n", array_slice($lines, 0, 10)));
    return count($new);
}

// keep the database up to date (one quick check per request)
try {
    ensure_schema();
} catch (Throwable $e) {
    error_log('inzo schema: ' . $e->getMessage());
}

function cfg(string $key, $default = null)
{
    return $GLOBALS['CFG'][$key] ?? $default;
}

/** Iranian mobile in any common form → 09xxxxxxxxx, or null. */
function normalize_phone(string $raw): ?string
{
    $map = ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9',
            '٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9'];
    $d = preg_replace('/\D/', '', strtr($raw, $map));
    if (str_starts_with($d, '0098')) $d = substr($d, 4);
    elseif (str_starts_with($d, '98') && strlen($d) === 12) $d = substr($d, 2);
    if (strlen($d) === 10 && $d[0] === '9') $d = '0' . $d;
    return preg_match('/^09\d{9}$/', $d) ? $d : null;
}

function now(): string
{
    return date('Y-m-d H:i:s');
}

function random_token(int $bytes = 32): string
{
    return rtrim(strtr(base64_encode(random_bytes($bytes)), '+/', '-_'), '=');
}

function h(?string $s): string
{
    return htmlspecialchars((string)$s, ENT_QUOTES, 'UTF-8');
}

function fa_digits($s): string
{
    return strtr((string)$s, ['0' => '۰', '1' => '۱', '2' => '۲', '3' => '۳', '4' => '۴', '5' => '۵', '6' => '۶', '7' => '۷', '8' => '۸', '9' => '۹']);
}

function money_fa(int $toman): string
{
    return fa_digits(number_format($toman)) . ' تومان';
}

/** True when this request came through the shops' own server (Caddy in front, inzoshop.ir). */
function via_shop_proxy(): bool
{
    static $ok = null;
    if ($ok !== null) return $ok;
    $ip = trim((string)cfg('shop_proxy_ip', ''));
    $key = (string)cfg('shop_proxy_key', '');
    $ok = $ip !== '' && strlen($key) >= 32
        && ($_SERVER['REMOTE_ADDR'] ?? '') === $ip
        && hash_equals($key, (string)($_SERVER['HTTP_X_INZO_PROXY'] ?? ''));
    return $ok;
}

/**
 * The private folder (keys, backups, receipts, voice samples…) is never on the web: its own
 * .htaccess is put back whenever it's missing, wherever the folder was made from.
 */
function storage_lock(): void
{
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage');
    if (is_file($d . '/.htaccess')) return;
    if (!is_dir($d)) @mkdir($d, 0700, true);
    @file_put_contents($d . '/.htaccess', "# private: never on the web\n<IfModule mod_authz_core.c>\n  Require all denied\n</IfModule>\n<IfModule !mod_authz_core.c>\n  Deny from all\n</IfModule>\n");
}

/** A public web address: https, and every IP it leads to is on the open internet. Returns curl's RESOLVE line (the checked IP is the one used). */
function url_public(string $url): ?string
{
    $p = parse_url($url);
    $host = strtolower((string)($p['host'] ?? ''));
    if (strtolower((string)($p['scheme'] ?? '')) !== 'https' || $host === '' || isset($p['user']) || !in_array((int)($p['port'] ?? 443), [443, 8443], true)) return null;
    $lit = $host;
    if ($lit[0] === '[') return null; // IPv6 written out: nobody links files like that
    $ips = filter_var($lit, FILTER_VALIDATE_IP) ? [$lit] : (gethostbynamel($host) ?: []);
    if (!$ips) return null;
    foreach ($ips as $ip) if (!filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE)) return null;
    return $lit === $ips[0] ? '' : $host . ':' . ($p['port'] ?? 443) . ':' . $ips[0];
}

/** Downloads a file from someone else's address: public https only (each redirect checked again), size-limited. → [bytes, mime] or null. */
function safe_get(string $url, int $max, int $timeout = 15): ?array
{
    for ($hop = 0; $hop < 4; $hop++) {
        $pin = url_public($url);
        if ($pin === null) return null;
        $buf = '';
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_FOLLOWLOCATION => false, CURLOPT_PROTOCOLS => CURLPROTO_HTTPS, CURLOPT_CONNECTTIMEOUT => 6, CURLOPT_TIMEOUT => $timeout,
            CURLOPT_IPRESOLVE => CURL_IPRESOLVE_V4, CURLOPT_USERAGENT => 'Mozilla/5.0 (Inzo)',
            CURLOPT_WRITEFUNCTION => function ($c, $s) use (&$buf, $max) {
                if (strlen($buf) + strlen($s) > $max) return -1;
                $buf .= $s;
                return strlen($s);
            },
        ]);
        if ($pin !== '') curl_setopt($ch, CURLOPT_RESOLVE, [$pin]);
        $ok = curl_exec($ch);
        $st = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $next = (string)curl_getinfo($ch, CURLINFO_REDIRECT_URL);
        $mime = (string)curl_getinfo($ch, CURLINFO_CONTENT_TYPE);
        curl_close($ch);
        if ($st >= 300 && $st < 400 && $next !== '') {
            $url = $next;
            continue;
        }
        return $ok !== false && $st === 200 ? [$buf, $mime] : null;
    }
    return null;
}

function client_ip(): string
{
    // behind the shops' server the visitor's address comes in X-Forwarded-For (set by that server, not the browser)
    if (via_shop_proxy()) {
        $f = trim(explode(',', (string)($_SERVER['HTTP_X_FORWARDED_FOR'] ?? ''))[0]);
        if (filter_var($f, FILTER_VALIDATE_IP)) return substr($f, 0, 45);
    }
    return substr((string)($_SERVER['REMOTE_ADDR'] ?? ''), 0, 45);
}
