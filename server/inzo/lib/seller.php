<?php
declare(strict_types=1);

/*
 * T7 (17-12): the smart seller on Instagram around the clock.
 *
 * On the phone, the smart seller (lib/ai/sales_agent.dart) answers while Inzo runs. When the
 * phone is away (Inzo closed, phone off — no request from it for 3 minutes) Instagram DMs are
 * answered here instead, with the same rules, from the «seller pack» the phone uploads: the
 * shop's name, facts, couriers and products with what's in stock (no costs, no customers).
 *
 * 0.85: it takes the sale all the way to the receipt (lib/seller_sale.php). What it does NOT do is
 * confirm money: the shop does. (Shops that chose «only answer» get the old way:  When a customer says what they want, it sends the summary with the real prices from
 * the pack and says the shop will confirm; the phone gets that draft (event «seller») and when
 * Inzo is back it asks the customer for «تأیید» as usual. Complaints etc. → handed to the shop.
 *
 *   POST   /seller/pack   {pack}   the phone's current pack (smart seller on + «وقتی اینزو بسته‌ست»)
 *   DELETE /seller/pack           off
 */

require_once __DIR__ . '/seller_brain.php';
require_once __DIR__ . '/seller_sale.php';
require_once __DIR__ . '/seller_see.php';

const SELLER_AWAY_SECS = 180;
const SELLER_LIVE_SECS = 75;
const SELLER_MAX_PRODUCTS = 500;

