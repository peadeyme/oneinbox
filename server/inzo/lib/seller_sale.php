<?php
declare(strict_types=1);

/*
 * 0.85 (23-12): a whole sale on the server while Inzo is closed (S5 / S-B).
 *
 * One row per chat says how far the sale is: address → confirm → pay → receipt (or placed, when
 * it's paid on delivery) → done. The app writes the same row while it answers itself, so closing
 * Inzo in the middle changes nothing. The model only talks and suggests items; every step here is
 * decided by code, with the real prices and stock.
 *
 * What the customer gave (phone, address) and the shop's card number are kept sealed (AES-256-GCM)
 * and go 7 days after the sale is over. Money is never confirmed here: the shop does that.
 *
 *   GET  /seller/sale?conv=…            the sale of a chat (opened, for the shop's own app)
 *   POST /seller/sale {conv, stage, data}  the app's own step ('none' = no sale any more)
 *   POST /seller/sale/imported {conv, sid} the app has made the order (its stock is held there now)
 *   POST /seller/report {kind, …}       news for the shop's linked Telegram chat
 */

const SALE_STAGES = ['address', 'confirm', 'pay', 'receipt', 'placed', 'done'];

function sale_routes(string $method, string $path): void
{
    if ($path === '/seller/sale' && $method === 'GET') {
        $u = need_user();
        $s = sale_get((int)$u['id'], mb_substr((string)($_GET['conv'] ?? ''), 0, 120));
        out(200, ['sale' => $s ? ['sid' => $s['sid'], 'stage' => $s['stage'], 'imported' => (bool)$s['imported'], 'at' => strtotime((string)$s['at']) * 1000, 'data' => $s['d']] : null]);
    }
    if ($path === '/seller/sale' && $method === 'POST') {
        $u = need_user();
        $b = body();
        $conv = mb_substr(trim((string)($b['conv'] ?? '')), 0, 120);
        if ($conv === '') fail(400, 'bad_request', 'درخواست ناقصه');
        if (!val('SELECT 1 FROM seller_packs WHERE user_id = ?', [$u['id']])) out(200, ['ok' => true]);
        $stage = (string)($b['stage'] ?? '');
        if ($stage === 'none') q('DELETE FROM seller_sales WHERE user_id = ? AND conv = ?', [$u['id'], $conv]);
        elseif (in_array($stage, SALE_STAGES, true)) {
            $d = sale_clean((array)($b['data'] ?? []));
            sale_put((int)$u['id'], $conv, '', $stage, $d, in_array($stage, ['pay', 'receipt', 'placed', 'done'], true));
        } else fail(400, 'bad_request', 'درخواست ناقصه');
        out(200, ['ok' => true]);
    }
    if ($path === '/seller/sale/imported' && $method === 'POST') {
        $u = need_user();
        $b = body();
        $s = sale_get((int)$u['id'], mb_substr((string)($b['conv'] ?? ''), 0, 120));
        if ($s && hash_equals((string)$s['sid'], (string)($b['sid'] ?? ''))) {
            $s['d']['oid'] = mb_substr((string)($b['oid'] ?? ''), 0, 40);
            $s['d']['no'] = max(0, (int)($b['no'] ?? 0));
            q('UPDATE seller_sales SET imported = 1, data = ? WHERE id = ?', [sale_seal($s['d']), $s['id']]);
        }
        out(200, ['ok' => true]);
    }
    if ($path === '/seller/report' && $method === 'POST') {
        $u = need_user();
        $b = body();
        if (rate_over('seller_report:' . $u['id'], 120, 3600)) out(200, ['ok' => true, 'sent' => 'limit']);
        out(200, ['ok' => true, 'sent' => seller_report((int)$u['id'], (string)($b['kind'] ?? ''), [
            'name' => (string)($b['name'] ?? ''), 'no' => (int)($b['no'] ?? 0), 'amount' => (int)($b['amount'] ?? 0), 'got' => (int)($b['got'] ?? 0), 'why' => (string)($b['why'] ?? ''),
            'pay' => (string)($b['pay'] ?? ''), 'due' => (int)($b['due'] ?? 0),
        ])]);
    }
}

