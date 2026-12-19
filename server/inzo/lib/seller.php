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
 * What the server does NOT do: it doesn't place orders, hold stock, read addresses or take
 * money. When a customer says what they want, it sends the summary with the real prices from
 * the pack and says the shop will confirm; the phone gets that draft (event «seller») and when
 * Inzo is back it asks the customer for «تأیید» as usual. Complaints etc. → handed to the shop.
 *
 *   POST   /seller/pack   {pack}   the phone's current pack (smart seller on + «وقتی اینزو بسته‌ست»)
 *   DELETE /seller/pack           off
 */

const SELLER_AWAY_SECS = 180;

function seller_routes(string $method, string $path): void
{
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
    foreach (array_slice((array)($p['products'] ?? []), 0, 40) as $x) {
        if (!is_array($x) || $s($x['name'] ?? '', 120) === '') continue;
        $products[] = ['p' => $s($x['p'] ?? '', 6), 'id' => $s($x['id'] ?? '', 40), 'name' => $s($x['name'], 120), 'price' => $i($x['price'] ?? 0),
            'desc' => $s($x['desc'] ?? '', 200),
            'v' => array_map(fn($v) => ['c' => $s($v['c'] ?? '', 30), 's' => $s($v['s'] ?? '', 20), 'n' => $i($v['n'] ?? 0)], array_slice((array)($x['v'] ?? []), 0, 60))];
    }
    $clean = [
        'store' => $s($p['store'] ?? '', 60), 'facts' => $s($p['facts'] ?? '', 1500), 'maxOff' => max(0, min(15, (int)($p['maxOff'] ?? 0))),
        'ships' => array_map(fn($x) => ['id' => $s($x['id'] ?? '', 20), 'price' => $i($x['price'] ?? 0), 'time' => $s($x['time'] ?? '', 40)], array_slice((array)($p['ships'] ?? []), 0, 8)),
        'freeOver' => $i($p['freeOver'] ?? 0),
        'products' => $products,
    ];
    q('INSERT INTO seller_packs (user_id, data, updated_at) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE data = VALUES(data), updated_at = VALUES(updated_at)',
        [$u['id'], json_encode($clean, JSON_UNESCAPED_UNICODE), now()]);
    out(200, ['ok' => true]);
}

/** Runs [seller_on_dm] once the webhook's answer has gone (a shutdown function: every exit path is covered). */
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

/** Is the phone away? No request from any of this shop's sessions for 3 minutes. */
function seller_phone_away(int $userId): bool
{
    $last = val('SELECT MAX(last_seen) FROM sessions WHERE user_id = ?', [$userId]);
    return !$last || strtotime((string)$last) < time() - SELLER_AWAY_SECS;
}

/**
 * Called from the Instagram webhooks for every DM (in and out). Keeps a short history per chat
 * (only while the seller pack exists) and answers a customer's text when the phone is away.
 * Runs after the webhook was answered.
 */