function seller_routes(string $method, string $path): void
{
    sale_routes($method, $path);
    see_routes($method, $path);
    // C25 (19-12): the phone says «I'm answering now» while Inzo is really in front (every ~45 s),
    // and «away» when it goes to the background. The server answers when there's no such word.
    if ($path === '/seller/live' && $method === 'POST') {
        $u = need_user();
        $on = !empty(body()['on']);
        q('UPDATE seller_packs SET live_at = ? WHERE user_id = ?', [$on ? now() : null, $u['id']]);
        out(200, ['ok' => true]);
    }
    // C27: who answers this chat — 'me' (the shop took over), 'ai' (handed to the smart seller)
    if ($path === '/seller/owner' && $method === 'POST') {
        $u = need_user();
        $b = body();
        $conv = mb_substr(trim((string)($b['conv'] ?? '')), 0, 120);
        $owner = in_array($b['owner'] ?? '', ['me', 'ai'], true) ? (string)$b['owner'] : null;
        if ($conv === '') fail(400, 'bad_request', 'درخواست ناقصه');
        q('INSERT INTO seller_chats (user_id, conv, customer, hist, at, owner) VALUES (?, ?, "", "[]", ?, ?)
           ON DUPLICATE KEY UPDATE owner = VALUES(owner), handed = IF(VALUES(owner) = "ai", 0, handed), seller_at = IF(VALUES(owner) = "ai", NULL, seller_at)',
            [$u['id'], $conv, now(), $owner]);
        out(200, ['ok' => true]);
    }
    // 23-12: the app's own seller says this on Instagram now: its echo isn't the shop answering
    if ($path === '/seller/said' && $method === 'POST') {
        $u = need_user();
        $b = body();
        $conv = mb_substr(trim((string)($b['conv'] ?? '')), 0, 120);
        $text = trim((string)($b['text'] ?? ''));
        if ($conv === '' || $text === '') fail(400, 'bad_request', 'درخواست ناقصه');
        if (val('SELECT 1 FROM seller_packs WHERE user_id = ?', [$u['id']])) seller_note_said((int)$u['id'], $conv, $text);
        out(200, ['ok' => true]);
    }
    // L3 / L11 (24-12): what the app remembers of this customer and how their last order is doing, sealed
    if ($path === '/seller/memory' && $method === 'POST') {
        $u = need_user();
        $b = body();
        $conv = mb_substr(trim((string)($b['conv'] ?? '')), 0, 120);
        if ($conv === '') fail(400, 'bad_request', 'درخواست ناقصه');
        if (val('SELECT 1 FROM seller_packs WHERE user_id = ?', [$u['id']])) seller_mem_put((int)$u['id'], $conv, memory_clean($b['mem'] ?? null) + array_filter(['bought' => mb_substr(trim((string)($b['bought'] ?? '')), 0, 200), 'order' => mb_substr(trim((string)($b['order'] ?? '')), 0, 300)]));
        out(200, ['ok' => true]);
    }
    // L6: the shop answered a question the seller had (the app sends it): the chat is the seller's again
    if ($path === '/seller/answer' && $method === 'POST') {
        $u = need_user();
        if (function_exists('team_need')) team_need($u, 'reply');
        $b = body();
        $conv = mb_substr(trim((string)($b['conv'] ?? '')), 0, 120);
        if ($conv === '') fail(400, 'bad_request', 'درخواست ناقصه');
        q('UPDATE seller_chats SET handed = 0, owner = IF(owner = "me", owner, NULL) WHERE user_id = ? AND conv = ?', [$u['id'], $conv]);
        out(200, ['ok' => true]);
    }
    // C43 (22-12): how long the phone's own answer took (for the panel's «سرعت فروشنده»)
    if ($path === '/seller/timing' && $method === 'POST') {
        $u = need_user();
        $b = body();
        $ms = fn($k) => max(0, min(3600000, (int)($b[$k] ?? 0)));
        seller_log((int)$u['id'], 'phone', $ms('wait'), $ms('ai'), $ms('total'), !empty($b['sent']), mb_substr((string)($b['why'] ?? ''), 0, 40));
        out(200, ['ok' => true]);
    }
    if ($path !== '/seller/pack') return;
    $u = need_user();
    if (function_exists('team_need')) team_need($u, 'settings');
    if ($method === 'DELETE') {
        q('DELETE FROM seller_packs WHERE user_id = ?', [$u['id']]);
        out(200, ['ok' => true]);
    }
    if ($method !== 'POST') fail(405, 'method', 'روش درخواست درست نیست');
    $p = body()['pack'] ?? null;
    if (!is_array($p)) fail(400, 'bad_request', 'درخواست ناقصه');
    $s = fn($v, int $n) => mb_substr(trim((string)$v), 0, $n);
    $i = fn($v) => max(0, min(2000000000, (int)$v));
    $products = [];
    foreach (array_slice((array)($p['products'] ?? []), 0, SELLER_MAX_PRODUCTS) as $x) {
        if (!is_array($x) || $s($x['name'] ?? '', 120) === '') continue;
        $imgs = array_values(array_filter(array_map('strval', array_slice((array)($x['imgs'] ?? []), 0, 3)), fn($v) => (bool)preg_match('/^[a-f0-9]{64}$/', $v)));
        $products[] = ['p' => $s($x['p'] ?? '', 6), 'id' => $s($x['id'] ?? '', 40), 'name' => $s($x['name'], 120), 'price' => $i($x['price'] ?? 0),
            'was' => $i($x['was'] ?? 0), 'cat' => $s($x['cat'] ?? '', 60), 'desc' => $s($x['desc'] ?? '', 1200), 'imgs' => $imgs, 'pickup' => !empty($x['pickup']),
            'v' => array_map(fn($v) => ['c' => $s($v['c'] ?? '', 30), 's' => $s($v['s'] ?? '', 20), 'n' => $i($v['n'] ?? 0)], array_slice((array)($x['v'] ?? []), 0, 60))];
    }
    $clean = [
        'store' => $s($p['store'] ?? '', 60), 'facts' => $s($p['facts'] ?? '', 1500), 'maxOff' => max(0, min(15, (int)($p['maxOff'] ?? 0))),
        'ships' => array_map(fn($x) => ['id' => $s($x['id'] ?? '', 20), 'price' => $i($x['price'] ?? 0), 'time' => $s($x['time'] ?? '', 40)], array_slice((array)($p['ships'] ?? []), 0, 8)),
        'freeOver' => $i($p['freeOver'] ?? 0),
        // C26: say «this is automatic» only when the shop wants it (off by default)
        'tell' => !empty($p['tell']),
        // 24-12: how it talks (L7), what the shop answered once (L6), whether pictures and voices go to the AI (L4, L5: only with the shop's yes)
        'tone' => ($p['tone'] ?? '') === 'formal' ? 'formal' : 'warm', 'style' => $s($p['style'] ?? '', 400), 'see' => !empty($p['see']), 'pair' => !empty($p['pair']),
        'answers' => array_values(array_filter(array_map(fn($x) => is_array($x) ? ['q' => $s($x['q'] ?? '', 160), 'a' => $s($x['a'] ?? '', 400), 'pid' => $s($x['pid'] ?? '', 40)] : ['a' => ''], array_slice((array)($p['answers'] ?? []), 0, 200)), fn($x) => $x['a'] !== '')),
        // S10 (21-12): when the seller answers — 'dm' only chats started by smart DM, 'buy' only
        // buying questions (default), 'all' every DM
        'mode' => in_array($p['mode'] ?? 'buy', ['dm', 'buy', 'all'], true) ? $p['mode'] : 'buy',
        'products' => $products,
        // 0.85: how far it goes ('answer' / 'sell'), in-person products, hold time, news for the shop
        'level' => ($p['level'] ?? 'answer') === 'sell' ? 'sell' : 'answer',
        'inPerson' => ($p['inPerson'] ?? '') === 'cod' ? 'cod' : 'deposit', 'depositPct' => max(5, min(95, (int)($p['depositPct'] ?? 30))),
        'hold' => max(6, min(168, (int)($p['hold'] ?? 48))), 'back' => in_array((int)($p['back'] ?? 30), [30, 120, 0], true) ? (int)($p['back'] ?? 30) : 30,
        'nudge' => !empty($p['nudge']), 'bot' => !empty($p['bot']), 'team' => !empty($p['team']),
        // D5 (24-12): «تا شب خاموش»: it comes back by itself, also while the app is closed
        'offUntil' => max(0, min(time() + 7 * 86400, (int)($p['offUntil'] ?? 0))),
        'news' => array_values(array_intersect(['placed', 'receipt', 'handoff', 'gaveup', 'done'], array_map('strval', (array)($p['news'] ?? [])))),
    ];
    // the card number is sealed on its own (never readable in the table)
    $card = preg_replace('/\D/', '', strtr($s($p['card'] ?? '', 40), ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']));
    if (strlen($card) === 16) {
        if (!function_exists('encrypt_secret')) require_once __DIR__ . '/crypto.php';
        $clean['card'] = encrypt_secret(json_encode(['n' => $card, 'h' => $s($p['holder'] ?? '', 60)], JSON_UNESCAPED_UNICODE));
    }
    q('INSERT INTO seller_packs (user_id, data, updated_at) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE data = VALUES(data), updated_at = VALUES(updated_at)',
        [$u['id'], json_encode($clean, JSON_UNESCAPED_UNICODE), now()]);
    out(200, ['ok' => true]);
}

/** C43: one line per answer (or why there was none), kept two weeks. */
function seller_log(int $userId, string $src, int $wait, int $ai, int $total, bool $sent, string $why): void
{
    try {
        q('INSERT INTO seller_log (user_id, src, wait_ms, ai_ms, total_ms, sent, why, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)', [$userId, $src, $wait, $ai, $total, $sent ? 1 : 0, $why, now()]);
        if (mt_rand(1, 200) === 1) q('DELETE FROM seller_log WHERE at < ?', [date('Y-m-d H:i:s', time() - 14 * 86400)]);
    } catch (Throwable $e) {
    }
}

/** What our own seller (here or in the app) said, marked as such: the echo of it isn't the shop. */
function seller_note_said(int $userId, string $conv, string $text): void
{
    $h = seller_hist_open(val('SELECT hist FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]));
    $h[] = ['w' => 's', 't' => seller_line($text), 'at' => time(), 'b' => 1];
    q('INSERT INTO seller_chats (user_id, conv, customer, hist, at, last_bot) VALUES (?, ?, "", ?, ?, ?)
       ON DUPLICATE KEY UPDATE hist = VALUES(hist), last_bot = VALUES(last_bot)',
        [$userId, $conv, seller_hist_seal(array_slice($h, -14)), now(), sha1(seller_line($text))]);
}

/** The short history of a chat holds phones, addresses and our card number: sealed in the table (0.85). */
function seller_hist_seal(array $h): string
{
    if (!function_exists('encrypt_secret')) require_once __DIR__ . '/crypto.php';
    return encrypt_secret(json_encode($h, JSON_UNESCAPED_UNICODE));
}

function seller_hist_open($v): array
{
    $v = (string)$v;
    if ($v === '') return [];
    if ($v[0] !== '[') { // (older rows are plain)
        if (!function_exists('decrypt_secret')) require_once __DIR__ . '/crypto.php';
        $v = (string)decrypt_secret($v);
    }
    return json_decode($v, true) ?: [];
}

/** What's remembered of a customer (size, colour, what they bought, how their order is doing): sealed. */
function seller_mem(int $userId, string $conv): array
{
    $v = (string)val('SELECT mem FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    if ($v === '') return [];
    if (!function_exists('decrypt_secret')) require_once __DIR__ . '/crypto.php';
    return json_decode((string)decrypt_secret($v), true) ?: [];
}

function seller_mem_put(int $userId, string $conv, array $m): void
{
    if (!function_exists('encrypt_secret')) require_once __DIR__ . '/crypto.php';
    $v = $m ? encrypt_secret(json_encode($m, JSON_UNESCAPED_UNICODE)) : null;
    q('INSERT INTO seller_chats (user_id, conv, customer, hist, at, mem) VALUES (?, ?, "", "[]", ?, ?) ON DUPLICATE KEY UPDATE mem = VALUES(mem)', [$userId, $conv, now(), $v]);
}

function seller_line(string $t): string
{
    return mb_substr((string)preg_replace('/\s+/u', ' ', trim($t)), 0, 400);
}

/** Was this one of our own seller's last lines? (Two answers in a row come back in any order.) */
function seller_is_own(array $hist, string $text): bool
{
    $t = seller_line($text);
    foreach (array_slice($hist, -6) as $x) if (($x['w'] ?? '') === 's' && !empty($x['b']) && ($x['t'] ?? '') === $t) return true;
    return false;
}

/** A DM as the seller reads it: its words, or what came instead of words. */
function seller_dm_text(array $data): string
{
    $t = trim((string)($data['text'] ?? ''));
    $a = (array)($data['att'][0] ?? []);
    if (!$a) return $t;
    // a shared post / reel isn't a picture they took (never a receipt)
    if (in_array((string)($a['kind'] ?? ''), ['share', 'ig_reel', 'reel', 'ig_post', 'post', 'story_mention', 'template'], true)) {
        // L4: whose post it is about, when Instagram gives its words (the shop's own post = that product)
        $w = trim((string)preg_replace('/\s+/u', ' ', (string)($a['title'] ?? '')));
        return $t !== '' && $w !== '' ? '[پست: ' . mb_substr($w, 0, 90) . '] ' . $t : $t;
    }
    $k = ['image' => '[عکس]', 'file' => '[فایل]', 'audio' => '[ویس]', 'video' => '[ویدیو]'][(string)($a['type'] ?? '')] ?? '';
    return trim($k . ' ' . $t);
}

/** Runs [seller_on_dm] once the webhook's answer has gone (a shutdown function: every exit path is covered). */
/** C43: a second look at this chat in ~20 s (queue row is_out = 2). */
function seller_recheck(array $acc, string $conv, string $customer, string $text): void
{
    q('DELETE FROM seller_queue WHERE conv = ? AND is_out = 2', [$conv]);
    q('INSERT INTO seller_queue (user_id, acc_id, conv, customer, is_out, text, at) VALUES (?, ?, ?, ?, 2, ?, ?)',
        [(int)$acc['user_id'], (int)$acc['id'], $conv, $customer, mb_substr($text, 0, 2000), date('Y-m-d H:i:s', time() + 18)]);
}

function seller_later(array $acc, string $conv, string $customer, bool $out, string $text): void
{
    if ($conv === '' || !val('SELECT 1 FROM seller_packs WHERE user_id = ?', [(int)$acc['user_id']])) return;
    if (!$out && !empty($GLOBALS['seller_skip'])) return;
    // W1 (19-12): with seller-cron.php running every minute, the DM waits in a queue (no PHP
    // worker held for seconds); without it, the old way (after the webhook's answer)
    if (strtotime(flag('seller_cron_at', '2000-01-01')) > time() - 180) {
        q('INSERT INTO seller_queue (user_id, acc_id, conv, customer, is_out, text, at) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [(int)$acc['user_id'], (int)$acc['id'], $conv, $customer, $out ? 1 : 0, mb_substr($text, 0, 2000), now()]);
        return;
    }
    register_shutdown_function(function () use ($acc, $conv, $customer, $out, $text) {
        if (function_exists('fastcgi_finish_request')) @fastcgi_finish_request();
        ignore_user_abort(true);
        @set_time_limit(90);
        try {
            seller_on_dm($acc, $conv, $customer, $out, $text);
        } catch (Throwable $e) {
            error_log('inzo seller: ' . $e->getMessage());
        }
    });
}

/**
 * Is the phone away? C25 (19-12): only the phone that runs the smart seller with Inzo really in
 * front says «I'm answering» (POST /seller/live, every ~45 s). Any other request (a suspended
 * iPhone waking for a widget, another device signed in) no longer counts.
 */
function seller_phone_away(int $userId): bool
{
    $last = val('SELECT live_at FROM seller_packs WHERE user_id = ?', [$userId]);
    return !$last || strtotime((string)$last) < time() - SELLER_LIVE_SECS;
}

/** C25: why the server stayed out of a DM (or answered) — shown in the admin panel. */
function seller_why(int $userId, string $conv, string $why): void
{
    $GLOBALS['seller_last_why'] = $why;
    try {
        q('UPDATE seller_chats SET why = ? WHERE user_id = ? AND conv = ?', [mb_substr($why, 0, 40), $userId, $conv]);
    } catch (Throwable $e) {
    }
}

/**
 * Called from the Instagram webhooks for every DM (in and out). Keeps a short history per chat
 * (only while the seller pack exists) and answers a customer's text when the phone is away.
 * Runs after the webhook was answered.
 */
function seller_on_dm(array $acc, string $conv, string $customer, bool $out, string $text, bool $queued = false, bool $answer = true, bool $recheck = false): void
{
    $userId = (int)$acc['user_id'];
    if ($conv === '' || !val('SELECT 1 FROM seller_packs WHERE user_id = ?', [$userId])) return;
    $st = row('SELECT * FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    $hist = $st ? seller_hist_open($st['hist']) : [];
    // C43 (21-12): a second look ~20 s after the phone said it would answer: if still nobody
    // answered this customer (last word is theirs), the server answers now
    if ($recheck) {
        if (!$st || ($hist[count($hist) - 1]['w'] ?? '') !== 'c' || ($st['owner'] ?? null) === 'me' || !empty($st['handed'])) return;
        seller_why($userId, $conv, 'phone silent 20 s → server');
        try {
            seller_answer($acc, $conv, $customer, $hist);
        } catch (Throwable $e) {
            error_log('inzo seller: ' . $e->getMessage());
        }
        return;
    }
    // our own answer coming back as an echo: already in the history
    if ($out && $st && (($st['last_bot'] !== null && sha1(seller_line($text)) === (string)$st['last_bot']) || seller_is_own($hist, $text))) return;
    $hist[] = ['w' => $out ? 's' : 'c', 't' => mb_substr(preg_replace('/\s+/u', ' ', $text), 0, 400), 'at' => (int)($GLOBALS['seller_got'] ?? time())];
    $hist = array_slice($hist, -14);
    q('INSERT INTO seller_chats (user_id, conv, customer, hist, seller_at, at, from_dm) VALUES (?, ?, ?, ?, ?, ?, ?)
       ON DUPLICATE KEY UPDATE customer = IF(VALUES(customer) = "", customer, VALUES(customer)), hist = VALUES(hist), seller_at = COALESCE(VALUES(seller_at), seller_at), at = VALUES(at)',
        [$userId, $conv, $customer, seller_hist_seal($hist), $out ? now() : null, now(), $out ? 1 : 0]);
    // the shop wrote itself: a chat handed to it is open to the seller again later
    // (S33: and one it had given to the seller follows the usual half hour from here)
    if ($out) q('UPDATE seller_chats SET handed = 0, owner = IF(owner = "ai", NULL, owner) WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    if ($out || trim($text) === '' || !$answer) return;
    $owner = $st['owner'] ?? null;
    // C27: the shop took this chat over in Inzo → stay out until it hands it back
    if ($owner === 'me') {
        seller_why($userId, $conv, 'shop took over');
        return;
    }
    // the shop answered this chat itself in the last 30 minutes (not handed back): stay out of it
    // (S33: the shop chooses how long: 30 minutes, 2 hours, or 0 = only when told)
    $back = (int)((json_decode((string)val('SELECT data FROM seller_packs WHERE user_id = ?', [$userId]), true) ?: [])['back'] ?? 30);
    if ($owner !== 'ai' && $st && $st['seller_at'] && ($back === 0 || strtotime((string)$st['seller_at']) > time() - $back * 60)) {
        seller_why($userId, $conv, 'shop wrote < 30 min');
        return;
    }
    if ($st && !empty($st['handed'])) {
        seller_why($userId, $conv, 'handed to shop');
        return;
    }
    if (!seller_phone_away($userId)) {
        // C43: never dropped — the phone may have been put away a moment later (iOS stops
        // Inzo before it can say so); look again in ~20 s
        seller_why($userId, $conv, 'phone answering (re-check in 20 s)');
        seller_recheck($acc, $conv, $customer, $text);
        return;
    }
    // a few seconds for the rest of what they're typing; then only the newest message is answered
    // (from the queue the wait already happened)
    if (!$queued) sleep(6);
    $now = row('SELECT hist, seller_at FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    $h2 = seller_hist_open($now['hist'] ?? null);
    $lastC = null;
    foreach ($h2 as $x) if (($x['w'] ?? '') === 'c') $lastC = $x;
    if (!$lastC || $lastC['t'] !== $hist[count($hist) - 1]['t'] || ($h2[count($h2) - 1]['w'] ?? '') !== 'c') return;
    if (!seller_phone_away($userId)) {
        seller_why($userId, $conv, 'phone answering (re-check in 20 s)');
        seller_recheck($acc, $conv, $customer, $text);
        return;
    }
    try {
        seller_answer($acc, $conv, $customer, $h2);
    } catch (Throwable $e) {
        error_log('inzo seller: ' . $e->getMessage());
    }
}

/**
 * S10 (21-12): why not to spend AI on this message (null = answer). Free checks only:
 * the shop's mode, buying words / product names, emoji-only or empty messages, a chat that
 * reads like a friend (long history, the shop wrote a lot, never about buying), a daily cap.
 */
function seller_not_worth(array $pack, array $hist, int $userId, ?int $fromDm = null): ?string
{
    $last = trim((string)($hist[count($hist) - 1]['t'] ?? ''));
    if (preg_match('/^\[(عکس|ویدیو|فایل)\]$/u', $last)) return 'a picture alone';
    if (!preg_match('/[\p{L}\p{N}]/u', $last)) return 'no words (emoji / sticker / shared post)';
    $mode = (string)($pack['mode'] ?? 'buy');
    // AU10: who wrote first is kept with the chat (the history only holds the last 14)
    $firstOut = $fromDm !== null ? $fromDm === 1 : ($hist[0]['w'] ?? '') === 's';
    if ($mode === 'dm' && !$firstOut) return 'mode: only after smart DM';
    if ($mode === 'buy' && !$firstOut) {
        $buy = seller_re('buy');
        $hit = (bool)preg_match($buy, $last);
        if (!$hit) foreach ((array)($pack['products'] ?? []) as $x) {
            $n = trim((string)($x['name'] ?? ''));
            if ($n !== '' && mb_strlen($n) >= 3 && mb_stripos($last, mb_substr($n, 0, 12)) !== false) { $hit = true; break; }
        }
        // in a chat already about buying, follow-ups («باشه»، «آدرسم اینه») count too
        if (!$hit) foreach (array_slice($hist, 0, -1) as $h) if (preg_match($buy, (string)($h['t'] ?? ''))) { $hit = true; break; }
        if (!$hit) return 'mode: not a buying question';
    }
    $shop = count(array_filter($hist, fn($h) => ($h['w'] ?? '') === 's'));
    if ($shop >= 10 && !$firstOut && !preg_match('/(قیمت|موجود|سایز|سفارش|خرید|price|order)/iu', implode(' ', array_column($hist, 't')))) return 'looks personal';
    if ((int)flag('seller_n_' . $userId . '_' . date('Ymd'), '0') >= 300) return 'daily cap';
    return null;
}

/** AU10: counted once the AI really answered. */
function seller_count(int $userId): void
{
    $k = 'seller_n_' . $userId . '_' . date('Ymd');
    set_flag($k, (string)((int)flag($k, '0') + 1));
}

/** The customer may chat with the AI: business account, Inzo subscription, AI left this month. */
function seller_may(int $userId): ?array
{
    $u = row('SELECT * FROM users WHERE id = ?', [$userId]);
    if (!$u || $u['deleted_at'] !== null || !empty($u['suspended']) || ($u['mode'] ?? 'business') !== 'business') return null;
    if (!sub_active($u)) return null;
    $u = roll_ai_month($u);
    $have = max(0, plan_ai_month(personal_free($u) ? 'personal' : (string)$u['plan_id']) - (int)$u['ai_used']) + (int)$u['ai_extra'];
    if ($have <= 0) return null;
    $cap = ai_user_cap($u);
    if ($cap > 0 && ai_user_month_cost($userId) >= $cap) return null;
    return $u;
}

/** S23 (23-12): they want a person — not «سلام ادمین جان، قیمتش؟». Same rule as the app (SalesAgent.wantsPerson). */
function seller_wants_person(string $said): bool
{
    $t = trim((string)preg_replace('/\s+/u', ' ', preg_replace('/[!?.،,؛;:…]+/u', ' ', mb_strtolower(strtr($said, ['ي' => 'ی', 'ك' => 'ک'])))));
    $who = '(?:اپراتور|ادمین|آدم(?: واقعی)?|انسان|پشتیبان(?:ی)?|مدیر(?: فروشگاه)?|خود فروشنده|یه نفر|operator|human|real person|admin)';
    return (bool)preg_match('/^(?:لطفا |لطفاً )?(?:اپراتور|پشتیبانی|پشتیبان|آدم واقعی|operator|human)(?: لطفا| لطفاً| please)?$/u', $t)
        || (bool)preg_match('/(?:با|به) (?:یه |یک )?' . $who . '.{0,25}(?:حرف|صحبت|وصل|بزنم|کنم|بدید|بدین|سپر)/u', $t)
        || (bool)preg_match('/(?:talk|speak|chat) (?:to|with) (?:an? |the )?(?:operator|human|real person|person|admin|owner)/u', $t)
        || (bool)preg_match('/(?:رباتی|ربات هستی|بات هستی).{0,20}(?:آدم|انسان|ادمین)/u', $t);
}

/** A word that says a password or a code is near («قرمز» isn't «رمز»). The app has the same (lib/ai/private_words.dart). */
const SECRET_WORD = '/(?<!\p{L})(?:رمز(?!\s?ارز)|پس\s?وو?رد|گذر\s?واژه|کلمه\s?(?:ی\s)?عبور|کد\s*(?:ورود|تای[یی]د|تأیید|تائید|فعال\s?سازی|یک\s?بار|یکبار|پیامک|دو\s?مرحله)|سی\s?وی\s?وی)|\b(?:password|passwd|passcode|pass|pwd|otp|pin|cvv2?|2fa)\b|\b(?:verification|login|security|confirmation)\s+code\b/iu';
const SECRET_KNOWN = '/^(?:apple|appleid|icloud|google|gmail|yahoo|instagram|telegram|whatsapp|facebook|twitter|email|mail|user|username|password|passwd|passcode|pass|code|login|account|wifi|wi-fi|iphone|android|windows|verification|security|confirmation|admin|inzo)[:=،,.]?$/iu';

/** A word that looks like a password by itself: small and capital letters with digits, or with a sign. */
function secret_looks(string $w): bool
{
    return (bool)preg_match('/^[\x21-\x7E]{8,40}$/', $w) && !str_contains($w, '/') && !preg_match('/^[@#]/', $w)
        && preg_match('/\d/', $w) && preg_match('/[A-Za-z]/', $w)
        && ((preg_match('/[a-z]/', $w) && preg_match('/[A-Z]/', $w) && !preg_match('/^[A-Za-z]{3,}\d{1,3}[A-Za-z]*$/', $w)) || preg_match('/[!@#$%^&*]/', $w));
}

/** v74 (26-12): IBANs, e-mails, passwords, login codes and long numbers hidden. $after: a message just before spoke of a password. */
function secrets_hide(string $s, bool $after = false): string
{
    $s = (string)preg_replace('/IR\s?[0-9۰-۹]{2}[0-9۰-۹\s]{20,}/iu', '[شبا]', $s);
    $s = (string)preg_replace('/[A-Za-z0-9_.+-]+@[A-Za-z0-9_-]+\.[A-Za-z0-9_.]*[A-Za-z0-9]/u', '[ایمیل]', $s);
    $near = $after && count(preg_split('/\s+/u', trim($s)) ?: []) <= 3;
    $lines = [];
    foreach (explode("\n", $s) as $l) {
        $here = (bool)preg_match(SECRET_WORD, $l);
        $secret = $here || $near;
        $near = $here || ($near && trim($l) === '');
        $fa = (bool)preg_match('/[\x{0600}-\x{06FF}]/u', $l);
        if ($secret) $l = (string)preg_replace('/\b((?:password|passcode|pass|pwd|pin|otp|code)\b\s*(?:is|:|=)\s*)(?!\S*\[)\S+/iu', '$1[رمز]', $l);
        $lines[] = (string)preg_replace_callback('/\S+/u', function ($m) use ($secret, $here, $fa) {
            $w = $m[0];
            if (strpbrk($w, '[]') !== false) return $w;
            $core = (string)preg_replace('/^[«"“(:=]+|[»"”)،,.؛;:!؟?]+$/u', '', $w);
            if ($core === '') return $w;
            $hide = $secret ? preg_match('/[0-9۰-۹٠-٩]/u', $core) || (preg_match('/[A-Za-z]/', $core) && mb_strlen($core) >= 4 && ($fa || !$here) && !preg_match(SECRET_KNOWN, $core)) : secret_looks($core);
            if (!$hide) return $w;
            $p = strpos($w, $core);
            return substr($w, 0, $p) . '[رمز]' . substr($w, $p + strlen($core));
        }, $l);
    }
    return (string)preg_replace_callback('/[0-9۰-۹٠-٩][0-9۰-۹٠-٩\s\-]{6,}[0-9۰-۹٠-٩]/u', fn($m) => mb_strlen((string)preg_replace('/[\s\-]/u', '', $m[0])) >= 10 ? '[شماره]' : $m[0], implode("\n", $lines));
}

/** The model saying it won't («به عنوان هوش مصنوعی نمی‌تونم…»), not an answer for a customer. */
function ai_refused(string $t): bool
{
    $t = str_replace("\n", ' ', $t);
    return (bool)preg_match('/(?:به\s?عنوان|من)\s+(?:یک|یه)?\s*(?:هوش مصنوعی|مدل زبانی|مدل هوش)|\bas an ai\b|\blanguage model\b|\bi[’\']?m (?:just )?an ai\b/iu', $t)
        || (preg_match('/نمی[\s\x{200c}]?(?:تونم|توانم|تونیم|توانیم)|قادر (?:به .{0,30})?نیستم|مجاز نیستم|معذورم|امکان.{0,25}(?:وجود ندار|نیست)|انجام(?:ش)? نمی[\s\x{200c}]?(?:دم|دهم)/iu', $t)
            && preg_match('/درخواست|بازنویسی|این متن|محتوا|حساس|محرمانه|اطلاعات شخصی|(?:اپل|apple).{0,3}(?:آیدی|ایدی|id)|رمز|پسورد|کمک(?:ت|تون|تان)? (?:کنم|کنیم)|دستورالعمل|سیاست/iu', $t))
        || preg_match('/\b(?:can[’\']?t|cannot|unable to|won[’\']?t|not able to)\b.{0,70}\b(?:request|assist|help (?:you )?with|rewrite|sensitive|credentials?|passwords?|personal information|content)\b/iu', $t);
}

/** The customer's words with phone, card, IBAN, e-mail and address hidden before any AI sees them (as the app does). */
function seller_mask(string $s, bool $after = false): string
{
    $s = secrets_hide($s, $after);
    $s = (string)preg_replace('/(آدرس|نشانی|address)\s*[:：]?[^\n]{0,220}/iu', '$1: [آدرس]', $s);
    if (preg_match_all('/(خیابان|خیابون|کوچه|پلاک|بلوار|میدان|میدون|واحد|طبقه|شهرک|بن\s?بست|کد\s?پستی)/u', $s, $m) && count(array_unique($m[1])) >= 2) return '[آدرس]';
    return $s;
}

function seller_answer(array $acc, string $conv, string $customer, array $hist): void
{
    $t0 = microtime(true);
    $got = (int)($hist[count($hist) - 1]['at'] ?? time());
    $GLOBALS['seller_ai_ms'] = 0;
    $GLOBALS['seller_sent'] = false;
    $GLOBALS['seller_last_why'] = '';
    try {
        seller_answer_do($acc, $conv, $customer, $hist);
    } finally {
        seller_log((int)$acc['user_id'], 'server', (int)max(0, ($t0 - $got) * 1000), (int)$GLOBALS['seller_ai_ms'], (int)max(0, (microtime(true) - $got) * 1000), (bool)$GLOBALS['seller_sent'], (string)$GLOBALS['seller_last_why']);
    }
}

function seller_answer_do(array $acc, string $conv, string $customer, array $hist): void
{
    $userId = (int)$acc['user_id'];
    $pack = json_decode((string)val('SELECT data FROM seller_packs WHERE user_id = ?', [$userId]), true);
    if (!is_array($pack)) return;
    // the shop turned it off for a while
    if ((int)($pack['offUntil'] ?? 0) > time()) {
        seller_why($userId, $conv, 'off for a while');
        return;
    }
    $last = trim((string)$hist[count($hist) - 1]['t']);
    // «I want a person»: hand over at once, no AI
    if (seller_wants_person($last)) {
        seller_send($acc, $conv, $customer, 'حتماً 🌸 گفتگو رو به همکارمون می‌سپارم، به‌زودی جواب می‌ده.', $pack);
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'person']);
        q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
        return;
    }
    // 0.85: a sale is on: the address, «تأیید», «واریز کردم» and the receipt need no AI
    $sale = ($pack['level'] ?? '') === 'sell' ? sale_get($userId, $conv) : null;
    // everything they wrote since our last word: the phone in one message, the address in the next
    $said = [];
    foreach (array_reverse($hist) as $x) {
        if (($x['w'] ?? '') !== 'c') break;
        array_unshift($said, trim((string)$x['t']));
    }
    if ($sale && sale_step($acc, $conv, $customer, $pack, implode("\n", $said))) return;
    // L4 / L5 (24-12): a voice becomes words, a picture becomes «which product is it»
    if (!empty($pack['see'])) $hist = seller_see($acc, $conv, $customer, $pack, $hist);
    $last = trim((string)$hist[count($hist) - 1]['t']);
    $mem = seller_mem($userId, $conv);
    // L11: «سفارشم کجاست؟» — from the order itself, no AI
    if (($mem['order'] ?? '') !== '' && preg_match(seller_re('where'), guard_plain($last))) {
        seller_send($acc, $conv, $customer, fa_digits((string)$mem['order']) . "\n\nسؤال دیگه‌ای هم بود در خدمتم 🌸", $pack);
        seller_why($userId, $conv, 'order status');
        return;
    }
    // S10: no AI when it isn't worth it (free check first)
    $dm = val('SELECT from_dm FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    $skip = seller_not_worth($pack, $hist, $userId, $dm === null || $dm === false ? null : (int)$dm);
    if ($skip !== null && !$sale) {
        seller_why($userId, $conv, $skip);
        return;
    }
    if (!function_exists('assistant_model')) {
        require_once __DIR__ . '/crypto.php';
        require_once __DIR__ . '/ai.php';
        require_once __DIR__ . '/assistant.php';
    }
    if (!seller_may($userId)) {
        // S29: no AI left (or no plan): the shop hears about it, the customer isn't just left
        seller_why($userId, $conv, 'no AI left / no plan');
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'quota']);
        return;
    }
    // L13 (24-12): an answer with a price or a promise the shop never gave is written again once;
    // what still isn't true is cut out, and if nothing is left the shop answers
    $fix = '';
    for ($go = 0; ; $go++) {
        $ctx = seller_context($pack, $hist, sale_state_fa($sale), $mem, $sale, $fix);
        $raw = seller_ai($userId, $conv, $ctx['prompt']);
        if ($raw === null) return;
        [$out, $action, $extra] = seller_parse($raw);
        $bad = guard_check($out, $ctx['facts']);
        if (!$bad || $go >= 1) break;
        $fix = guard_retry($bad);
    }
    if ($bad) {
        seller_why($userId, $conv, 'cut: ' . $bad[0]);
        $out = guard_strip($out, $ctx['facts']);
        if ($out === '' && $action === null) $action = ['a' => 'handoff'];
    }
    // «as an AI I can't…» never goes to a customer
    if ($out !== '' && ai_refused($out)) {
        seller_why($userId, $conv, 'the model refused');
        $out = '';
        $action = ['a' => 'handoff'];
    }
    if ($out === '' && $action === null) {
        seller_why($userId, $conv, 'empty answer');
        return;
    }
    // L3: what they said about themselves (size, colour, taste) is kept, sealed; the app hears it too
    $new = memory_clean($extra['remember'] ?? null);
    if ($new && array_diff_assoc($new, $mem)) {
        $mem = $new + $mem;
        seller_mem_put($userId, $conv, $mem);
    }
    // K3: which products and answers it used, for «چرا این رو گفت؟» in the app
    $why = seller_used($pack, $ctx, (array)($extra['used'] ?? []));
    if ($out !== '' && ($why || $new)) social_event($userId, 'instagram', 'seller', random_token(12), ['conv' => $conv, 'said' => ['t' => mb_substr($out, 0, 80), 'used' => $why, 'mem' => $new]]);
    $out = fa_digits($out);
    $a = is_array($action) ? (string)($action['a'] ?? '') : '';
    // L6: not in what we know: the shop is asked once, the customer waits for a real answer
    if ($a === 'ask') {
        $ques = mb_substr(trim((string)($action['q'] ?? '')), 0, 160) ?: mb_substr($last, 0, 160);
        $pid = '';
        foreach ($pack['products'] as $x) if ($x['p'] === (string)($action['p'] ?? '')) $pid = $x['id'];
        seller_send($acc, $conv, $customer, $out !== '' ? $out : 'همین الان می‌پرسم و همین‌جا بهتون می‌گم 🌸', $pack);
        seller_report($userId, 'handoff', ['name' => sale_name($userId, $conv), 'why' => 'سؤال: ' . $ques]);
        social_event($userId, 'instagram', 'seller', random_token(12), ['conv' => $conv, 'ask' => ['q' => $ques, 'pid' => $pid]]);
        q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
        seller_why($userId, $conv, 'asked the shop');
        return;
    }
    // L8: «خبرم کن»: on the shop's list; told when it's back in stock
    if ($a === 'wait') {
        foreach ($pack['products'] as $x) if ($x['p'] === (string)($action['p'] ?? '')) {
            $item = trim($x['name'] . ' ' . trim((string)($action['color'] ?? '')) . ' ' . trim((string)($action['size'] ?? '')));
            social_event($userId, 'instagram', 'seller', random_token(12), ['conv' => $conv, 'wait' => ['pid' => $x['id'], 'item' => mb_substr($item, 0, 120), 'color' => mb_substr((string)($action['color'] ?? ''), 0, 30), 'size' => mb_substr((string)($action['size'] ?? ''), 0, 20)]]);
            seller_send($acc, $conv, $customer, $out !== '' ? $out : 'حتماً 🌸 تا موجود شد همین‌جا خبرتون می‌کنم.', $pack);
            seller_why($userId, $conv, 'waitlist');
            return;
        }
    }
    // L10: their placed order, changed or cancelled
    if ($a === 'change') {
        sale_change($acc, $conv, $customer, $pack, $sale, $action, $out);
        return;
    }
    if ($a === 'handoff') {
        seller_send($acc, $conv, $customer, $out !== '' ? $out : 'این رو از همکارم می‌پرسم و زود خبرت می‌کنم 🌸', $pack);
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'unknown']);
        q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
        seller_why($userId, $conv, 'handed (model)');
        return;
    }
    // C22: the customer asked to see it → the product's real photos (never a promise without them)
    if ($a === 'photo') {
        if (!function_exists('shop_dir')) require_once __DIR__ . '/shop.php';
        $p = null;
        foreach ($pack['products'] as $x) if (($x['p'] ?? '') === (string)($action['p'] ?? '')) $p = $x;
        $files = [];
        foreach (($p['imgs'] ?? []) as $id) {
            $f = shop_dir($userId) . '/' . $id;
            if (is_file($f)) $files[] = $f;
        }
        if (!$files) {
            seller_send($acc, $conv, $customer, 'عکسش رو همکارم همین الان براتون می‌فرسته 🌸', $pack);
            seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'photo']);
            q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
            seller_why($userId, $conv, 'photo → shop (none)');
            return;
        }
        $sent = 0;
        foreach (array_slice($files, 0, 3) as $f) if (seller_send_photo($acc, $conv, $customer, $f)) $sent++;
        if ($sent === 0) {
            seller_send($acc, $conv, $customer, 'عکسش رو همکارم همین الان براتون می‌فرسته 🌸', $pack);
            seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'photo']);
            q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
            seller_why($userId, $conv, 'photo failed → shop');
            return;
        }
        if ($out !== '') seller_send($acc, $conv, $customer, $out, $pack);
        seller_why($userId, $conv, 'answered + photo');
        return;
    }
    if ($a === 'summary') {
        $draft = seller_draft($pack, $action);
        if (!$draft) {
            seller_send($acc, $conv, $customer, 'ببخشید، این مورد الان موجود نیست یا دقیق پیداش نکردم. رنگ و سایزی که می‌خواید رو دوباره بگید؟', $pack);
            return;
        }
        if (($pack['level'] ?? '') === 'sell') {
            sale_begin($acc, $conv, $customer, $pack, $draft, $out);
            return;
        }
        $lines = [];
        $sum = 0;
        foreach ($draft['items'] as $it) {
            $lines[] = '• ' . $it['name'] . ($it['color'] !== '' ? ' · ' . $it['color'] : '') . ($it['size'] !== '' ? ' · ' . $it['size'] : '') . ' × ' . $it['qty'] . ' — ' . money_fa($it['price'] * $it['qty']);
            $sum += $it['price'] * $it['qty'];
        }
        $off = intdiv($sum * $draft['off'], 100);
        $ship = ($pack['freeOver'] > 0 && $sum - $off >= $pack['freeOver']) ? 0 : $draft['shipFee'];
        $txt = ($out !== '' ? $out . "\n\n" : '') . "خلاصه‌ی سفارش:\n" . implode("\n", $lines)
            . ($off > 0 ? "\nتخفیف: " . money_fa($off) : '') . "\nارسال: " . ($ship > 0 ? money_fa($ship) : 'رایگان')
            . "\nجمع: " . money_fa($sum - $off + $ship)
            . "\n\nدرخواستتون رو برای فروشگاه فرستادم ✅ برای تأیید نهایی و پرداخت، همین‌جا بهتون پیام می‌دیم.";
        seller_send($acc, $conv, $customer, fa_digits($txt), $pack);
        seller_tell_phone($userId, $conv, ['draft' => $draft]);
        seller_why($userId, $conv, 'answered + summary');
        return;
    }
    if ($out !== '' && seller_send($acc, $conv, $customer, $out, $pack)) seller_why($userId, $conv, 'answered');
}

