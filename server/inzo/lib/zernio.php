<?php
declare(strict_types=1);

/*
 * Zernio — the official Instagram / WhatsApp API behind Inzo's social inbox.
 * The API key lives only in config.php ('zernio_key'); the app never sees it.
 * Docs: https://docs.zernio.com
 */

if (!function_exists('array_is_list')) {
    function array_is_list(array $a): bool
    {
        $i = 0;
        foreach ($a as $k => $_) {
            if ($k !== $i++) return false;
        }
        return true;
    }
}

function zernio_ready(): bool
{
    return trim((string)cfg('zernio_key', '')) !== '';
}

/**
 * One call to Zernio. Returns [httpStatus, decodedJson].
 * $files: ['file' => '/tmp/path'] sends multipart/form-data instead of JSON.
 */
function zernio(string $method, string $path, array $query = [], ?array $body = null, array $files = [], int $timeout = 20): array
{
    // Zernio said "too many requests": wait it out instead of asking again and again
    // (every refused call extends the block). Reads wait; writes (sending a reply) still go.
    $until = zernio_cooling();
    if ($until > time() && $method === 'GET') return [429, ['error' => 'cooldown', 'message' => 'rate limited, waiting', 'retryIn' => $until - time()]];
    // a GET answered a moment ago (several screens ask for the same list at once)
    $ck = $method === 'GET' && !$files ? zernio_cache_key($path, $query) : null;
    if ($ck !== null && ($hit = zernio_cache_get($ck)) !== null) return $hit;
    $res = zernio_send($method, $path, $query, $body, $files, $timeout);
    if ($res[0] === 429) zernio_cool((int)($res[1]['retryAfter'] ?? $res[1]['retry_after'] ?? 0));
    elseif ($ck !== null && $res[0] < 400) zernio_cache_put($ck, $res);
    return $res;
}

/** Inzo's own private folder for these small files (never the shared /tmp: answers hold customers' messages). */
function zernio_dir(): string
{
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/zcache';
    if (!is_dir($d)) @mkdir($d, 0700, true);
    return $d;
}

/** Until when Zernio asked us to wait (unix time), shared by every request on this server. */
function zernio_cooling(): int
{
    $f = zernio_dir() . '/cool';
    return is_file($f) ? (int)@file_get_contents($f) : 0;
}

function zernio_cool(int $seconds): void
{
    // 20 s at first, longer if it keeps happening right after a wait (up to 2 minutes)
    $prev = zernio_cooling();
    $s = $seconds > 0 ? min($seconds, 120) : (($prev > 0 && time() - $prev < 60) ? 60 : 20);
    @file_put_contents(zernio_dir() . '/cool', (string)(time() + $s));
}

function zernio_cache_key(string $path, array $query): ?string
{
    // lists that change slowly; messages and the chat list stay fresh
    $ttl = match (true) {
        str_starts_with($path, '/comment-automations') => 60,
        (bool)preg_match('#^/inbox/conversations/[^/]+$#', $path) => 600,
        str_contains($path, '/instagram/stories') => 60,
        str_starts_with($path, '/analytics') => 300,
        str_contains($path, 'business-discovery') => 600,
        str_starts_with($path, '/inbox/conversations') => 5,
        str_starts_with($path, '/inbox/comments') => 15,
        default => 0,
    };
    if ($ttl === 0) return null;
    return $ttl . '_' . sha1($path . '?' . http_build_query($query));
}

function zernio_cache_get(string $key): ?array
{
    [$ttl, $h] = explode('_', $key, 2);
    $f = zernio_dir() . '/' . $h;
    if (!is_file($f) || filemtime($f) < time() - (int)$ttl) return null;
    $v = json_decode((string)@file_get_contents($f), true);
    return is_array($v) ? $v : null;
}

function zernio_cache_put(string $key, array $res): void
{
    [, $h] = explode('_', $key, 2);
    @file_put_contents(zernio_dir() . '/' . $h, json_encode($res, JSON_UNESCAPED_UNICODE));
    // now and then, drop old answers
    if (random_int(1, 50) === 1) {
        foreach (glob(zernio_dir() . '/*') ?: [] as $f) {
            if (basename($f) !== 'cool' && filemtime($f) < time() - 900) @unlink($f);
        }
    }
}

/** Forget cached answers after a change (a new rule, a sent message…). */
function zernio_cache_clear(): void
{
    foreach (glob(zernio_dir() . '/*') ?: [] as $f) {
        if (basename($f) !== 'cool') @unlink($f);
    }
}

