<?php
declare(strict_types=1);

/*
 * Bale Pay: buying an Inzo plan with the Bale wallet, through Inzo's own Bale bot
 * (the official Bale bot API — no third-party plugin in between).
 *
 * The flow:
 *   checkout page → «پرداخت با بله» → ble.ir/<bot>?start=p<token>
 *   → the bot sends a money request (sendInvoice) in the chat
 *   → Bale asks before taking the money (pre_checkout_query): we check order and amount
 *   → paid (successful_payment): the transaction is looked up (inquireTransaction)
 *     and the plan is switched on, the same way as a ZarinPal payment.
 *
 * config.php:
 *   'bale_bot_token'    => '',   // from @botfather in Bale
 *   'bale_bot_username' => '',   // the bot's username, without @
 *   'bale_wallet_token' => '',   // the wallet payment token from @botfather (WALLET-…)
 *   'bale_test'         => true, // test payments: no real money moves
 * The webhook address is registered from the admin panel (Settings › Bale Pay).
 * Amounts go to Bale in rial (toman × 10), like ZarinPal.
 */

const BALE_TEST_WALLET = 'WALLET-TEST-1111111111111111';

function bale_ready(): bool
{
    return (string)cfg('bale_bot_token', '') !== ''
        && (string)cfg('bale_bot_username', '') !== ''
        && (cfg('bale_test', true) || (string)cfg('bale_wallet_token', '') !== '');
}

/** The wallet token in use (the official test token while bale_test is on). */
function bale_wallet(): string
{
    return cfg('bale_test', true) ? BALE_TEST_WALLET : (string)cfg('bale_wallet_token', '');
}

/** Calls the bot API. Returns `result`, or throws with Bale's own message. */
function bale_api(string $method, array $params = [])
{
    $token = (string)cfg('bale_bot_token', '');
    if ($token === '') throw new RuntimeException('توکن ربات بله در config.php وارد نشده');
    [$status, $body] = http_json('POST', 'https://tapi.bale.ai/bot' . $token . '/' . $method, $params);
    if (empty($body['ok'])) {
        throw new RuntimeException('بله: ' . (string)($body['description'] ?? ('HTTP ' . $status)));
    }
    return $body['result'] ?? true;
}

/** Secret part of the webhook address: only Bale (which we told) knows it. */
function bale_hook_secret(): string
{
    return substr(hash_hmac('sha256', 'bale-hook', (string)cfg('bale_bot_token', '') . (string)cfg('app_key', '') . (string)cfg('cron_key', '')), 0, 32);
}

function bale_hook_url(): string
{
    return rtrim((string)cfg('pay_url'), '/') . '/bale-hook?s=' . bale_hook_secret();
}

/** A 6-digit code for a checkout, to send to the bot by hand if the link loses it. */
function bale_short_code(string $token): string
{
    return str_pad((string)(crc32('bale' . $token) % 1000000), 6, '0', STR_PAD_LEFT);
}

/** The open Bale checkout with this 6-digit code (last 2 hours). */
function bale_checkout_by_code(string $code): ?array
{
    foreach (q("SELECT * FROM checkouts WHERE gateway = 'bale' AND status = 'pending' AND created_at >= ? ORDER BY created_at DESC LIMIT 300", [date('Y-m-d H:i:s', time() - 7200)])->fetchAll() as $c) {
        if (bale_short_code((string)$c['token']) === $code) return $c;
    }
    return null;
}

/** The link that opens Inzo's bot in Bale with this checkout. */
function bale_pay_link(string $token): string
{
    return 'https://ble.ir/' . rawurlencode((string)cfg('bale_bot_username')) . '?start=p' . $token;
}

function bale_send(int|string $chatId, string $text, ?array $buttons = null): void
{
    $p = ['chat_id' => $chatId, 'text' => $text];
    if ($buttons) $p['reply_markup'] = ['inline_keyboard' => $buttons];
    try {
        bale_api('sendMessage', $p);
    } catch (Throwable $e) {
        error_log('inzo bale send: ' . $e->getMessage());
    }
}

/** A checkout that can still be paid with Bale (pending, not older than 2 hours). */
function bale_checkout(string $token): ?array
{
    if (!preg_match('/^[A-Za-z0-9_-]{10,64}$/', $token)) return null;
    $c = row('SELECT * FROM checkouts WHERE token = ?', [$token]);
    if (!$c) return null;
    return $c;
}

