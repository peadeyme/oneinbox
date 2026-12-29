<?php
declare(strict_types=1);

/*
 * What a team member may take out of the shop and put into it — decided here, on the server.
 *
 * The app hides what a member has no permission for, but an app can be changed by whoever holds
 * the phone. So for a team member (never for the owner) the server opens each synced item with
 * the shop's key, for that one request and only in memory:
 *   out: a customer's phone / address, purchase prices, bot tokens are taken off when the member
 *        isn't allowed to see them;
 *   in:  only the parts the member may change are taken; the rest stays as the shop has it, and
 *        the member's phone gets the real item back.
 * In end-to-end mode (panel) the server has no key: members' items it can't check are refused
 * where they matter (settings, the site).
 *
 * The foreign card lock is here too: a member can't send a card number or a Sheba that isn't
 * the shop's.
 */

/** Settings only the owner changes: where the money goes, the bots' tokens, the shop's mode. */
const SHIELD_OUT_KINDS = ['settings', 'customer', 'order', 'product', 'note'];
/** What an order says about money besides its status: the rest that came, what was given back. */
const SHIELD_ORDER_MONEY = ['restAt', 'returns'];
const SHIELD_OWNER_SETTINGS = ['cardNumber', 'cardHolder', 'sheba', 'botTokens', 'personal', 'shopTg', 'asstWords'];

// ───────────── the shop's sealed items ─────────────

/** The shop's sync key, or null (end-to-end mode, or nothing synced yet). */
function shield_key(int $owner): ?string
{
    static $keys = [];
    if (array_key_exists($owner, $keys)) return $keys[$owner];
    if (!function_exists('sync_unwrap')) require_once __DIR__ . '/sync.php';
    if (sync_e2e()) return $keys[$owner] = null;
    $raw = sync_unwrap((string)(val('SELECT key_escrow FROM sync_state WHERE user_id = ?', [$owner]) ?? ''));
    return $keys[$owner] = ($raw !== null && strlen($raw) === 32 ? $raw : null);
}

/** One sealed item → object (order and empty maps kept as they were), or null. */
function shield_open(string $key, ?string $sealed): ?stdClass
{
    $raw = base64_decode((string)$sealed, true);
    if ($raw === false || strlen($raw) < 29) return null;
    $p = openssl_decrypt(substr($raw, 12, -16), 'aes-256-gcm', $key, OPENSSL_RAW_DATA, substr($raw, 0, 12), substr($raw, -16));
    $j = $p === false ? null : json_decode($p);
    return $j instanceof stdClass ? $j : null;
}

function shield_seal(string $key, stdClass $j): string
{
    $iv = random_bytes(12);
    $tag = '';
    $c = openssl_encrypt((string)json_encode($j, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_PRESERVE_ZERO_FRACTION), 'aes-256-gcm', $key, OPENSSL_RAW_DATA, $iv, $tag);
    return base64_encode($iv . $c . $tag);
}

/** The shop's stored item, opened. */
function shield_item(int $owner, string $kind, string $id): ?stdClass
{
    $key = shield_key($owner);
    if (!$key) return null;
    return shield_open($key, val('SELECT data FROM sync_items WHERE user_id = ? AND kind = ? AND item_id = ? AND deleted = 0', [$owner, $kind, $id]));
}

// ───────────── out: what a member's device gets ─────────────

/** Takes off what this member may not see. Returns false when the item isn't for them at all. */
function shield_out(string $kind, stdClass $j, array $member, array $perms): bool
{
    $can = fn(string $p) => in_array($p, $perms, true);
    switch ($kind) {
        case 'settings':
            // Bale / Rubika run on the member's own phone, so only who answers customers gets the tokens
            if (!$can('reply') && isset($j->botTokens)) $j->botTokens = new stdClass();
            // what the owner's assistant learnt is the owner's own
            unset($j->asstWords);
            break;
        case 'customer':
            if (!$can('customerPhone')) {
                foreach (['phone', 'address', 'postal'] as $k) if (isset($j->$k)) $j->$k = '';
            }
            break;
        case 'order':
            // an order the member wrote themselves keeps the address they typed
            if (!$can('customerPhone') && ($j->by ?? '') !== 'm' . $member['id']) {
                foreach (['shipPhone', 'shipAddress', 'shipPostal'] as $k) if (isset($j->$k)) $j->$k = '';
            }
            if (!$can('reports') && is_array($j->items ?? null)) {
                foreach ($j->items as $i) if ($i instanceof stdClass) unset($i->cost);
                unset($j->shipCost);
            }
            break;
        case 'product':
            if (!$can('reports') && !$can('stock')) unset($j->cost);
            break;
        case 'note':
            // a team note of a chat that's someone else's
            if (!$can('allChats') && shield_chat_hidden((int)$member['owner_id'], $member, (string)($j->c ?? ''))) return false;
            break;
    }
    return true;
}

