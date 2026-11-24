<?php
declare(strict_types=1);

/* ZarinPal REST v4. Amounts go to ZarinPal in rial (toman × 10). */

function zp_base(): string
{
    return cfg('zarinpal_sandbox', true) ? 'https://sandbox.zarinpal.com' : 'https://payment.zarinpal.com';
}

/** Starts a payment. Returns [authority, startPayUrl] or throws with a readable message. */
function zp_request(int $toman, string $callback, string $description, string $phone): array
{
    $merchant = (string)cfg('zarinpal_merchant');
    if (strlen($merchant) !== 36) throw new RuntimeException('مرچنت‌کد زرین‌پال در config.php وارد نشده');
    [$status, $body] = http_json('POST', zp_base() . '/pg/v4/payment/request.json', [
        'merchant_id' => $merchant,
        'amount' => $toman * 10,
        'callback_url' => $callback,
        'description' => $description,
        'metadata' => ['mobile' => $phone],
    ]);
    $code = (int)($body['data']['code'] ?? 0);
    $authority = (string)($body['data']['authority'] ?? '');
    if ($code !== 100 || $authority === '') {
        $msg = $body['errors']['message'] ?? ('کد ' . $code);
        throw new RuntimeException('زرین‌پال: ' . (is_string($msg) ? $msg : json_encode($msg, JSON_UNESCAPED_UNICODE)));
    }
    return [$authority, zp_base() . '/pg/StartPay/' . rawurlencode($authority)];
}

/** Confirms a payment after the bank. Returns the reference id, or null when it failed. */
function zp_verify(int $toman, string $authority): ?string
{
    [$status, $body] = http_json('POST', zp_base() . '/pg/v4/payment/verify.json', [
        'merchant_id' => (string)cfg('zarinpal_merchant'),
        'amount' => $toman * 10,
        'authority' => $authority,
    ]);
    $code = (int)($body['data']['code'] ?? 0);
    // 100 = verified now, 101 = already verified before (page refreshed)
    if ($code === 100 || $code === 101) return (string)($body['data']['ref_id'] ?? '');
    return null;
}