function bale_open(array $c): bool
{
    return $c['status'] !== 'paid' && strtotime((string)$c['created_at']) >= time() - 7200;
}

/** The money request's details (shared by the chat message and the payment link). */
function bale_invoice_params(array $c): array
{
    $it = item((string)$c['item']);
    if (!$it) throw new RuntimeException('item');
    return [
        'title' => mb_substr('Inzo — ' . $it['title'], 0, 32),
        // phone in an isolated left-to-right run, so it doesn't turn around inside Persian text
        'description' => mb_substr('خرید ' . $it['title'] . ' برای حساب ' . "\u{2066}" . fa_digits(mask_phone_plain((string)(user_by_id((int)$c['user_id'])['phone'] ?? ''))) . "\u{2069}" . ' — ' . money_fa((int)$c['amount']), 0, 255),
        'payload' => $c['token'],
        'provider_token' => bale_wallet(),
        'currency' => 'IRR',
        'prices' => [['label' => $it['title'], 'amount' => (int)$c['amount'] * 10]],
    ];
}

/**
 * A payment link that opens the money request straight in Bale (app or web) —
 * no «Start», no start parameter (Bale's web version drops it).
 */
function bale_invoice_link(array $c): string
{
    $r = bale_api('createInvoiceLink', bale_invoice_params($c));
    $url = is_string($r) ? $r : (string)($r['url'] ?? $r['link'] ?? $r['invoice_link'] ?? '');
    $url = trim($url);
    // Bale may give the link without https:// (ble.ir/…). What it gives now is «invoice_id=…»,
    // which only a Bale mini app can open (openInvoice) — not a web page: then the chat route is used.
    if (preg_match('#^(www\.)?ble\.ir/#i', $url)) $url = 'https://' . $url;
    if (!preg_match('#^(https://|bale://)#i', $url)) {
        throw new RuntimeException('بله لینک پرداخت نداد: ' . mb_substr(json_encode($r, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), 0, 150));
    }
    q("UPDATE checkouts SET gateway = 'bale', authority = 'bale:link', status = 'pending' WHERE token = ? AND status <> 'paid'", [$c['token']]);
    return $url;
}

/** Someone opened the bot with a checkout: send the money request. */
function bale_send_invoice(int|string $chatId, array $c): void
{
    q("UPDATE checkouts SET gateway = 'bale', authority = ?, status = 'pending' WHERE token = ? AND status <> 'paid'", ['bale:' . $chatId, $c['token']]);
    bale_api('sendInvoice', ['chat_id' => $chatId] + bale_invoice_params($c));
}

function mask_phone_plain(string $p): string
{
    return strlen($p) >= 11 ? substr($p, 0, 4) . '***' . substr($p, -4) : $p;
}

/** Looks the payment up with Bale. False only when Bale clearly says it didn't go through. */
function bale_confirmed(string $transactionId): bool
{
    if ($transactionId === '') return true; // nothing to look up: the payment update itself is the proof
    try {
        $r = bale_api('inquireTransaction', ['transaction_id' => $transactionId]);
    } catch (Throwable $e) {
        error_log('inzo bale inquire: ' . $e->getMessage());
        return true; // the lookup failed, not the payment
    }
    $st = strtolower((string)(is_array($r) ? ($r['status'] ?? $r['state'] ?? '') : ''));
    return !preg_match('/fail|reject|cancel|revers|refund|error/', $st);
}