// ───────────── in: what a member's device may change ─────────────

/**
 * A member's change to one item. $new null = delete it. Returns
 *   ['take', object|null]  store this (null = delete)
 *   ['keep']               nothing changes; the member's device is given the shop's item again
 */
function shield_in(string $kind, string $id, ?stdClass $new, ?stdClass $old, array $member, array $perms): array
{
    $can = fn(string $p) => in_array($p, $perms, true);
    $any = fn(string ...$p) => (bool)array_intersect($p, $perms);
    $owner = (int)$member['owner_id'];
    $log = fn(string $a, string $d = '') => team_log($owner, (int)$member['user_id'], (string)$member['name'], $a, $d);

    if ($new === null) {
        switch ($kind) {
            case 'order':
                if (!$can('orders') || !$can('delete')) return ['keep'];
                $log('order_delete', '#' . (int)($old->number ?? 0));
                return ['take', null];
            case 'product':
                if (!$can('stock')) return ['keep'];
                $log('product_delete', mb_substr((string)($old->name ?? ''), 0, 60));
                return ['take', null];
            case 'reply':
                return $any('settings', 'reply') ? ['take', null] : ['keep'];
            case 'note':
                return $can('delete') || ($old->b ?? '') === 'm' . $member['id'] ? ['take', null] : ['keep'];
            case 'conv':
                return $can('allChats') || shield_theirs($old, $member) ? ['take', null] : ['keep'];
            case 'wait':
            case 'folders':
                return ['take', null];
            case 'book':
                if (!$can('reports') || (!$can('delete') && ($old->by ?? '') !== 'm' . $member['id'])) return ['keep'];
                $log('book_delete', number_format((int)($old->amount ?? 0)));
                return ['take', null];
            default: // settings, site, customer, stock, prints, meta
                return ['keep'];
        }
    }

    switch ($kind) {
        case 'settings':
            if (!$old) return ['keep'];
            $out = clone $old;
            if ($can('settings') && !shield_foreign_in($owner, $new, $member, 'settings')) {
                foreach (get_object_vars($new) as $k => $v) {
                    if (!in_array($k, SHIELD_OWNER_SETTINGS, true) && $k !== 'hiddenMsgs') $out->$k = $v;
                }
            }
            // «پاک کردن برای من» travels with the settings
            if ($can('delete') && is_array($new->hiddenMsgs ?? null)) {
                $added = array_diff(array_map('strval', $new->hiddenMsgs), array_map('strval', (array)($old->hiddenMsgs ?? [])));
                $out->hiddenMsgs = array_values($new->hiddenMsgs);
                if ($added) shield_deleted($owner, $member, count($added));
            }
            return ['take', $out];

        case 'site':
            if (!$can('settings') || shield_foreign_in($owner, $new, $member, 'site')) return ['keep'];
            return ['take', $new];

        case 'product':
            if ($can('stock')) {
                if ($old && !$can('reports') && !$can('stock') && isset($old->cost)) $new->cost = $old->cost;
                return ['take', $new];
            }
            // an order takes its goods out of stock: that number only
            if (!$old || !$can('orders')) return ['keep'];
            $out = clone $old;
            if (isset($new->stock)) $out->stock = $new->stock;
            return ['take', $out];

        case 'stock':
            // the list of stock moves only grows from a member's phone
            if (!$any('stock', 'orders')) return ['keep'];
            $seen = [];
            $moves = [];
            foreach (array_merge((array)($old->moves ?? []), (array)($new->moves ?? [])) as $m) {
                $h = json_encode($m);
                if (!($m instanceof stdClass) || isset($seen[$h])) continue;
                $seen[$h] = true;
                $moves[] = $m;
            }
            usort($moves, fn($a, $b) => strcmp((string)($a->at ?? ''), (string)($b->at ?? '')));
            $out = new stdClass();
            $out->moves = array_slice($moves, -400);
            return ['take', $out];

        case 'order':
            if (!$any('orders', 'receipts')) return ['keep'];
            if (shield_foreign_in($owner, $new, $member, 'order')) return ['keep'];
            if (!$old) {
                if (!$can('orders')) return ['keep'];
                // from the shop's website: the customer's details come from there, not from the member's phone
                $site = (string)($new->siteCode ?? '');
                $d = $site !== '' ? json_decode((string)(val('SELECT data FROM shop_orders WHERE owner_id = ? AND code = ?', [$owner, $site]) ?? ''), true) : null;
                if (is_array($d)) {
                    $new->by = 'site';
                    foreach (['shipPhone' => 'phone', 'shipAddress' => 'address', 'shipPostal' => 'postal'] as $k => $from) $new->$k = shield_blank($new->$k ?? '') ? (string)($d[$from] ?? '') : $new->$k;
                } elseif (($new->by ?? '') === 'ai') {
                    // the smart seller took it on this member's phone: its own mark stays, and the log says whose phone
                    $log('order', '#' . (int)($new->number ?? 0) . ' (AI)');
                } else {
                    $new->by = 'm' . $member['id'];
                }
                if (!$can('reports')) shield_cost_from_shop($owner, $new);
                // paid on the site through the shop's own gateway: the bank said so to this server, whoever's phone brings it
                $bank = is_array($d) && ($d['pay'] ?? '') === 'online' && ($d['payRef'] ?? '') !== '' && val("SELECT 1 FROM shop_orders WHERE owner_id = ? AND code = ? AND pay_state = 'paid'", [$owner, $site]);
                if ($bank) {
                    $new->status = 'paid';
                    $new->payRef = (string)$d['payRef'];
                }
                // an order that arrives already «paid» needs the same permission as confirming it
                elseif (in_array((string)($new->status ?? ''), ['paid', 'shipped', 'delivered'], true) && !$can('receipts')) $new->status = 'pending';
                if (!$can('receipts')) foreach (SHIELD_ORDER_MONEY as $k) unset($new->$k);
                return ['take', $new];
            }
            if (isset($old->by)) $new->by = $old->by;
            else unset($new->by);
            if (!$can('customerPhone')) {
                foreach (['shipPhone', 'shipAddress', 'shipPostal'] as $k) {
                    if (shield_blank($new->$k ?? '') && !shield_blank($old->$k ?? '')) $new->$k = $old->$k;
                }
            }
            if (!$can('reports')) {
                shield_costs($new, $old);
                if (isset($old->shipCost)) $new->shipCost = $old->shipCost;
                else unset($new->shipCost);
            }
            // the rest of the money that came, and money given back: like a receipt
            if (!$can('receipts')) foreach (SHIELD_ORDER_MONEY as $k) {
                if (isset($old->$k)) $new->$k = $old->$k;
                else unset($new->$k);
            }
            if (!$can('receipts') && isset($old->paidAt)) $new->paidAt = $old->paidAt;
            $was = (string)($old->status ?? '');
            $is = (string)($new->status ?? '');
            // money counted as received needs «تأیید رسید»
            if ($was === 'pending' && in_array($is, ['paid', 'shipped', 'delivered'], true) && !$can('receipts')) {
                $new->status = $old->status;
                foreach (['paidAt', 'payRef'] as $k) {
                    if (isset($old->$k)) $new->$k = $old->$k;
                    else unset($new->$k);
                }
                $is = $was;
            }
            if (!$can('orders')) {
                // an accountant confirms receipts; the order itself stays as it is
                $out = clone $old;
                foreach (['status', 'paidAt', 'payRef', 'receiptAmount', 'receiptAt', 'shipCost', ...SHIELD_ORDER_MONEY] as $k) if (isset($new->$k)) $out->$k = $new->$k;
                $new = $out;
            }
            if ($was !== $is) {
                $no = '#' . (int)($new->number ?? 0);
                if ($is === 'canceled') $log('order_cancel', $no);
                elseif ($is === 'paid') $log('receipt', $no);
            }
            return ['take', $new];

        case 'customer':
            if (!$any('reply', 'orders', 'customerPhone')) return ['keep'];
            if (!$can('customerPhone')) {
                foreach (['phone', 'address', 'postal'] as $k) {
                    if (shield_blank($new->$k ?? '') && !shield_blank($old->$k ?? '')) $new->$k = $old->$k;
                }
                if (str_contains((string)($new->phone ?? ''), '•')) shield_site_customer($owner, $new);
            }
            return ['take', $new];

        case 'reply': // ready replies
            if (!$any('settings', 'reply') || shield_foreign_in($owner, $new, $member, 'reply')) return ['keep'];
            return ['take', $new];

        case 'prints':
            // which receipt belongs to which order: adds, never takes away
            $out = $old ? clone $old : new stdClass();
            $map = $out->m ?? new stdClass();
            $map = $map instanceof stdClass ? clone $map : new stdClass();
            if (($new->m ?? null) instanceof stdClass) {
                foreach (get_object_vars($new->m) as $k => $v) if (!isset($map->$k)) $map->$k = $v;
            }
            $out->m = $map;
            return ['take', $out];

        case 'meta':
            $out = $old ? clone $old : new stdClass();
            $out->nextOrderNo = max((int)($old->nextOrderNo ?? 0), (int)($new->nextOrderNo ?? 0));
            return ['take', $out];

        case 'note':
            if ($old && ($old->b ?? '') !== 'm' . $member['id']) return ['keep'];
            $new->b = 'm' . $member['id']; // always signed with their own name
            return ['take', $new];

        case 'conv':
            // a chat that's someone else's isn't taken by writing one's own name on it
            return $can('allChats') || shield_theirs($old, $member) ? ['take', $new] : ['keep'];
        case 'wait':
        case 'folders':
            return ['take', $new];
        case 'book':
            if (!$can('reports')) return ['keep'];
            if (isset($old->by)) $new->by = $old->by;
            else $new->by = 'm' . $member['id'];
            if (!$old || (int)($old->amount ?? 0) !== (int)($new->amount ?? 0)) $log('book', number_format((int)($new->amount ?? 0)));
            return ['take', $new];
    }
    return ['keep'];
}

