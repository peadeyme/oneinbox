<?php
declare(strict_types=1);

/** Sends the login code. Returns true when the provider accepted it. */
function send_login_code(string $phone, string $code): bool
{
    return send_sms_template($phone, (string)cfg('sms_template'), (string)cfg('sms_param', 'CODE'), $code);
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