function seller_on_dm(array $acc, string $conv, string $customer, bool $out, string $text, bool $queued = false, bool $answer = true): void
{
    $userId = (int)$acc['user_id'];
    if ($conv === '' || !val('SELECT 1 FROM seller_packs WHERE user_id = ?', [$userId])) return;
    $st = row('SELECT * FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    $hist = $st ? (json_decode((string)$st['hist'], true) ?: []) : [];
    // our own answer coming back as an echo: already in the history
    if ($out && $st && $st['last_bot'] !== null && trim($text) === trim((string)$st['last_bot'])) return;
    $hist[] = ['w' => $out ? 's' : 'c', 't' => mb_substr(preg_replace('/\s+/u', ' ', $text), 0, 400), 'at' => time()];
    $hist = array_slice($hist, -14);
    q('INSERT INTO seller_chats (user_id, conv, customer, hist, seller_at, at) VALUES (?, ?, ?, ?, ?, ?)
       ON DUPLICATE KEY UPDATE customer = IF(VALUES(customer) = "", customer, VALUES(customer)), hist = VALUES(hist), seller_at = COALESCE(VALUES(seller_at), seller_at), at = VALUES(at)',
        [$userId, $conv, $customer, json_encode($hist, JSON_UNESCAPED_UNICODE), $out ? now() : null, now()]);
    // the shop wrote itself: a chat handed to it is open to the seller again later
    if ($out) q('UPDATE seller_chats SET handed = 0 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    if ($out || trim($text) === '' || !$answer) return;
    // the shop answered this chat itself in the last 30 minutes: stay out of it
    if ($st && $st['seller_at'] && strtotime((string)$st['seller_at']) > time() - 1800) return;
    if ($st && !empty($st['handed'])) return;
    if (!seller_phone_away($userId)) return;
    // a few seconds for the rest of what they're typing; then only the newest message is answered
    // (from the queue the wait already happened)
    if (!$queued) sleep(6);
    $now = row('SELECT hist, seller_at FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    $h2 = json_decode((string)($now['hist'] ?? '[]'), true) ?: [];
    $lastC = null;
    foreach ($h2 as $x) if (($x['w'] ?? '') === 'c') $lastC = $x;
    if (!$lastC || $lastC['t'] !== $hist[count($hist) - 1]['t'] || ($h2[count($h2) - 1]['w'] ?? '') !== 'c') return;
    if (!seller_phone_away($userId)) return;
    try {
        seller_answer($acc, $conv, $customer, $h2);
    } catch (Throwable $e) {
        error_log('inzo seller: ' . $e->getMessage());
    }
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

function seller_answer(array $acc, string $conv, string $customer, array $hist): void
{
    $userId = (int)$acc['user_id'];
    $pack = json_decode((string)val('SELECT data FROM seller_packs WHERE user_id = ?', [$userId]), true);
    if (!is_array($pack)) return;
    $last = trim((string)$hist[count($hist) - 1]['t']);
    // «I want a person»: hand over at once, no AI
    if (preg_match('/(اپراتور|ادمین|آدم واقعی|انسان|پشتیبان|مدیر فروشگاه|خود فروشنده|operator|human|real person|admin)/iu', $last)) {
        seller_send($acc, $conv, $customer, 'حتماً 🌸 گفتگو رو به همکارمون می‌سپارم، به‌زودی جواب می‌ده.', false);
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'person']);
        q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
        return;
    }
    if (!function_exists('assistant_model')) {
        require_once __DIR__ . '/crypto.php';
        require_once __DIR__ . '/ai.php';
        require_once __DIR__ . '/assistant.php';
    }
    if (!seller_may($userId)) return;
    $mm = assistant_model('seller');
    if (!$mm) return;
    [$model, $key] = $mm;
    $req = ['model' => $model['id'], 'max_tokens' => 700, 'messages' => [['role' => 'user', 'content' => seller_prompt($pack, $hist)]]];
    [$st, $b] = http_json('POST', assistant_url((string)$model['provider']), $req, ['Authorization: Bearer ' . $key]);
    if ($st !== 200) {
        assistant_log_error('seller (server) ' . $model['provider'] . '/' . $model['id'] . ' — ' . ai_err($st, $b));
        return;
    }
    $tin = (int)($b['usage']['prompt_tokens'] ?? 0);
    $tout = (int)($b['usage']['completion_tokens'] ?? 0);
    try {
        q('INSERT INTO ai_log (user_id, at, feature, model, tokens_in, tokens_out, n) VALUES (?, NOW(), ?, ?, ?, ?, 1)', [$userId, 'seller', $model['id'], $tin, $tout]);
    } catch (Throwable $e) {
    }
    use_ai($userId, 1);
    ai_settle_tokens($userId, $tin + $tout);
    $out = trim((string)($b['choices'][0]['message']['content'] ?? ''));
    if ($out === '') return;
    $action = null;
    if (preg_match('/ACTION\s*:?\s*(\{.*\})\s*$/su', $out, $m, PREG_OFFSET_CAPTURE)) {
        $action = json_decode($m[1][0], true);
        $out = trim(substr($out, 0, $m[0][1]));
    }
    $out = trim(preg_replace('/^ACTION.*$/mu', '', $out));
    $out = fa_digits($out);
    $a = is_array($action) ? (string)($action['a'] ?? '') : '';
    if ($a === 'handoff') {
        seller_send($acc, $conv, $customer, $out !== '' ? $out : 'این رو از همکارم می‌پرسم و زود خبرت می‌کنم 🌸', true);
        seller_tell_phone($userId, $conv, ['handoff' => true, 'why' => 'unknown']);
        q('UPDATE seller_chats SET handed = 1 WHERE user_id = ? AND conv = ?', [$userId, $conv]);
        return;
    }
    if ($a === 'summary') {
        $draft = seller_draft($pack, $action);
        if (!$draft) {
            seller_send($acc, $conv, $customer, 'ببخشید، این مورد الان موجود نیست یا دقیق پیداش نکردم. رنگ و سایزی که می‌خوای رو دوباره بگو؟', true);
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
        $txt = ($out !== '' ? $out . "\n\n" : '') . "خلاصه‌ی سفارشت:\n" . implode("\n", $lines)
            . ($off > 0 ? "\nتخفیف: " . money_fa($off) : '') . "\nارسال: " . ($ship > 0 ? money_fa($ship) : 'رایگان')
            . "\nجمع: " . money_fa($sum - $off + $ship)
            . "\n\nیادداشتش کردم ✅ فروشنده به‌زودی برای تأیید نهایی و روش پرداخت بهت پیام می‌ده.";
        seller_send($acc, $conv, $customer, fa_digits($txt), true);
        seller_tell_phone($userId, $conv, ['draft' => $draft]);
        return;
    }
    if ($out !== '') seller_send($acc, $conv, $customer, $out, true);
}

/** What the model sees (the phone's rules, without the parts only the phone can do). */
function seller_prompt(array $pack, array $hist): string
{
    $products = [];
    foreach ($pack['products'] as $p) {
        $vs = [];
        foreach ($p['v'] as $v) {
            if ($v['n'] <= 0) continue;
            $nm = trim($v['c'] . ' ' . $v['s']);
            $vs[] = ($nm === '' ? 'تک' : $nm) . ' (' . $v['n'] . ' عدد)';
        }
        $products[] = $p['p'] . ' | ' . $p['name'] . ' | ' . $p['price'] . ' تومان | ' . ($vs ? 'موجود: ' . implode('، ', $vs) : 'ناموجود') . ($p['desc'] !== '' ? ' | ' . $p['desc'] : '');
    }
    $ships = implode('، ', array_map(fn($s) => $s['id'] . ': ' . $s['price'] . ' تومان' . ($s['time'] !== '' ? ' (' . $s['time'] . ')' : ''), $pack['ships']));
    $talk = implode("\n", array_map(fn($x) => (($x['w'] ?? '') === 'c' ? 'مشتری: ' : 'فروشنده: ') . $x['t'], $hist));
    return implode("\n", array_filter([
        'تو فروشنده‌ی آنلاین فروشگاه «' . $pack['store'] . '» هستی و در اینستاگرام با مشتری حرف می‌زنی. کوتاه، گرم و طبیعی بنویس، مثل خود فروشنده.',
        'قانون‌ها:',
        '۱. فقط محصول‌های لیست زیر رو پیشنهاد بده، با همین قیمت‌ها. هیچ قیمت، موجودی، زمان ارسال یا قولی از خودت نساز.',
        '۲. ' . ($pack['maxOff'] > 0 ? 'حداکثر ' . $pack['maxOff'] . '٪ تخفیف می‌تونی بدی، فقط اگه مشتری چونه زد.' : 'تخفیف نده.') . ' قیمت رو خودت عوض نکن.',
        '۳. پرداخت رو هیچ‌وقت «تأیید شد» نگو و شماره کارت نده؛ تأیید سفارش و پرداخت کار خود فروشنده‌ست.',
        '۴. شکایت، مرجوعی، خرابی، سفارش قبلی، یا هر چیزی که جوابش توی اطلاعات نیست: فقط بگو بررسی می‌کنی و اکشن handoff بده.',
        '۵. آدرس و شماره‌ی مشتری رو نپرس و تکرار نکن؛ خود فروشنده بعداً می‌گیره.',
        '۶. جمع و خلاصه‌ی سفارش رو خودت ننویس؛ برنامه با قیمت واقعی می‌نویسه. فقط اکشن summary رو بده.',
        '',
        'محصولات (شناسه | اسم | قیمت | موجودی):',
        $products ? implode("\n", $products) : '(هنوز محصولی ثبت نشده)',
        $ships !== '' ? "\nروش‌های ارسال: " . $ships . ($pack['freeOver'] > 0 ? ' — ارسال رایگان بالای ' . $pack['freeOver'] . ' تومان' : '') : '',
        $pack['facts'] !== '' ? "\nاطلاعات فروشگاه: " . $pack['facts'] : '',
        "\nگفتگو:",
        $talk,
        '',
        'اول متن جوابت به آخرین پیام مشتری رو بنویس. بعد اگه لازم بود، در خط آخر فقط یکی از این‌ها رو بنویس:',
        'ACTION {"a":"summary","items":[{"p":"P3","color":"کرم","size":"38","qty":1}],"ship":"post","off":0}  ← وقتی مشتری دقیقاً گفت چی، چه رنگ و سایزی و چندتا می‌خواد',
        'ACTION {"a":"handoff"}  ← وقتی باید به خود فروشنده سپرده بشه',
        'اگه هیچ‌کدوم لازم نیست، خط ACTION ننویس.',
    ], fn($x) => $x !== ''));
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

/** Sends one DM (Zernio or Meta). The first automatic message in a month says it's automatic. */
function seller_send(array $acc, string $conv, string $customer, string $text, bool $tell): void
{
    $userId = (int)$acc['user_id'];
    $st = row('SELECT told_at FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]);
    if ($tell && (!$st || !$st['told_at'] || strtotime((string)$st['told_at']) < time() - 30 * 86400)) {
        $text .= "\n\n(این پاسخ خودکاره؛ هر وقت خواستی بنویس «اپراتور» تا خود فروشنده جواب بده.)";
        q('UPDATE seller_chats SET told_at = ? WHERE user_id = ? AND conv = ?', [now(), $userId, $conv]);
    }
    if (function_exists('meta_is') && meta_is($acc)) {
        if ($customer === '') return;
        meta_send($acc, ['id' => $customer], ['text' => $text]);
    } else {
        zernio('POST', '/inbox/conversations/' . rawurlencode($conv) . '/messages', [], ['accountId' => $acc['zernio_account_id'], 'message' => $text]);
    }
    $h = json_decode((string)val('SELECT hist FROM seller_chats WHERE user_id = ? AND conv = ?', [$userId, $conv]), true) ?: [];
    $h[] = ['w' => 's', 't' => mb_substr(preg_replace('/\s+/u', ' ', $text), 0, 400), 'at' => time()];
    q('UPDATE seller_chats SET hist = ?, last_bot = ? WHERE user_id = ? AND conv = ?', [json_encode(array_slice($h, -14), JSON_UNESCAPED_UNICODE), mb_substr($text, 0, 1000), $userId, $conv]);
}

/** Tells the phone (picked up with the other Instagram events when Inzo is back). */
function seller_tell_phone(int $userId, string $conv, array $what): void
{
    social_event($userId, 'instagram', 'seller', random_token(12), ['conv' => $conv] + $what);
}

/** Cron: old chat notes go (history is only needed while a conversation is going). */
function seller_cron(): void
{
    q('DELETE FROM seller_chats WHERE at < ?', [date('Y-m-d H:i:s', time() - 3 * 86400)]);
}

/** W1: one run of seller-cron.php — DMs that waited ≥ 5 s, oldest first, a chat at a time. */
function seller_queue_run(int $seconds = 55): int
{
    set_flag('seller_cron_at', now());
    $end = time() + $seconds;
    $done = 0;
    while (time() < $end) {
        $rows = q('SELECT * FROM seller_queue WHERE at <= ? ORDER BY id LIMIT 20', [date('Y-m-d H:i:s', time() - 5)])->fetchAll();
        $lastIn = [];
        foreach ($rows as $r) if (!$r['is_out']) $lastIn[$r['conv']] = (int)$r['id'];
        foreach ($rows as $r) {
            q('DELETE FROM seller_queue WHERE id = ?', [$r['id']]);
            // a newer message in this chat is queued too: this one only goes into the history
            $newer = !$r['is_out'] && (($lastIn[$r['conv']] ?? 0) !== (int)$r['id'] || (bool)val('SELECT 1 FROM seller_queue WHERE conv = ? AND id > ? AND is_out = 0', [$r['conv'], $r['id']]));
            // a newer message in the same chat waits too: answer only the newest
            $acc = row('SELECT * FROM social_accounts WHERE id = ?', [(int)$r['acc_id']]);
            if (!$acc) continue;
            try {
                seller_on_dm($acc, (string)$r['conv'], (string)$r['customer'], (bool)$r['is_out'], (string)$r['text'], true, !$newer);
                $done++;
            } catch (Throwable $e) {
                error_log('inzo seller queue: ' . $e->getMessage());
            }
        }
        sleep(3);
    }
    q('DELETE FROM seller_queue WHERE at < ?', [date('Y-m-d H:i:s', time() - 3600)]);
    return $done;
}