/** Only what a sale needs, at sane sizes. */
function sale_clean(array $d): array
{
    $s = fn($k, int $n) => mb_substr(trim((string)($d[$k] ?? '')), 0, $n);
    $i = fn($v) => max(0, min(2000000000, (int)$v));
    $items = [];
    foreach (array_slice((array)($d['items'] ?? []), 0, 10) as $x) {
        if (!is_array($x)) continue;
        $items[] = ['pid' => mb_substr((string)($x['pid'] ?? ''), 0, 40), 'name' => mb_substr((string)($x['name'] ?? ''), 0, 120), 'price' => $i($x['price'] ?? 0),
            'qty' => max(1, min(20, (int)($x['qty'] ?? 1))), 'color' => mb_substr((string)($x['color'] ?? ''), 0, 30), 'size' => mb_substr((string)($x['size'] ?? ''), 0, 20)];
    }
    return ['items' => $items, 'ship' => $s('ship', 20), 'shipFee' => $i($d['shipFee'] ?? 0), 'off' => max(0, min(90, (int)($d['off'] ?? 0))),
        'pay' => in_array($d['pay'] ?? '', ['full', 'deposit', 'cod'], true) ? $d['pay'] : 'full', 'total' => $i($d['total'] ?? 0), 'due' => $i($d['due'] ?? 0),
        'phone' => $s('phone', 15), 'address' => $s('address', 500), 'postal' => $s('postal', 12), 'pickup' => !empty($d['pickup']),
        'oid' => $s('oid', 40), 'no' => $i($d['no'] ?? 0), 'said' => !empty($d['said'])];
}

function sale_seal(array $d): string
{
    if (!function_exists('encrypt_secret')) require_once __DIR__ . '/crypto.php';
    return encrypt_secret(json_encode($d, JSON_UNESCAPED_UNICODE));
}

/** The sale going on in a chat, with its details opened in ['d'] (null = none, or it's over). */
function sale_get(int $userId, string $conv): ?array
{
    $r = row("SELECT * FROM seller_sales WHERE user_id = ? AND conv = ? AND stage <> 'done'", [$userId, $conv]);
    if (!$r) return null;
    if (!function_exists('decrypt_secret')) require_once __DIR__ . '/crypto.php';
    $d = json_decode((string)decrypt_secret((string)$r['data']), true);
    if (!is_array($d)) return null;
    $r['d'] = $d;
    return $r;
}

function sale_put(int $userId, string $conv, string $customer, string $stage, array $d, bool $imported = false): void
{
    q('INSERT INTO seller_sales (user_id, conv, customer, stage, data, sid, imported, at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
       ON DUPLICATE KEY UPDATE customer = IF(VALUES(customer) = "", customer, VALUES(customer)), at = IF(stage = "done" OR (stage IN ("pay", "receipt", "placed") AND VALUES(stage) IN ("address", "confirm")), VALUES(at), at),
         sid = IF(stage = "done" OR (stage IN ("pay", "receipt", "placed") AND VALUES(stage) IN ("address", "confirm")), VALUES(sid), sid),
         nudged = IF(stage = VALUES(stage), nudged, 0), stage = VALUES(stage), data = VALUES(data), imported = VALUES(imported), updated_at = VALUES(updated_at)',
        [$userId, $conv, $customer, $stage, sale_seal($d), random_token(9), $imported ? 1 : 0, now(), now()]);
}

/** How many of a variant can still be sold: the app's count, less what the server sold since (orders the app hasn't made yet). */
function sale_left(int $userId, array $pack, string $pid, string $color, string $size, string $exceptConv = ''): int
{
    $n = 0;
    foreach ($pack['products'] as $p) if ($p['id'] === $pid) foreach ($p['v'] as $v) if ($v['c'] === $color && $v['s'] === $size) $n = (int)$v['n'];
    foreach (q("SELECT conv FROM seller_sales WHERE user_id = ? AND imported = 0 AND stage IN ('pay', 'receipt', 'placed')", [$userId])->fetchAll() as $r) {
        if ($r['conv'] === $exceptConv) continue;
        $s = sale_get($userId, (string)$r['conv']);
        foreach ((array)($s['d']['items'] ?? []) as $it) if ($it['pid'] === $pid && $it['color'] === $color && $it['size'] === $size) $n -= (int)$it['qty'];
    }
    return max(0, $n);
}

/** Delivery, total and what's due now, for these items: in-person products follow the shop's choice (deposit or on delivery). */
function sale_money(array $pack, array $items, int $off, ?array $ship): array
{
    $sum = 0;
    $pickup = (bool)$items;
    foreach ($items as $it) {
        $sum += $it['price'] * $it['qty'];
        $here = false;
        foreach ($pack['products'] as $p) if ($p['id'] === $it['pid']) $here = !empty($p['pickup']);
        if (!$here) $pickup = false;
    }
    $cut = (int)round($sum * $off / 100);
    $fee = $pickup || ($pack['freeOver'] > 0 && $sum - $cut >= $pack['freeOver']) ? 0 : (int)($ship['price'] ?? 0);
    $total = max(0, $sum - $cut + $fee);
    $pay = !$pickup ? 'full' : (($pack['inPerson'] ?? 'deposit') === 'cod' ? 'cod' : 'deposit');
    // a deposit is rounded up to a whole thousand toman (never more than the total)
    $due = $pay === 'full' ? $total : ($pay === 'cod' ? 0 : min($total, (int)(ceil($total * max(5, min(95, (int)($pack['depositPct'] ?? 30))) / 100 / 1000) * 1000)));
    return ['pickup' => $pickup, 'off' => $off, 'cut' => $cut, 'shipFee' => $fee, 'total' => $total, 'pay' => $pay, 'due' => $due];
}

