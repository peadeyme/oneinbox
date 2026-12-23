<?php
declare(strict_types=1);

/**
 * Inzo to Inzo — shops talking to shops (0.49).
 *
 * Privacy (lawyer's advice, 2026-12-06): we keep who wrote to whom and when, and when
 * each shop was last online. What they wrote is encrypted on the phone with the chat's
 * key; the server stores only that locked text. Each chat's key is kept locked with the
 * server's master key (the same one as sync, apart from the database) so a new phone
 * gets its history back with just the number and code. The panel has no way to read
 * chats; every time a key is handed out it is written down (sync_key_log, what 'net').
 *
 * A report: the server opens only the reported message (and the earlier ones the
 * reporter chose to add), checks it really is what the other shop sent, and keeps
 * that text for the panel. Nothing else is ever opened.
 *
 *   GET  /net/me                     my Inzo ID (null until made)
 *   PUT  /net/me                     {handle, title, bio, listed, kind, city}
 *   GET  /net/find?q=                shops in the directory (or one exact @handle)
 *   POST /net/request {handle}       ask to connect
 *   POST /net/answer {id, accept}    accept / decline a request
 *   POST /net/block {id, on}         block / unblock
 *   GET  /net/sync?after=&keys=      my chats + new messages (+ chat keys when asked)
 *   POST /net/send {link, kind, body, media?}
 *   POST /net/read {link, upTo}
 *   POST /net/delete {id}            my own message, for both
 *   POST /net/media?link=            upload an encrypted file → {id}
 *   GET  /net/media/{id}             download it (only the two shops of its chat)
 *   POST /net/report {id, reason, note, context:[ids]}
 *   POST /net/adopt {link, product}  "I added your product" (only ids: for price updates)
 */

const NET_KINDS = ['text', 'photo', 'voice', 'product', 'catalog', 'price', 'file'];
const NET_RESERVED = ['inzo', 'admin', 'support', 'help', 'official', 'team', 'inzochat', 'pedicode', 'api', 'shop', 'root', 'system'];
const NET_REASONS = ['spam', 'scam', 'abuse', 'illegal', 'fake', 'other'];

function net_media_dir(): string
{
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/net';
    if (!is_dir($d)) {
        @mkdir($d, 0700, true);
        @file_put_contents($d . '/.htaccess', "Require all denied\nDeny from all\n");
    }
    return $d;
}

function net_profile(int $uid): ?array
{
    return row('SELECT * FROM net_profiles WHERE user_id = ?', [$uid]);
}

function net_profile_json(?array $p, ?array $u = null, bool $seen = false): ?array
{
    if (!$p) return null;
    $j = [
        'id' => (string)$p['user_id'],
        'handle' => (string)$p['handle'],
        'title' => (string)$p['title'],
        'bio' => (string)($p['bio'] ?? ''),
        'kind' => (string)($p['kind'] ?? 'shop'),
        'city' => (string)($p['city'] ?? ''),
        'listed' => (bool)$p['listed'],
    ];
    if ($seen && $u) $j['seen'] = !empty($u['last_seen']) ? date('c', strtotime((string)$u['last_seen'])) : null;
    return $j;
}

/** Whether this shop may start chats / send messages right now ('' = yes, else why not). */
function net_blocked_reason(array $u): string
{
    if (!empty($u['net_banned'])) return 'دسترسی‌ت به ارتباط با فروشگاه‌ها به‌خاطر گزارش‌ها بسته شده؛ با پشتیبانی اینزو در تماس باش';
    if (!empty($u['net_limited_until']) && strtotime((string)$u['net_limited_until']) > time()) {
        return 'تا ' . jdate_short(date('Y-m-d', strtotime((string)$u['net_limited_until']))) . ' نمی‌تونی پیام یا درخواست تازه بفرستی (به‌خاطر گزارش‌ها)';
    }
    return '';
}