/**
 * C20 (19-12): the model answers in JSON {"reply": …, "action": …}; only «reply» goes to the
 * customer. Anything else it writes (its own thinking, notes about «the customer») is dropped.
 * Old «text + ACTION {…}» answers still work.
 */
function seller_parse(string $raw): array
{
    $raw = trim(preg_replace('/^```(?:json)?\s*|\s*```$/u', '', trim($raw)));
    $j = json_decode($raw, true);
    if (!is_array($j) && preg_match('/\{.*\}/su', $raw, $m)) $j = json_decode($m[0], true);
    if (is_array($j) && (isset($j['reply']) || isset($j['action']))) {
        $act = is_array($j['action'] ?? null) && !empty($j['action']['a']) ? $j['action'] : null;
        return [seller_clean((string)($j['reply'] ?? '')), $act, ['used' => (array)($j['used'] ?? []), 'remember' => $j['remember'] ?? null]];
    }
    $action = null;
    if (preg_match('/ACTION\s*:?\s*(\{.*\})\s*$/su', $raw, $m, PREG_OFFSET_CAPTURE)) {
        $action = json_decode($m[1][0], true);
        $raw = trim(substr($raw, 0, $m[0][1]));
    }
    $raw = trim(preg_replace('/^ACTION.*$/mu', '', $raw));
    return [seller_clean($raw), is_array($action) ? $action : null, []];
}