/** A chat of nobody's, or this member's own. */
function shield_theirs(?stdClass $conv, array $member): bool
{
    return !$conv || empty($conv->as) || $conv->as === 'm' . $member['id'];
}

/** End-to-end mode: the server can't look inside, so it goes by the kind of item alone. */
function shield_blind(string $kind, bool $del, array $perms): bool
{
    $any = fn(string ...$p) => (bool)array_intersect($p, $perms);
    if ($del) return in_array($kind, ['conv', 'wait', 'folders'], true) || ($kind === 'product' && $any('stock')) || ($kind === 'order' && $any('orders') && $any('delete')) || ($kind === 'book' && $any('reports') && $any('delete'));
    return match ($kind) {
        'settings', 'site' => false,
        'product', 'stock' => $any('stock', 'orders'),
        'order' => $any('orders', 'receipts'),
        'customer' => $any('reply', 'orders', 'customerPhone'),
        'reply' => $any('settings', 'reply'),
        'book' => $any('reports'),
        default => true,
    };
}

/** Nothing there, or only the masked form a member was given. */
function shield_blank($v): bool
{
    return trim((string)$v) === '' || str_contains((string)$v, '•');
}

/** 09121234567 → 0912•••4567 */
function phone_mask(string $p): string
{
    return strlen($p) >= 10 ? substr($p, 0, strlen($p) - 7) . '•••' . substr($p, -4) : ($p === '' ? '' : '•••');
}

