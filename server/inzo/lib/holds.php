<?php
declare(strict_types=1);

/*
 * 26-12: the card lock for what isn't text. The member's app looks before it sends:
 *  - a card or Sheba that isn't the shop's in a photo or a voice → not sent, the owner is told
 *    (the app does it with /team/audit, like a text)
 *  - something that looks like a card number but can't be read for sure → it waits for the owner's yes
 *  - nothing could be read → it goes, and the owner is told
 *  - a number written in pieces: the digits of the last hour in that chat, side by side
 *
 *   POST /team/look    {pic: base64}                                  → {read, text, card}
 *   POST /team/hold    {mid, kind, tail, customer, seen, pic}         → {ok}     (member)
 *   POST /team/unread  {kind, customer}                               → {ok}     (member)
 *   GET  /team/holds                                                  → {list}   (owner: waiting ones; member: their own)
 *   POST /team/hold/decide {id, ok}                                   → {ok}     (owner)
 */

const LOOK_DAILY = 300; // photos of one shop's team in a day
const LOOK_WORDS = 'هر عددی با ۴ رقم یا بیشتر رو که توی این عکس نوشته شده، دقیقاً همون‌طور که هست و خط به خط بنویس (فارسی یا انگلیسی، روی کارت بانکی، کاغذ، صفحه‌ی گوشی یا هر جای دیگه). فقط JSON بده: {"numbers":["..."],"bankcard":true یا false}. bankcard یعنی توی عکس کارت بانکی، شماره کارت یا شبا هست، حتی اگه رقم‌هاش خوانا نیست. چیزی حدس نزن و درباره‌ی بقیه‌ی عکس چیزی ننویس.';

/** Digit groups of a text, in order («6037 99» → 603799; a word between two of them parts them). */
function digit_pieces(string $text): array
{
    return preg_match_all('/\d(?:[^\p{L}\d]{0,3}\d)*/u', digits_plain($text), $m) ? array_map(fn($x) => (string)preg_replace('/\D/', '', $x), $m[0]) : [];
}

/** Cards and Shebas that only appear when these texts' digits are put side by side. */
function pay_numbers_in_pieces(array $texts): array
{
    $p = [];
    foreach ($texts as $t) array_push($p, ...digit_pieces((string)$t));
    $out = [];
    // whole pieces that make a Sheba or a card together
    for ($i = 0, $n = count($p); $i < $n; $i++) {
        $d = '';
        for ($j = $i; $j < $n && strlen($d) < 24; $j++) {
            $d .= $p[$j];
            if (strlen($d) === 24 && $d[2] === '0' && sheba_ok($d)) $out['IR' . $d] = true;
        }
    }
    // a card anywhere in the row (a known bank's number, so chance doesn't make one)
    $all = implode('', $p);
    for ($i = 0; $i + 16 <= strlen($all); $i++) {
        $c = substr($all, $i, 16);
        if (!in_array(substr($c, 0, 6), IR_BINS, true) || !luhn_ok($c)) continue;
        foreach (array_keys($out) as $o) if (str_contains((string)$o, $c)) continue 2;
        $out[$c] = true;
    }
    return array_map('strval', array_keys($out));
}

/** A member's message to one chat: checked together with the digits they sent there in the last hour. */
function card_lock_pieces(array $shop, string $conv, string $text): void
{
    $m = $shop['_member'] ?? null;
    if (!$m || $conv === '' || !digit_pieces($text)) return;
    require_once __DIR__ . '/crypto.php';
    $owner = (int)$shop['id'];
    $own = shop_pay_numbers($owner);
    if (!$own) return; // (not known: card_lock already told the owner)
    $before = array_reverse(q('SELECT digits FROM team_digits WHERE owner_id = ? AND conv = ? AND at > ? ORDER BY id DESC LIMIT 24', [$owner, $conv, date('Y-m-d H:i:s', time() - 3600)])->fetchAll());
    $texts = array_map(fn($r) => (string)decrypt_secret((string)$r['digits']), $before);
    foreach (pay_numbers_in_pieces([...$texts, $text]) as $n) {
        if (in_array($n, $own, true)) continue;
        foreign_card_caught($owner, $m, $n, 'pieces');
        fail(403, 'foreign_card', 'این شماره (با پیام‌های قبلی) کارت یا شبایی می‌شه که مال فروشگاه نیست؛ فرستاده نشد و به صاحب فروشگاه خبر داده شد');
    }
    q('INSERT INTO team_digits (owner_id, conv, digits, at) VALUES (?, ?, ?, ?)', [$owner, $conv, encrypt_secret(implode(' x ', digit_pieces($text))), now()]);
}