function net_link_of(int $uid, int $id): array
{
    $l = row('SELECT * FROM net_links WHERE id = ? AND (a_id = ? OR b_id = ?)', [$id, $uid, $uid]);
    if (!$l) fail(404, 'not_found', 'این گفتگو پیدا نشد');
    return $l;
}

function net_peer(array $l, int $uid): int
{
    return (int)$l['a_id'] === $uid ? (int)$l['b_id'] : (int)$l['a_id'];
}

/** A message's locked body → its JSON (null when it doesn't open). Only for reports. */
function net_open(array $l, string $body): ?array
{
    $key = sync_unwrap($l['chat_key'] ?? null);
    $raw = base64_decode($body, true);
    if (!$key || $raw === false || strlen($raw) < 29) return null;
    $p = openssl_decrypt(substr($raw, 12, -16), 'aes-256-gcm', $key, OPENSSL_RAW_DATA, substr($raw, 0, 12), substr($raw, -16));
    if ($p === false) return null;
    $j = json_decode($p, true);
    return is_array($j) ? $j : null;
}

/** What a reported message said, in one line for the panel. */
function net_text_of(?array $j, string $kind): string
{
    if (!$j) return '(باز نشد)';
    $t = trim((string)($j['t'] ?? ''));
    $p = is_array($j['p'] ?? null) ? $j['p'] : null;
    return match ($kind) {
        'product' => '🛍 ' . (string)($p['name'] ?? '') . ' — ' . number_format((int)($p['price'] ?? 0)) . ' تومان' . ($t !== '' ? "\n" . $t : ''),
        'catalog' => '📚 کاتالوگ ' . count((array)($j['items'] ?? [])) . ' محصول' . ($t !== '' ? "\n" . $t : ''),
        'photo' => '🖼 عکس' . ($t !== '' ? ': ' . $t : ''),
        'voice' => '🎤 ویس',
        'price' => '💲 تغییر قیمت ' . (string)($p['name'] ?? ''),
        default => $t,
    };
}

function net_link_json(array $l, int $uid, bool $withKey, array $u): array
{
    $peerId = net_peer($l, $uid);
    $peer = net_profile($peerId);
    $pu = user_by_id($peerId);
    $read = (int)(val('SELECT last_read FROM net_reads WHERE link_id = ? AND user_id = ?', [$l['id'], $uid]) ?? 0);
    $peerRead = (int)(val('SELECT last_read FROM net_reads WHERE link_id = ? AND user_id = ?', [$l['id'], $peerId]) ?? 0);
    $unread = (int)val('SELECT COUNT(*) FROM net_messages WHERE link_id = ? AND sender_id <> ? AND id > ? AND deleted = 0', [$l['id'], $uid, $read]);
    $status = (string)$l['status'];
    $dir = $status === 'pending' ? ((int)$l['from_id'] === $uid ? 'out' : 'in') : '';
    $j = [
        'id' => (int)$l['id'],
        'status' => $status, // pending | accepted | declined | blocked
        'dir' => $dir,
        'blockedByMe' => (int)($l['blocked_by'] ?? 0) === $uid,
        'peer' => net_profile_json($peer, $status === 'accepted' ? $pu : null, $status === 'accepted') ?? ['id' => (string)$peerId, 'handle' => '', 'title' => 'فروشگاه', 'bio' => '', 'kind' => 'shop', 'city' => '', 'listed' => false],
        'unread' => $unread,
        'peerRead' => $peerRead,
        'at' => date('c', strtotime((string)($l['last_at'] ?? $l['created_at']))),
        'note' => (string)($l['note'] ?? ''),
    ];
    if ($withKey && $status === 'accepted' || $withKey && $status === 'blocked') {
        $k = sync_unwrap($l['chat_key'] ?? null);
        if ($k) $j['key'] = base64_encode($k);
    }
    return $j;
}

