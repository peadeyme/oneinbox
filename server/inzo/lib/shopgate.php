<?php
declare(strict_types=1);

/*
 * 0.86 (24-12): a shop's own online gateway. The seller has a contract with Zibal or ZarinPal and
 * enters its merchant code in the app; the money goes from the bank straight to the seller. Inzo
 * never holds it and never counts it as its own income.
 *   · the code is kept sealed (crypto.php) and is never sent back, only its last four characters
 *   · only the owner sets it or takes it off
 *   · an order counts as paid only after this server asked the gateway itself (verify) and the
 *     amount is right; the address the buyer comes back to is never proof of anything
 *   · an unpaid order gives its stock back (the buyer cancelled, or after 25 minutes)
 */

if (!function_exists('decrypt_secret')) require_once __DIR__ . '/crypto.php';

const SHOP_GATES = ['zibal' => 'زیبال', 'zarinpal' => 'زرین‌پال'];
const SHOP_PAY_WAIT = 1500; // seconds

/** The shop's working gateway: ['gate', 'merchant'], or null. */
function shop_gate(int $owner): ?array
{
    $r = row('SELECT gate, merchant FROM shop_gates WHERE owner_id = ? AND is_on = 1', [$owner]);
    if (!$r || !isset(SHOP_GATES[$r['gate']])) return null;
    $m = decrypt_secret((string)$r['merchant']);
    return $m ? ['gate' => (string)$r['gate'], 'merchant' => $m] : null;
}

/** What the app shows about it. */
function shop_gate_state(int $owner): ?array
{
    $r = row('SELECT gate, tail, is_on FROM shop_gates WHERE owner_id = ?', [$owner]);
    return $r ? ['gate' => $r['gate'], 'name' => SHOP_GATES[$r['gate']] ?? $r['gate'], 'tail' => $r['tail'], 'on' => (int)$r['is_on'] === 1] : null;
}

/** Asks the gateway for a payment page: [its id, the page's address]. Throws with a text people can read. */
function shop_gate_start(array $g, int $toman, string $back, string $what, string $phone, string $code): array
{
    if ($g['gate'] === 'zarinpal') {
        [$s, $b] = http_json('POST', rtrim((string)cfg('shop_zarinpal_base', 'https://payment.zarinpal.com'), '/') . '/pg/v4/payment/request.json', [
            'merchant_id' => $g['merchant'], 'amount' => $toman * 10, 'callback_url' => $back, 'description' => $what,
            'metadata' => ['mobile' => $phone, 'order_id' => $code],
        ]);
        $c = (int)($b['data']['code'] ?? 0);
        $id = (string)($b['data']['authority'] ?? '');
        if ($c !== 100 || $id === '') {
            $m = $b['errors']['message'] ?? '';
            throw new RuntimeException('زرین‌پال: ' . (is_string($m) && $m !== '' ? mb_substr($m, 0, 160) : 'کد ' . (int)($b['errors']['code'] ?? $c)));
        }
        return [$id, 'https://payment.zarinpal.com/pg/StartPay/' . rawurlencode($id)];
    }
    $body = ['merchant' => $g['merchant'], 'amount' => $toman * 10, 'callbackUrl' => $back, 'description' => $what, 'orderId' => $code];
    if (preg_match('/^09\d{9}$/', $phone)) $body['mobile'] = $phone;
    [$s, $b] = http_json('POST', rtrim((string)cfg('shop_zibal_base', 'https://gateway.zibal.ir'), '/') . '/v1/request', $body);
    $c = (int)($b['result'] ?? 0);
    $id = (string)($b['trackId'] ?? '');
    if ($c !== 100 || $id === '') {
        $t = zb_error($c);
        if ($c === 115 && ($ip = (string)cfg('server_ip', (string)($_SERVER['SERVER_ADDR'] ?? ''))) !== '') $t .= ' (آی‌پی سرور اینزو: ' . $ip . ')';
        throw new RuntimeException('زیبال: ' . $t);
    }
    return [$id, 'https://gateway.zibal.ir/start/' . rawurlencode($id)];
}