/** Written by code from real prices — the model never writes a total. */
function sale_summary(array $d): string
{
    $l = ['🧾 خلاصه‌ی سفارش:'];
    $sum = 0;
    foreach ($d['items'] as $it) {
        $l[] = '• ' . $it['name'] . ($it['color'] !== '' ? ' · ' . $it['color'] : '') . ($it['size'] !== '' ? ' · ' . $it['size'] : '') . ' × ' . $it['qty'] . ' — ' . money_fa($it['price'] * $it['qty']);
        $sum += $it['price'] * $it['qty'];
    }
    $cut = $sum + $d['shipFee'] - $d['total'];
    if ($cut > 0) $l[] = 'تخفیف: ' . money_fa($cut);
    $l[] = $d['pickup'] ? 'تحویل: حضوری' : 'ارسال: ' . ($d['shipFee'] > 0 ? money_fa($d['shipFee']) : 'رایگان');
    $l[] = 'جمع: ' . money_fa($d['total']);
    if ($d['pay'] === 'deposit') $l[] = 'بیعانه: ' . money_fa($d['due']) . ' (بقیه، ' . money_fa($d['total'] - $d['due']) . '، موقع تحویل)';
    if ($d['pay'] === 'cod') $l[] = 'پرداخت: موقع تحویل';
    return fa_digits(implode("\n", $l) . "\n\nاگه درسته بنویسید «تأیید» تا ثبتش کنم 🌸");
}

/** «بله ممنون» is a yes, «بله ولی سایز ۴۰» isn't. Same rule as the app (SalesAgent.isYes). */
function sale_yes(string $said): bool
{
    if (preg_match('/[؟?]/u', $said)) return false;
    $t = trim((string)preg_replace('/\s+/u', ' ', preg_replace('/[^\p{L}\p{N}\x{200c} ]+/u', ' ', mb_strtolower(strtr($said, ['ي' => 'ی', 'ك' => 'ک'])))));
    ['yes' => $yes, 'soft' => $soft] = seller_rules();
    $w = array_values(array_filter(explode(' ', $t), fn($x) => $x !== ''));
    return $w && count($w) <= 7 && array_intersect($w, $yes) && !array_diff($w, $yes, $soft);
}

function sale_no(string $said): bool
{
    $t = trim((string)preg_replace('/[!?.،,؛;:…🙏🌸\s]+/u', ' ', $said));
    return (bool)preg_match('/^(نه|خیر|نمیخوام|نمی‌خوام|نمی خوام|لغو|کنسل|no|nope|cancel|نه ممنون|نه مرسی|منصرف شدم|پشیمون شدم)$/iu', $t);
}

function sale_paid_said(string $said): bool
{
    return (bool)preg_match(seller_re('paid'), $said);
}