/** Drops lines where the model talks ABOUT the customer instead of TO them, and stock counts. */
function seller_clean(string $t): string
{
    $keep = [];
    foreach (preg_split('/\R/u', $t) as $line) {
        if (preg_match('/(^|\s)(مشتری|کاربر)\s*(می‌|می|ن?)(پرسه|خواد|گفته|نگفته|میگه|می‌گه)|سؤال می‌پرسم|سوال می‌پرسم|جوابش رو|^\s*(فکر|تحلیل|یادداشت)\s*:/u', $line)) continue;
        $keep[] = $line;
    }
    $t = trim(implode("\n", $keep));
    // C23: never tell how many are left
    $t = preg_replace('/\s*[\(（]\s*[0-9۰-۹]+\s*(عدد|تا|دونه|جفت)\s*[\)）]/u', '', $t);
    $t = preg_replace('/\n{3,}/u', "\n\n", $t);
    return trim($t);
}

/** One question to the model → its raw answer (null: it failed, and the shop was told). */
function seller_ai(int $userId, string $conv, $prompt): ?string
{
    // tests put a stand-in here
    if (!empty($GLOBALS['seller_ai_fake'])) return ($GLOBALS['seller_ai_fake'])($prompt);
    $mm = assistant_model('seller');
    if (!$mm) {
        seller_why($userId, $conv, 'no AI model');
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'ai']);
        return null;
    }
    [$model, $key] = $mm;
    $req = ['model' => $model['id'], 'max_tokens' => 700, 'messages' => [['role' => 'user', 'content' => $prompt]]];
    // V5: the answer doesn't need the model to «think» first; one that doesn't know the setting is asked again without it
    if (flag('ai_reasoning', 'low') === 'low') $req['reasoning_effort'] = 'low';
    $a0 = microtime(true);
    [$st, $b] = http_json('POST', assistant_url((string)$model['provider']), $req, ['Authorization: Bearer ' . $key]);
    if ($st === 400 && isset($req['reasoning_effort'])) {
        unset($req['reasoning_effort']);
        [$st, $b] = http_json('POST', assistant_url((string)$model['provider']), $req, ['Authorization: Bearer ' . $key]);
    }
    $GLOBALS['seller_ai_ms'] = (int)($GLOBALS['seller_ai_ms'] ?? 0) + (int)round((microtime(true) - $a0) * 1000);
    if ($st !== 200) {
        seller_why($userId, $conv, 'AI error ' . $st);
        // S29: the customer isn't left with nothing said to the shop
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'ai']);
        assistant_log_error('seller (server) ' . $model['provider'] . '/' . $model['id'] . ' — ' . ai_err($st, $b));
        return null;
    }
    $tin = (int)($b['usage']['prompt_tokens'] ?? 0);
    $tout = (int)($b['usage']['completion_tokens'] ?? 0);
    try {
        q('INSERT INTO ai_log (user_id, at, feature, model, tokens_in, tokens_out, n) VALUES (?, NOW(), ?, ?, ?, ?, 1)', [$userId, 'seller', $model['id'], $tin, $tout]);
    } catch (Throwable $e) {
    }
    seller_count($userId);
    use_ai($userId, 1);
    ai_settle_tokens($userId, $tin + $tout);
    return trim((string)($b['choices'][0]['message']['content'] ?? ''));
}