/** A website customer that reached the shop through a member who only saw the masked number. */
function shield_site_customer(int $owner, stdClass $c): void
{
    $mask = (string)$c->phone;
    foreach (q('SELECT data FROM shop_orders WHERE owner_id = ? AND data IS NOT NULL ORDER BY id DESC LIMIT 60', [$owner])->fetchAll() as $o) {
        $d = json_decode((string)$o['data'], true) ?: [];
        if (phone_mask((string)($d['phone'] ?? '')) !== $mask) continue;
        $c->phone = (string)$d['phone'];
        if (shield_blank($c->address ?? '')) $c->address = (string)($d['address'] ?? '');
        if (shield_blank($c->postal ?? '')) $c->postal = (string)($d['postal'] ?? '');
        return;
    }
    $c->phone = '';
}

/** The member's phone doesn't know what the goods cost the shop; the shop's own reports need it. */
function shield_cost_from_shop(int $owner, stdClass $order): void
{
    foreach ((array)($order->items ?? []) as $i) {
        if (!($i instanceof stdClass) || !empty($i->cost) || empty($i->productId)) continue;
        $p = shield_item($owner, 'product', (string)$i->productId);
        if ($p && !empty($p->cost)) $i->cost = $p->cost;
    }
}

/** Purchase prices the member's phone never had go back where they were. */
function shield_costs(stdClass $new, stdClass $old): void
{
    $by = [];
    foreach ((array)($old->items ?? []) as $i) {
        if ($i instanceof stdClass && isset($i->cost)) $by[($i->productId ?? '') . '|' . ($i->name ?? '') . '|' . ($i->color ?? '') . '|' . ($i->size ?? '')] = $i->cost;
    }
    foreach ((array)($new->items ?? []) as $i) {
        if (!($i instanceof stdClass)) continue;
        $k = ($i->productId ?? '') . '|' . ($i->name ?? '') . '|' . ($i->color ?? '') . '|' . ($i->size ?? '');
        if (isset($by[$k])) $i->cost = $by[$k];
    }
}

