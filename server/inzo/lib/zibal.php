<?php
declare(strict_types=1);

/* Zibal (gateway.zibal.ir v1). Amounts go to Zibal in rial (toman × 10).
   Test mode: Zibal's own test merchant «zibal» — no real money. */

function zb_merchant(): string
{
    return cfg('zibal_sandbox', true) ? 'zibal' : trim((string)cfg('zibal_merchant'));
}

/** Readable text for Zibal's result codes. */
function zb_error(int $code): string
{
    return [
        102 => 'مرچنت پیدا نشد',
        103 => 'مرچنت غیرفعاله',
        104 => 'مرچنت نامعتبره',
        105 => 'مبلغ باید بیشتر از ۱٬۰۰۰ ریال باشه',
        106 => 'آدرس برگشت نامعتبره',
        113 => 'مبلغ از سقف تراکنش بیشتره',
        114 => 'کد ملی نامعتبره',
        115 => 'IP سرور توی پنل زیبال ثبت نشده یا فرق داره',
    ][$code] ?? ('کد ' . $code);
}

/** Starts a payment. Returns [trackId, startUrl] or throws with a readable message. */
function zb_request(int $toman, string $callback, string $description, string $phone, string $orderId): array
{
    $merchant = zb_merchant();
    if ($merchant === '') throw new RuntimeException('مرچنت‌کد زیبال در config.php وارد نشده');
    $body = [
        'merchant' => $merchant,
        'amount' => $toman * 10,
        'callbackUrl' => $callback,
        'description' => $description,
        'orderId' => $orderId,
    ];
    if (preg_match('/^09\d{9}$/', $phone)) $body['mobile'] = $phone;
    [$status, $res] = http_json('POST', 'https://gateway.zibal.ir/v1/request', $body);
    $code = (int)($res['result'] ?? 0);
    $track = (string)($res['trackId'] ?? '');
    if ($code !== 100 || $track === '') throw new RuntimeException('زیبال: ' . zb_error($code));
    return [$track, 'https://gateway.zibal.ir/start/' . rawurlencode($track)];
}

/** Confirms a payment after the bank. Returns the reference number, or null when it failed or the amount differs. */
function zb_verify(int $toman, string $trackId): ?string
{
    [$status, $res] = http_json('POST', 'https://gateway.zibal.ir/v1/verify', [
        'merchant' => zb_merchant(),
        'trackId' => is_numeric($trackId) ? (int)$trackId : $trackId,
    ]);
    $code = (int)($res['result'] ?? 0);
    // 100 = verified now, 201 = already verified before (page refreshed)
    if ($code !== 100 && $code !== 201) return null;
    if (isset($res['amount']) && (int)$res['amount'] !== $toman * 10) return null;
    return (string)($res['refNumber'] ?? $trackId);
}

/* ── The site's bank gateway: Zibal or ZarinPal ─────────────────── */

/** 'zibal' or 'zarinpal'. config «pay_gateway»; without it Zibal once its merchant is set. */
function pay_gateway(): string
{
    $g = (string)cfg('pay_gateway', '');
    if ($g === 'zibal' || $g === 'zarinpal') return $g;
    return trim((string)cfg('zibal_merchant')) !== '' ? 'zibal' : 'zarinpal';
}

function pay_gateway_fa(): string
{
    return pay_gateway() === 'zibal' ? 'زیبال' : 'زرین‌پال';
}

/** True while the active gateway takes test payments only. */
function pay_sandbox(): bool
{
    return pay_gateway() === 'zibal' ? (bool)cfg('zibal_sandbox', true) : (bool)cfg('zarinpal_sandbox', true);
}

/**
 * A test payment moves no money, so on the real site it buys nothing — except for the numbers
 * in config «test_phones» (Inzo's own, to try the gateway).
 */
function pay_test_ok(string $gateway, string $phone): bool
{
    $test = match ($gateway) {
        'zibal' => (bool)cfg('zibal_sandbox', true),
        'bale' => (bool)cfg('bale_test', true),
        default => (bool)cfg('zarinpal_sandbox', true),
    };
    if (!$test) return true;
    $host = (string)parse_url((string)cfg('pay_url', ''), PHP_URL_HOST);
    if (in_array($host, ['', 'localhost', '127.0.0.1'], true)) return true;
    return in_array($phone, array_map('strval', (array)cfg('test_phones', [])), true);
}

/** For the panel: 'live' | 'sandbox' | 'missing'. */
function pay_state(): string
{
    if (pay_gateway() === 'zibal') {
        if (cfg('zibal_sandbox', true)) return 'sandbox';
        return trim((string)cfg('zibal_merchant')) !== '' ? 'live' : 'missing';
    }
    return strlen((string)cfg('zarinpal_merchant')) === 36 ? (cfg('zarinpal_sandbox', true) ? 'sandbox' : 'live') : 'missing';
}