/** Was it paid, all of it? The bank's reference; null = no. Throws when the gateway didn't answer (nobody knows yet). */
function shop_gate_verify(array $g, int $toman, string $id): ?string
{
    if ($g['gate'] === 'zarinpal') {
        [$s, $b] = http_json('POST', rtrim((string)cfg('shop_zarinpal_base', 'https://payment.zarinpal.com'), '/') . '/pg/v4/payment/verify.json',
            ['merchant_id' => $g['merchant'], 'amount' => $toman * 10, 'authority' => $id]);
        if ($s >= 500 || $s === 429 || !$b) throw new RuntimeException('gateway ' . $s);
        $c = (int)($b['data']['code'] ?? 0);
        return $c === 100 || $c === 101 ? (string)($b['data']['ref_id'] ?? $id) : null;
    }
    [$s, $b] = http_json('POST', rtrim((string)cfg('shop_zibal_base', 'https://gateway.zibal.ir'), '/') . '/v1/verify',
        ['merchant' => $g['merchant'], 'trackId' => is_numeric($id) ? (int)$id : $id]);
    if ($s >= 500 || $s === 429 || !isset($b['result'])) throw new RuntimeException('gateway ' . $s);
    $c = (int)$b['result'];
    if ($c !== 100 && $c !== 201) return null;
    if (isset($b['amount']) && (int)$b['amount'] !== $toman * 10) return null;
    return (string)($b['refNumber'] ?? $id);
}

/** Puts an order's things back on the shelf (site side). Call it inside a transaction. */
function shop_restock(int $owner, array $items): void
{
    $live = json_decode((string)val('SELECT data FROM shops WHERE owner_id = ? FOR UPDATE', [$owner]), true);
    if (!is_array($live)) return;
    $changed = false;
    foreach ($live['products'] as &$p) {
        if (!$p['stock']) continue;
        foreach ($items as $it) {
            if (($it['pid'] ?? null) !== $p['id']) continue;
            $k = ($it['color'] ?? '') . '|' . ($it['size'] ?? '');
            $k = array_key_exists($k, $p['stock']) ? $k : (array_key_exists('', $p['stock']) ? '' : null);
            if ($k === null) continue;
            $p['stock'][$k] = (int)$p['stock'][$k] + (int)($it['qty'] ?? 0);
            $changed = true;
        }
    }
    unset($p);
    if ($changed) q('UPDATE shops SET data = ? WHERE owner_id = ?', [json_encode($live, JSON_UNESCAPED_UNICODE), $owner]);
}

/** Not paid: the stock goes back and the buyer's details are erased. Once only. */
function shop_pay_failed(int $id): bool
{
    $pdo = db();
    $pdo->beginTransaction();
    try {
        // the shop's row first, then the order's: the same order as placing one (no deadlock)
        $owner = (int)(val('SELECT owner_id FROM shop_orders WHERE id = ?', [$id]) ?? 0);
        val('SELECT owner_id FROM shops WHERE owner_id = ? FOR UPDATE', [$owner]);
        $o = row("SELECT data FROM shop_orders WHERE id = ? AND pay_state = 'wait' FOR UPDATE", [$id]);
        if ($o) {
            shop_restock($owner, (array)(json_decode((string)$o['data'], true)['items'] ?? []));
            q("UPDATE shop_orders SET pay_state = 'fail', status = 'canceled', status_at = ?, data = NULL WHERE id = ?", [now(), $id]);
        }
        $pdo->commit();
        return (bool)$o;
    } catch (Throwable $e) {
        $pdo->rollBack();
        throw $e;
    }
}

/**
 * Settles a waiting order with the gateway: 'paid', 'fail', or 'wait' (the gateway didn't answer).
 * Safe to call as often as the buyer refreshes the page.
 */