function zernio_send(string $method, string $path, array $query, ?array $body, array $files, int $timeout): array
{
    $base = rtrim((string)cfg('zernio_base', 'https://zernio.com/api/v1'), '/');
    $url = $base . '/' . ltrim($path, '/');
    $query = array_filter($query, fn($v) => $v !== null && $v !== '');
    if ($query) $url .= (str_contains($url, '?') ? '&' : '?') . http_build_query($query);
    $ch = curl_init($url);
    $headers = ['Authorization: Bearer ' . cfg('zernio_key', ''), 'Accept: application/json'];
    $opts = [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_TIMEOUT => $timeout,
        CURLOPT_CONNECTTIMEOUT => 8,
    ];
    if ($files) {
        $form = $body ?? [];
        foreach ($files as $field => $file) {
            $form[$field] = new CURLFile($file['path'], $file['type'] ?? 'application/octet-stream', $file['name'] ?? basename($file['path']));
        }
        $opts[CURLOPT_POSTFIELDS] = $form;
    } elseif ($body !== null) {
        $headers[] = 'Content-Type: application/json';
        $opts[CURLOPT_POSTFIELDS] = json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    }
    $opts[CURLOPT_HTTPHEADER] = $headers;
    curl_setopt_array($ch, $opts);
    $raw = curl_exec($ch);
    $status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    $err = curl_error($ch);
    curl_close($ch);
    $json = is_string($raw) ? json_decode($raw, true) : null;
    if (!is_array($json)) $json = $err !== '' ? ['error' => 'network', 'message' => $err] : [];
    zernio_log($method, $path, $status, is_string($raw) ? $raw : $err);
    if ($method !== 'GET' && $status < 400) zernio_cache_clear();
    return [$status, $json];
}

/** Keeps the last few hundred answers so the admin panel can show what Zernio really returned. */
function zernio_log(string $method, string $path, int $status, string $raw): void
{
    try {
        q('INSERT INTO zernio_log (at, method, path, status, body) VALUES (?, ?, ?, ?, ?)', [now(), $method, mb_substr($path, 0, 200), $status, mb_substr($raw, 0, 6000)]);
    } catch (Throwable $e) {
    }
}

/** First value found under any of these keys ("a.b" walks into nested arrays). */
function zpick(?array $a, string ...$keys)
{
    if (!$a) return null;
    foreach ($keys as $k) {
        $cur = $a;
        foreach (explode('.', $k) as $part) {
            if (is_array($cur) && array_key_exists($part, $cur)) {
                $cur = $cur[$part];
            } else {
                $cur = null;
                break;
            }
        }
        if ($cur !== null && $cur !== '') return $cur;
    }
    return null;
}

/** The first list of records inside a response that looks like what we want (Zernio wraps lists differently). */
function zlist(?array $a, array $wrappers = ['data', 'items', 'results', 'media', 'stories', 'accounts', 'automations', 'messages', 'comments', 'posts']): array
{
    if (!$a) return [];
    if (array_is_list($a)) return $a;
    foreach ($wrappers as $w) {
        $v = zpick($a, $w);
        if (is_array($v)) {
            if (array_is_list($v)) return $v;
            $inner = zlist($v, $wrappers);
            if ($inner) return $inner;
        }
    }
    // unknown wrapper: the first nested list of records that have an id
    foreach ($a as $v) {
        if (!is_array($v)) continue;
        if (array_is_list($v) && isset($v[0]) && is_array($v[0]) && (isset($v[0]['id']) || isset($v[0]['_id']))) return $v;
        if (!array_is_list($v)) {
            $inner = zlist($v, $wrappers);
            if ($inner) return $inner;
        }
    }
    return [];
}

function zerr(array $j): string
{
    $m = zpick($j, 'message', 'error.message', 'error', 'details.hint');
    return is_string($m) ? $m : 'zernio';
}

/** Each Inzo user has one Zernio profile (created the first time they connect something). */
function zernio_profile(array $u): ?string
{
    $pid = (string)($u['zernio_profile_id'] ?? '');
    if ($pid !== '') return $pid;
    [$st, $j] = zernio('POST', '/profiles', [], ['name' => 'Inzo user ' . $u['id'], 'externalId' => 'inzo-' . $u['id']]);
    $pid = (string)(zpick($j, 'profile._id', 'profile.id', '_id', 'id') ?? '');
    if ($pid === '' && $st === 409) {
        // already there (a retry after a crash): find it by our own id
        [, $l] = zernio('GET', '/profiles', ['externalId' => 'inzo-' . $u['id']]);
        $first = zlist($l, ['profiles', 'data'])[0] ?? null;
        $pid = (string)(zpick($first, '_id', 'id') ?? '');
    }
    if ($pid === '') return null;
    q('UPDATE users SET zernio_profile_id = ? WHERE id = ?', [$pid, $u['id']]);
    return $pid;
}