/** One update from Bale. */
function bale_handle(array $u): void
{
    set_flag('bale_last_update', (string)time());
    // before the money is taken: is this order still payable, for this amount?
    if (isset($u['pre_checkout_query'])) {
        $q = $u['pre_checkout_query'];
        $c = bale_checkout((string)($q['invoice_payload'] ?? ''));
        $ok = $c && bale_open($c) && (int)($q['total_amount'] ?? -1) === (int)$c['amount'] * 10;
        $p = ['pre_checkout_query_id' => (string)($q['id'] ?? ''), 'ok' => $ok];
        if (!$ok) $p['error_message'] = $c && $c['status'] === 'paid' ? 'این خرید قبلاً پرداخت شده.' : 'این لینک پرداخت دیگه معتبر نیست؛ از Inzo دوباره روی خرید بزن.';
        try {
            bale_api('answerPreCheckoutQuery', $p);
        } catch (Throwable $e) {
            error_log('inzo bale precheckout: ' . $e->getMessage());
        }
        return;
    }

    $m = $u['message'] ?? null;
    $pay = $u['successful_payment'] ?? ($m['successful_payment'] ?? null);
    $chatId = $m['chat']['id'] ?? ($m['from']['id'] ?? null);

    // paid
    if (is_array($pay)) {
        $c = bale_checkout((string)($pay['invoice_payload'] ?? ''));
        if (!$c) {
            error_log('inzo bale paid, unknown checkout');
            return;
        }
        $it = item((string)$c['item']);
        if ($c['status'] !== 'paid') {
            $tx = (string)($pay['telegram_payment_charge_id'] ?? '');
            $ref = (string)($pay['provider_payment_charge_id'] ?? '') ?: $tx;
            $right = (int)($pay['total_amount'] ?? -1) === (int)$c['amount'] * 10;
            if (!$right || !bale_confirmed($tx)) {
                error_log('inzo bale paid but not confirmed: ' . $c['token']);
                if ($chatId) bale_send($chatId, 'پرداخت تأیید نشد. اگه پولی کم شده، به پشتیبانی Inzo پیام بده: support@inzo.chat');
                return;
            }
            checkout_mark_paid((string)$c['token'], 'bale:' . $ref);
        }
        if ($chatId) {
            $done = rtrim((string)cfg('pay_url'), '/') . '/checkout?t=' . rawurlencode((string)$c['token']);
            bale_send($chatId, '✅ پرداخت انجام شد. ' . ($it['title'] ?? 'اشتراک') . ' روی حسابت فعال شد.', [[['text' => 'برگشت به Inzo', 'url' => $done]]]);
        }
        return;
    }

    if (!$m || !$chatId) return;
    $text = trim((string)($m['text'] ?? ''));

    // opened from a checkout: «/start p<token>»
    if (preg_match('/^\/start\s+p([A-Za-z0-9_-]{10,64})$/', $text, $mm)) {
        $c = bale_checkout($mm[1]);
        if (!$c) {
            bale_send($chatId, 'این لینک پرداخت پیدا نشد. از داخل Inzo دوباره روی خرید بزن.');
            return;
        }
        if ($c['status'] === 'paid') {
            bale_send($chatId, '✅ این خرید قبلاً پرداخت شده و فعاله.');
            return;
        }
        if (!bale_open($c)) {
            bale_send($chatId, 'این لینک منقضی شده. از داخل Inzo دوباره روی خرید بزن.');
            return;
        }
        try {
            bale_send_invoice($chatId, $c);
        } catch (Throwable $e) {
            error_log('inzo bale invoice: ' . $e->getMessage());
            set_flag('bale_last_error', mb_substr($e->getMessage(), 0, 200));
            bale_send($chatId, 'الان نشد درخواست پرداخت رو بفرستم. چند لحظه بعد دوباره از Inzo امتحان کن.');
        }
        return;
    }

    // the 6-digit code from the payment page (Persian digits too)
    $digits = strtr($text, ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']);
    if (preg_match('/^\d{6}$/', $digits) && ($c = bale_checkout_by_code($digits))) {
        try {
            bale_send_invoice($chatId, $c);
        } catch (Throwable $e) {
            error_log('inzo bale invoice: ' . $e->getMessage());
            set_flag('bale_last_error', mb_substr($e->getMessage(), 0, 200));
            bale_send($chatId, 'الان نشد درخواست پرداخت رو بفرستم. چند لحظه بعد دوباره امتحان کن.');
        }
        return;
    }

    if (str_starts_with($text, '/start') || $text !== '') {
        bale_send($chatId, "سلام 👋 این ربات Inzo است.\nاز داخل اپ یا سایت Inzo روی «پرداخت با بله» بزن؛ اگه درخواست پرداخت نیومد، کد ۶ رقمی صفحه‌ی پرداخت رو همین‌جا بفرست.", [[['text' => 'inzo.chat', 'url' => 'https://inzo.chat']]]);
    }
}