/** What the customer said lately, newest first, with how much it counts for finding the product. */
function seller_said(array $hist): array
{
    $said = [];
    $w = 1.0;
    foreach (array_reverse(array_slice($hist, -8)) as $x) {
        $c = ($x['w'] ?? '') === 'c';
        $said[] = [(string)$x['t'], $c ? $w : $w * 0.4];
        if ($c) $w *= 0.55;
    }
    return $said;
}

/**
 * What the model sees and what it may say: the fitting products out of all of them (L1), everything
 * about the ones being talked about (L2), the shop's facts and answers (L6), what we know of this
 * customer (L3). → ['prompt' => …, 'facts' => for the guard, 'list' => products it saw, 'answers' => …]
 */
function seller_context(array $pack, array $hist, string $state = '', array $mem = [], ?array $sale = null, string $fix = ''): array
{
    $by = [];
    foreach ($pack['products'] as $p) $by[$p['p']] = $p;
    $keep = [];
    foreach ((array)($sale['d']['items'] ?? []) as $it) foreach ($by as $k => $p) if (($p['id'] ?? '') === $it['pid']) $keep[] = (string)$k;
    $pick = find_pick(array_map('find_item', array_values($by)), seller_said($hist), $keep);
    $line = function (array $p): string {
        $vs = [];
        foreach ($p['v'] as $v) {
            if ($v['n'] <= 0) continue;
            $nm = trim($v['c'] . ' ' . $v['s']);
            // C23: the model only learns «in stock», never how many
            $vs[] = $nm === '' ? 'تک' : $nm;
        }
        return $p['p'] . ' | ' . $p['name'] . ' | ' . $p['price'] . ' تومان | ' . ($vs ? 'موجود: ' . implode('، ', $vs) : 'ناموجود')
            . (!empty($p['imgs']) ? ' | عکس داره' : ' | عکس نداره') . (!empty($p['pickup']) ? ' | تحویل حضوری' : '');
    };
    $list = $details = $text = [];
    $prices = [];
    foreach ($pick['list'] as $x) {
        $p = $by[$x['id']];
        $list[] = $line($p);
        $prices[] = (int)$p['price'];
        if (($p['was'] ?? 0) > 0) $prices[] = (int)$p['was'];
        $text[] = $p['name'];
    }
    foreach ($pick['about'] as $x) {
        $d = trim((string)$by[$x['id']]['desc']);
        if ($d === '') continue;
        $details[] = $x['id'] . ' (' . $by[$x['id']]['name'] . '): ' . $d;
        $text[] = $d;
    }
    $ships = implode('، ', array_map(fn($s) => $s['id'] . ': ' . $s['price'] . ' تومان' . ($s['time'] !== '' ? ' (' . $s['time'] . ')' : ''), $pack['ships']));
    if ($ships !== '' && $pack['freeOver'] > 0) $ships .= ' — ارسال رایگان بالای ' . $pack['freeOver'] . ' تومان';
    // the shop's own answers: about these products, or close to what was asked
    $ans = [];
    $ids = array_map(fn($x) => $by[$x['id']]['id'] ?? '', $pick['about']);
    $ask = find_tokens((string)($hist[count($hist) - 1]['t'] ?? ''));
    foreach ((array)($pack['answers'] ?? []) as $k => $x) {
        $near = 0.0;
        foreach (find_tokens($x['q']) as $w) $near += find_best($w, $ask);
        if ($near < 1 && !($x['pid'] !== '' && in_array($x['pid'], $ids, true)) && count($pack['answers']) > 12) continue;
        $ans['F' . ($k + 1)] = $x;
        if (count($ans) >= 12) break;
    }
    $answers = implode("\n", array_map(fn($k, $x) => $k . ': ' . ($x['q'] !== '' ? $x['q'] . ' → ' : '') . $x['a'], array_keys($ans), $ans));
    // C21: greet only in the first reply of a chat
    $greeted = false;
    foreach ($hist as $x) if (($x['w'] ?? '') === 's') $greeted = true;
    $lines = [];
    $left = 0; // «رمزش چیه؟»: the short answer after it may be one
    foreach ($hist as $x) {
        $lines[] = (($x['w'] ?? '') === 'c' ? 'مشتری: ' : 'فروشنده: ') . seller_mask((string)$x['t'], $left > 0);
        $left = preg_match(SECRET_WORD, (string)$x['t']) ? 3 : $left - 1;
    }
    $talk = implode("\n", $lines);
    $prompt = rules_prompt(['store' => $pack['store'], 'channel' => 'اینستاگرام', 'maxOff' => (int)$pack['maxOff'], 'tone' => $pack['tone'] ?? 'warm', 'style' => $pack['style'] ?? '', 'greeted' => $greeted,
        'pair' => empty($pack['pair']) || $sale ? false : (empty($mem['paired']) ? 'may' : 'done'), 'actions' => ['summary', 'photo', 'ask', 'wait', ...($sale && in_array($sale['stage'], ['pay', 'receipt', 'placed'], true) ? ['change'] : []), 'handoff'],
        'products' => implode("\n", $list), 'more' => $pick['more'], 'details' => implode("\n", $details), 'ships' => $ships, 'facts' => $pack['facts'], 'answers' => $answers,
        'about' => memory_line($mem, (string)($mem['bought'] ?? '')), 'state' => trim($state . (($mem['order'] ?? '') !== '' ? ' سفارش قبلیش: ' . $mem['order'] : '')), 'talk' => $talk, 'fix' => $fix]);
    $d = $sale['d'] ?? null;
    return ['prompt' => $prompt, 'list' => $pick['list'], 'answers' => $ans, 'facts' => [
        'prices' => $prices, 'ships' => array_map(fn($s) => (int)$s['price'], $pack['ships']), 'maxOff' => (int)$pack['maxOff'], 'freeOver' => (int)$pack['freeOver'],
        'totals' => $d ? array_values(array_filter([(int)$d['total'], (int)$d['due'], (int)$d['total'] - (int)$d['due']])) : [],
        'text' => implode("\n", [$pack['facts'], $ships, $answers, (string)($mem['order'] ?? ''), ...$text]),
    ]];
}