/** A member's phone is given these again (what they may see has changed). */
function shield_refresh(int $owner): void
{
    $pdo = db();
    $own = !$pdo->inTransaction();
    if ($own) $pdo->beginTransaction();
    try {
        $rev = val('SELECT rev FROM sync_state WHERE user_id = ? FOR UPDATE', [$owner]);
        if ($rev !== null) {
            $rev = (int)$rev;
            $ids = q("SELECT kind, item_id FROM sync_items WHERE user_id = ? AND deleted = 0 AND kind IN ('settings', 'customer', 'order', 'product', 'note', 'book') ORDER BY rev", [$owner])->fetchAll();
            $up = $pdo->prepare('UPDATE sync_items SET rev = ? WHERE user_id = ? AND kind = ? AND item_id = ?');
            foreach ($ids as $r) $up->execute([++$rev, $owner, $r['kind'], $r['item_id']]);
            q('UPDATE sync_state SET rev = ? WHERE user_id = ?', [$rev, $owner]);
        }
        if ($own) $pdo->commit();
    } catch (Throwable $e) {
        if ($own && $pdo->inTransaction()) $pdo->rollBack();
        throw $e;
    }
}

/** Once per shop after this protection came: what members' phones already hold is given again, without what they may not see. */
function shield_first_time(int $owner): void
{
    if (flag('shield_' . $owner, '') !== '') return;
    set_flag('shield_' . $owner, '1');
    shield_refresh($owner);
}

// ───────────── chats handed to someone else ─────────────

/** Chats of this shop that are another person's, as 'ig:<conv>' => true. */
function shield_hidden_chats(int $owner, array $member): array
{
    static $memo = [];
    $mk = $owner . '|' . $member['id'];
    if (isset($memo[$mk])) return $memo[$mk];
    $out = [];
    $key = shield_key($owner);
    if ($key) {
        foreach (q("SELECT item_id, data FROM sync_items WHERE user_id = ? AND kind = 'conv' AND deleted = 0", [$owner]) as $r) {
            $j = shield_open($key, $r['data']);
            if ($j && !empty($j->as) && $j->as !== 'm' . $member['id']) $out[(string)$r['item_id']] = true;
        }
        // Zernio can give one chat two ids: the same person's other ids count too
        if ($out) {
            $who = [];
            $rows = q("SELECT platform, data FROM social_events WHERE user_id = ? AND kind IN ('message', 'story') ORDER BY id DESC LIMIT 3000", [$owner])->fetchAll();
            $of = [];
            foreach ($rows as $r) {
                $d = json_decode((string)$r['data'], true) ?: [];
                $c = ($r['platform'] === 'whatsapp' ? 'wa:' : 'ig:') . ($d['conv'] ?? '');
                $p = (string)($d['participant'] ?? '');
                if ($p === '') continue;
                $of[$c] = $r['platform'] . '|' . $p;
                if (isset($out[$c])) $who[$r['platform'] . '|' . $p] = true;
            }
            foreach ($of as $c => $p) if (isset($who[$p])) $out[$c] = true;
        }
    }
    return $memo[$mk] = $out;
}

function shield_chat_hidden(int $owner, array $member, string $convId): bool
{
    return $convId !== '' && isset(shield_hidden_chats($owner, $member)[$convId]);
}

/** For the social routes: is this chat closed to the person asking? */
function shield_conv_closed(array $shop, string $platform, string $conv): bool
{
    $m = $shop['_member'] ?? null;
    if (!$m || in_array('allChats', team_perms($m), true)) return false;
    return shield_chat_hidden((int)$shop['id'], $m, ($platform === 'whatsapp' ? 'wa:' : 'ig:') . $conv);
}