/** Phone, postal code and address in what they wrote (it may come in several messages). */
function sale_contact(string $said, array $d): array
{
    $lat = strtr($said, ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9', '٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9']);
    $new = false;
    $rest = $lat;
    if (preg_match('/(?:\+98|0098|0)[\s\-]?9(?:[\s\-]?\d){9}(?!\d)/', $lat, $m)) {
        $p = preg_replace('/\D/', '', $m[0]);
        $d['phone'] = '0' . substr($p, -10);
        $rest = str_replace($m[0], ' ', $rest);
        $new = true;
    }
    if (preg_match('/(?<!\d)[13-9]\d{4}[\s\-]?\d{5}(?!\d)/', $rest, $m)) {
        $d['postal'] = preg_replace('/\D/', '', $m[0]);
        $rest = str_replace($m[0], ' ', $rest);
        $new = true;
    }
    // (trimmed by characters, not bytes: a byte trim cuts Persian letters in half)
    $rest = (string)preg_replace('/^[\s،,.\-:]+|[\s،,.\-:]+$/u', '', (string)preg_replace('/\s+/u', ' ', (string)preg_replace('/(شماره(?:‌ی)?(?: موبایل| تماس| من)?(?:م)?|موبایل|کد\s?پستی|آدرس|نشانی)\s*[:：]?/u', ' ', $rest)));
    $street = preg_match_all('/(خیابان|خیابون|کوچه|پلاک|بلوار|میدان|میدون|واحد|طبقه|شهرک|اتوبان|جاده|روستا|بن\s?بست|استان|شهر)/u', $rest);
    if (!preg_match('/[؟?]/u', $said) && (($street >= 1 && mb_strlen($rest) >= 10) || ($new && mb_strlen($rest) >= 18))) {
        $have = trim((string)($d['address'] ?? ''));
        if (!str_contains($have, $rest)) $d['address'] = mb_substr(trim($have === '' ? $rest : $have . '، ' . $rest), 0, 500);
        $new = true;
    }
    return [$new, $d];
}

/** What we still need before the summary. */
function sale_missing(array $d): array
{
    $m = [];
    if (!preg_match('/^09\d{9}$/', (string)($d['phone'] ?? ''))) $m[] = 'شماره‌ی موبایل';
    if (empty($d['pickup']) && mb_strlen(trim((string)($d['address'] ?? ''))) < 10) $m[] = 'آدرس کامل (با کد پستی اگه دارید)';
    return $m;
}

/**
 * The part of a sale that needs no AI: taking the address, «تأیید», «واریز کردم», the receipt.
 * True = this message was dealt with.
 */
function sale_step(array $acc, string $conv, string $customer, array $pack, string $last): bool
{
    $userId = (int)$acc['user_id'];
    $s = sale_get($userId, $conv);
    if (!$s) return false;
    $d = $s['d'];
    $photo = str_contains($last, '[عکس]') || str_contains($last, '[فایل]');
    if ($s['stage'] === 'address') {
        [$new, $d] = sale_contact($last, $d);
        if (!$new) {
            if (!sale_no($last)) return false;
            sale_drop($acc, $conv, $customer, $pack, $s);
            return true;
        }
        $miss = sale_missing($d);
        sale_put($userId, $conv, $customer, $miss ? 'address' : 'confirm', $d);
        seller_send($acc, $conv, $customer, $miss ? 'ممنون 🙏 فقط ' . implode(' و ', $miss) . ' مونده.' : sale_summary($d), $pack);
        seller_why($userId, $conv, $miss ? 'sale: address' : 'sale: summary');
        return true;
    }
    if ($s['stage'] === 'confirm') {
        if (sale_yes($last)) {
            sale_place($acc, $conv, $customer, $pack, $d);
            return true;
        }
        if (sale_no($last)) {
            sale_drop($acc, $conv, $customer, $pack, $s);
            return true;
        }
        return false;
    }
    if ($s['stage'] === 'pay') {
        if ($photo) {
            $d['said'] = true;
            sale_put($userId, $conv, $customer, 'receipt', $d, (bool)$s['imported']);
            // on the shop's list first, then said
            seller_tell_phone($userId, $conv, ['sale' => ['stage' => 'receipt', 'oid' => $d['oid'] ?? '']]);
            seller_send($acc, $conv, $customer, 'رسیدتون برای ثبت نهایی ارسال شد برای مدیریت فروشگاه 🙏 نتیجه رو همین‌جا بهتون می‌گم.', $pack);
            seller_report($userId, 'receipt', ['name' => sale_name($userId, $conv), 'no' => (int)($d['no'] ?? 0), 'amount' => (int)$d['due']]);
            seller_why($userId, $conv, 'sale: receipt');
            return true;
        }
        if (sale_paid_said($last)) {
            $d['said'] = true;
            sale_put($userId, $conv, $customer, 'pay', $d, (bool)$s['imported']);
            seller_send($acc, $conv, $customer, 'ممنون 🙏 لطفاً عکس رسید رو همین‌جا بفرستید تا برای ثبت نهایی بره برای مدیریت فروشگاه.', $pack);
            seller_why($userId, $conv, 'sale: asks receipt');
            return true;
        }
    }
    return false;
}

function sale_drop(array $acc, string $conv, string $customer, array $pack, array $s): void
{
    $userId = (int)$acc['user_id'];
    q("UPDATE seller_sales SET stage = 'done', updated_at = ? WHERE id = ?", [now(), $s['id']]);
    seller_tell_phone($userId, $conv, ['sale' => ['stage' => 'none']]);
    seller_send($acc, $conv, $customer, 'باشه، چیزی ثبت نشد 🌸 اگه خواستید مدل یا سایز دیگه‌ای ببینید، در خدمتم.', $pack);
    seller_report($userId, 'gaveup', ['name' => sale_name($userId, $conv), 'amount' => (int)$s['d']['total'], 'why' => 'موقع تأیید سفارش گفت نمی‌خواد']);
    seller_why($userId, $conv, 'sale: no');
}

/** The customer said what they want: summary (or what's missing). */
function sale_begin(array $acc, string $conv, string $customer, array $pack, array $draft, string $say): void
{
    $userId = (int)$acc['user_id'];
    $ship = null;
    foreach ($pack['ships'] as $x) if ($x['id'] === $draft['ship']) $ship = $x;
    $m = sale_money($pack, $draft['items'], (int)$draft['off'], $ship);
    $old = sale_get($userId, $conv);
    // a second order while the first one is still only here: never written over — a person sorts it out
    if ($old && !$old['imported'] && in_array($old['stage'], ['pay', 'receipt', 'placed'], true)) {
        seller_send($acc, $conv, $customer, 'سفارش قبلیتون ثبت شده و بازه 🌸 برای اضافه کردن این یکی، همکارم همین‌جا باهاتون هماهنگ می‌کنه.', $pack);
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'second']);
        q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
        seller_why($userId, $conv, 'sale: second order');
        return;
    }
    // what they already gave stays when they only change the item
    $d = ['items' => $draft['items'], 'ship' => $m['pickup'] ? '' : $draft['ship'], 'off' => $m['off'], 'shipFee' => $m['shipFee'], 'total' => $m['total'], 'due' => $m['due'], 'pay' => $m['pay'], 'pickup' => $m['pickup'],
        'phone' => $old['d']['phone'] ?? '', 'address' => $old['d']['address'] ?? '', 'postal' => $old['d']['postal'] ?? '', 'oid' => '', 'no' => 0, 'said' => false];
    $miss = sale_missing($d);
    sale_put($userId, $conv, $customer, $miss ? 'address' : 'confirm', $d);
    if ($say !== '') $say .= "\n\n";
    seller_send($acc, $conv, $customer, $say . ($miss ? 'برای ثبت سفارش ' . implode(' و ', $miss) . ' رو بفرستید لطفاً 🌸' : sale_summary($d)), $pack);
    seller_why($userId, $conv, $miss ? 'sale: needs address' : 'sale: summary');
}