function shop_pay_settle(int $id): string
{
    $o = row('SELECT id, owner_id, code, data, pay_state, pay_gate, pay_track FROM shop_orders WHERE id = ?', [$id]);
    if (!$o) return 'fail';
    if ($o['pay_state'] !== 'wait') return (string)$o['pay_state'];
    $r = row('SELECT gate, merchant FROM shop_gates WHERE owner_id = ?', [$o['owner_id']]); // even if switched off meanwhile
    $m = $r && $r['gate'] === $o['pay_gate'] ? decrypt_secret((string)$r['merchant']) : null;
    $d = json_decode((string)$o['data'], true) ?: [];
    if (!$m || (string)$o['pay_track'] === '') return shop_pay_failed($id) ? 'fail' : (string)val('SELECT pay_state FROM shop_orders WHERE id = ?', [$id]);
    try {
        $ref = shop_gate_verify(['gate' => $o['pay_gate'], 'merchant' => $m], (int)($d['total'] ?? 0), (string)$o['pay_track']);
    } catch (Throwable $e) {
        return 'wait';
    }
    if ($ref === null) return shop_pay_failed($id) ? 'fail' : (string)val('SELECT pay_state FROM shop_orders WHERE id = ?', [$id]);
    $d['payRef'] = mb_substr($ref, 0, 60);
    $n = q("UPDATE shop_orders SET pay_state = 'paid', status = 'paid', status_at = ?, data = ? WHERE id = ? AND pay_state = 'wait'",
        [now(), json_encode($d, JSON_UNESCAPED_UNICODE), $id])->rowCount();
    if ($n === 1) {
        shop_order_news((int)$o['owner_id'], (string)$o['code'], $d);
        shop_order_sms((int)$o['owner_id'], (string)$o['code'], (string)($d['phone'] ?? ''));
    }
    return (string)val('SELECT pay_state FROM shop_orders WHERE id = ?', [$id]);
}

/** The shop hears about a site order with Inzo closed too: the owner, and members who take orders (Inzo's Telegram bot, each one's own link). */
function shop_order_news(int $owner, string $code, array $d): void
{
    try {
        if (!function_exists('tg_linked')) return;
        $pay = ['online' => "\n✅ آنلاین پرداخت شد", 'cod' => "\nپرداخت در محل"][$d['pay'] ?? ''] ?? "\nرسید کارت‌به‌کارت فرستاده؛ حسابت رو ببین و تو اینزو تأیید کن";
        $t = "🛍 سفارش تازه از سایت\n" . mb_substr((string)($d['name'] ?? ''), 0, 60) . ' · ' . money_fa((int)($d['total'] ?? 0)) . $pay . "\nکد سفارش: " . $code . "\nبرای دیدنش اینزو رو باز کن.";
        $who = array_map('intval', array_column(q("SELECT user_id FROM team_members WHERE owner_id = ? AND status = 'active' AND user_id IS NOT NULL AND FIND_IN_SET('orders', perms) > 0 ORDER BY id LIMIT 20", [$owner])->fetchAll(), 'user_id'));
        foreach (array_unique([$owner, ...$who]) as $u) if (tg_linked($u)) tg_send_user($u, $t);
    } catch (Throwable $e) {
    }
}

/** The buyer gets the order's code by SMS (when the seller turned it on and Inzo has the template). */
function shop_order_sms(int $owner, string $code, string $phone): void
{
    if ((string)cfg('sms_shop_template', '') === '') return;
    $d = json_decode((string)val('SELECT data FROM shops WHERE owner_id = ?', [$owner]), true);
    if (empty($d['smsOrder'])) return;
    try {
        send_sms_template($phone, (string)cfg('sms_shop_template'), (string)cfg('sms_shop_param', 'CODE'), $code);
    } catch (Throwable $e) {
    }
}

/** Orders whose buyer never came back from the bank: cron for everyone; one shop's own when its app asks for its orders. */
function shop_pay_cron(?int $owner = null): int
{
    $n = 0;
    foreach (q("SELECT id, created_at FROM shop_orders WHERE pay_state = 'wait' AND created_at < ?" . ($owner === null ? ' ORDER BY id LIMIT 60' : ' AND owner_id = ' . $owner . ' ORDER BY id LIMIT 3'), [date('Y-m-d H:i:s', time() - SHOP_PAY_WAIT)])->fetchAll() as $o) {
        $s = shop_pay_settle((int)$o['id']);
        // the gateway hasn't answered for a day: an unverified payment goes back to the buyer by itself
        if ($s === 'wait' && strtotime((string)$o['created_at']) < time() - 86400) shop_pay_failed((int)$o['id']);
        $n++;
    }
    return $n;
}