function shield_conv_need(array $shop, string $platform, string $conv): void
{
    if (shield_conv_closed($shop, $platform, $conv)) fail(403, 'not_yours', 'این چت دست یکی دیگه از تیمه');
}

// ───────────── the foreign card lock ─────────────

/** First six digits of Iranian bank cards. */
const IR_BINS = ['603799', '589210', '627648', '627961', '603770', '628023', '627760', '502908', '627412', '622106', '639194', '627884', '502229', '639347', '639599', '627488',
    '502910', '621986', '639346', '639607', '636214', '504706', '502806', '502938', '603769', '610433', '991975', '627353', '585983', '589463', '627381', '639370', '636949',
    '505785', '505416', '636795', '628157', '504172', '606373', '507677', '606256', '505801', '505809', '639217', '581874', '505426', '504165', '606737', '585947', '636797', '504193'];

/** Digits of any script (۰-۹, ٠-٩, full width, «math» digits) → 0-9; keycap marks and direction marks go. */
function digits_plain(string $s): string
{
    $s = preg_replace('/[\x{FE0F}\x{20E3}\x{200B}-\x{200F}\x{202A}-\x{202E}\x{2060}-\x{2069}\x{00AD}\x{0640}\x{FEFF}]/u', '', $s) ?? $s;
    return preg_replace_callback('/\p{Nd}/u', function ($m) {
        $c = mb_ord($m[0], 'UTF-8');
        if ($c < 128) return $m[0];
        if ($c >= 0x1D7CE && $c <= 0x1D7FF) return (string)(($c - 0x1D7CE) % 10);
        // every other set of decimal digits is ten in a row; find where this one starts
        $z = $c;
        while ($c - $z < 9 && preg_match('/\p{Nd}/u', mb_chr($z - 1, 'UTF-8'))) $z--;
        return (string)($c - $z);
    }, $s) ?? $s;
}

function luhn_ok(string $d): bool
{
    $sum = 0;
    for ($i = 0, $n = strlen($d); $i < $n; $i++) {
        $x = (int)$d[$n - 1 - $i];
        if ($i % 2 === 1 && ($x *= 2) > 9) $x -= 9;
        $sum += $x;
    }
    return $sum % 10 === 0;
}

/** Is this 24-digit number (without IR) a real Sheba? */
function sheba_ok(string $d): bool
{
    if (!preg_match('/^\d{24}$/', $d)) return false;
    $r = 0;
    foreach (str_split(substr($d, 2) . '1827' . substr($d, 0, 2)) as $c) $r = ($r * 10 + (int)$c) % 97;
    return $r === 1;
}

/** Card numbers and Shebas in a text (however they're spaced or written). */
function pay_numbers(string $text): array
{
    $t = digits_plain($text);
    $out = [];
    // runs of digits with at most three signs (space, dash, dot, new line…) between two of them
    if (preg_match_all('/\d(?:[^\p{L}\d]{0,3}\d){15,}/u', $t, $m, PREG_OFFSET_CAPTURE)) {
        foreach ($m[0] as [$run, $at]) {
            $d = preg_replace('/\D/', '', $run);
            $n = strlen($d);
            $ir = (bool)preg_match('/ir[^a-z0-9]{0,6}$/i', substr($t, max(0, $at - 12), min(12, $at)));
            for ($i = 0; $i + 24 <= $n; $i++) {
                $s = substr($d, $i, 24);
                // without «IR» in front: only when it really looks like one (Iranian banks' codes begin with 0)
                if (sheba_ok($s) && (($ir && $i === 0) || $s[2] === '0')) $out['IR' . $s] = true;
            }
            for ($i = 0; $i + 16 <= $n; $i++) {
                $c = substr($d, $i, 16);
                if (!luhn_ok($c)) continue;
                if (in_array(substr($c, 0, 6), IR_BINS, true) || ($n === 16 && in_array($c[0], ['4', '5', '6', '9'], true))) {
                    // the middle of a Sheba isn't a card
                    foreach (array_keys($out) as $o) if (str_starts_with($o, 'IR') && str_contains($o, $c)) continue 2;
                    $out[$c] = true;
                }
            }
        }
    }
    return array_map('strval', array_keys($out));
}