/**
 * L10 (24-12): they want their order changed (another size, one more piece) or cancelled. Only while
 * nobody has paid and the app hasn't taken it; otherwise a person sorts it out.
 */
function sale_change(array $acc, string $conv, string $customer, array $pack, ?array $s, array $action, string $say): void
{
    $userId = (int)$acc['user_id'];
    $hand = function () use ($acc, $conv, $customer, $pack, $userId): void {
        seller_send($acc, $conv, $customer, 'چشم، همکارم همین‌جا براتون درستش می‌کنه 🌸', $pack);
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'change']);
        q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
        seller_why($userId, $conv, 'sale: change → shop');
    };
    if (!$s || $s['imported'] || !empty($s['d']['said']) || !in_array($s['stage'], ['address', 'confirm', 'pay', 'placed'], true)) {
        $hand();
        return;
    }
    if (!empty($action['cancel'])) {
        q("UPDATE seller_sales SET stage = 'done', updated_at = ? WHERE id = ?", [now(), $s['id']]);
        seller_tell_phone($userId, $conv, ['sale' => ['stage' => 'none']]);
        seller_send($acc, $conv, $customer, 'سفارشتون لغو شد 🌸 هر وقت خواستید در خدمتم.', $pack);
        seller_report($userId, 'gaveup', ['name' => sale_name($userId, $conv), 'amount' => (int)$s['d']['total'], 'why' => 'خودش سفارش رو لغو کرد']);
        seller_why($userId, $conv, 'sale: cancelled by customer');
        return;
    }
    $draft = seller_draft($pack, $action + ['ship' => $s['d']['ship'] ?? '', 'off' => $s['d']['off'] ?? 0]);
    if (!$draft) {
        seller_send($acc, $conv, $customer, 'این مورد الان موجود نیست؛ سفارشتون همون قبلی می‌مونه. رنگ یا سایز دیگه‌ای می‌خواید؟', $pack);
        return;
    }
    if (in_array($s['stage'], ['address', 'confirm'], true)) {
        sale_begin($acc, $conv, $customer, $pack, $draft, $say);
        return;
    }
    $lock = 'inzo_sale_' . $userId;
    val('SELECT GET_LOCK(?, 5)', [$lock]);
    try {
        foreach ($draft['items'] as $it) if (sale_left($userId, $pack, $it['pid'], $it['color'], $it['size'], $conv) < $it['qty']) {
            seller_send($acc, $conv, $customer, '«' . $it['name'] . '» به این تعداد نمونده؛ سفارشتون همون قبلی می‌مونه.', $pack);
            return;
        }
        $ship = null;
        foreach ($pack['ships'] as $x) if ($x['id'] === $draft['ship']) $ship = $x;
        $m = sale_money($pack, $draft['items'], (int)$draft['off'], $ship);
        $d = array_merge($s['d'], ['items' => $draft['items'], 'ship' => $m['pickup'] ? '' : $draft['ship'], 'off' => $m['off'], 'shipFee' => $m['shipFee'], 'total' => $m['total'], 'due' => $m['due'], 'pay' => $m['pay'], 'pickup' => $m['pickup']]);
        sale_put($userId, $conv, $customer, $m['pay'] === 'cod' ? 'placed' : 'pay', $d);
    } finally {
        val('SELECT RELEASE_LOCK(?)', [$lock]);
    }
    seller_tell_phone($userId, $conv, ['sale' => ['stage' => $m['pay'] === 'cod' ? 'placed' : 'pay']]);
    $sum = preg_replace('/\n\nاگه درسته.*$/su', '', sale_summary($d));
    seller_send($acc, $conv, $customer, 'سفارشتون عوض شد ✅' . "\n" . $sum . ($m['due'] > 0 ? "\n" . fa_digits('مبلغ قابل پرداخت: ' . money_fa($m['due'])) . ' (به همون کارت)' : ''), $pack);
    seller_why($userId, $conv, 'sale: changed');
}

