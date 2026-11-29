<?php
declare(strict_types=1);

/*
 * The «INZO» chat in the app (the All tab only): the panel's messages to users
 * as bubbles (text, a picture, a button), the user's replies (they go to
 * support as one ticket, and support's answers come back here), and INZO's
 * stories (what's new, for people on a new enough version).
 *
 * Pictures and videos uploaded in the panel live in Inzo's own storage
 * (storage/inzo_media) and are served by GET /inzo/media/{name}.
 */

const INZO_TICKET = 'گفتگو در چت INZO';

function inzo_media_dir(): string
{
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/inzo_media';
    if (!is_dir($d)) @mkdir($d, 0750, true);
    return $d;
}

/** A panel upload (data: URL) → its stored name, e.g. 3f2a….jpg. Images ≤ 6 MB, videos ≤ 20 MB. */
function inzo_media_save(string $data): string
{
    if (!preg_match('#^data:([a-z]+/[a-z0-9.+-]+);base64,#i', $data, $m)) throw new RuntimeException('فایل نامعتبره');
    $mime = strtolower($m[1]);
    $ext = match ($mime) {
        'image/jpeg', 'image/jpg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        'video/mp4' => 'mp4',
        'video/quicktime' => 'mov',
        default => throw new RuntimeException('فقط عکس (jpg/png/webp) یا ویدیو (mp4/mov)'),
    };
    $bin = base64_decode(substr($data, strlen($m[0])), true);
    $video = in_array($ext, ['mp4', 'mov'], true);
    if ($bin === false || $bin === '') throw new RuntimeException('فایل خرابه');
    if (strlen($bin) > ($video ? 20 : 6) * 1024 * 1024) throw new RuntimeException($video ? 'ویدیو باید کمتر از ۲۰ مگابایت باشه' : 'عکس باید کمتر از ۶ مگابایت باشه');
    if (!$video && !@getimagesizefromstring($bin)) throw new RuntimeException('عکس خرابه');
    $name = substr(sha1($bin), 0, 24) . '.' . $ext;
    $path = inzo_media_dir() . '/' . $name;
    if (!is_file($path) && file_put_contents($path, $bin) === false) throw new RuntimeException('ذخیره نشد');
    return $name;
}

/** Where the panel (another address) can show a stored picture. */
function inzo_media_url(string $name): string
{
    return rtrim((string)cfg('api_url', 'https://api.inzochat.ir'), '/') . '/inzo/media/' . $name;
}

/**
 * A link a message or story opens: https://…, inzo://… (a page in the app), or
 * «@inzo.chat» / «instagram:inzo.chat» → that Instagram page.
 */
function inzo_link(string $link): string
{
    $link = trim($link);
    if ($link === '') return '';
    if (preg_match('/^(?:@|instagram:)([A-Za-z0-9._]{1,30})$/', $link, $m)) return 'https://instagram.com/' . $m[1];
    if (!preg_match('#^(https://|inzo://)#', $link) || strlen($link) > 300) err('لینک باید با https:// یا inzo:// شروع بشه (یا ‎@inzo.chat برای اینستاگرام).');
    return $link;
}

function inzo_media_ok(?string $name): bool
{
    return is_string($name) && preg_match('/^[a-f0-9]{24}\.(jpg|png|webp|gif|mp4|mov)$/', $name) === 1;
}

/** Is the app new enough for this (a story about a feature only for those who have it)? */
function inzo_version_ok(?string $min, ?string $have): bool
{
    if ($min === null || $min === '') return true;
    if ($have === null || $have === '') return false;
    return version_compare($have, $min, '>=');
}

/** The open ticket that is this user's INZO chat (made on the first reply). */
function inzo_ticket(int $uid, bool $make): ?int
{
    $id = val('SELECT id FROM tickets WHERE user_id = ? AND subject = ? ORDER BY id DESC LIMIT 1', [$uid, INZO_TICKET]);
    if ($id || !$make) return $id ? (int)$id : null;
    q('INSERT INTO tickets (user_id, subject, status, created_at, updated_at) VALUES (?, ?, ?, ?, ?)', [$uid, INZO_TICKET, 'open', now(), now()]);
    return (int)db()->lastInsertId();
}