function net_routes(string $method, string $path): void
{
    if (!str_starts_with($path, '/net/')) return;
    $u = need_shop();
    $uid = (int)$u['id'];
    // shops talk to shops: not in personal mode
    if (($u['mode'] ?? 'business') === 'personal') fail(403, 'business_only', 'اینزو به اینزو فقط در حالت کسب‌وکار هست');
    if (!empty($u['_member'])) {
        // the team chats on the shop's behalf; only the owner sets up the shop's ID
        if (in_array($path, ['/net/me'], true) && $method === 'PUT') team_need($u, 'owner');
        // … and only whoever answers customers writes or deletes there
        if ($method !== 'GET') team_need($u, $path === '/net/delete' ? 'delete' : 'reply');
        elseif ($path !== '/net/me' && !array_intersect(['reply', 'allChats'], team_perms($u['_member']))) team_need($u, 'reply');
    }

    if ($path === '/net/me' && $method === 'GET') {
        $p = net_profile($uid);
        $sug = '';
        if (!$p) {
            $sub = (string)(val('SELECT sub FROM shops WHERE owner_id = ?', [$uid]) ?? '');
            if ($sub !== '' && !row('SELECT user_id FROM net_profiles WHERE handle = ?', [$sub])) $sug = $sub;
        }
        out(200, ['me' => net_profile_json($p), 'suggest' => $sug, 'limit' => net_blocked_reason($u)]);
    }

    if ($path === '/net/me' && $method === 'PUT') {
        $b = body();
        $h = strtolower(trim((string)($b['handle'] ?? ''), " @\t\n"));
        if (!preg_match('/^[a-z][a-z0-9_.]{3,29}$/', $h) || str_ends_with($h, '.') || str_contains($h, '..')) {
            fail(422, 'bad_handle', 'شناسه باید ۴ تا ۳۰ حرف انگلیسی کوچک، عدد، نقطه یا _ باشه و با حرف شروع بشه');
        }
        foreach (NET_RESERVED as $r) {
            if ($h === $r || str_starts_with($h, $r . '.') || str_starts_with($h, $r . '_')) fail(422, 'reserved', 'این شناسه رزرو شده؛ یه شناسه‌ی دیگه انتخاب کن');
        }
        $other = val('SELECT user_id FROM net_profiles WHERE handle = ? AND user_id <> ?', [$h, $uid]);
        if ($other) fail(409, 'taken', 'این شناسه مال یه فروشگاه دیگه‌ست');
        $title = mb_substr(trim((string)($b['title'] ?? '')), 0, 80);
        if ($title === '') fail(422, 'no_title', 'اسم فروشگاه لازمه');
        $kind = in_array($b['kind'] ?? 'shop', ['shop', 'wholesale', 'both'], true) ? (string)($b['kind'] ?? 'shop') : 'shop';
        q('INSERT INTO net_profiles (user_id, handle, title, bio, listed, kind, city, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
           ON DUPLICATE KEY UPDATE handle = VALUES(handle), title = VALUES(title), bio = VALUES(bio), listed = VALUES(listed), kind = VALUES(kind), city = VALUES(city), updated_at = VALUES(updated_at)',
            [$uid, $h, $title, mb_substr(trim((string)($b['bio'] ?? '')), 0, 300), !empty($b['listed']) ? 1 : 0, $kind, mb_substr(trim((string)($b['city'] ?? '')), 0, 40), now(), now()]);
        out(200, ['me' => net_profile_json(net_profile($uid))]);
    }

    if ($path === '/net/find' && $method === 'GET') {
        $q = trim((string)($_GET['q'] ?? ''));
        $h = strtolower(ltrim($q, '@'));
        $list = [];
        $seen = [];
        if ($h !== '') {
            $exact = row('SELECT p.* FROM net_profiles p JOIN users u ON u.id = p.user_id WHERE p.handle = ? AND p.user_id <> ? AND COALESCE(u.net_banned, 0) = 0', [$h, $uid]);
            if ($exact) {
                $list[] = net_profile_json($exact);
                $seen[(int)$exact['user_id']] = true;
            }
        }
        $like = '%' . str_replace(['%', '_'], ['\\%', '\\_'], $q) . '%';
        $rows = q("SELECT p.* FROM net_profiles p JOIN users u ON u.id = p.user_id
                   WHERE p.listed = 1 AND p.user_id <> ? AND COALESCE(u.net_banned, 0) = 0 AND (? = '' OR p.handle LIKE ? OR p.title LIKE ? OR p.city LIKE ?)
                   ORDER BY p.updated_at DESC LIMIT 30", [$uid, $q, $like, $like, $like])->fetchAll();
        foreach ($rows as $r) {
            if (isset($seen[(int)$r['user_id']])) continue;
            $list[] = net_profile_json($r);
        }
        out(200, ['list' => $list]);
    }

    if ($path === '/net/request' && $method === 'POST') {
        $why = net_blocked_reason($u);
        if ($why !== '') fail(403, 'net_limited', $why);
        if (!net_profile($uid)) fail(409, 'no_profile', 'اول شناسه‌ی اینزوی فروشگاهت رو بساز');
        $h = strtolower(trim((string)(body()['handle'] ?? ''), " @"));
        $p = row('SELECT * FROM net_profiles WHERE handle = ?', [$h]);
        if (!$p || (int)$p['user_id'] === $uid) fail(404, 'not_found', 'فروشگاهی با این شناسه پیدا نشد');
        $pu = user_by_id((int)$p['user_id']);
        if (!$pu || !empty($pu['net_banned'])) fail(404, 'not_found', 'فروشگاهی با این شناسه پیدا نشد');
        $a = min($uid, (int)$p['user_id']);
        $bb = max($uid, (int)$p['user_id']);
        $l = row('SELECT * FROM net_links WHERE a_id = ? AND b_id = ?', [$a, $bb]);
        // too many fresh requests in a day: slow down (spam)
        $today = (int)val("SELECT COUNT(*) FROM net_links WHERE from_id = ? AND created_at > ?", [$uid, date('Y-m-d H:i:s', time() - 86400)]);
        if ($today >= 30) fail(429, 'too_many', 'امروز درخواست زیادی فرستادی؛ فردا دوباره امتحان کن');
        $note = mb_substr(trim((string)(body()['note'] ?? '')), 0, 200);
        if ($l) {
            if ($l['status'] === 'blocked') fail(403, 'blocked', 'امکان ارتباط با این فروشگاه نیست');
            if ($l['status'] === 'accepted') out(200, ['link' => net_link_json($l, $uid, false, $u)]);
            // they asked me first: this is a yes
            if ($l['status'] === 'pending' && (int)$l['from_id'] !== $uid) {
                q("UPDATE net_links SET status = 'accepted', answered_at = ?, last_at = ? WHERE id = ?", [now(), now(), $l['id']]);
            } else {
                q("UPDATE net_links SET status = 'pending', from_id = ?, note = ?, created_at = ?, last_at = ? WHERE id = ?", [$uid, $note, now(), now(), $l['id']]);
            }
        } else {
            q("INSERT INTO net_links (a_id, b_id, from_id, status, chat_key, note, created_at, last_at) VALUES (?, ?, ?, 'pending', ?, ?, ?, ?)",
                [$a, $bb, $uid, sync_wrap(random_bytes(32)), $note, now(), now()]);
        }
        $l = row('SELECT * FROM net_links WHERE a_id = ? AND b_id = ?', [$a, $bb]);
        out(200, ['link' => net_link_json($l, $uid, false, $u)]);
    }

    if ($path === '/net/answer' && $method === 'POST') {
        $b = body();
        $l = net_link_of($uid, (int)($b['id'] ?? 0));
        if ($l['status'] !== 'pending' || (int)$l['from_id'] === $uid) fail(409, 'not_pending', 'این درخواست دیگه منتظر جواب نیست');
        $yes = !empty($b['accept']);
        q('UPDATE net_links SET status = ?, answered_at = ?, last_at = ? WHERE id = ?', [$yes ? 'accepted' : 'declined', now(), now(), $l['id']]);
        $l = net_link_of($uid, (int)$l['id']);
        out(200, ['link' => net_link_json($l, $uid, $yes, $u)]);
    }

    if ($path === '/net/block' && $method === 'POST') {
        $b = body();
        $l = net_link_of($uid, (int)($b['id'] ?? 0));
        if (!empty($b['on'])) {
            q("UPDATE net_links SET status = 'blocked', blocked_by = ? WHERE id = ?", [$uid, $l['id']]);
        } else {
            if ((int)($l['blocked_by'] ?? 0) !== $uid) fail(403, 'not_yours', 'این ارتباط رو طرف مقابل بسته');
            q("UPDATE net_links SET status = IF(answered_at IS NULL, 'declined', 'accepted'), blocked_by = NULL WHERE id = ?", [$l['id']]);
        }
        out(200, ['link' => net_link_json(net_link_of($uid, (int)$l['id']), $uid, false, $u)]);
    }

    if ($path === '/net/sync' && $method === 'GET') {
        $after = max(0, (int)($_GET['after'] ?? 0));
        $keys = !empty($_GET['keys']);
        $links = q("SELECT * FROM net_links WHERE (a_id = ? OR b_id = ?) AND NOT (status = 'declined' AND from_id <> ?) ORDER BY last_at DESC LIMIT 500", [$uid, $uid, $uid])->fetchAll();
        $ids = array_map(fn($l) => (int)$l['id'], $links);
        $msgs = [];
        $more = false;
        if ($ids) {
            $in = implode(',', $ids);
            $rows = q("SELECT m.* FROM net_messages m JOIN net_links l ON l.id = m.link_id
                       WHERE m.link_id IN ($in) AND m.id > ? AND l.status IN ('accepted', 'blocked') ORDER BY m.id ASC LIMIT 301", [$after])->fetchAll();
            $more = count($rows) > 300;
            foreach (array_slice($rows, 0, 300) as $m) {
                $msgs[] = [
                    'id' => (int)$m['id'], 'link' => (int)$m['link_id'], 'mine' => (int)$m['sender_id'] === $uid, 'kind' => (string)$m['kind'],
                    'body' => (int)$m['deleted'] ? null : (string)$m['body'], 'media' => (int)$m['deleted'] ? null : $m['media'],
                    'deleted' => (bool)$m['deleted'], 'at' => date('c', strtotime((string)$m['created_at'])),
                ];
            }
        }
        if ($keys) sync_key_log($uid, $u, 'net');
        out(200, [
            'me' => net_profile_json(net_profile($uid)),
            'limit' => net_blocked_reason($u),
            'links' => array_map(fn($l) => net_link_json($l, $uid, $keys, $u), $links),
            'messages' => $msgs,
            'more' => $more,
            // edits that arrived since: deletions of older messages
            'gone' => $ids ? array_map('intval', array_column(q('SELECT id FROM net_messages WHERE link_id IN (' . implode(',', $ids) . ') AND deleted = 1 AND deleted_at > ?', [date('Y-m-d H:i:s', time() - 7 * 86400)])->fetchAll(), 'id')) : [],
        ]);
    }

    if ($path === '/net/send' && $method === 'POST') {
        $why = net_blocked_reason($u);
        if ($why !== '') fail(403, 'net_limited', $why);
        $b = body();
        $l = net_link_of($uid, (int)($b['link'] ?? 0));
        if ($l['status'] !== 'accepted') fail(403, 'not_linked', $l['status'] === 'blocked' ? 'این ارتباط بسته شده' : 'هنوز درخواستت قبول نشده');
        $kind = in_array($b['kind'] ?? '', NET_KINDS, true) ? (string)$b['kind'] : 'text';
        $body = (string)($b['body'] ?? '');
        if ($body === '' || strlen($body) > 600000 || base64_decode($body, true) === false) fail(422, 'bad_body', 'پیام درست فرستاده نشد');
        $media = null;
        if (!empty($b['media'])) {
            $media = (string)$b['media'];
            if (!row('SELECT id FROM net_media WHERE id = ? AND link_id = ? AND owner_id = ?', [$media, $l['id'], $uid])) fail(422, 'bad_media', 'فایل پیدا نشد؛ دوباره بفرست');
        }
        // the same message twice (a retry after a dropped line): once
        $cid = mb_substr((string)($b['cid'] ?? ''), 0, 40);
        if ($cid !== '') {
            $dup = row('SELECT * FROM net_messages WHERE link_id = ? AND sender_id = ? AND cid = ?', [$l['id'], $uid, $cid]);
            if ($dup) out(200, ['id' => (int)$dup['id'], 'at' => date('c', strtotime((string)$dup['created_at']))]);
        }
        q('INSERT INTO net_messages (link_id, sender_id, kind, body, media, cid, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)', [$l['id'], $uid, $kind, $body, $media, $cid ?: null, now()]);
        $id = (int)db()->lastInsertId();
        q('UPDATE net_links SET last_at = ? WHERE id = ?', [now(), $l['id']]);
        q('INSERT INTO net_reads (link_id, user_id, last_read) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE last_read = GREATEST(last_read, VALUES(last_read))', [$l['id'], $uid, $id]);
        out(200, ['id' => $id, 'at' => date('c')]);
    }

    if ($path === '/net/read' && $method === 'POST') {
        $b = body();
        $l = net_link_of($uid, (int)($b['link'] ?? 0));
        q('INSERT INTO net_reads (link_id, user_id, last_read) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE last_read = GREATEST(last_read, VALUES(last_read))', [$l['id'], $uid, max(0, (int)($b['upTo'] ?? 0))]);
        out(200, ['ok' => true]);
    }

    if ($path === '/net/delete' && $method === 'POST') {
        $m = row('SELECT * FROM net_messages WHERE id = ? AND sender_id = ?', [(int)(body()['id'] ?? 0), $uid]);
        if (!$m) fail(404, 'not_found', 'پیام پیدا نشد');
        // a reported message stays for the report (only the panel's copy of it)
        q('UPDATE net_messages SET deleted = 1, deleted_at = ?, body = IF(id IN (SELECT message_id FROM net_reports), body, \'\') WHERE id = ?', [now(), $m['id']]);
        if ($m['media'] && !row('SELECT id FROM net_reports WHERE message_id = ?', [$m['id']])) {
            @unlink(net_media_dir() . '/' . $m['media']);
            q('DELETE FROM net_media WHERE id = ?', [$m['media']]);
        }
        out(200, ['ok' => true]);
    }

    if ($path === '/net/media' && $method === 'POST') {
        $why = net_blocked_reason($u);
        if ($why !== '') fail(403, 'net_limited', $why);
        $l = net_link_of($uid, (int)($_GET['link'] ?? ($_POST['link'] ?? 0)));
        if ($l['status'] !== 'accepted') fail(403, 'not_linked', 'هنوز درخواستت قبول نشده');
        $f = $_FILES['file'] ?? null;
        if (!$f || ($f['error'] ?? 1) !== UPLOAD_ERR_OK) fail(422, 'no_file', 'فایل نرسید');
        $size = (int)$f['size'];
        if ($size <= 28 || $size > 25 * 1024 * 1024) fail(413, 'too_big', 'فایل تا ۲۵ مگ');
        $id = random_token(20);
        if (!move_uploaded_file((string)$f['tmp_name'], net_media_dir() . '/' . $id)) fail(500, 'store_failed', 'فایل ذخیره نشد');
        q('INSERT INTO net_media (id, link_id, owner_id, size, created_at) VALUES (?, ?, ?, ?, ?)', [$id, $l['id'], $uid, $size, now()]);
        out(200, ['id' => $id]);
    }

    if (preg_match('#^/net/media/([A-Za-z0-9_-]{10,40})$#', $path, $mm) && $method === 'GET') {
        $md = row('SELECT * FROM net_media WHERE id = ?', [$mm[1]]);
        if (!$md) fail(404, 'not_found', 'فایل پیدا نشد');
        net_link_of($uid, (int)$md['link_id']);
        $file = net_media_dir() . '/' . $md['id'];
        if (!is_file($file)) fail(404, 'not_found', 'فایل پیدا نشد');
        header('Content-Type: application/octet-stream');
        header('Content-Length: ' . filesize($file));
        header('Cache-Control: private, max-age=31536000');
        readfile($file);
        exit;
    }

    if ($path === '/net/report' && $method === 'POST') {
        $b = body();
        $m = row('SELECT * FROM net_messages WHERE id = ?', [(int)($b['id'] ?? 0)]);
        if (!$m || (int)$m['sender_id'] === $uid) fail(404, 'not_found', 'پیام پیدا نشد');
        $l = net_link_of($uid, (int)$m['link_id']);
        if (row('SELECT id FROM net_reports WHERE message_id = ? AND reporter_id = ?', [$m['id'], $uid])) out(200, ['ok' => true, 'again' => true]);
        $reason = in_array($b['reason'] ?? '', NET_REASONS, true) ? (string)$b['reason'] : 'other';
        // only this message (and the earlier ones the reporter picked from the same chat) is opened
        $j = net_open($l, (string)$m['body']);
        $text = net_text_of($j, (string)$m['kind']);
        $ctx = [];
        foreach (array_slice(array_map('intval', (array)($b['context'] ?? [])), 0, 10) as $cid) {
            $c = row('SELECT * FROM net_messages WHERE id = ? AND link_id = ? AND id < ? AND deleted = 0', [$cid, $l['id'], $m['id']]);
            if (!$c) continue;
            $ctx[] = ['id' => (int)$c['id'], 'mine' => (int)$c['sender_id'] === $uid, 'at' => date('c', strtotime((string)$c['created_at'])), 'text' => net_text_of(net_open($l, (string)$c['body']), (string)$c['kind'])];
        }
        q('INSERT INTO net_reports (message_id, link_id, reporter_id, reported_id, reason, note, text, verified, context, status, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)', [
            $m['id'], $l['id'], $uid, (int)$m['sender_id'], $reason, mb_substr(trim((string)($b['note'] ?? '')), 0, 500),
            $text, $j ? 1 : 0, $ctx ? json_encode($ctx, JSON_UNESCAPED_UNICODE) : null, 'open', now(),
        ]);
        sync_key_log($uid, $u, 'report');
        // block too, if they asked
        if (!empty($b['block'])) q("UPDATE net_links SET status = 'blocked', blocked_by = ? WHERE id = ?", [$uid, $l['id']]);
        out(200, ['ok' => true]);
    }

    if ($path === '/net/adopt' && $method === 'POST') {
        $b = body();
        $l = net_link_of($uid, (int)($b['link'] ?? 0));
        $p = mb_substr((string)($b['product'] ?? ''), 0, 64);
        if ($p === '') fail(422, 'bad', 'محصول مشخص نیست');
        if (!empty($b['off'])) {
            q('DELETE FROM net_adopt WHERE link_id = ? AND product = ? AND adopter_id = ?', [$l['id'], $p, $uid]);
        } else {
            q('INSERT IGNORE INTO net_adopt (link_id, product, adopter_id, created_at) VALUES (?, ?, ?, ?)', [$l['id'], $p, $uid, now()]);
        }
        out(200, ['ok' => true]);
    }

    // which of my chats have added this product of mine (to tell them its new price)
    if ($path === '/net/adopters' && $method === 'GET') {
        $p = mb_substr((string)($_GET['product'] ?? ''), 0, 64);
        $rows = q("SELECT a.link_id FROM net_adopt a JOIN net_links l ON l.id = a.link_id
                   WHERE a.product = ? AND a.adopter_id <> ? AND (l.a_id = ? OR l.b_id = ?) AND l.status = 'accepted'", [$p, $uid, $uid, $uid])->fetchAll();
        out(200, ['links' => array_map(fn($r) => (int)$r['link_id'], $rows)]);
    }

    fail(404, 'not_found', 'پیدا نشد');
}