/** «تأیید»: placed, its stock counted out, and the payment asked for. */
function sale_place(array $acc, string $conv, string $customer, array $pack, array $d): void
{
    $userId = (int)$acc['user_id'];
    // two customers, one last piece: one at a time
    $lock = 'inzo_sale_' . $userId;
    val('SELECT GET_LOCK(?, 5)', [$lock]);
    try {
        foreach ($d['items'] as $it) {
            if (sale_left($userId, $pack, $it['pid'], $it['color'], $it['size'], $conv) < $it['qty']) {
                q("UPDATE seller_sales SET stage = 'done', updated_at = ? WHERE user_id = ? AND conv = ?", [now(), $userId, $conv]);
                seller_tell_phone($userId, $conv, ['sale' => ['stage' => 'none']]);
                seller_send($acc, $conv, $customer, 'ببخشید 🙏 «' . $it['name'] . '» همین الان تموم شد. می‌خواید چیز دیگه‌ای جاش ببینید؟', $pack);
                seller_why($userId, $conv, 'sale: sold out');
                return;
            }
        }
        sale_put($userId, $conv, $customer, $d['pay'] === 'cod' ? 'placed' : 'pay', $d);
    } finally {
        val('SELECT RELEASE_LOCK(?)', [$lock]);
    }
    $name = sale_name($userId, $conv);
    // L9: once per purchase: the next one may have its own matching product
    $mem = seller_mem($userId, $conv);
    if (isset($mem['paired'])) seller_mem_put($userId, $conv, array_diff_key($mem, ['paired' => 1]));
    seller_tell_phone($userId, $conv, ['sale' => ['stage' => $d['pay'] === 'cod' ? 'placed' : 'pay']]);
    seller_report($userId, 'placed', ['name' => $name, 'amount' => (int)$d['total'], 'due' => (int)$d['due'], 'pay' => $d['pay']]);
    if ($d['pay'] === 'cod') {
        seller_send($acc, $conv, $customer, fa_digits('سفارشتون ثبت شد ✅ مبلغ ' . money_fa($d['total']) . ' رو موقع تحویل پرداخت می‌کنید. برای هماهنگی زمان تحویل همین‌جا خبرتون می‌کنیم.'), $pack);
        seller_why($userId, $conv, 'sale: placed, on delivery');
        return;
    }
    $card = sale_card($pack);
    if ($card[0] === '') {
        seller_send($acc, $conv, $customer, 'سفارشتون ثبت شد ✅ روش پرداخت رو همکارم همین‌جا براتون می‌فرسته.', $pack);
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'card']);
        q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
        seller_why($userId, $conv, 'sale: no card number');
        return;
    }
    $t = "سفارشتون ثبت شد ✅\n" . ($d['pay'] === 'deposit' ? 'بیعانه‌ی قابل پرداخت: ' . money_fa($d['due']) . "\nبقیه موقع تحویل: " . money_fa($d['total'] - $d['due']) : 'مبلغ قابل پرداخت: ' . money_fa($d['due']))
        . "\nشماره کارت: " . trim(chunk_split($card[0], 4, ' ')) . ($card[1] !== '' ? "\nبه نام: " . $card[1] : '')
        . "\n\nبعد از واریز، عکس رسید رو همین‌جا بفرستید. سفارشتون تا " . (int)($pack['hold'] ?? 48) . ' ساعت نگه داشته می‌شه.';
    seller_send($acc, $conv, $customer, fa_digits($t), $pack);
    seller_why($userId, $conv, 'sale: placed, card sent');
}

/** [number, holder] of the shop's card, from the sealed part of the pack. */
function sale_card(array $pack): array
{
    if (empty($pack['card'])) return ['', ''];
    if (!function_exists('decrypt_secret')) require_once __DIR__ . '/crypto.php';
    $c = json_decode((string)decrypt_secret((string)$pack['card']), true);
    return is_array($c) ? [(string)($c['n'] ?? ''), (string)($c['h'] ?? '')] : ['', ''];
}

function sale_name(int $userId, string $conv): string
{
    $p = row('SELECT name, username FROM social_profiles WHERE user_id = ? AND conv = ? LIMIT 1', [$userId, $conv]);
    return trim((string)($p['name'] ?? '')) ?: trim((string)($p['username'] ?? ''));
}