function inzo_routes(string $method, string $path): void
{
    // a picture / video of a message or a story (names are random; nothing private is stored here)
    if ($method === 'GET' && preg_match('#^/inzo/media/([a-f0-9]{24}\.[a-z0-9]{3,4})$#', $path, $m)) {
        $f = inzo_media_dir() . '/' . $m[1];
        if (!inzo_media_ok($m[1]) || !is_file($f)) fail(404, 'not_found', 'پیدا نشد');
        $ext = pathinfo($f, PATHINFO_EXTENSION);
        $type = ['jpg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp', 'gif' => 'image/gif', 'mp4' => 'video/mp4', 'mov' => 'video/quicktime'][$ext] ?? 'application/octet-stream';
        header('Content-Type: ' . $type);
        header('Content-Length: ' . filesize($f));
        header('Cache-Control: public, max-age=2592000, immutable');
        readfile($f);
        exit;
    }

    // the INZO chat: the panel's messages + this user's conversation with support there, and the stories
    if ($method === 'GET' && $path === '/inzo') {
        $u = need_user();
        $ver = device_headers()['version'];
        $items = [];
        foreach (q('SELECT m.*, s.at AS seen FROM messages m LEFT JOIN message_seen s ON s.message_id = m.id AND s.user_id = ?
                    WHERE m.active = 1 AND m.starts_at <= ? AND (m.ends_at IS NULL OR m.ends_at > ?) ORDER BY m.starts_at DESC LIMIT 40', [$u['id'], now(), now()]) as $m) {
            if (!audience_has($m, $u) || !inzo_version_ok($m['min_version'] ?? null, $ver)) continue;
            $items[] = [
                'id' => 'm' . $m['id'], 'from' => 'inzo', 'title' => $m['title'], 'text' => $m['body'],
                'image' => inzo_media_ok($m['image'] ?? null) ? $m['image'] : null,
                'link' => $m['link'], 'button' => $m['button'] ?? null,
                'at' => date('c', strtotime((string)$m['starts_at'])), 'seen' => $m['seen'] !== null,
            ];
        }
        $tid = inzo_ticket((int)$u['id'], false);
        if ($tid) {
            foreach (q('SELECT id, from_admin, text, at FROM ticket_msgs WHERE ticket_id = ? ORDER BY id DESC LIMIT 60', [$tid]) as $t) {
                $items[] = ['id' => 't' . $t['id'], 'from' => $t['from_admin'] ? 'inzo' : 'me', 'text' => $t['text'], 'at' => date('c', strtotime((string)$t['at']))];
            }
        }
        usort($items, fn($a, $b) => strcmp($a['at'], $b['at']));
        $stories = [];
        foreach (q('SELECT st.*, s.at AS seen FROM stories st LEFT JOIN story_seen s ON s.story_id = st.id AND s.user_id = ?
                    WHERE st.active = 1 AND st.starts_at <= ? AND (st.ends_at IS NULL OR st.ends_at > ?) ORDER BY st.starts_at ASC LIMIT 20', [$u['id'], now(), now()]) as $s) {
            if (!audience_has($s, $u) || !inzo_version_ok($s['min_version'] ?? null, $ver) || !inzo_media_ok($s['media'])) continue;
            $stories[] = [
                'id' => (int)$s['id'], 'media' => $s['media'], 'video' => (bool)preg_match('/\.(mp4|mov)$/', $s['media']),
                'caption' => $s['caption'], 'link' => $s['link'], 'button' => $s['button'],
                'at' => date('c', strtotime((string)$s['starts_at'])), 'seen' => $s['seen'] !== null,
            ];
        }
        out(200, ['items' => $items, 'stories' => $stories]);
    }

    // the user writes in the INZO chat → support (one ticket for the whole chat)
    if ($method === 'POST' && $path === '/inzo/reply') {
        $u = need_user();
        $text = mb_substr(trim((string)(body()['text'] ?? '')), 0, 4000);
        if ($text === '') fail(422, 'bad_input', 'متن خالیه');
        if ((int)val('SELECT COUNT(*) FROM ticket_msgs tm JOIN tickets t ON t.id = tm.ticket_id WHERE t.user_id = ? AND tm.from_admin = 0 AND tm.at > ?',
                [$u['id'], date('Y-m-d H:i:s', time() - 3600)]) >= 30) fail(429, 'too_many', 'کمی بعد دوباره بنویس');
        $tid = inzo_ticket((int)$u['id'], true);
        q('INSERT INTO ticket_msgs (ticket_id, from_admin, text, at) VALUES (?, 0, ?, ?)', [$tid, $text, now()]);
        q("UPDATE tickets SET status = 'open', updated_at = ? WHERE id = ?", [now(), $tid]);
        out(200, ['id' => 't' . db()->lastInsertId(), 'at' => date('c')]);
    }

    if ($method === 'POST' && preg_match('#^/inzo/seen$#', $path)) {
        $u = need_user();
        foreach (array_slice((array)(body()['ids'] ?? []), 0, 60) as $id) {
            if (preg_match('/^m(\d+)$/', (string)$id, $m)) q('INSERT IGNORE INTO message_seen (message_id, user_id, at) VALUES (?, ?, ?)', [(int)$m[1], $u['id'], now()]);
        }
        out(200, ['ok' => true]);
    }

    // a story was watched / its button tapped (for the panel's numbers)
    if ($method === 'POST' && preg_match('#^/stories/(\d+)/(seen|click)$#', $path, $m)) {
        $u = need_user();
        if ($m[2] === 'seen') {
            q('INSERT IGNORE INTO story_seen (story_id, user_id, at, clicked) VALUES (?, ?, ?, 0)', [(int)$m[1], $u['id'], now()]);
        } else {
            q('INSERT INTO story_seen (story_id, user_id, at, clicked) VALUES (?, ?, ?, 1) ON DUPLICATE KEY UPDATE clicked = 1', [(int)$m[1], $u['id'], now()]);
        }
        out(200, ['ok' => true]);
    }
}