/** The numbers written in a photo (null: it couldn't be read). Costs the shop nothing. */
function look_photo(int $owner, string $file): ?array
{
    foreach (['crypto', 'ai', 'assistant', 'seller_see'] as $x) require_once __DIR__ . "/$x.php";
    $pic = see_data($file, 1400);
    if ($pic === null) return null;
    if (!empty($GLOBALS['look_fake'])) return ($GLOBALS['look_fake'])($pic);
    $mm = assistant_model('vision');
    if (!$mm) return null;
    [$model, $key] = $mm;
    [$st, $b] = http_json('POST', assistant_url((string)$model['provider']), ['model' => $model['id'], 'max_tokens' => 400,
        'messages' => [['role' => 'user', 'content' => [['type' => 'text', 'text' => LOOK_WORDS], ['type' => 'image_url', 'image_url' => ['url' => $pic]]]]]], ['Authorization: Bearer ' . $key]);
    if ($st !== 200) {
        assistant_log_error('card look ' . $model['provider'] . '/' . $model['id'] . ' — ' . ai_err($st, $b));
        return null;
    }
    try {
        q('INSERT INTO ai_log (user_id, at, feature, model, tokens_in, tokens_out, n) VALUES (?, NOW(), ?, ?, ?, ?, 1)',
            [$owner, 'cardlook', $model['id'], (int)($b['usage']['prompt_tokens'] ?? 0), (int)($b['usage']['completion_tokens'] ?? 0)]);
    } catch (Throwable $e) {
    }
    $j = preg_match('/\{.*\}/su', (string)($b['choices'][0]['message']['content'] ?? ''), $x) ? json_decode($x[0], true) : null;
    return is_array($j) && isset($j['numbers']) ? $j : null;
}