/** The names of the products and answers it said it used, for the shop. */
function seller_used(array $pack, array $ctx, array $used): array
{
    $out = [];
    foreach (array_slice($used, 0, 6) as $u) {
        $u = is_scalar($u) ? (string)$u : '';
        foreach ($ctx['list'] as $x) if ($x['id'] === $u) $out[] = ['p' => $x['name']];
        if (isset($ctx['answers'][$u])) $out[] = ['f' => $ctx['answers'][$u]['a']];
    }
    return $out;
}

/** (kept for the tests of what the AI sees) */
function seller_prompt(array $pack, array $hist, string $state = ''): string
{
    return seller_context($pack, $hist, $state)['prompt'];
}

/** The model's suggestion → items that really exist and are in stock, at their real prices (or null). */
function seller_draft(array $pack, array $a): ?array
{
    $norm = fn($s) => mb_strtolower(trim(strtr((string)$s, ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9', 'ي' => 'ی', 'ك' => 'ک'])));
    $by = [];
    foreach ($pack['products'] as $p) $by[$p['p']] = $p;
    $items = [];
    foreach (array_slice((array)($a['items'] ?? []), 0, 10) as $x) {
        $p = $by[(string)($x['p'] ?? '')] ?? null;
        if (!$p || $p['price'] <= 0) return null;
        $qty = max(1, min(20, (int)($x['qty'] ?? 1)));
        $c = $norm($x['color'] ?? '');
        $s = $norm($x['size'] ?? '');
        $hit = null;
        foreach ($p['v'] as $v) {
            $vc = $norm($v['c']);
            $vs = $norm($v['s']);
            $okC = $vc === '' || $c === $vc || ($c !== '' && (str_starts_with($vc, $c) || str_starts_with($c, $vc)));
            $okS = $vs === '' || $s === $vs;
            if ($okC && $okS && $v['n'] >= $qty) {
                $hit = $v;
                break;
            }
        }
        if (!$hit) return null;
        $items[] = ['pid' => $p['id'], 'name' => $p['name'], 'price' => $p['price'], 'qty' => $qty, 'color' => $hit['c'], 'size' => $hit['s']];
    }
    if (!$items) return null;
    $ship = null;
    foreach ($pack['ships'] as $s) if ($s['id'] === (string)($a['ship'] ?? '')) $ship = $s;
    $ship = $ship ?? ($pack['ships'][0] ?? null);
    return ['items' => $items, 'ship' => $ship['id'] ?? '', 'shipFee' => (int)($ship['price'] ?? 0), 'off' => max(0, min($pack['maxOff'], (int)($a['off'] ?? 0)))];
}

/**
 * Sends one DM (Zernio or Meta). C26 (19-12): «this is automatic» only when the shop turned it on
 * (once a month per chat). A3: a failed send is logged and not counted as said.
 */
function seller_send(array $acc, string $conv, string $customer, string $text, array|bool $pack): bool
{
    $userId = (int)$acc['user_id'];
    $tell = is_array($pack) ? !empty($pack['tell']) : (bool)$pack;
    $st = row('SELECT told_at FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    $told = false;
    if ($tell && (!$st || !$st['told_at'] || strtotime((string)$st['told_at']) < time() - 30 * 86400)) {
        $text .= "\n\n(این پاسخ خودکاره؛ هر وقت خواستید بنویسید «اپراتور» تا خود فروشنده جواب بده.)";
        $told = true;
    }
    $ok = false;
    $why = '';
    if (function_exists('meta_is') && meta_is($acc)) {
        if ($customer === '') {
            $why = 'no recipient';
        } else {
            [$code, $j] = meta_send($acc, ['id' => $customer], ['text' => $text]);
            $ok = $code >= 200 && $code < 400;
            if (!$ok) $why = mb_substr(meta_err($j), 0, 200);
        }
    } else {
        [$code, $j] = zernio('POST', '/inbox/conversations/' . rawurlencode($conv) . '/messages', [], ['accountId' => $acc['zernio_account_id'], 'message' => $text]);
        $ok = $code >= 200 && $code < 400 && zpick($j, 'success') !== false;
        if (!$ok) $why = 'zernio ' . $code;
    }
    if (!$ok) {
        if (function_exists('social_problem')) social_problem('seller send failed: ' . $why);
        seller_why($userId, $conv, 'send failed');
        return false;
    }
    $GLOBALS['seller_sent'] = true;
    if ($told) q('UPDATE seller_chats SET told_at = ? WHERE user_id = ? AND conv = ?', [now(), $userId, $conv]);
    seller_note_said($userId, $conv, $text);
    return true;
}

/** C22: one product photo from the shop's own files (Meta: uploaded to Meta; Zernio: by link). */
function seller_send_photo(array $acc, string $conv, string $customer, string $file): bool
{
    $ok = false;
    if (function_exists('meta_is') && meta_is($acc)) {
        if ($customer === '') return false;
        // the attachment API goes by the file's extension
        $tmp = sys_get_temp_dir() . '/inzo-seller-' . bin2hex(random_bytes(6)) . '.jpg';
        if (!@copy($file, $tmp)) return false;
        $att = meta_attach_upload($acc, $tmp, 'image');
        @unlink($tmp);
        if ($att !== null) {
            [$code] = meta_send($acc, ['id' => $customer], ['attachment' => ['type' => 'image', 'payload' => ['attachment_id' => $att]]]);
            $ok = $code >= 200 && $code < 400;
        }
    } else {
        [$st, $j] = zernio('POST', '/media/upload-direct', [], null, ['file' => ['path' => $file, 'type' => 'image/jpeg', 'name' => 'photo.jpg']], 60);
        $url = zpick($j, 'url', 'publicUrl', 'data.url', 'media.url');
        if ($st >= 200 && $st < 400 && is_string($url)) {
            [$code, $j2] = zernio('POST', '/inbox/conversations/' . rawurlencode($conv) . '/messages', [],
                ['accountId' => $acc['zernio_account_id'], 'attachmentUrl' => $url, 'attachmentType' => 'image']);
            $ok = $code >= 200 && $code < 400 && zpick($j2, 'success') !== false;
        }
    }
    if (!$ok && function_exists('social_problem')) social_problem('seller photo failed');
    return $ok;
}

/** Tells the phone (picked up with the other Instagram events when Inzo is back). */
function seller_tell_phone(int $userId, string $conv, array $what): void
{
    if (!empty($what['handoff'])) {
        $why = ['person' => 'خواست با خود فروشنده صحبت کنه', 'unknown' => 'فروشنده جواب دقیق رو نداشت', 'photo' => 'عکس محصول رو خواست', 'card' => 'سفارش ثبت شد ولی شماره کارت نداری', 'second' => 'یه سفارش باز داره و یکی دیگه هم می‌خواد', 'change' => 'می‌خواد سفارش ثبت‌شده‌ش عوض بشه', 'quota' => 'سهم هوش مصنوعی تموم شده', 'ai' => 'هوش مصنوعی جواب نداد'];
        seller_report($userId, 'handoff', ['name' => sale_name($userId, $conv), 'why' => $why[$what['why'] ?? ''] ?? '']);
    }
    social_event($userId, 'instagram', 'seller', random_token(12), ['conv' => $conv] + $what);
}

/** Cron: old chat notes go (history is only needed while a conversation is going). */
function seller_cron(): void
{
    sale_cron();
    // «began with our smart DM» is remembered for a month; the words themselves go after 3 days
    q('UPDATE seller_chats SET hist = "[]", last_bot = NULL WHERE from_dm = 1 AND at < ?', [date('Y-m-d H:i:s', time() - 3 * 86400)]);
    q('UPDATE seller_chats SET hist = "[]", last_bot = NULL WHERE mem IS NOT NULL AND at < ?', [date('Y-m-d H:i:s', time() - 3 * 86400)]);
    q('DELETE FROM seller_chats WHERE (COALESCE(from_dm, 0) = 0 AND mem IS NULL AND at < ?) OR at < ?', [date('Y-m-d H:i:s', time() - 3 * 86400), date('Y-m-d H:i:s', time() - 30 * 86400)]);
}

/** W1: one run of seller-cron.php — DMs that waited ≥ 5 s, oldest first, a chat at a time. */
function seller_queue_run(int $seconds = 55): int
{
    set_flag('seller_cron_at', now());
    // A4 (19-12): one run at a time (a slow AI answer could make two runs overlap → two answers)
    if ((int)val("SELECT GET_LOCK('inzo_seller_queue', 0)") !== 1) return 0;
    $end = time() + $seconds;
    $done = 0;
    while (time() < $end) {
        // C43: 2 s for the rest of what they're typing (was 5 s), polled every second (was 3 s)
        $rows = q('SELECT * FROM seller_queue WHERE at <= ? ORDER BY id LIMIT 20', [date('Y-m-d H:i:s', time() - 2)])->fetchAll();
        $lastIn = [];
        foreach ($rows as $r) if (!$r['is_out']) $lastIn[$r['conv']] = (int)$r['id'];
        foreach ($rows as $r) {
            q('DELETE FROM seller_queue WHERE id = ?', [$r['id']]);
            // a newer message in this chat is queued too: this one only goes into the history
            $newer = !$r['is_out'] && (($lastIn[$r['conv']] ?? 0) !== (int)$r['id'] || (bool)val('SELECT 1 FROM seller_queue WHERE conv = ? AND id > ? AND is_out = 0', [$r['conv'], $r['id']]));
            // a newer message in the same chat waits too: answer only the newest
            $acc = row('SELECT * FROM social_accounts WHERE id = ?', [(int)$r['acc_id']]);
            if (!$acc) continue;
            // when the DM really came (the queue holds it a few seconds)
            if ((int)$r['is_out'] === 2) unset($GLOBALS['seller_got']);
            else $GLOBALS['seller_got'] = strtotime((string)$r['at']);
            try {
                if ((int)$r['is_out'] === 2) {
                    seller_on_dm($acc, (string)$r['conv'], (string)$r['customer'], false, (string)$r['text'], true, true, true);
                    $done++;
                    continue;
                }
                seller_on_dm($acc, (string)$r['conv'], (string)$r['customer'], (bool)$r['is_out'], (string)$r['text'], true, !$newer);
                $done++;
            } catch (Throwable $e) {
                error_log('inzo seller queue: ' . $e->getMessage());
            }
        }
        sleep(1);
    }
    q('DELETE FROM seller_queue WHERE at < ?', [date('Y-m-d H:i:s', time() - 3600)]);
    val("SELECT RELEASE_LOCK('inzo_seller_queue')");
    return $done;
}
