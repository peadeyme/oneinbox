<?php
declare(strict_types=1);

/** Sends the login code. Returns true when the provider accepted it. */
function send_login_code(string $phone, string $code): bool
{
    $ok = send_sms_template($phone, (string)cfg('sms_template'), (string)cfg('sms_param', 'CODE'), $code);
    // counted for «profit per customer» (panel); the number only, never the code
    try {
        if ((string)cfg('sms_provider', 'log') !== 'log') q('INSERT INTO sms_log (phone, ok, at) VALUES (?, ?, ?)', [$phone, $ok ? 1 : 0, now()]);
    } catch (Throwable $e) {
    }
    return $ok;
}

/** Sends one value through an approved SMS template (pattern). 'log' mode sends nothing and returns true. */
function send_sms_template(string $phone, string $template, string $param, string $value): bool
{
    $provider = (string)cfg('sms_provider', 'log');
    if ($provider !== 'log' && $template === '') return false;
    $code = $value;
    try {
        switch ($provider) {
            case 'log':
                // Testing: nothing is sent; the admin panel shows the latest codes.
                return true;

            case 'kavenegar':
                $url = sprintf(
                    'https://api.kavenegar.com/v1/%s/verify/lookup.json?%s',
                    rawurlencode((string)cfg('sms_api_key')),
                    http_build_query(['receptor' => $phone, 'token' => $code, 'template' => $template])
                );
                [$status, $body] = http_json('GET', $url);
                return $status === 200 && (int)($body['return']['status'] ?? 0) === 200;

            case 'smsir':
                [$status, $body] = http_json('POST', 'https://api.sms.ir/v1/send/verify', [
                    'mobile' => $phone,
                    'templateId' => (int)$template,
                    'parameters' => [['name' => $param, 'value' => $code]],
                ], ['X-API-KEY: ' . cfg('sms_api_key')]);
                return $status === 200 && (int)($body['status'] ?? 0) === 1;
        }
    } catch (Throwable $e) {
        error_log('inzo sms: ' . $e->getMessage());
    }
    return false;
}

/** Small JSON HTTP client: returns [statusCode, decodedBody]. */
function http_json(string $method, string $url, ?array $json = null, array $headers = []): array
{
    $ch = curl_init($url);
    $h = array_merge(['Accept: application/json'], $headers);
    if ($json !== null) {
        $h[] = 'Content-Type: application/json';
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($json, JSON_UNESCAPED_UNICODE));
    }
    curl_setopt_array($ch, [
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_HTTPHEADER => $h,
        CURLOPT_CONNECTTIMEOUT => 10,
        CURLOPT_TIMEOUT => 20,
    ]);
    $raw = curl_exec($ch);
    $status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    $err = curl_error($ch);
    curl_close($ch);
    if ($raw === false) throw new RuntimeException('http: ' . $err);
    $body = json_decode((string)$raw, true);
    return [$status, is_array($body) ? $body : []];
}


/** What's left on the SMS account: ['value' => number, 'unit' => text] (cached 10 minutes), or null. */
function sms_credit(bool $fresh = false): ?array
{
    $provider = (string)cfg('sms_provider', 'log');
    if ($provider === 'log' || !cfg('sms_api_key')) return null;
    $cache = json_decode(flag('sms_credit_cache', ''), true);
    if (!$fresh && is_array($cache) && ($cache['at'] ?? 0) > time() - 600) return $cache['v'];
    $v = null;
    try {
        if ($provider === 'smsir') {
            [$st, $b] = http_json('GET', 'https://api.sms.ir/v1/credit', null, ['X-API-KEY: ' . cfg('sms_api_key')]);
            if ($st === 200 && (int)($b['status'] ?? 0) === 1) $v = ['value' => (float)$b['data'], 'unit' => 'اعتبار'];
        } elseif ($provider === 'kavenegar') {
            [$st, $b] = http_json('GET', sprintf('https://api.kavenegar.com/v1/%s/account/info.json', rawurlencode((string)cfg('sms_api_key'))));
            if ($st === 200) $v = ['value' => (int)round(((int)($b['entries']['remaincredit'] ?? 0)) / 10), 'unit' => 'تومان'];
        }
    } catch (Throwable $e) {
        error_log('inzo sms credit: ' . $e->getMessage());
    }
    if ($v !== null) set_flag('sms_credit_cache', json_encode(['at' => time(), 'v' => $v]));
    return $v ?? (is_array($cache) ? $cache['v'] : null);
}