/** The shop's own card and Sheba (from its settings and its site). Null = the server can't know them. */
function shop_pay_numbers(int $owner): ?array
{
    $s = shield_item($owner, 'settings', 'main');
    if (!$s) return null;
    $own = [];
    foreach (['cardNumber', 'sheba'] as $k) {
        $d = preg_replace('/\D/', '', digits_plain((string)($s->$k ?? '')));
        if ($d !== '') $own[] = strlen($d) === 24 ? 'IR' . $d : $d;
    }
    $site = json_decode((string)(val('SELECT data FROM shops WHERE owner_id = ?', [$owner]) ?? ''), true);
    if (!empty($site['card']['number'])) $own[] = (string)$site['card']['number'];
    return $own;
}

/** A card or Sheba in these texts that isn't the shop's, or null. */
function foreign_pay_number(int $owner, array $texts): ?string
{
    $all = [];
    foreach ($texts as $t) foreach (pay_numbers((string)$t) as $n) $all[$n] = true;
    if (!$all) return null;
    $own = shop_pay_numbers($owner);
    if ($own === null) return null; // end-to-end mode: only the app can check
    if (!$own) {
        // the shop never told Inzo its card: nothing to compare with
        owner_alert($owner, 'nocard', '💳 شماره کارتت رو توی اینزو ثبت کن', 'یکی از تیم شماره کارت یا شبا فرستاد، ولی اینزو کارت فروشگاه رو نمی‌دونه که مقایسه کنه. از «فروش و سفارش‌ها › پرداخت کارت‌به‌کارت» ثبتش کن تا جلوی فرستادن کارت غریبه گرفته بشه.', 86400);
        return null;
    }
    foreach (array_keys($all) as $n) if (!in_array((string)$n, $own, true)) return (string)$n;
    return null;
}

function pay_number_tail(string $n): string
{
    return (str_starts_with($n, 'IR') ? 'شبا' : 'کارت') . ' •••• ' . substr($n, -4);
}

/** Every text inside an item. */
function shield_texts($v): array
{
    if (is_string($v)) return [$v];
    $out = [];
    if ($v instanceof stdClass || is_array($v)) foreach ((array)$v as $x) array_push($out, ...shield_texts($x));
    return $out;
}

/** A member wrote someone else's card into something that is kept (a template, the site…). */
function shield_foreign_in(int $owner, stdClass $j, array $member, string $where): bool
{
    $copy = clone $j;
    // these are kept from the shop anyway
    foreach (SHIELD_OWNER_SETTINGS as $k) unset($copy->$k);
    $n = foreign_pay_number($owner, shield_texts($copy));
    if ($n === null) return false;
    foreign_card_caught($owner, $member, $n, $where);
    return true;
}

/** For a message, a caption, an automation… of a team member: stops the request. */
function card_lock(array $shop, ...$texts): void
{
    $m = $shop['_member'] ?? null;
    if (!$m) return;
    $flat = [];
    foreach ($texts as $t) array_push($flat, ...shield_texts($t));
    $n = foreign_pay_number((int)$shop['id'], $flat);
    if ($n === null) return;
    foreign_card_caught((int)$shop['id'], $m, $n, 'message');
    fail(403, 'foreign_card', 'این شماره کارت یا شبا مال فروشگاه نیست؛ فرستاده نشد و به صاحب فروشگاه خبر داده شد');
}

function foreign_card_caught(int $owner, array $member, string $n, string $where): void
{
    $tail = pay_number_tail($n);
    team_log($owner, (int)$member['user_id'], (string)$member['name'], 'foreign_card', $tail . ' · ' . $where);
    owner_alert($owner, 'card' . $member['id'], '⛔️ شماره کارت غریبه', $member['name'] . ' خواست ' . $tail . ' رو بفرسته یا ثبت کنه که مال فروشگاه نیست. اینزو جلوش رو گرفت.', 300);
}

// ───────────── telling the owner ─────────────