/** Said to the model, so «واریز کردم» or «رسید رسید؟» gets the true answer. */
function sale_state_fa(?array $s): string
{
    if (!$s) return '';
    $d = $s['d'];
    return match ($s['stage']) {
        'address' => 'سفارشش معلومه و منتظر ' . implode(' و ', sale_missing($d)) . ' از مشتری هستیم.',
        'confirm' => 'خلاصه‌ی سفارش براش فرستاده شده و منتظر «تأیید» اونه.',
        'pay' => 'سفارشش ثبت شده (' . $d['total'] . ' تومان)؛ منتظر واریز ' . $d['due'] . ' تومان و عکس رسید. دوباره ثبتش نکن.',
        'receipt' => 'رسیدش رسیده و منتظر تأیید مدیریت فروشگاهه. نگو تأیید شده. دوباره ثبتش نکن.',
        'placed' => 'سفارشش ثبت شده و پولش موقع تحویله. دوباره ثبتش نکن.',
        default => '',
    };
}

// ───────────── news for the shop ─────────────

/**
 * S19–S21: what the seller did, to the shop's linked Telegram chat (Inzo's bot). Only the name, the
 * order's number, the amount and what happened — never a phone, an address or a receipt picture.
 */
/** K6: the members who may confirm receipts (nobody else hears about the shop's money). */
function seller_news_members(int $owner): array
{
    return array_map('intval', array_column(q("SELECT user_id FROM team_members WHERE owner_id = ? AND status = 'active' AND user_id IS NOT NULL AND FIND_IN_SET('receipts', perms) > 0 ORDER BY id LIMIT 20", [$owner])->fetchAll(), 'user_id'));
}

function seller_report(int $userId, string $kind, array $x): string
{
    try {
        $pack = json_decode((string)val('SELECT data FROM seller_packs WHERE user_id = ?', [$userId]), true);
        if (!is_array($pack) || empty($pack['bot']) || !in_array($kind, (array)($pack['news'] ?? []), true)) return 'off';
        if (!function_exists('tg_send_user')) require_once __DIR__ . '/tgbot.php';
        $name = mb_substr(trim((string)preg_replace('/\s+/u', ' ', (string)($x['name'] ?? ''))), 0, 40) ?: 'یه مشتری';
        $no = (int)($x['no'] ?? 0) > 0 ? ' (سفارش ' . (int)$x['no'] . ')' : '';
        $sum = (int)($x['amount'] ?? 0) > 0 ? money_fa((int)$x['amount']) : '';
        $t = match ($kind) {
            'placed' => "🛍 فروشنده سفارش گرفت\n$name$no" . ($sum !== '' ? "\nجمع: $sum" : '') . (($x['pay'] ?? '') === 'cod' ? "\nپرداخت موقع تحویل" : "\nمنتظر واریز" . (($x['pay'] ?? '') === 'deposit' ? ' بیعانه: ' . money_fa((int)($x['due'] ?? 0)) : '')),
            'receipt' => "🧾 رسید اومد\n$name$no" . ($sum !== '' ? "\nباید باشه: $sum" : '') . ((int)($x['got'] ?? 0) > 0 ? "\nروی رسید: " . money_fa((int)$x['got']) . ((int)$x['got'] !== (int)($x['amount'] ?? 0) ? ' ⚠️' : '') : '') . "\nحسابت رو ببین و تو اینزو تأیید یا رد کن.",
            'handoff' => "👋 $name منتظر توئه$no" . (trim((string)($x['why'] ?? '')) !== '' ? "\n" . mb_substr(trim((string)$x['why']), 0, 160) : ''),
            'gaveup' => "🌙 $name خرید نکرد" . ($sum !== '' ? "\nمبلغ: $sum" : '') . (trim((string)($x['why'] ?? '')) !== '' ? "\n" . mb_substr(trim((string)$x['why']), 0, 160) : ''),
            'done' => "✅ فروش کامل شد\n$name$no" . ($sum !== '' ? "\nجمع: $sum" : ''),
            default => '',
        };
        if ($t === '') return 'off';
        // K6 (24-12): and the members who may confirm receipts (their own linked Telegram), about the
        // money only: an order, a receipt, a finished sale
        if (!empty($pack['team']) && in_array($kind, ['placed', 'receipt', 'done'], true)) {
            foreach (seller_news_members($userId) as $m) tg_send_user($m, fa_digits($t));
        }
        return tg_send_user($userId, fa_digits($t));
    } catch (Throwable $e) {
        error_log('inzo seller report: ' . $e->getMessage());
        return 'failed';
    }
}

// ───────────── every minute / every day ─────────────

/**
 * S12: one polite reminder when a customer goes quiet in the middle of a sale: 3 hours after our
 * last word, inside Instagram's 24 hours, between 10 and 21, once per step, never after a «no».
 */