function holds_routes(string $method, string $path, array $me, array $shop, array $b): void
{
    $m = $shop['_member'] ?? null;
    $owner = (int)$shop['id'];
    $s = fn(string $k, int $n) => mb_substr(trim(is_scalar($b[$k] ?? null) ? (string)$b[$k] : ''), 0, $n);
    $what = fn(string $k) => ['photo' => 'عکس', 'voice' => 'ویس', 'video' => 'ویدیو', 'file' => 'فایل'][$k] ?? 'فایل';

    if ($method === 'POST' && $path === '/team/look') {
        if (!$m) out(200, ['read' => false, 'text' => '', 'card' => false]);
        if (!rate_ok('look:' . $owner, LOOK_DAILY, 86400) || rate_over('lookm:' . $me['id'], 40, 600)) out(200, ['read' => false, 'text' => '', 'card' => false]);
        rate_ok('lookm:' . $me['id'], 40, 600);
        $raw = base64_decode((string)($b['pic'] ?? ''), true);
        if ($raw === false || $raw === '' || strlen($raw) > 6 * 1048576) fail(422, 'bad_input', 'عکس باز نشد');
        $tmp = tempnam(sys_get_temp_dir(), 'inzo-look');
        try {
            file_put_contents($tmp, $raw);
            $j = look_photo($owner, $tmp);
        } catch (Throwable $e) {
            error_log('inzo look: ' . $e->getMessage());
            $j = null;
        } finally {
            @unlink($tmp);
        }
        $lines = array_filter((array)($j['numbers'] ?? []), 'is_scalar');
        out(200, ['read' => $j !== null, 'text' => mb_substr(implode("\n", array_map('strval', $lines)), 0, 2000), 'card' => !empty($j['bankcard'])]);
    }

    if ($method === 'POST' && $path === '/team/unread') {
        if ($m) {
            $k = $what($s('kind', 10));
            team_log($owner, (int)$me['id'], (string)$m['name'], 'media_unread', $k . ' · ' . $s('customer', 60));
            owner_alert($owner, 'unread' . $m['id'], '👀 ' . $k . 'ی که اینزو نتونست بخونه', $m['name'] . ' برای «' . $s('customer', 60) . '» یه ' . $k . ' فرستاد که نوشته‌ها یا حرف‌هاش خونده نشد. اگه لازمه، خودت یه نگاه بهش بنداز.', 3600);
        }
        out(200, ['ok' => true]);
    }

    if ($method === 'POST' && $path === '/team/hold') {
        if (!$m) fail(403, 'no_permission', 'این برای اعضای تیمه');
        $mid = $s('mid', 60);
        $kind = $s('kind', 10);
        if ($mid === '' || !in_array($kind, ['photo', 'voice', 'video', 'file'], true)) fail(422, 'bad_input', 'درخواست درست نیست');
        if ((int)val("SELECT COUNT(*) FROM team_holds WHERE member_id = ? AND state = 'wait'", [$m['id']]) >= 30) fail(429, 'limit', 'خیلی از پیام‌هات منتظر تأیید مونده');
        $pic = (string)(is_string($b['pic'] ?? null) ? $b['pic'] : '');
        if (strlen($pic) > 400000 || base64_decode($pic, true) === false) $pic = '';
        q('INSERT IGNORE INTO team_holds (owner_id, member_id, mid, kind, tail, customer, seen, pic, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [$owner, $m['id'], $mid, $kind, $s('tail', 40), $s('customer', 80), $s('seen', 600), $pic ?: null, now()]);
        team_log($owner, (int)$me['id'], (string)$m['name'], 'media_hold', $what($kind) . ' · ' . $s('customer', 60));
        owner_alert($owner, 'hold' . $m['id'], '✋ یه ' . $what($kind) . ' منتظر تأیید توئه', $m['name'] . ' خواست برای «' . $s('customer', 60) . '» ' . $what($kind) . 'ی بفرسته که انگار توش شماره کارت هست. تا از «تیم» تأییدش نکنی، نمی‌ره.', 120);
        out(200, ['ok' => true]);
    }

    if ($method === 'GET' && $path === '/team/holds') {
        if ($m) {
            $l = q('SELECT mid, state FROM team_holds WHERE member_id = ? AND at > ?', [$m['id'], date('Y-m-d H:i:s', time() - 3 * 86400)])->fetchAll();
            out(200, ['list' => array_map(fn($r) => ['mid' => $r['mid'], 'state' => $r['state']], $l)]);
        }
        $l = q("SELECT h.*, t.name FROM team_holds h LEFT JOIN team_members t ON t.id = h.member_id WHERE h.owner_id = ? AND h.state = 'wait' ORDER BY h.id DESC LIMIT 50", [$owner])->fetchAll();
        out(200, ['list' => array_map(fn($r) => ['id' => (string)$r['id'], 'who' => (string)$r['name'], 'kind' => $r['kind'], 'tail' => $r['tail'], 'customer' => $r['customer'],
            'seen' => (string)$r['seen'], 'pic' => $r['pic'], 'at' => date('c', strtotime((string)$r['at']))], $l)]);
    }

    if ($method === 'POST' && $path === '/team/hold/decide') {
        team_need($shop, 'owner');
        $ok = !empty($b['ok']);
        $h = row('SELECT h.*, t.name FROM team_holds h LEFT JOIN team_members t ON t.id = h.member_id WHERE h.id = ? AND h.owner_id = ?', [(int)($b['id'] ?? 0), $owner]);
        if (!$h) fail(404, 'not_found', 'پیدا نشد');
        $won = q("UPDATE team_holds SET state = ?, done_at = ?, pic = NULL, seen = NULL WHERE id = ? AND state = 'wait'", [$ok ? 'yes' : 'no', now(), $h['id']])->rowCount() > 0;
        if ($won) team_log($owner, (int)$me['id'], 'صاحب فروشگاه', $ok ? 'media_ok' : 'media_no', $what((string)$h['kind']) . ' · ' . $h['name'] . ' · ' . $h['customer']);
        out(200, ['ok' => true]);
    }
}

/** Nothing of this is kept longer than it's needed. */
function holds_cron(): int
{
    q('DELETE FROM team_digits WHERE at < ?', [date('Y-m-d H:i:s', time() - 3600)]);
    return q('DELETE FROM team_holds WHERE at < ?', [date('Y-m-d H:i:s', time() - 7 * 86400)])->rowCount();
}