/** Where the shop's money goes was changed (from the owner's own account): said at once, in case it wasn't them. */
function shield_card_changed(int $owner, string $id, string $sealed): void
{
    $key = shield_key($owner);
    $old = $key ? shield_item($owner, 'settings', $id) : null;
    $new = $old ? shield_open($key, $sealed) : null;
    if (!$new) return;
    foreach (['cardNumber' => 'کارت', 'sheba' => 'شبا'] as $k => $fa) {
        $a = preg_replace('/\D/', '', digits_plain((string)($old->$k ?? '')));
        $b = preg_replace('/\D/', '', digits_plain((string)($new->$k ?? '')));
        // (typed digit by digit: only whole numbers count)
        if ($a === $b || !in_array(strlen($b), [16, 24], true)) continue;
        $was = strlen($a) >= 16 ? ' (قبلی •••• ' . substr($a, -4) . ')' : '';
        team_log($owner, $owner, 'صاحب فروشگاه', 'card_change', $fa . ' •••• ' . substr($b, -4) . $was);
        owner_alert($owner, 'cardch' . substr($b, -6), '💳 شماره ' . $fa . ' فروشگاه عوض شد', 'شماره ' . $fa . ' جدید: •••• ' . substr($b, -4) . $was . '. اگه کار تو نبوده، همین الان از «حساب › دستگاه‌ها» بقیه رو خارج کن و به پشتیبانی خبر بده.', 60);
    }
}

/** Messages a member took away: written down, and the owner hears when it's many in a row. */
function shield_deleted(int $owner, array $member, int $n): void
{
    for ($i = 0; $i < min(20, $n); $i++) team_log($owner, (int)$member['user_id'], (string)$member['name'], 'msg_delete');
    $recent = (int)val("SELECT COUNT(*) FROM team_audit WHERE owner_id = ? AND by_user = ? AND action = 'msg_delete' AND at > ?",
        [$owner, (int)$member['user_id'], date('Y-m-d H:i:s', time() - 600)]);
    if ($recent >= 5) owner_alert($owner, 'del' . $member['id'], '🗑 چند پیام پشت هم پاک شد', $member['name'] . ' توی ۱۰ دقیقه‌ی گذشته ' . fa_digits((string)$recent) . ' پیام رو پاک کرد.', 1800);
}

/** In the INZO chat and, when linked, the owner's Telegram. The same thing at most once in $every seconds. */
function owner_alert(int $owner, string $what, string $title, string $body, int $every = 600): void
{
    // inside a database transaction nothing waits on Telegram: said right after it
    if (db()->inTransaction()) {
        $GLOBALS['OWNER_ALERTS'][] = [$owner, $what, $title, $body, $every];
        return;
    }
    try {
        $won = q('INSERT IGNORE INTO rate_hits (k, slot, n, at) VALUES (?, ?, 1, ?)', ['alert|' . $owner . '|' . $what, intdiv(time(), max(60, $every)), now()])->rowCount() > 0;
        if (!$won) return;
        q('INSERT INTO messages (title, body, link, audience, user_id, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, NULL, ?, ?, ?, ?, 1, ?, ?)',
            [$title, mb_substr($body, 0, 900), 'user', $owner, now(), date('Y-m-d H:i:s', time() + 30 * 86400), 'امنیت', now()]);
        tg_send_user($owner, $title . "\n" . $body);
    } catch (Throwable $e) {
        error_log('inzo alert: ' . $e->getMessage());
    }
}

function owner_alerts_send(): void
{
    $l = $GLOBALS['OWNER_ALERTS'] ?? [];
    $GLOBALS['OWNER_ALERTS'] = [];
    foreach ($l as $a) owner_alert(...$a);
}

// ───────────── counting tries (one database step, so a burst can't slip through) ─────────────

/** Has this counter passed its limit? (doesn't count this one) */
function rate_over(string $what, int $max, int $seconds): bool
{
    return (int)(val('SELECT n FROM rate_hits WHERE k = ? AND slot = ?', [substr($what, 0, 80) . '|' . $seconds, intdiv(time(), $seconds)]) ?? 0) >= $max;
}

/** Adds one to this counter and says whether it's still within the limit. */
function rate_ok(string $what, int $max, int $seconds): bool
{
    $slot = intdiv(time(), $seconds);
    $k = substr($what, 0, 80) . '|' . $seconds;
    q('INSERT INTO rate_hits (k, slot, n, at) VALUES (?, ?, 1, ?) ON DUPLICATE KEY UPDATE n = n + 1', [$k, $slot, now()]);
    $n = (int)val('SELECT n FROM rate_hits WHERE k = ? AND slot = ?', [$k, $slot]);
    if (random_int(1, 200) === 1) q('DELETE FROM rate_hits WHERE at < ?', [date('Y-m-d H:i:s', time() - 2 * 86400)]);
    return $n <= $max;
}
