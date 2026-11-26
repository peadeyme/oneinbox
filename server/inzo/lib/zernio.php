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