function sale_nudges(int $max = 5): int
{
    $h = (int)date('G');
    if ($h < 10 || $h >= 21) return 0;
    $n = 0;
    foreach (q("SELECT s.* FROM seller_sales s JOIN seller_packs p ON p.user_id = s.user_id WHERE s.nudged = 0 AND s.stage IN ('address', 'confirm', 'pay') AND s.updated_at < ? AND s.updated_at > ? ORDER BY s.updated_at LIMIT 40",
        [date('Y-m-d H:i:s', time() - 3 * 3600), date('Y-m-d H:i:s', time() - 22 * 3600)])->fetchAll() as $r) {
        if ($n >= $max) break;
        $uid = (int)$r['user_id'];
        $conv = (string)$r['conv'];
        $pack = json_decode((string)val('SELECT data FROM seller_packs WHERE user_id = ?', [$uid]), true);
        $c = row('SELECT * FROM seller_chats WHERE user_id = ? AND conv = ?', [$uid, $conv]);
        if (social_is_personal($uid)) continue; // v75: nobody is reminded to pay someone who isn't a shop any more
        if (!is_array($pack) || (int)($pack['offUntil'] ?? 0) > time() || empty($pack['nudge']) || !$c || !empty($c['handed']) || ($c['owner'] ?? '') === 'me' || !seller_phone_away($uid)) continue;
        if ($c['seller_at'] && strtotime((string)$c['seller_at']) > strtotime((string)$r['updated_at'])) continue; // the shop is talking to them
        $hist = seller_hist_open($c['hist']);
        $lastC = 0;
        foreach ($hist as $x) if (($x['w'] ?? '') === 'c') $lastC = max($lastC, (int)($x['at'] ?? 0));
        if (!$hist || ($hist[count($hist) - 1]['w'] ?? '') !== 's' || $lastC < time() - 22 * 3600) continue;
        $acc = row("SELECT * FROM social_accounts WHERE user_id = ? AND platform = 'instagram' AND status = 'active' ORDER BY id DESC LIMIT 1", [$uid]);
        q('UPDATE seller_sales SET nudged = 1 WHERE id = ?', [$r['id']]);
        if (!$acc) continue;
        $t = match ($r['stage']) {
            'address' => 'سلام دوباره 🌸 سفارشتون آماده‌ی ثبته؛ هر وقت خواستید مشخصات ارسال رو بفرستید. سؤالی هم بود در خدمتم.',
            'confirm' => 'سلام دوباره 🌸 خلاصه‌ی سفارشتون رو دیدید؟ اگه درسته «تأیید» بفرستید، اگه چیزی باید عوض بشه هم بگید.',
            default => 'سلام دوباره 🌸 سفارشتون هنوز براتون نگه داشته شده. اگه واریز کردید، عکس رسید رو همین‌جا بفرستید.',
        };
        if (seller_send($acc, $conv, (string)$r['customer'], $t, $pack)) $n++;
    }
    return $n;
}

/** Orders placed here that nobody paid for (and the app never took): the stock is free again; old details are erased. */
function sale_cron(): void
{
    foreach (q("SELECT * FROM seller_sales WHERE imported = 0 AND stage = 'pay' AND updated_at < ?", [date('Y-m-d H:i:s', time() - 24 * 3600)])->fetchAll() as $r) {
        $s = sale_get((int)$r['user_id'], (string)$r['conv']);
        $pack = json_decode((string)val('SELECT data FROM seller_packs WHERE user_id = ?', [$r['user_id']]), true);
        if (!$s || !empty($s['d']['said'])) continue; // they said they paid: the shop decides
        if (strtotime((string)$r['updated_at']) > time() - 3600 * max(6, (int)($pack['hold'] ?? 48))) continue;
        q("UPDATE seller_sales SET stage = 'done', updated_at = ? WHERE id = ?", [now(), $r['id']]);
        seller_tell_phone((int)$r['user_id'], (string)$r['conv'], ['sale' => ['stage' => 'none']]);
        seller_report((int)$r['user_id'], 'gaveup', ['name' => sale_name((int)$r['user_id'], (string)$r['conv']), 'amount' => (int)$s['d']['total'], 'why' => 'سفارش ثبت شد ولی پرداختش نیومد']);
    }
    q("DELETE FROM seller_sales WHERE stage IN ('done', 'address', 'confirm') AND updated_at < ?", [date('Y-m-d H:i:s', time() - 7 * 86400)]);
    q('DELETE FROM seller_sales WHERE imported = 1 AND updated_at < ?', [date('Y-m-d H:i:s', time() - 14 * 86400)]);
    // never kept longer than this, whatever happened; nothing of a deleted account
    q('DELETE FROM seller_sales WHERE updated_at < ? OR user_id IN (SELECT id FROM users WHERE deleted_at IS NOT NULL)', [date('Y-m-d H:i:s', time() - 30 * 86400)]);
}
