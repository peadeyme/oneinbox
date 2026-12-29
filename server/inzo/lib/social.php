<?php
declare(strict_types=1);

/*
 * Instagram & WhatsApp for Inzo (through Zernio). Business subscriptions only,
 * one Instagram page and one WhatsApp number per subscription.
 *
 *   GET    /social                         → what is connected, WhatsApp free replies used
 *   POST   /social/connect {platform}      → {url}  (open it; comes back to inzo://social)
 *   POST   /social/disconnect {platform}
 *   GET    /social/conversations?platform= &cursor=
 *   GET    /social/messages?platform= &conv= &cursor=
 *   POST   /social/send {platform, conv, text?, url?, type?}
 *   POST   /social/read {platform, conv}
 *   POST   /social/upload  (multipart: file)   → {url}
 *   GET    /social/events?after=               → new messages / comments since the last call
 *   GET    /social/comments                    → recent comments (all posts) with where they came from
 *   GET    /social/comments/{postId}           → every comment of one post
 *   POST   /social/comments/reply {postId, commentId, text, private}
 *   POST   /social/comments/hide {postId, commentId, hide}
 *   POST   /social/comments/delete {postId, commentId}
 *   GET    /social/media                       → the page's posts, reels and live stories
 *   GET    /social/att?platform=&conv=&msg=&i= → a fresh link for a DM photo / video
 *   GET    /social/lookup?username=            → another business page: profile + posts
 *   GET    /social/tags                        → posts the page is tagged in
 *   GET    /social/stories/{id}/insights       → one live story's numbers
 *   GET    /social/insights                    → page numbers for the Analytics tab (these 30 days and the 30 before)
 *   GET    /social/automations/{id}/people     → who got this rule's DM, when, and why some didn't
 *   GET    /social/automations · POST /social/automations · PATCH|DELETE /social/automations/{id}
 *   GET    /social/settings?platform= · POST /social/settings {platform, welcomeOn, welcomeText}
 *   POST   /hooks/zernio                       → Zernio's webhook (signed)
 */

require_once __DIR__ . '/zernio.php';
require_once __DIR__ . '/meta.php';
require_once __DIR__ . '/seller.php';
require_once __DIR__ . '/mode.php';

const SOCIAL_PLATFORMS = ['instagram', 'whatsapp'];

function social_platform(?string $p): string
{
    $p = (string)$p;
    if (!in_array($p, SOCIAL_PLATFORMS, true)) fail(422, 'bad_platform', 'کانال نامعتبر');
    return $p;
}

function social_feature(string $platform): bool
{
    $v = val('SELECT enabled FROM features WHERE k = ?', [$platform]);
    return $v === null || $v === false ? true : (bool)$v;
}

/**
 * Business mode. Connecting Instagram / WhatsApp and their messages and comments are free,
 * always (0.48): the subscription is only for the extras — publishing, automations.
 */
function social_user(bool $extra = false): array
{
    $u = need_shop();
    if (!zernio_ready() && !meta_ready()) fail(503, 'not_ready', 'این بخش هنوز روی سرور راه‌اندازی نشده');
    if ($extra && !sub_active($u)) fail(402, 'sub_required', 'این قابلیت با اشتراک فعال کار می‌کنه');
    return $u;
}

/** v75: smart DMs, the welcome message and the starter questions belong to a shop: not in personal mode. */
function social_need_business(array $u): void
{
    if (mode_is_personal($u)) fail(403, 'business_only', 'این بخش برای حالت کسب‌وکاره');
}

/** Is this account in personal mode? (webhooks: nothing of the shop answers anyone then) */
function social_is_personal(int $userId): bool
{
    return (string)(val('SELECT mode FROM users WHERE id = ?', [$userId]) ?? '') === 'personal';
}

/**
 * v75: the smart DMs run at Zernio and the starter questions at Instagram, so hiding them in the app
 * isn't enough: in personal mode they're paused there, and what was paused comes back with the shop.
 * users.biz_paused: {"autos": [ids], "ib": bool}; users.biz_sync = 1 until it's done (the cron tries again).
 */
function social_mode_sync(array $u): bool
{
    $uid = (int)$u['id'];
    $done = fn() => q('UPDATE users SET biz_sync = 0 WHERE id = ?', [$uid]) !== null;
    $personal = mode_is_personal($u);
    $was = json_decode((string)($u['biz_paused'] ?? ''), true);
    $was = is_array($was) ? $was + ['autos' => [], 'ib' => false] : ['autos' => [], 'ib' => false];
    $acc = row("SELECT * FROM social_accounts WHERE user_id = ? AND platform = 'instagram' AND status = 'active' ORDER BY id DESC LIMIT 1", [$uid]);
    // (a page on Meta's own API has no such rules there)
    if (!$acc || meta_is($acc) || (string)$acc['zernio_account_id'] === '' || (string)$u['zernio_profile_id'] === '') return $done();
    if (!zernio_ready()) return false;
    zernio_cache_clear(); // the rules as they are this minute
    $keep = function () use (&$was, $uid): void {
        q('UPDATE users SET biz_paused = ? WHERE id = ?', [$was['autos'] || $was['ib'] ? json_encode($was) : null, $uid]);
    };
    $ok = true;
    $aid = rawurlencode((string)$acc['zernio_account_id']);
    $ibs = json_decode((string)(val("SELECT icebreakers FROM social_settings WHERE user_id = ? AND platform = 'instagram'", [$uid]) ?? '[]'), true) ?: [];
    if ($personal) {
        [$st, $j] = zernio('GET', '/comment-automations', ['profileId' => $u['zernio_profile_id'], 'accountId' => $acc['zernio_account_id']]);
        if ($st >= 400) $ok = false;
        else foreach (zlist($j, ['automations', 'data']) as $x) {
            if (!is_array($x) || (zpick($x, 'isActive', 'active') ?? true) === false) continue;
            $id = (string)zpick($x, 'id', '_id');
            if ($id === '') continue;
            // written down first: if the answer gets lost, it still comes back later
            if (!in_array($id, $was['autos'], true)) $was['autos'][] = $id;
            $keep();
            [$s2] = zernio('PATCH', '/comment-automations/' . rawurlencode($id), [], ['isActive' => false]);
            if ($s2 >= 400 && $s2 !== 404) $ok = false;
        }
        if ($ibs) {
            [$s3] = zernio('DELETE', "/accounts/$aid/instagram-ice-breakers");
            if ($s3 >= 400 && $s3 !== 404) $ok = false;
            else $was['ib'] = true;
        }
    } else {
        $left = [];
        foreach ($was['autos'] as $id) {
            // its own time ran out meanwhile: it stays off
            if ((int)(val('SELECT ended FROM social_automation_meta WHERE user_id = ? AND zid = ?', [$uid, $id]) ?? 0) === 1) continue;
            [$s2] = zernio('PATCH', '/comment-automations/' . rawurlencode((string)$id), [], ['isActive' => true]);
            if ($s2 >= 400 && $s2 !== 404) $left[] = $id;
        }
        $was['autos'] = $left;
        if ($left) $ok = false;
        if ($was['ib'] && $ibs) {
            $q = [];
            foreach (array_values($ibs) as $i => $x) $q[] = ['question' => $x['q'], 'payload' => 'INZO_IB_' . $i];
            [$s3] = zernio('PUT', "/accounts/$aid/instagram-ice-breakers", [], ['ice_breakers' => $q]);
            if ($s3 >= 400) $ok = false;
            else $was['ib'] = false;
        } else {
            $was['ib'] = false;
        }
    }
    $keep();
    zernio_cache_clear();
    return $ok ? $done() : false;
}

/** Every minute: switches whose pages weren't reached the first time. */
function social_mode_cron(): int
{
    $n = 0;
    foreach (q('SELECT * FROM users WHERE biz_sync = 1 AND deleted_at IS NULL ORDER BY RAND() LIMIT 5')->fetchAll() as $u) {
        try {
            if (social_mode_sync($u)) $n++;
        } catch (Throwable $e) {
            error_log('inzo mode sync ' . $u['id'] . ': ' . $e->getMessage());
        }
    }
    return $n;
}

function social_account(int $userId, string $platform): ?array
{
    return row("SELECT * FROM social_accounts WHERE user_id = ? AND platform = ? AND status = 'active'", [$userId, $platform]);
}

function social_need_account(array $u, string $platform): array
{
    $a = social_account((int)$u['id'], $platform);
    if (!$a) fail(409, 'not_connected', $platform === 'instagram' ? 'اینستاگرام وصل نیست' : 'واتس‌اپ وصل نیست');
    return $a;
}

function social_account_json(?array $a, bool $member = false): ?array
{
    if (!$a) return null;
    return [
        // the page's id at Zernio is nobody else's business
        'id' => $member ? null : $a['zernio_account_id'],
        'username' => $a['username'],
        'name' => $a['name'],
        'picture' => $a['picture'],
        'connectedAt' => date('c', strtotime((string)$a['connected_at'])),
    ];
}

function wa_month(): string
{
    return date('Y-m');
}

function wa_used(int $userId): int
{
    return (int)(val('SELECT sent FROM wa_usage WHERE user_id = ? AND month = ?', [$userId, wa_month()]) ?? 0);
}

function wa_cap(): int
{
    return max(0, (int)flag('wa_free_cap', '1000'));
}

function wa_count(int $userId): void
{
    q('INSERT INTO wa_usage (user_id, month, sent) VALUES (?, ?, 1) ON DUPLICATE KEY UPDATE sent = sent + 1', [$userId, wa_month()]);
}

// ───────────── a new page: confirmed by whoever holds it, then saved ─────────────

/** Remembers what came back from Instagram until the person says «yes, to this Inzo account». */
function social_connect_hold(string $state, array $info): void
{
    q('UPDATE social_states SET pending = ? WHERE state = ?', [encrypt_secret((string)json_encode($info, JSON_UNESCAPED_UNICODE)), $state]);
}

/** Proves the «yes» came from the page this server showed. */
function social_confirm_key(array $st): string
{
    return substr(hash_hmac('sha256', $st['state'] . '|' . $st['user_id'], secret_key()), 0, 32);
}

/** «No», or nobody answered: Inzo gives the access back. */
function social_connect_drop(array $st): void
{
    $i = json_decode((string)decrypt_secret((string)$st['pending']), true);
    q('DELETE FROM social_states WHERE state = ?', [$st['state']]);
    if (!is_array($i) || ($i['provider'] ?? '') !== 'zernio') return;
    // (not when that page is already in use here)
    if (!val("SELECT 1 FROM social_accounts WHERE platform = ? AND zernio_account_id = ? AND status = 'active'", [$st['platform'], $i['id']])) zernio('DELETE', '/accounts/' . rawurlencode((string)$i['id']));
}

/** Saves a page the person has just signed in to (and proved it at Instagram). A page that was on another Inzo account moves; both hear about it. */
function social_connect_save(array $u, string $platform, array $i): void
{
    // one page / number per subscription: a new connection replaces the old one
    foreach (q("SELECT * FROM social_accounts WHERE user_id = ? AND platform = ? AND status = 'active' AND zernio_account_id <> ?", [$u['id'], $platform, $i['id']])->fetchAll() as $old) {
        if (!meta_is($old) && zernio_ready()) zernio('DELETE', '/accounts/' . rawurlencode((string)$old['zernio_account_id']));
        q("UPDATE social_accounts SET status = 'removed' WHERE id = ?", [$old['id']]);
    }
    $was = row('SELECT * FROM social_accounts WHERE platform = ? AND zernio_account_id = ?', [$platform, $i['id']]);
    $meta = $i['provider'] === 'meta';
    q("INSERT INTO social_accounts (user_id, platform, zernio_account_id, username, name, picture, status, connected_at, provider, meta_token, meta_mode, meta_page, meta_ids)
       VALUES (?, ?, ?, ?, ?, ?, 'active', ?, ?, ?, ?, ?, ?)
       ON DUPLICATE KEY UPDATE user_id = VALUES(user_id), username = VALUES(username), name = VALUES(name), picture = VALUES(picture), status = 'active',
         connected_at = VALUES(connected_at), provider = VALUES(provider), meta_token = VALUES(meta_token), meta_mode = VALUES(meta_mode), meta_page = VALUES(meta_page), meta_ids = VALUES(meta_ids)",
        [$u['id'], $platform, $i['id'], mb_substr((string)$i['username'], 0, 80), mb_substr((string)$i['name'], 0, 120), is_string($i['picture'] ?? null) ? mb_substr($i['picture'], 0, 1000) : null, now(),
            $meta ? 'meta' : 'zernio', $meta ? encrypt_secret((string)$i['token']) : null, $meta ? $i['mode'] : null, $meta ? $i['page'] : null, $meta ? mb_substr((string)$i['ids'], 0, 200) : null]);
    // a page connected in personal mode may still carry a shop's old rules: the cron looks
    if (mode_is_personal($u) && $platform === 'instagram') q('UPDATE users SET biz_sync = 1 WHERE id = ?', [$u['id']]);
    $page = ($platform === 'whatsapp' ? 'واتس‌اپ ' : 'پیج ') . ($i['username'] !== '' ? '@' . $i['username'] : '');
    if ($was && (int)$was['user_id'] !== (int)$u['id'] && $was['status'] === 'active') {
        q('DELETE FROM social_convs WHERE user_id = ? AND platform = ?', [$was['user_id'], $platform]);
        social_problem('a page moved to another account', $platform . ' ' . $i['id'] . ': user ' . $was['user_id'] . ' -> ' . $u['id']);
        owner_alert((int)$was['user_id'], 'moved', '⚠️ ' . $page . ' از حسابت جدا شد', $page . ' با ورود به خود اینستاگرام/متا به یه حساب دیگه‌ی اینزو وصل شد. اگه کار خودت نبوده، همین الان رمز اینستاگرامت رو عوض کن و به پشتیبانی خبر بده.', 60);
    }
    owner_alert((int)$u['id'], 'conn' . $platform, '🔗 ' . $page . ' وصل شد', $page . ' به حساب اینزوی تو وصل شد. اگه کار تو نبوده به پشتیبانی خبر بده.', 60);
    if ($meta && ($acc = row('SELECT * FROM social_accounts WHERE platform = ? AND zernio_account_id = ?', [$platform, $i['id']]))) meta_subscribe($acc);
}

/** First string under a key that looks like one of $needles (searched a few levels deep). */
function zfind($a, array $needles, int $depth = 3)
{
    if (!is_array($a) || $depth < 0) return null;
    foreach ($a as $k => $v) {
        $key = strtolower(str_replace(['_', '-'], '', (string)$k));
        foreach ($needles as $n) {
            if ($key === $n && (is_string($v) || is_bool($v) || is_numeric($v)) && $v !== '') return $v;
        }
    }
    foreach ($a as $v) {
        if (is_array($v)) {
            $r = zfind($v, $needles, $depth - 1);
            if ($r !== null) return $r;
        }
    }
    return null;
}

/** A Zernio conversation → what the app shows in the chat list. */
function social_conv_json(array $c): array
{
    $p = is_array($c['instagramProfile'] ?? null) ? $c['instagramProfile'] : [];
    // the first time, keep one sample of Instagram's profile shape (for support)
    if ($p && flag('zernio_ig_profile_sample', '') === '') {
        try { set_flag('zernio_ig_profile_sample', mb_substr((string)json_encode($p, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), 0, 1500)); } catch (Throwable $e) {}
    }
    $pic = zpick($c, 'participantPicture') ?? zfind($p, ['profilepic', 'profilepicture', 'profilepictureurl', 'profilepicurl', 'picture', 'avatar', 'avatarurl', 'pictureurl']);
    $follows = zfind($p, ['isuserfollowbusiness', 'followsbusiness', 'isfollower', 'followsyou', 'userfollowsbusiness']);
    return [
        'id' => (string)zpick($c, 'id', '_id'),
        // Instagram: the person's full name first (participantName is often the handle)
        'name' => (string)(zfind($p, ['fullname', 'name']) ?? zpick($c, 'participantName') ?? zpick($c, 'participants.0.name') ?? ''),
        'username' => (string)(zfind($p, ['username', 'handle']) ?? zpick($c, 'participantUsername', 'whatsappUsername') ?? ''),
        'picture' => is_string($pic) && preg_match('#^https?://#i', $pic) ? $pic : null,
        'last' => (string)(is_string($c['lastMessage'] ?? null) ? $c['lastMessage'] : (zpick($c, 'lastMessage.text', 'lastMessage.message') ?? '')),
        'at' => zpick($c, 'lastMessageAt', 'updatedTime', 'updatedAt'),
        'unread' => (int)(zpick($c, 'unreadCount') ?? 0),
        'follows' => $follows === null ? null : (bool)$follows,
        'followers' => zfind($p, ['followercount', 'followerscount']),
        'verified' => (bool)(zfind($p, ['isverifieduser', 'isverified', 'verified']) ?? false),
        'url' => zpick($c, 'url'),
        'status' => (string)(zpick($c, 'status') ?? 'active'),
        'participant' => (string)(zpick($c, 'participantId') ?? ''),
    ];
}

/** A cached social_profiles row → what the app reads. */
function social_profile_json(array $r): array
{
    return [
        'id' => (string)$r['conv'],
        'name' => (string)($r['name'] ?? ''),
        'username' => (string)($r['username'] ?? ''),
        'picture' => is_string($r['picture'] ?? null) && preg_match('#^https?://#i', $r['picture']) ? $r['picture'] : null,
        'last' => $r['last_text'] ?? null,
        'out' => $r['last_out'] === null ? null : (bool)$r['last_out'],
        'kind' => $r['last_kind'] ?? null,
        'at' => $r['last_at'] ?? null,
    ];
}

/** Fills in what the list is missing from what we fetched before (photo, name, last message). */
function social_merge_profiles(int $userId, string $platform, array $list): array
{
    $ids = array_values(array_filter(array_map(fn($c) => (string)$c['id'], $list)));
    if (!$ids) return $list;
    $have = [];
    try {
        foreach (array_chunk($ids, 200) as $chunk) {
            $in = implode(',', array_fill(0, count($chunk), '?'));
            foreach (q("SELECT * FROM social_profiles WHERE user_id = ? AND platform = ? AND conv IN ($in)", array_merge([$userId, $platform], $chunk)) as $r) {
                $have[$r['conv']] = $r;
            }
        }
    } catch (Throwable $e) {
        return $list; // the table comes with schema step 8
    }
    foreach ($list as &$c) {
        $r = $have[$c['id']] ?? null;
        if (!$r) continue;
        if (!$c['picture'] && is_string($r['picture']) && $r['picture'] !== '') $c['picture'] = $r['picture'];
        if ($r['name'] && ($c['name'] === '' || $c['name'] === $c['username'])) $c['name'] = $r['name'];
        if ($c['username'] === '' && $r['username']) $c['username'] = $r['username'];
        // the last message, if it's still the last one
        if ($r['last_at'] && $c['at'] && abs(strtotime((string)$r['last_at']) - strtotime((string)$c['at'])) <= 2) {
            if ($r['last_text'] !== null && $r['last_text'] !== '') $c['last'] = $r['last_text'];
            $c['lastOut'] = $r['last_out'] === null ? null : (bool)$r['last_out'];
            $c['lastKind'] = $r['last_kind'];
        }
    }
    unset($c);
    return $list;
}

function social_attachments($list): array
{
    $out = [];
    foreach ((array)$list as $i => $a) {
        if (!is_array($a)) continue;
        $type = (string)(zpick($a, 'type') ?? 'file');
        $kind = (string)(zpick($a, 'originalType') ?? '');
        $url = zpick($a, 'url');
        $link = zpick($a, 'payload.url', 'payload.link', 'payload.permalink');
        // a shared post / reel: its "url" is often the Instagram page, not a picture
        if (is_string($url) && preg_match('#^https?://(www\.)?instagram\.com/#i', $url)) {
            $link ??= $url;
            $url = null;
        }
        $out[] = [
            'type' => $type,
            'kind' => $kind,
            'mime' => (string)(zpick($a, 'mimeType') ?? ''),
            'url' => $url,
            'preview' => zpick($a, 'previewUrl', 'payload.image', 'payload.imageUrl', 'payload.thumbnail', 'payload.thumbnailUrl'),
            'name' => zpick($a, 'filename', 'name'),
            'title' => zpick($a, 'payload.title', 'payload.caption', 'title'),
            'subtitle' => zpick($a, 'payload.subtitle', 'payload.description'),
            'link' => $link,
            'refresh' => zpick($a, 'refreshUrl') !== null,
            'index' => $i,
            'buttons' => social_buttons(zpick($a, 'payload.buttons', 'payload.elements.0.buttons', 'buttons') ?? []),
        ];
    }
    return $out;
}

function social_msg_json(array $m): array
{
    $att = social_attachments(zpick($m, 'attachments') ?? []);
    $mention = (bool)zpick($m, 'isStoryMention');
    foreach ($att as $a) {
        if ($a['kind'] === 'story_mention') $mention = true;
    }
    $dir = (string)(zpick($m, 'direction') ?? 'incoming');
    return [
        'id' => (string)zpick($m, 'id', '_id', 'platformMessageId'),
        'out' => $dir === 'outgoing',
        'text' => (string)(zpick($m, 'message', 'text') ?? ''),
        'at' => zpick($m, 'sentAt', 'createdAt'),
        'att' => $att,
        'storyReply' => zpick($m, 'storyReply.storyUrl', 'storyReply.url') ?? (zpick($m, 'storyReply') ? '' : null),
        'storyMention' => $mention,
        'sender' => (string)(zpick($m, 'senderName', 'sender.name', 'sender.username') ?? ''),
        'deleted' => (bool)zpick($m, 'isDeleted'),
        'read' => zpick($m, 'readAt') !== null || zpick($m, 'deliveryStatus') === 'read',
        'status' => zpick($m, 'deliveryStatus'),
        'quoted' => zpick($m, 'metadata.quotedMessageId', 'replyTo', 'metadata.replyTo'),
        'edited' => (bool)zpick($m, 'isEdited'),
        'hidden' => (bool)zpick($m, 'noRenderableContent'),
        'reactions' => array_values(array_map(fn($r) => ['emoji' => (string)($r['emoji'] ?? ''), 'mine' => !empty($r['fromMe'])],
            array_filter((array)(zpick($m, 'reactions') ?? []), 'is_array'))),
        'via' => zpick($m, 'sentVia'),
        'quick' => social_buttons(zpick($m, 'quickReplies', 'quick_replies', 'metadata.quickReplies') ?? [], true),
    ];
}

/** Template buttons / quick replies → [{t, k: url|text|other, d}] (Instagram's own names or Zernio's). */
function social_buttons($list, bool $quick = false): array
{
    $out = [];
    foreach ((array)$list as $b) {
        if (!is_array($b)) continue;
        $title = (string)(zpick($b, 'title', 'text', 'label') ?? '');
        if ($title === '') continue;
        $url = zpick($b, 'url', 'payload.url');
        $type = strtolower((string)(zpick($b, 'type', 'content_type') ?? ''));
        if (is_string($url) && $url !== '' && ($type === '' || str_contains($type, 'url') || str_contains($type, 'web'))) {
            $out[] = ['t' => $title, 'k' => 'url', 'd' => $url];
        } elseif ($quick || $type === 'postback' || $type === 'text') {
            $out[] = ['t' => $title, 'k' => 'text'];
        } else {
            $out[] = ['t' => $title, 'k' => 'other'];
        }
        if (count($out) >= 13) break;
    }
    return $out;
}

/** Instagram media (Graph names or Zernio names) → one shape. */
function social_media_json(array $m, ?string $forceType = null): array
{
    $product = strtoupper((string)(zpick($m, 'media_product_type', 'mediaProductType', 'productType') ?? ''));
    $mt = strtoupper((string)(zpick($m, 'media_type', 'mediaType', 'type') ?? ''));
    $type = $forceType ?? match (true) {
        $product === 'STORY' || $mt === 'STORY' => 'story',
        $product === 'REELS' || $mt === 'REEL' || $mt === 'REELS' => 'reel',
        $mt === 'CAROUSEL_ALBUM' || $mt === 'CAROUSEL' => 'carousel',
        $mt === 'VIDEO' => 'video',
        default => 'post',
    };
    return [
        'id' => (string)zpick($m, 'platformPostId', 'platformAnalytics.0.platformPostId', 'id', 'postId', '_id'),
        'type' => $type,
        'thumb' => zpick($m, 'thumbnail_url', 'thumbnailUrl', 'picture', 'media_url', 'mediaUrl', 'imageUrl', 'previewUrl', 'mediaItems.0.thumbnailUrl', 'mediaItems.0.thumbnail', 'mediaItems.0.url'),
        'caption' => (string)(zpick($m, 'caption', 'content', 'text') ?? ''),
        'permalink' => zpick($m, 'permalink', 'platformPostUrl', 'platformAnalytics.0.platformPostUrl', 'url'),
        'at' => zpick($m, 'publishedAt', 'timestamp', 'createdTime', 'createdAt'),
        'likes' => (int)(zpick($m, 'like_count', 'likeCount', 'likes', 'analytics.likes') ?? 0),
        'comments' => (int)(zpick($m, 'comments_count', 'commentsCount', 'commentCount', 'analytics.comments') ?? 0),
        'views' => (int)(zpick($m, 'viewCount', 'views', 'video_views', 'plays', 'analytics.views', 'analytics.plays', 'analytics.impressions', 'analytics.reach') ?? 0),
        'reach' => (int)(zpick($m, 'analytics.reach', 'reach') ?? 0),
        'saves' => (int)(zpick($m, 'analytics.saves', 'analytics.saved', 'saved') ?? 0),
        'shares' => (int)(zpick($m, 'analytics.shares', 'shares') ?? 0),
    ];
}

/** Length the way Meta counts it (UTF-16: an emoji is two). */
function u16len(string $s): int
{
    return intdiv(strlen(mb_convert_encoding($s, 'UTF-16LE', 'UTF-8')), 2);
}

function u16cut(string $s, int $max): string
{
    while (u16len($s) > $max) $s = mb_substr($s, 0, mb_strlen($s) - max(1, intdiv(u16len($s) - $max, 2)));
    return $s;
}

/** Instagram's limit for a DM that has a button under it. */
const DM_WITH_BUTTON = 640;

/**
 * Our automation fields → Zernio's comment-automation body.
 * $strict: a text that's too long is refused (never cut without a word); the cron, with nobody to tell, cuts it.
 */
function social_automation_body(array $b, array $acc, string $pid, bool $create, bool $strict = true): array
{
    $trigger = in_array($b['trigger'] ?? '', ['comment', 'story_reply', 'story_mention'], true) ? $b['trigger'] : 'comment';
    $clean = fn($l, $max) => array_values(array_slice(array_filter(array_map(fn($x) => mb_substr(trim((string)$x), 0, $max), (array)$l), fn($x) => $x !== ''), 0, 6));
    $keywords = $trigger === 'story_mention' ? [] : array_slice($clean($b['keywords'] ?? [], 60), 0, 20);
    $replies = $trigger === 'comment' ? $clean($b['replies'] ?? [], 300) : [];
    $dms = $clean($b['dms'] ?? [], 900);
    if (!$dms) fail(422, 'dm_required', 'متن دایرکت رو بنویس');
    $out = [
        'name' => mb_substr(trim((string)($b['name'] ?? '')) ?: 'Inzo', 0, 80),
        'keywords' => $keywords,
        'matchMode' => ($b['match'] ?? '') === 'exact' ? 'exact' : (($b['match'] ?? '') === 'word' ? 'word' : 'contains'),
        'dmMessage' => $dms[0],
        'dmMessageVariations' => array_slice($dms, 1, 5),
        'isActive' => ($b['active'] ?? true) !== false,
        'repeatPolicy' => !empty($b['everyComment']) ? ['mode' => 'every_comment', 'cooldownHours' => 24] : ['mode' => 'once'],
    ];
    if ($create) {
        $out['profileId'] = $pid;
        $out['accountId'] = $acc['zernio_account_id'];
        $out['trigger'] = $trigger;
    }
    $post = trim((string)($b['postId'] ?? ''));
    if ($post !== '') {
        $out['platformPostId'] = $post;
        $out['postTitle'] = mb_substr(trim((string)($b['postTitle'] ?? '')), 0, 80);
    } elseif (!$create) {
        $out['platformPostId'] = null;
    }
    if ($replies) {
        $out['commentReply'] = $replies[0];
        $out['commentReplyVariations'] = array_slice($replies, 1, 5);
    } elseif (!$create && array_key_exists('replies', $b)) {
        // 29-12: emptied in the app: emptied there too (it used to stay)
        $out['commentReply'] = '';
        $out['commentReplyVariations'] = [];
    }
    if (array_key_exists('exclude', $b)) $out['excludeKeywords'] = array_slice(array_values(array_unique($trigger === 'story_mention' ? [] : array_filter(array_map(fn($x) => is_scalar($x) ? mb_substr(trim((string)$x), 0, 60) : '', (array)$b['exclude']), fn($x) => $x !== ''))), 0, 20);
    // one shape per DM: a product card, or a link button, or ready answers to tap
    $card = is_array($b['card'] ?? null) ? $b['card'] : [];
    $title = mb_substr(trim((string)($card['title'] ?? '')), 0, 80);
    $quick = [];
    foreach ((array)($b['quick'] ?? []) as $x) {
        $x = is_scalar($x) ? u16cut(trim((string)$x), 20) : '';
        if ($x !== '' && count($quick) < 13) $quick[] = ['title' => $x, 'payload' => $x];
    }
    $bt = mb_substr(trim((string)($b['buttonTitle'] ?? '')), 0, 20);
    $bu = trim((string)($b['buttonUrl'] ?? ''));
    $button = $bt !== '' && preg_match('#^https?://#i', $bu) ? [['type' => 'url', 'title' => $bt, 'url' => $bu]] : [];
    if ($title !== '') {
        $pic = trim((string)($card['image'] ?? ''));
        $out['template'] = ['type' => 'generic', 'elements' => [array_filter([
            'title' => $title,
            'subtitle' => mb_substr(trim((string)($card['sub'] ?? '')), 0, 80),
            'imageUrl' => preg_match('#^https?://#i', $pic) ? $pic : '',
            'buttons' => $button,
        ])]];
        if (!$create) $out += ['buttons' => [], 'quickReplies' => null];
    } elseif ($button) {
        $out['buttons'] = $button;
        if (!$create) $out += ['template' => null, 'quickReplies' => null];
        // the other versions too, not only the first
        foreach ([$out['dmMessage'], ...$out['dmMessageVariations']] as $t) {
            if ($strict && u16len($t) > DM_WITH_BUTTON) fail(422, 'dm_long', 'با دکمه‌ی لینک، هر متن دایرکت حداکثر ۶۴۰ حرفه؛ کوتاه‌ترش کن یا دکمه رو بردار');
        }
        $out['dmMessage'] = u16cut($out['dmMessage'], DM_WITH_BUTTON);
        $out['dmMessageVariations'] = array_map(fn($t) => u16cut($t, DM_WITH_BUTTON), $out['dmMessageVariations']);
    } elseif ($quick) {
        $out['quickReplies'] = $quick;
        if (!$create) $out += ['buttons' => [], 'template' => null];
    } elseif (!$create) {
        $out['buttons'] = [];
        if (array_key_exists('card', $b)) $out['template'] = null;
        if (array_key_exists('quick', $b)) $out['quickReplies'] = null;
    }
    $img = trim((string)($b['imageUrl'] ?? ''));
    if (preg_match('#^https?://#i', $img)) $out['dmMedia'] = ['type' => 'image', 'url' => $img];
    elseif (!$create && array_key_exists('imageUrl', $b)) $out['dmMedia'] = null;
    if (!empty($b['followersOnly'])) {
        $out['audience'] = ['followerStatus' => 'follower', 'whenUnknown' => 'verify'];
        $out['followGate'] = [
            'message' => mb_substr(trim((string)($b['gateText'] ?? '')) ?: 'اول پیج رو فالو کن، بعد دکمه‌ی زیر رو بزن تا برات بفرستم 🙌', 0, 640),
            'buttonLabel' => 'فالو کردم',
            'profileButtonLabel' => 'رفتن به پیج',
        ];
    } elseif (!$create) {
        $out['audience'] = ['followerStatus' => 'any'];
    }
    $out['actions'] = ['likeComment' => !empty($b['likeComment']), 'hideComment' => false];
    // the same keywords also answer people who DM the word instead of commenting it
    if ($trigger === 'comment') $out['alsoMatchInDms'] = !empty($b['alsoDm']) && $keywords;
    return $out;
}

/**
 * Changes a rule. Zernio's docs don't say how a public reply or a photo is taken off, so when it
 * refuses that, the rest is saved and the app is told what stayed (never «saved» over something that wasn't).
 * → [status, answer, what stayed on]
 */
function social_automation_patch(string $id, array $patch): array
{
    $at = '/comment-automations/' . rawurlencode($id);
    [$st, $j] = zernio('PATCH', $at, [], $patch);
    $off = array_filter(['replies' => ($patch['commentReply'] ?? null) === '', 'image' => array_key_exists('dmMedia', $patch) && $patch['dmMedia'] === null]);
    if ($off && in_array($st, [400, 422], true)) {
        $less = $patch;
        if (isset($off['replies'])) unset($less['commentReply'], $less['commentReplyVariations']);
        if (isset($off['image'])) unset($less['dmMedia']);
        [$st, $j] = zernio('PATCH', $at, [], $less);
    }
    $kept = [];
    $auto = zpick($j, 'automation') ?? $j;
    if ($st < 400 && is_array($auto)) {
        if (isset($off['replies']) && (string)(zpick($auto, 'commentReply') ?? '') !== '') $kept[] = 'replies';
        if (isset($off['image']) && zpick($auto, 'dmMedia.url')) $kept[] = 'image';
    }
    return [$st, $j, $kept];
}

function social_automation_json(array $a, ?array $meta): array
{
    $vars = fn($first, $more) => array_values(array_filter(array_merge([$first], (array)$more), fn($x) => is_string($x) && $x !== ''));
    $btn = (array)(zpick($a, 'buttons') ?? []);
    $btn = $btn[0] ?? null;
    $st = (array)(zpick($a, 'stats') ?? []);
    $card = zpick($a, 'template.elements.0');
    if (is_array($card) && is_array($card['buttons'][0] ?? null)) $btn = $card['buttons'][0];
    return [
        'id' => (string)zpick($a, 'id', '_id'),
        'exclude' => array_values((array)(zpick($a, 'excludeKeywords') ?? [])),
        'quick' => array_values(array_filter(array_map(fn($x) => is_array($x) ? (string)($x['title'] ?? '') : '', (array)(zpick($a, 'quickReplies') ?? [])))),
        'card' => is_array($card) ? ['title' => (string)($card['title'] ?? ''), 'sub' => (string)($card['subtitle'] ?? ''), 'image' => (string)($card['imageUrl'] ?? '')] : null,
        'pid' => (string)($meta['pid'] ?? ''),
        'gateText' => (string)(zpick($a, 'followGate.message') ?? ''),
        'name' => (string)(zpick($a, 'name') ?? ''),
        'trigger' => (string)(zpick($a, 'trigger') ?? 'comment'),
        'postId' => (string)(zpick($a, 'platformPostId') ?? ''),
        'postTitle' => (string)(zpick($a, 'postTitle') ?? ''),
        'thumb' => $meta['thumb'] ?? null,
        'postType' => $meta['post_type'] ?? null,
        'keywords' => array_values((array)(zpick($a, 'keywords') ?? [])),
        'match' => (string)(zpick($a, 'matchMode') ?? 'contains'),
        'replies' => $vars(zpick($a, 'commentReply'), zpick($a, 'commentReplyVariations')),
        'dms' => $vars(zpick($a, 'dmMessage'), zpick($a, 'dmMessageVariations')),
        'buttonTitle' => is_array($btn) ? (zpick($btn, 'title') ?? '') : '',
        'buttonUrl' => is_array($btn) ? (zpick($btn, 'url') ?? '') : '',
        'imageUrl' => zpick($a, 'dmMedia.url') ?? '',
        'followersOnly' => zpick($a, 'audience.followerStatus') === 'follower',
        'everyComment' => zpick($a, 'repeatPolicy.mode') === 'every_comment',
        'likeComment' => (bool)zpick($a, 'actions.likeComment'),
        'alsoDm' => (bool)zpick($a, 'alsoMatchInDms'),
        'active' => (bool)(zpick($a, 'isActive') ?? true),
        'endsAt' => $meta && $meta['ends_at'] ? date('c', strtotime((string)$meta['ends_at'])) : null,
        'stats' => [
            'triggered' => (int)($st['triggered'] ?? 0),
            'sent' => (int)($st['dmsSent'] ?? 0),
            'failed' => (int)($st['dmsFailed'] ?? 0),
            'people' => (int)($st['uniqueContacts'] ?? 0),
            'clicks' => (int)($st['linkClicks'] ?? 0),
            'uniqueClicks' => (int)($st['uniqueClicks'] ?? 0),
            'gatePassed' => (int)($st['followGatePassed'] ?? 0),
        ],
    ];
}

/** Only a rule of this shop's own page (Inzo's one key at Zernio could reach everyone's). */
function social_automation_mine(array $u, array $a, string $id): void
{
    if (val('SELECT 1 FROM social_automation_meta WHERE user_id = ? AND zid = ?', [$u['id'], $id])) return;
    if ((string)$u['zernio_profile_id'] !== '') {
        [$st, $j] = zernio('GET', '/comment-automations', ['profileId' => $u['zernio_profile_id'], 'accountId' => $a['zernio_account_id']]);
        if ($st >= 400) zfail($st, 'الان نشد؛ دوباره امتحان کن');
        foreach (zlist($j, ['automations', 'data']) as $x) {
            if (!is_array($x) || (string)zpick($x, 'id', '_id') !== $id) continue;
            $acc = (string)(zpick($x, 'accountId._id', 'accountId.id', 'accountId') ?? '');
            if ($acc === '' || $acc === (string)$a['zernio_account_id']) return;
        }
    }
    fail(404, 'not_found', 'این قانون پیدا نشد');
}

function social_meta_save(int $userId, string $zid, array $b): void
{
    $ends = !empty($b['endsAt']) && strtotime((string)$b['endsAt']) ? date('Y-m-d H:i:s', strtotime((string)$b['endsAt'])) : null;
    // the product its card shows (the app keeps the price on it right)
    $pid = is_array($b['card'] ?? null) && is_string($b['pid'] ?? null) ? mb_substr($b['pid'], 0, 60) : '';
    q('INSERT INTO social_automation_meta (user_id, zid, thumb, post_type, ends_at, ended, pid) VALUES (?, ?, ?, ?, ?, 0, ?)
       ON DUPLICATE KEY UPDATE thumb = VALUES(thumb), post_type = VALUES(post_type), ends_at = VALUES(ends_at), ended = 0, pid = VALUES(pid)',
        [$userId, $zid, mb_substr((string)($b['thumb'] ?? ''), 0, 1000) ?: null, mb_substr((string)($b['postType'] ?? ''), 0, 12) ?: null, $ends, $pid ?: null]);
}

/** A refusal from Zernio: when it only asked us to slow down, say so (the app waits and tries again). */
function zfail(int $st, string $fa): void
{
    if ($st === 429) fail(503, 'busy', 'اینستاگرام چند لحظه صبر خواسته؛ خودش دوباره امتحان می‌کنه');
    fail(502, 'zernio', $fa);
}

/**
 * Who may call what on the shop's Instagram / WhatsApp. First match wins; a route that isn't
 * here is the owner's only — a new one stays closed until it's given a permission.
 * '' = anyone in the team · 'owner' · or a list: one of these is enough.
 */
const SOCIAL_PERMS = [
    ['GET', '#^/social$#', ''],
    ['POST', '#^/social/(connect|disconnect)$#', 'owner'],
    ['GET', '#^/social/(conversations|events)$#', ''], // the lists are filtered below
    ['GET', '#^/social/(messages|pic|att)$#', 'reply,allChats'],
    ['POST', '#^/social/(enrich|read)$#', 'reply,allChats'],
    ['POST', '#^/social/send$#', 'reply'],
    ['POST', '#^/social/upload$#', 'reply,publish,automation'],
    ['GET', '#^/social/comments#', 'reply,publish,automation,settings'],
    ['POST', '#^/social/comments/reply$#', 'reply'],
    ['POST', '#^/social/comments/hide$#', 'settings,publish'],
    ['POST', '#^/social/comments/delete$#', 'settings'],
    ['GET', '#^/social/(media|lookup|tags|stories/[0-9_]+/insights)$#', 'reply,publish,automation,settings,reports'],
    ['GET', '#^/social/insights$#', 'reports,publish,automation,settings'],
    ['POST', '#^/social/publish$#', 'publish'],
    ['GET', '#^/social/(publish/limit|scheduled)$#', 'publish'],
    ['DELETE', '#^/social/scheduled/#', 'publish'],
    ['PATCH', '#^/social/scheduled/#', 'publish'],
    ['GET', '#^/social/automations$#', 'reply,automation,settings'],
    ['GET', '#^/social/automations/[A-Za-z0-9_-]{6,64}/people$#', 'automation,reports'],
    ['POST', '#^/social/automations$#', 'automation'],
    ['PATCH', '#^/social/automations/#', 'automation'],
    ['DELETE', '#^/social/automations/#', 'automation'],
    ['GET', '#^/social/(icebreakers|settings)$#', 'reply,automation,settings'],
    ['PUT', '#^/social/icebreakers$#', 'automation,settings'],
    ['POST', '#^/social/settings$#', 'automation,settings'],
];

/** Every /social/… call passes here first: the ids in it, the member's permissions, their chats, the card lock. */
function social_gate(string $method, string $path): void
{
    $json = $method !== 'GET' && !$_FILES ? body() : [];
    $in = fn(string $k) => (string)(is_scalar($json[$k] ?? null) ? $json[$k] : (is_scalar($_GET[$k] ?? null) ? $_GET[$k] : ''));
    // ids go into Zernio's / Meta's addresses: nothing that could change the address
    foreach (['conv', 'msg', 'postId', 'commentId'] as $k) {
        $v = $in($k);
        if ($v !== '' && (!preg_match('/^[\x21-\x7e]{1,255}$/', $v) || preg_match('/^\.+$/', $v))) fail(422, 'bad_input', 'درخواست درست نیست');
    }
    $shop = need_shop();
    $conv = $in('conv');
    $platform = $in('platform') === 'whatsapp' ? 'whatsapp' : 'instagram';
    if ($conv !== '') social_conv_mine((int)$shop['id'], $platform, $conv);
    if (!isset($shop['_member'])) return;

    $need = 'owner';
    foreach (SOCIAL_PERMS as [$m, $re, $p]) {
        if ($m === $method && preg_match($re, $path)) {
            $need = $p;
            break;
        }
    }
    if ($need !== '' && !array_intersect(explode(',', $need), team_perms($shop['_member']))) team_need($shop, $need === 'owner' ? 'owner' : explode(',', $need)[0]);
    if ($conv !== '') shield_conv_need($shop, $platform, $conv);
    if ($method === 'POST' && $path === '/social/enrich') {
        foreach (array_slice((array)($json['convs'] ?? []), 0, 50) as $c) if (is_string($c)) shield_conv_need($shop, $platform, $c);
    }
    // nothing a member writes to customers or on the page may carry someone else's card
    if ($method !== 'GET' && $json) {
        foreach (['platform', 'conv', 'convs', 'postId', 'commentId', 'known', 'sharedMediaId', 'replyTo', 'url', 'media', 'thumb', 'imageUrl', 'coverUrl', 'permalink'] as $k) unset($json[$k]);
        card_lock($shop, $json);
        if ($conv !== '' && $path === '/social/send') {
            require_once __DIR__ . '/holds.php';
            card_lock_pieces($shop, $platform . ':' . $conv, implode("\n", array_filter([$json['text'] ?? '', $json['caption'] ?? ''], 'is_string')));
        }
    }
}

/** Chats we have seen, and whose they are: another shop's chat never opens here, even if someone has its id. */
function social_conv_mine(int $uid, string $platform, string $conv): void
{
    $o = val('SELECT user_id FROM social_convs WHERE platform = ? AND conv = ?', [$platform, $conv]);
    if ($o === null || (int)$o === $uid) return;
    // (a page that moved to another Inzo account: the list from Instagram has set it right by now)
    fail(404, 'not_found', 'این گفتگو پیدا نشد');
}

function social_conv_seen(int $uid, string $platform, array $convs): void
{
    $convs = array_values(array_unique(array_filter($convs, fn($c) => is_string($c) && $c !== '' && strlen($c) <= 191)));
    foreach (array_chunk($convs, 100) as $l) {
        $a = [];
        foreach ($l as $c) array_push($a, $platform, $c, $uid);
        q('INSERT INTO social_convs (platform, conv, user_id) VALUES ' . implode(',', array_fill(0, count($l), '(?, ?, ?)')) . ' ON DUPLICATE KEY UPDATE user_id = VALUES(user_id)', $a);
    }
}

/** A member with no «همه‌ی چت‌ها» sees the chats that are theirs or nobody's; one who isn't on chats at all sees none. */
function social_list_for(array $shop, string $platform, array $list): array
{
    $m = $shop['_member'] ?? null;
    if (!$m) return $list;
    $p = team_perms($m);
    if (!array_intersect(['reply', 'allChats'], $p)) return [];
    if (in_array('allChats', $p, true)) return $list;
    return array_values(array_filter($list, fn($c) => !shield_conv_closed($shop, $platform, (string)($c['id'] ?? ''))));
}

function social_routes(string $method, string $path): void
{
    if ($method === 'POST' && $path === '/hooks/zernio') social_webhook();
    meta_routes($method, $path);
    if (!str_starts_with($path, '/social')) return;
    social_gate($method, $path);
    // Instagram pages connected through Meta (Inzo's own app) are answered in lib/meta.php
    meta_social_routes($method, $path);

    // ── status ──
    if ($method === 'GET' && $path === '/social') {
        $u = need_shop();
        out(200, [
            'ready' => zernio_ready() || meta_ready(),
            // (0.50: messages work in both modes; kept true for older apps that checked it)
            'business' => true,
            'active' => sub_active($u),
            'enabled' => ['instagram' => social_feature('instagram'), 'whatsapp' => social_feature('whatsapp')],
            'instagram' => social_account_json(social_account((int)$u['id'], 'instagram'), isset($u['_member'])),
            'whatsapp' => social_account_json(social_account((int)$u['id'], 'whatsapp'), isset($u['_member'])),
            'wa' => ['used' => wa_used((int)$u['id']), 'cap' => wa_cap()],
            'lastEvent' => (int)(val('SELECT MAX(id) FROM social_events WHERE user_id = ?', [$u['id']]) ?? 0),
        ]);
    }

    // ── connect: a one-time link that opens Instagram / Meta's own page ──
    if ($method === 'POST' && $path === '/social/connect') {
        $u = social_user();
        team_need($u, 'owner');
        $platform = social_platform(body()['platform'] ?? '');
        if (!social_feature($platform)) fail(403, 'off', 'این بخش فعلاً غیرفعاله');
        if (app_off($u, $platform === 'instagram' ? 'ig' : 'wa')) fail(403, 'app_off', 'اتصال این برنامه برای حسابت بسته شده؛ با پشتیبانی در تماس باش');
        $pid = zernio_profile($u);
        if (!$pid) fail(502, 'zernio', 'اتصال برقرار نشد؛ کمی بعد دوباره امتحان کن');
        $state = random_token(18);
        q('INSERT INTO social_states (state, user_id, platform, created_at) VALUES (?, ?, ?, ?)', [$state, $u['id'], $platform, now()]);
        $back = rtrim((string)cfg('pay_url', ''), '/') . '/social?s=' . $state;
        $query = ['profileId' => $pid, 'redirect_url' => $back];
        if ($platform === 'whatsapp') {
            $query += ['signup' => 'hosted', 'brandName' => 'Inzo', 'onboarding' => 'business_app'];
        } else {
            $query += ['scopes' => 'analytics,comments,messaging'];
        }
        [$st, $j] = zernio('GET', '/connect/' . $platform, $query);
        $url = zpick($j, 'authUrl', 'url');
        if (!is_string($url) || $url === '') {
            if ($st === 402) fail(402, 'zernio_billing', 'سقف اتصال‌های رایگان پر شده؛ به پشتیبانی Inzo خبر بده');
            fail(502, 'zernio', 'اتصال برقرار نشد؛ کمی بعد دوباره امتحان کن');
        }
        out(200, ['url' => $url]);
    }

    if ($method === 'POST' && $path === '/social/disconnect') {
        $u = need_shop();
        team_need($u, 'owner');
        social_forget($u, social_platform(body()['platform'] ?? ''));
        out(200, ['ok' => true]);
    }

    // ── direct messages ──
    if ($method === 'GET' && $path === '/social/conversations') {
        $u = social_user();
        $platform = social_platform($_GET['platform'] ?? '');
        $a = social_need_account($u, $platform);
        $q = [
            'profileId' => $u['zernio_profile_id'], 'accountId' => $a['zernio_account_id'], 'platform' => $platform,
            'limit' => 100, 'cursor' => (string)($_GET['cursor'] ?? ''), 'sortOrder' => 'desc',
        ];
        // only what changed since the app last asked (fast refresh)
        $since = (string)($_GET['since'] ?? '');
        if ($since !== '' && strtotime($since)) {
            $q['updatedSince'] = date('c', strtotime($since) - 90);
            unset($q['cursor'], $q['sortOrder']);
        }
        [$st, $j] = zernio('GET', '/inbox/conversations', $q);
        if ($st >= 400) zfail($st, 'گفتگوها نیومدن؛ دوباره امتحان کن');
        $list = array_values(array_map('social_conv_json', array_filter(zlist($j, ['data', 'conversations']), 'is_array')));
        social_conv_seen((int)$u['id'], $platform, array_column($list, 'id'));
        out(200, [
            'list' => social_list_for($u, $platform, social_merge_profiles((int)$u['id'], $platform, $list)),
            'next' => zpick($j, 'pagination.nextCursor'),
            'now' => date('c'),
        ]);
    }

    // details the list leaves out (photo, full name, what the last message was),
    // fetched once per chat and kept: the app asks for the ones it's missing
    if ($method === 'POST' && $path === '/social/enrich') {
        $u = social_user();
        $b = body();
        $platform = social_platform($b['platform'] ?? '');
        $a = social_need_account($u, $platform);
        // a few at a time (each costs Zernio two requests)
        $ids = array_slice(array_values(array_filter(array_map('strval', (array)($b['convs'] ?? [])), fn($x) => $x !== '' && strlen($x) <= 80)), 0, 6);
        $outList = [];
        $started = microtime(true);
        foreach ($ids as $conv) {
            if (microtime(true) - $started > 18) break; // keep the request short; the app asks again
            if (zernio_cooling() > time()) break; // Zernio asked us to wait
            $row = ['conv' => $conv];
            // the conversation itself: picture and names
            [$st, $j] = zernio('GET', '/inbox/conversations/' . rawurlencode($conv), ['accountId' => $a['zernio_account_id']], null, [], 8);
            if ($st < 400 && is_array($j)) {
                $c = is_array($j['data'] ?? null) ? $j['data'] : (is_array($j['conversation'] ?? null) ? $j['conversation'] : $j);
                $cj = social_conv_json($c);
                $row['name'] = $cj['name'];
                $row['username'] = $cj['username'];
                $row['picture'] = $cj['picture'];
            }
            // the newest message: who sent it and what it was
            [$st, $j] = zernio('GET', '/inbox/conversations/' . rawurlencode($conv) . '/messages', [
                'accountId' => $a['zernio_account_id'], 'limit' => 1, 'sortOrder' => 'desc',
            ], null, [], 8);
            if ($st < 400) {
                $m = array_values(array_filter(zlist($j, ['messages', 'data']), 'is_array'))[0] ?? null;
                if ($m) {
                    $mj = social_msg_json($m);
                    $att = $mj['att'][0] ?? null;
                    $row['last_text'] = mb_substr($mj['text'], 0, 290);
                    $row['last_out'] = $mj['out'] ? 1 : 0;
                    $row['last_kind'] = $mj['text'] !== '' ? 'text' : (string)($att ? ($att['kind'] !== '' ? $att['kind'] : $att['type']) : '');
                    $row['last_at'] = is_string($mj['at']) ? $mj['at'] : null;
                }
            }
            q("INSERT INTO social_profiles (user_id, platform, conv, name, username, picture, last_text, last_out, last_kind, last_at, updated_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NOW())
               ON DUPLICATE KEY UPDATE
                 name = COALESCE(NULLIF(VALUES(name), ''), name), username = COALESCE(NULLIF(VALUES(username), ''), username),
                 picture = COALESCE(VALUES(picture), picture), last_text = VALUES(last_text), last_out = VALUES(last_out),
                 last_kind = VALUES(last_kind), last_at = VALUES(last_at), updated_at = NOW()", [
                $u['id'], $platform, $conv, $row['name'] ?? null, $row['username'] ?? null, $row['picture'] ?? null,
                $row['last_text'] ?? null, $row['last_out'] ?? null, $row['last_kind'] ?? null, $row['last_at'] ?? null,
            ]);
            $outList[] = social_profile_json(array_merge(['name' => null, 'username' => null, 'picture' => null, 'last_text' => null, 'last_out' => null, 'last_kind' => null, 'last_at' => null], $row));
        }
        out(200, ['list' => $outList]);
    }

    if ($method === 'GET' && $path === '/social/messages') {
        $u = social_user();
        $platform = social_platform($_GET['platform'] ?? '');
        $a = social_need_account($u, $platform);
        $conv = (string)($_GET['conv'] ?? '');
        if ($conv === '') fail(422, 'bad_input', 'گفتگو مشخص نیست');
        [$st, $j] = zernio('GET', '/inbox/conversations/' . rawurlencode($conv) . '/messages', [
            'accountId' => $a['zernio_account_id'], 'limit' => 100, 'sortOrder' => 'desc', 'cursor' => (string)($_GET['cursor'] ?? ''),
        ]);
        if ($st >= 400) zfail($st, 'پیام‌ها نیومدن؛ دوباره امتحان کن');
        $msgs = array_reverse(array_map('social_msg_json', array_filter(zlist($j, ['messages', 'data']), 'is_array')));
        out(200, ['list' => $msgs, 'next' => zpick($j, 'pagination.nextCursor')]);
    }

    // a customer's profile photo, through Inzo: kept here for a week, and taken
    // again from Zernio when Instagram's link has expired (they last a few days).
    // The phone gets it from here when the direct link doesn't open.
    if ($method === 'GET' && $path === '/social/pic') {
        $u = social_user();
        $platform = social_platform($_GET['platform'] ?? '');
        $conv = (string)($_GET['conv'] ?? '');
        if ($conv === '' || strlen($conv) > 80) fail(422, 'bad_input', 'گفتگو مشخص نیست');
        $dir = zernio_dir() . '/pics';
        if (!is_dir($dir)) @mkdir($dir, 0700, true);
        if (mt_rand(1, 200) === 1) {
            foreach ((array)glob($dir . '/*.img*') as $old) {
                if (is_string($old) && filemtime($old) < time() - 14 * 86400) @unlink($old);
            }
        }
        $f = $dir . '/' . sha1($u['id'] . '|' . $platform . '|' . $conv) . '.img';
        if (is_file($f) && filesize($f) > 0 && filemtime($f) > time() - 7 * 86400) social_pic_out($f);
        // asked today and there was none: don't ask Zernio again for a day
        $none = $f . '.none';
        if (is_file($none) && filemtime($none) > time() - 86400) fail(404, 'no_pic', 'عکسی نیست');
        $a = social_need_account($u, $platform);
        $url = null;
        try {
            $url = val('SELECT picture FROM social_profiles WHERE user_id = ? AND platform = ? AND conv = ?', [$u['id'], $platform, $conv]);
        } catch (Throwable $e) {
        }
        $bytes = is_string($url) && $url !== '' && !social_pic_expired($url) ? social_pic_get($url) : null;
        if ($bytes === null && zernio_cooling() <= time()) {
            // a fresh link from Zernio
            [$st, $j] = zernio('GET', '/inbox/conversations/' . rawurlencode($conv), ['accountId' => $a['zernio_account_id']], null, [], 8);
            if ($st < 400 && is_array($j)) {
                $c = is_array($j['data'] ?? null) ? $j['data'] : (is_array($j['conversation'] ?? null) ? $j['conversation'] : $j);
                $fresh = social_conv_json($c)['picture'];
                if ($fresh) {
                    try {
                        q('UPDATE social_profiles SET picture = ? WHERE user_id = ? AND platform = ? AND conv = ?', [$fresh, $u['id'], $platform, $conv]);
                    } catch (Throwable $e) {
                    }
                    $bytes = social_pic_get($fresh);
                    if ($bytes === null) {
                        @touch($none);
                        social_problem($platform . ' profile photo: the link from Zernio did not open from the server');
                    }
                } else {
                    @touch($none);
                    // no picture: the person has none, or hides it. Not an error; asked again after a day.
                }
            }
        }
        if ($bytes !== null) {
            @file_put_contents($f, $bytes, LOCK_EX);
            social_pic_out($f);
        }
        if (is_file($f) && filesize($f) > 0) social_pic_out($f); // an old copy is better than a letter
        fail(404, 'no_pic', 'عکسی نیست');
    }

    // a fresh link for a DM photo / video (Instagram's links expire)
    if ($method === 'GET' && $path === '/social/att') {
        $u = social_user();
        $platform = social_platform($_GET['platform'] ?? '');
        $a = social_need_account($u, $platform);
        $conv = (string)($_GET['conv'] ?? '');
        $msg = (string)($_GET['msg'] ?? '');
        $i = max(0, (int)($_GET['i'] ?? 0));
        if ($conv === '' || $msg === '') fail(422, 'bad_input', 'پیام مشخص نیست');
        [$st, $j] = zernio('GET', '/inbox/conversations/' . rawurlencode($conv) . '/messages/' . rawurlencode($msg) . '/attachments/' . $i,
            ['accountId' => $a['zernio_account_id'], 'format' => 'json']);
        $url = zpick($j, 'url', 'data.url');
        if ($st >= 400 || !is_string($url)) fail(404, 'gone', 'اینستاگرام دیگه این فایل رو نمی‌ده');
        out(200, ['url' => $url]);
    }

    if ($method === 'POST' && $path === '/social/send') {
        $u = social_user();
        team_need($u, 'reply');
        $b = body();
        $platform = social_platform($b['platform'] ?? '');
        $a = social_need_account($u, $platform);
        $conv = (string)($b['conv'] ?? '');
        $text = mb_substr(trim((string)($b['text'] ?? '')), 0, 4000);
        $url = trim((string)($b['url'] ?? ''));
        $sticker = ($b['sticker'] ?? '') === 'like_heart';
        $shared = preg_match('#^[0-9_]{5,40}$#', (string)($b['sharedMediaId'] ?? '')) ? (string)$b['sharedMediaId'] : '';
        if ($conv === '' || ($text === '' && $url === '' && !$sticker && $shared === '')) fail(422, 'bad_input', 'پیام خالیه');
        if ($platform === 'whatsapp' && wa_used((int)$u['id']) >= wa_cap()) {
            fail(429, 'wa_cap', 'سقف جواب‌های رایگان واتس‌اپ این ماه پر شده');
        }
        $send = ['accountId' => $a['zernio_account_id']];
        if ($text !== '') $send['message'] = $text;
        if (preg_match('#^https?://#i', $url)) {
            $send['attachmentUrl'] = $url;
            $send['attachmentType'] = in_array($b['type'] ?? '', ['image', 'video', 'audio', 'file'], true) ? $b['type'] : 'image';
        }
        if ($platform === 'instagram' && $sticker) $send = ['accountId' => $a['zernio_account_id'], 'sticker' => 'like_heart'];
        if ($platform === 'instagram' && $shared !== '') $send = ['accountId' => $a['zernio_account_id'], 'sharedMediaId' => $shared];
        $replyTo = (string)($b['replyTo'] ?? '');
        if ($platform === 'whatsapp' && $replyTo !== '') $send['replyTo'] = $replyTo;
        if ($platform === 'instagram' && !empty($b['humanAgent'])) {
            $send['messagingType'] = 'MESSAGE_TAG';
            $send['messageTag'] = 'HUMAN_AGENT';
        }
        [$st, $j] = zernio('POST', '/inbox/conversations/' . rawurlencode($conv) . '/messages', [], $send);
        if ($st >= 400 || zpick($j, 'success') === false) {
            $m = zerr($j);
            if (stripos($m, 'window') !== false || stripos($m, '24') !== false) fail(409, 'window', 'مهلت جواب دادن به این گفتگو تموم شده');
            // the real reason, for the panel and for the seller (format, size…)
            social_problem('send failed (' . $platform . ', ' . ($send['attachmentType'] ?? 'text') . '): ' . mb_substr($m, 0, 300));
            $why = match (true) {
                (bool)preg_match('/format|type|mime|codec|unsupported/i', $m) => 'این نوع فایل رو اینستاگرام قبول نمی‌کنه',
                (bool)preg_match('/size|large|too big|exceed/i', $m) => 'فایل برای اینستاگرام خیلی بزرگه',
                $m !== '' => mb_substr($m, 0, 120),
                default => '',
            };
            fail(502, 'send_failed', 'پیام فرستاده نشد' . ($why !== '' ? ': ' . $why : ''));
        }
        if ($platform === 'whatsapp') wa_count((int)$u['id']);
        out(200, ['ok' => true, 'id' => zpick($j, 'data.messageId', 'messageId')]);
    }

    if ($method === 'POST' && $path === '/social/read') {
        $u = social_user();
        $b = body();
        $a = social_need_account($u, social_platform($b['platform'] ?? ''));
        zernio('POST', '/inbox/conversations/' . rawurlencode((string)($b['conv'] ?? '')) . '/read', [], ['accountId' => $a['zernio_account_id']]);
        out(200, ['ok' => true]);
    }

    if ($method === 'POST' && $path === '/social/upload') {
        social_user();
        $f = $_FILES['file'] ?? null;
        if (!$f || ($f['error'] ?? 1) !== UPLOAD_ERR_OK) fail(422, 'no_file', 'فایل نرسید');
        if ((int)$f['size'] > 25 * 1024 * 1024) fail(413, 'too_big', 'فایل خیلی بزرگه (حداکثر ۲۵ مگ)');
        // the phone often sends application/octet-stream; Instagram goes by the real type
        $ext = strtolower(pathinfo((string)($f['name'] ?? ''), PATHINFO_EXTENSION));
        $mimeByExt = ['jpg' => 'image/jpeg', 'jpeg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp', 'heic' => 'image/heic',
            'mp4' => 'video/mp4', 'mov' => 'video/quicktime', 'm4v' => 'video/mp4', 'm4a' => 'audio/mp4', 'aac' => 'audio/aac',
            'mp3' => 'audio/mpeg', 'wav' => 'audio/wav', 'ogg' => 'audio/ogg', 'pdf' => 'application/pdf'];
        $mime = $mimeByExt[$ext] ?? (($f['type'] ?? '') ?: 'application/octet-stream');
        if (str_starts_with($mime, 'image/') && (int)$f['size'] > 8 * 1024 * 1024) fail(413, 'too_big', 'عکس بیشتر از ۸ مگه؛ اینستاگرام قبول نمی‌کنه');
        [$st, $j] = zernio('POST', '/media/upload-direct', [], null, ['file' => ['path' => $f['tmp_name'], 'type' => $mime, 'name' => $f['name'] ?: 'file']], 60);
        $url = zpick($j, 'url', 'publicUrl', 'data.url', 'media.url');
        if ($st >= 400 || !is_string($url)) fail(502, 'upload_failed', 'فایل آپلود نشد');
        out(200, ['url' => $url]);
    }

    // ── what happened since the app last asked (new DMs / comments) ──
    if ($method === 'GET' && $path === '/social/events') {
        $u = need_shop();
        $after = max(0, (int)($_GET['after'] ?? 0));
        $rows = q('SELECT id, platform, kind, data, created_at FROM social_events WHERE user_id = ? AND id > ? ORDER BY id LIMIT 200', [$u['id'], $after])->fetchAll();
        if ($m = $u['_member'] ?? null) {
            $p = team_perms($m);
            $chats = (bool)array_intersect(['reply', 'allChats'], $p);
            foreach ($rows as &$r) {
                $c = (string)((json_decode((string)$r['data'], true) ?: [])['conv'] ?? '');
                $see = $c !== '' ? $chats && !shield_conv_closed($u, (string)$r['platform'], $c) : ($r['kind'] !== 'comment' || (bool)array_intersect(['reply', 'publish', 'automation', 'settings'], $p));
                // the event itself stays (the app counts by its number); what was in it doesn't
                if (!$see) $r = ['kind' => 'read', 'data' => '{"conv":""}'] + $r;
            }
            unset($r);
        }
        out(200, ['list' => array_map(fn($r) => [
            'id' => (int)$r['id'], 'platform' => $r['platform'], 'kind' => $r['kind'],
            'data' => json_decode((string)$r['data'], true) ?: [], 'at' => date('c', strtotime((string)$r['created_at'])),
        ], $rows)]);
    }

    // ── comments ──
    if ($method === 'GET' && $path === '/social/comments') {
        $u = social_user();
        social_need_account($u, 'instagram');
        // recent comments as they arrived (webhook), newest first, each with the post it came from
        $rows = q("SELECT id, data, created_at FROM social_events WHERE user_id = ? AND platform = 'instagram' AND kind IN ('comment', 'story') ORDER BY id DESC LIMIT 200", [$u['id']])->fetchAll();
        $types = [];
        foreach (q('SELECT post_id, post_type, thumb FROM social_media_cache WHERE user_id = ?', [$u['id']]) as $m) $types[$m['post_id']] = $m;
        $list = [];
        foreach ($rows as $r) {
            $d = json_decode((string)$r['data'], true) ?: [];
            if (isset($u['_member']) && !empty($d['conv']) && (!array_intersect(['reply', 'allChats'], team_perms($u['_member'])) || shield_conv_closed($u, 'instagram', (string)$d['conv']))) continue;
            $pid = (string)($d['postId'] ?? '');
            if (isset($types[$pid])) {
                $d['postType'] = $d['postType'] ?? $types[$pid]['post_type'];
                $d['thumb'] = $d['thumb'] ?? $types[$pid]['thumb'];
            }
            $d['eventId'] = (int)$r['id'];
            $list[] = $d;
        }
        // older comments (before Inzo was connected, or older than a week): straight from Instagram
        $seen = [];
        foreach ($list as $d) $seen[(string)($d['commentId'] ?? '')] = true;
        $acc = social_account((int)$u['id'], 'instagram');
        [$sp, $jp] = zernio('GET', '/inbox/comments', ['accountId' => $acc['zernio_account_id'], 'platform' => 'instagram', 'limit' => 20, 'sortBy' => 'date', 'sortOrder' => 'desc', 'minComments' => 1], null, [], 20);
        $posts = $sp < 400 ? array_values(array_filter((array)(zpick($jp, 'data') ?? []), fn($p) => is_array($p) && (int)($p['commentCount'] ?? 1) > 0)) : [];
        foreach (array_slice($posts, 0, 6) as $p) {
            $pid = (string)($p['id'] ?? '');
            if ($pid === '') continue;
            [$sc, $jc] = zernio('GET', '/inbox/comments/' . rawurlencode($pid), ['accountId' => $acc['zernio_account_id'], 'limit' => 25], null, [], 15);
            if ($sc >= 400) continue;
            $meta = $types[$pid] ?? null;
            foreach ((array)(zpick($jc, 'comments') ?? zlist($jc, ['comments', 'data'])) as $c) {
                if (!is_array($c) || zpick($c, 'from.isOwner')) continue;
                $cid = (string)($c['id'] ?? '');
                if ($cid === '' || isset($seen[$cid])) continue;
                $seen[$cid] = true;
                $list[] = [
                    'commentId' => $cid, 'postId' => $pid,
                    'text' => mb_substr((string)(zpick($c, 'message', 'text') ?? ''), 0, 1000),
                    'user' => (string)(zpick($c, 'from.username', 'from.name') ?? ''),
                    'name' => (string)(zpick($c, 'from.name') ?? ''),
                    'picture' => zpick($c, 'from.picture'),
                    'at' => zpick($c, 'createdTime', 'createdAt'),
                    'thumb' => zpick($p, 'picture') ?? ($meta['thumb'] ?? null),
                    'postType' => $meta['post_type'] ?? null,
                    'permalink' => zpick($p, 'permalink'),
                    'caption' => mb_substr((string)(zpick($p, 'content') ?? ''), 0, 200),
                    'old' => true,
                ];
            }
        }
        usort($list, fn($x, $y) => strcmp((string)($y['at'] ?? ''), (string)($x['at'] ?? '')));
        out(200, ['list' => array_slice($list, 0, 300)]);
    }

    if ($method === 'GET' && preg_match('#^/social/comments/([A-Za-z0-9_.:-]{3,80})$#', $path, $m)) {
        $u = social_user();
        $a = social_need_account($u, 'instagram');
        [$st, $j] = zernio('GET', '/inbox/comments/' . rawurlencode($m[1]), ['accountId' => $a['zernio_account_id'], 'limit' => 100, 'cursor' => (string)($_GET['cursor'] ?? '')]);
        if ($st >= 400) zfail($st, 'کامنت‌ها نیومدن؛ دوباره امتحان کن');
        $map = function (array $c) use (&$map): array {
            return [
                'id' => (string)zpick($c, 'id'),
                'text' => (string)(zpick($c, 'message', 'text') ?? ''),
                'at' => zpick($c, 'createdTime', 'createdAt'),
                'user' => (string)(zpick($c, 'from.username', 'from.name') ?? ''),
                'name' => (string)(zpick($c, 'from.name') ?? ''),
                'picture' => zpick($c, 'from.picture'),
                'likes' => (int)(zpick($c, 'likeCount') ?? 0),
                'hidden' => (bool)zpick($c, 'isHidden'),
                'canReply' => (bool)(zpick($c, 'canReply') ?? true),
                'canHide' => (bool)(zpick($c, 'canHide') ?? true),
                'replies' => array_map($map, array_filter((array)(zpick($c, 'replies') ?? []), 'is_array')),
            ];
        };
        $post = zpick($j, 'post') ?? [];
        out(200, [
            'list' => array_map($map, array_filter(zlist($j, ['comments', 'data']), 'is_array')),
            'post' => is_array($post) ? ['thumb' => zpick($post, 'thumbnailUrl', 'mediaUrl'), 'caption' => zpick($post, 'content', 'caption'), 'permalink' => zpick($post, 'permalink', 'platformPostUrl')] : null,
            'next' => zpick($j, 'pagination.nextCursor', 'pagination.cursor'),
        ]);
    }

    if ($method === 'POST' && $path === '/social/comments/reply') {
        $u = social_user();
        team_need($u, 'reply');
        $a = social_need_account($u, 'instagram');
        $b = body();
        $post = (string)($b['postId'] ?? '');
        $cid = (string)($b['commentId'] ?? '');
        $text = mb_substr(trim((string)($b['text'] ?? '')), 0, 2000);
        if ($post === '' || $cid === '' || $text === '') fail(422, 'bad_input', 'متن جواب خالیه');
        if (!empty($b['private'])) {
            [$st, $j] = zernio('POST', '/inbox/comments/' . rawurlencode($post) . '/' . rawurlencode($cid) . '/private-reply', [], ['accountId' => $a['zernio_account_id'], 'message' => $text]);
            if (zpick($j, 'details.privateReplyConsumed')) fail(409, 'used', 'به این کامنت قبلاً یه بار دایرکت داده شده (اینستاگرام فقط یه بار اجازه می‌ده)');
        } else {
            [$st, $j] = zernio('POST', '/inbox/comments/' . rawurlencode($post), [], ['accountId' => $a['zernio_account_id'], 'commentId' => $cid, 'message' => $text]);
        }
        if ($st >= 400) fail(502, 'reply_failed', 'جواب فرستاده نشد');
        out(200, ['ok' => true]);
    }

    if ($method === 'POST' && $path === '/social/comments/hide') {
        $u = social_user();
        $a = social_need_account($u, 'instagram');
        $b = body();
        $action = !empty($b['hide']) ? 'hide' : 'unhide';
        [$st] = zernio('POST', '/inbox/comments/' . rawurlencode((string)($b['postId'] ?? '')) . '/' . rawurlencode((string)($b['commentId'] ?? '')) . '/' . $action, [], ['accountId' => $a['zernio_account_id']]);
        if ($st >= 400) fail(502, 'failed', 'انجام نشد');
        out(200, ['ok' => true]);
    }

    if ($method === 'POST' && $path === '/social/comments/delete') {
        $u = social_user();
        team_need($u, 'settings');
        $a = social_need_account($u, 'instagram');
        $b = body();
        [$st] = zernio('DELETE', '/inbox/comments/' . rawurlencode((string)($b['postId'] ?? '')), ['accountId' => $a['zernio_account_id'], 'commentId' => (string)($b['commentId'] ?? '')]);
        if ($st >= 400) fail(502, 'failed', 'حذف نشد');
        out(200, ['ok' => true]);
    }

    // ── the page's posts, reels and stories (for "manage page" and labels) ──
    if ($method === 'GET' && $path === '/social/media') {
        $u = social_user();
        $a = social_need_account($u, 'instagram');
        // C34 (19-12): the page's posts took ~25 s (six calls to Zernio, one after the other).
        // The last answer is kept for 2 minutes; «?fresh=1» (pull to refresh) asks again.
        $cdir = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/media_cache';
        $cfile = $cdir . '/' . (int)$u['id'] . '-' . preg_replace('/[^A-Za-z0-9_-]/', '', (string)$a['zernio_account_id']) . '.json';
        if (empty($_GET['fresh']) && is_file($cfile) && filemtime($cfile) > time() - 120) {
            $hit = json_decode((string)@file_get_contents($cfile), true);
            if (is_array($hit)) out(200, $hit + ['cached' => true]);
        }
        $accId = (string)$a['zernio_account_id'];
        $acc = rawurlencode($accId);
        $byId = [];
        $add = function (array $m) use (&$byId) {
            if ($m['id'] === '') return;
            $old = $byId[$m['id']] ?? null;
            if (!$old) { $byId[$m['id']] = $m; return; }
            // keep the richest copy of each field
            foreach ($m as $k => $v) {
                if (($old[$k] ?? null) === null || $old[$k] === '' || $old[$k] === 0) $old[$k] = $v;
            }
            $byId[$m['id']] = $old;
        };
        $followers = null;
        $mediaCount = null;
        // 1) ask Zernio to fetch the newest posts from Instagram (also those posted in the Instagram app)
        [$sx, $jx] = zernio('POST', '/posts/sync-external', [], ['accountId' => $accId], [], 25);
        if ($sx < 400) {
            foreach ((array)(zpick($jx, 'posts') ?? []) as $m) {
                if (is_array($m)) $add(social_media_json($m));
            }
        } else {
            zernio_log('POST', '/posts/sync-external (media)', $sx, (string)json_encode($jx, JSON_UNESCAPED_UNICODE));
        }
        // 2) every post Zernio knows of this page (a year back, newest first)
        for ($page = 1; $page <= 3; $page++) {
            [$sa, $ja] = zernio('GET', '/analytics', [
                'accountId' => $accId, 'platform' => 'instagram', 'source' => 'all', 'fromDate' => date('Y-m-d', time() - 365 * 86400),
                'toDate' => date('Y-m-d', time() + 86400), 'limit' => 50, 'page' => $page, 'sortBy' => 'date', 'order' => 'desc',
            ], null, [], 25);
            if ($sa >= 400) break;
            $posts = (array)(zpick($ja, 'posts') ?? []);
            foreach ($posts as $m) {
                if (is_array($m)) $add(social_media_json($m));
            }
            if (count($posts) < 50 || !zpick($ja, 'pagination.hasMore')) break;
        }
        // 3) posts that have comments (Zernio's comment inbox; also covers old posts)
        [$sc, $jc] = zernio('GET', '/inbox/comments', ['accountId' => $accId, 'platform' => 'instagram', 'limit' => 50, 'sortBy' => 'date', 'sortOrder' => 'desc'], null, [], 20);
        if ($sc < 400) {
            foreach ((array)(zpick($jc, 'data') ?? zlist($jc, ['data', 'posts'])) as $m) {
                if (is_array($m)) $add(social_media_json($m));
            }
        }
        // 4) the page's own profile numbers (Facebook-login pages only)
        [$sb, $jb] = zernio('GET', "/accounts/$acc/instagram/business-discovery", ['username' => $a['username'], 'limit' => 50], null, [], 20);
        if ($sb < 400) {
            $followers = zpick($jb, 'profile.followersCount', 'followers_count', 'business_discovery.followers_count');
            $mediaCount = zpick($jb, 'profile.mediaCount', 'media_count', 'business_discovery.media_count');
            foreach ((array)(zpick($jb, 'media', 'business_discovery.media.data') ?? []) as $m) {
                if (is_array($m) && zpick($m, 'id')) $add(social_media_json($m));
            }
        }
        if ($followers === null) {
            [$sf, $jf] = zernio('GET', '/analytics/instagram/follower-history', ['accountId' => $accId, 'metrics' => 'follower_count', 'metricType' => 'total_value']);
            if ($sf < 400) $followers = zpick($jf, 'metrics.follower_count.total');
        }
        $items = array_values(array_filter($byId, fn($m) => $m['type'] !== 'story'));
        usort($items, fn($x, $y) => strcmp((string)($y['at'] ?? ''), (string)($x['at'] ?? '')));
        [$st2, $j2] = zernio('GET', "/accounts/$acc/instagram/stories");
        $stories = [];
        if ($st2 < 400) {
            foreach (zlist($j2, ['stories', 'data', 'media']) as $m) {
                if (is_array($m) && zpick($m, 'id')) $stories[] = social_media_json($m, 'story');
            }
        }
        foreach (array_merge($items, $stories) as $m) {
            q('INSERT INTO social_media_cache (user_id, post_id, post_type, thumb, caption, updated_at) VALUES (?, ?, ?, ?, ?, ?)
               ON DUPLICATE KEY UPDATE post_type = VALUES(post_type), thumb = VALUES(thumb), caption = VALUES(caption), updated_at = VALUES(updated_at)',
                [$u['id'], $m['id'], $m['type'], mb_substr((string)$m['thumb'], 0, 1000) ?: null, mb_substr($m['caption'], 0, 300), now()]);
        }
        try {
            social_next_bind($u, $a, $items);
        } catch (Throwable $e) {
            error_log('inzo next rule: ' . $e->getMessage());
        }
        $res = ['posts' => $items, 'stories' => $stories, 'username' => $a['username'],
            'followers' => is_numeric($followers) ? (int)$followers : null, 'mediaCount' => is_numeric($mediaCount) ? (int)$mediaCount : count($items)];
        if (!is_dir($cdir)) @mkdir($cdir, 0700, true);
        @file_put_contents($cfile, json_encode($res, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), LOCK_EX);
        out(200, $res);
    }

    // ── another page: profile + recent posts (Instagram allows this for business / creator pages) ──
    if ($method === 'GET' && $path === '/social/lookup') {
        $u = social_user();
        $a = social_need_account($u, 'instagram');
        $name = ltrim(trim((string)($_GET['username'] ?? '')), '@');
        if (!preg_match('#^[A-Za-z0-9._]{1,30}$#', $name)) fail(422, 'bad_input', 'یوزرنیم درست نیست');
        [$st, $j] = zernio('GET', '/accounts/' . rawurlencode((string)$a['zernio_account_id']) . '/instagram/business-discovery', ['username' => $name, 'limit' => 24]);
        if ($st === 404) fail(404, 'not_found', 'این پیج پیدا نشد، یا پیج شخصیه (اینستاگرام فقط پیج‌های کسب‌وکار و کریتور رو نشون می‌ده)');
        if ($st >= 400) fail(502, 'unavailable', 'اینستاگرام اجازه‌ی دیدن این پیج رو نداد');
        $media = [];
        foreach ((array)(zpick($j, 'media') ?? []) as $m) {
            if (is_array($m) && zpick($m, 'id')) $media[] = social_media_json($m);
        }
        out(200, [
            'username' => (string)(zpick($j, 'profile.username') ?? $name),
            'name' => zpick($j, 'profile.name'),
            'bio' => zpick($j, 'profile.biography'),
            'website' => zpick($j, 'profile.website'),
            'picture' => zpick($j, 'profile.profilePictureUrl'),
            'followers' => zpick($j, 'profile.followersCount'),
            'follows' => zpick($j, 'profile.followsCount'),
            'mediaCount' => zpick($j, 'profile.mediaCount'),
            'media' => $media,
        ]);
    }

    // ── posts the page is tagged in ──
    if ($method === 'GET' && $path === '/social/tags') {
        $u = social_user();
        $a = social_need_account($u, 'instagram');
        [$st, $j] = zernio('GET', '/accounts/' . rawurlencode((string)$a['zernio_account_id']) . '/instagram/tags', ['limit' => 30]);
        $list = [];
        foreach ($st < 400 ? zlist($j, ['data', 'media', 'tags']) : [] as $m) {
            if (!is_array($m)) continue;
            $x = social_media_json($m);
            $x['by'] = (string)(zpick($m, 'username', 'owner.username') ?? '');
            $list[] = $x;
        }
        out(200, ['list' => $list, 'ok' => $st < 400]);
    }

    // ── one live story's numbers ──
    if ($method === 'GET' && preg_match('#^/social/stories/([0-9_]{5,40})/insights$#', $path, $m)) {
        $u = social_user();
        $a = social_need_account($u, 'instagram');
        [$st, $j] = zernio('GET', '/accounts/' . rawurlencode((string)$a['zernio_account_id']) . '/instagram/stories/' . $m[1] . '/insights');
        if ($st >= 400) fail(502, 'unavailable', 'آمار این استوری هنوز آماده نیست');
        $n = fn(string ...$k) => (int)(zpick($j, ...$k) ?? zfind($j, array_map(fn($x) => strtolower(str_replace('_', '', $x)), $k)) ?? 0);
        out(200, [
            'reach' => $n('reach', 'insights.reach', 'metrics.reach'),
            'views' => $n('views', 'impressions', 'insights.views', 'metrics.views'),
            'replies' => $n('replies', 'insights.replies', 'metrics.replies'),
            'shares' => $n('shares', 'insights.shares', 'metrics.shares'),
            'exits' => $n('exits', 'navigation.exits'),
            'tapsForward' => $n('taps_forward', 'tapsForward', 'navigation.taps_forward'),
            'tapsBack' => $n('taps_back', 'tapsBack', 'navigation.taps_back'),
        ]);
    }

    // ── analytics: Instagram's own numbers; the app turns them into advice ──
    if ($method === 'GET' && $path === '/social/insights') {
        $u = social_user();
        $a = social_need_account($u, 'instagram');
        $acc = (string)$a['zernio_account_id'];
        $day = fn(int $back) => date('Y-m-d', time() - $back * 86400);
        $from = $day(29);
        $to = $day(0);
        $get = function (string $path, array $q) {
            [$st, $j] = zernio('GET', $path, $q);
            return $st < 400 ? $j : null;
        };
        // 29-12: profile views aren't in the four numbers it sends by default: asked for by name
        $page = function (string $from, string $to) use ($get, $acc) {
            $at = ['accountId' => $acc, 'fromDate' => $from, 'toDate' => $to];
            return $get('/analytics/instagram/account-insights', $at + ['metrics' => 'reach,views,accounts_engaged,total_interactions,profile_views,website_clicks,saves,shares'])
                ?? $get('/analytics/instagram/account-insights', $at);
        };
        out(200, [
            'insights' => $page($from, $to),
            'before' => $page($day(59), $day(30)),
            'followers' => $get('/accounts/follower-stats', ['accountIds' => $acc, 'fromDate' => $from, 'toDate' => $to, 'granularity' => 'daily']),
            'bestTime' => $get('/analytics/best-time', ['accountId' => $acc, 'platform' => 'instagram', 'profileId' => $u['zernio_profile_id']]),
            'frequency' => $get('/analytics/posting-frequency', ['accountId' => $acc, 'platform' => 'instagram', 'profileId' => $u['zernio_profile_id']]),
        ]);
    }

    // ── publishing (post, carousel, reel, story), now or scheduled ──
    if ($method === 'POST' && $path === '/social/publish') {
        // a new post: the page's cached posts (C34) are out of date
        $u = social_user(true);
        team_need($u, 'publish');
        foreach (glob((string)cfg('storage_dir', __DIR__ . '/../storage') . '/media_cache/' . (int)$u['id'] . '-*.json') ?: [] as $f) @unlink($f);
        $a = social_need_account($u, 'instagram');
        $b = body();
        $kind = in_array($b['kind'] ?? '', ['post', 'reel', 'story'], true) ? $b['kind'] : 'post';
        $media = [];
        foreach ((array)($b['media'] ?? []) as $m) {
            $url = is_array($m) ? (string)($m['url'] ?? '') : '';
            if (!preg_match('#^https://#i', $url)) continue;
            $media[] = ['url' => $url, 'type' => ($m['type'] ?? '') === 'video' ? 'video' : 'image'];
        }
        if (!$media) fail(422, 'no_media', 'دست‌کم یه عکس یا ویدیو انتخاب کن');
        if (count($media) > 10) fail(422, 'too_many', 'حداکثر ۱۰ تا عکس یا ویدیو');
        if ($kind === 'reel' && (count($media) !== 1 || $media[0]['type'] !== 'video')) fail(422, 'reel_video', 'ریلز فقط یه ویدیو می‌خواد');
        if ($kind === 'story' && count($media) !== 1) fail(422, 'story_one', 'استوری فقط یه عکس یا ویدیو می‌خواد');
        $caption = mb_substr((string)($b['caption'] ?? ''), 0, 2200);
        $psd = [];
        if ($kind === 'story') $psd['contentType'] = 'story';
        if ($kind !== 'story') {
            if (array_key_exists('comments', $b)) $psd['commentsEnabled'] = (bool)$b['comments'];
            $fc = trim((string)($b['firstComment'] ?? ''));
            if ($fc !== '' && $kind === 'post') $psd['firstComment'] = mb_substr($fc, 0, 2200);
            $col = array_slice(array_values(array_filter(array_map(fn($x) => ltrim(trim((string)$x), '@'), (array)($b['collaborators'] ?? [])))), 0, 3);
            if ($col) $psd['collaborators'] = $col;
        }
        $tags = [];
        foreach ((array)($b['tags'] ?? []) as $t) {
            if (!is_array($t) || trim((string)($t['username'] ?? '')) === '') continue;
            $tag = ['username' => ltrim(trim((string)$t['username']), '@')];
            if (isset($t['x'], $t['y'])) { $tag['x'] = max(0, min(1, (float)$t['x'])); $tag['y'] = max(0, min(1, (float)$t['y'])); }
            if (isset($t['index'])) $tag['mediaIndex'] = max(0, (int)$t['index']);
            $tags[] = $tag;
        }
        if ($tags) $psd['userTags'] = array_slice($tags, 0, 20);
        if ($kind === 'reel') {
            $psd['shareToFeed'] = !array_key_exists('shareToFeed', $b) || (bool)$b['shareToFeed'];
            if (preg_match('#^https://#i', (string)($b['coverUrl'] ?? ''))) $psd['instagramThumbnail'] = (string)$b['coverUrl'];
            elseif (isset($b['thumbOffset'])) $psd['thumbOffset'] = max(0, (int)$b['thumbOffset']);
            $an = trim((string)($b['audioName'] ?? ''));
            if ($an !== '') $psd['audioName'] = mb_substr($an, 0, 80);
        }
        if (!empty($b['ai'])) $psd['isAiGenerated'] = true;
        if (!empty($b['mute']) && $kind !== 'post') $psd['muteAudio'] = true;
        $entry = ['platform' => 'instagram', 'accountId' => (string)$a['zernio_account_id']];
        if ($psd) $entry['platformSpecificData'] = $psd;
        $req = ['content' => $caption, 'mediaItems' => $media, 'platforms' => [$entry], 'externalId' => 'inzo-' . $u['id']];
        $when = (string)($b['schedule'] ?? '');
        if ($when !== '' && ($t = strtotime($when)) && $t > time() + 120) {
            $req['scheduledFor'] = gmdate('Y-m-d\TH:i:s\Z', $t);
        } else {
            $req['publishNow'] = true;
        }
        [$st, $j] = zernio('POST', '/posts', [], $req, [], 90);
        $status = (string)(zpick($j, 'post.status') ?? '');
        if ($st >= 400 || in_array($status, ['failed', 'partial'], true)) {
            $msg = (string)(zpick($j, 'post.platforms.0.errorMessage', 'platformResults.0.error', 'error', 'message') ?? '');
            zernio_log('POST', '/posts (publish failed)', $st, (string)json_encode($j, JSON_UNESCAPED_UNICODE));
            fail(502, 'publish_failed', $msg !== '' ? 'اینستاگرام قبول نکرد: ' . mb_substr($msg, 0, 160) : 'منتشر نشد؛ دوباره امتحان کن');
        }
        out(200, [
            'ok' => true,
            'id' => zpick($j, 'post._id', 'post.id'),
            'status' => $status ?: (isset($req['scheduledFor']) ? 'scheduled' : 'published'),
            'url' => zpick($j, 'post.platforms.0.platformPostUrl'),
            'postId' => zpick($j, 'post.platforms.0.platformPostId'),
        ]);
    }

    if ($method === 'GET' && $path === '/social/publish/limit') {
        $u = social_user();
        $a = social_need_account($u, 'instagram');
        [$st, $j] = zernio('GET', '/accounts/' . rawurlencode((string)$a['zernio_account_id']) . '/instagram/publishing-limit');
        out(200, $st < 400 ? [
            'used' => zpick($j, 'quotaUsage', 'quota_usage', 'data.quota_usage', 'usage', 'used'),
            'total' => zpick($j, 'config.quota_total', 'quotaTotal', 'quota_total', 'data.config.quota_total', 'limit', 'total'),
        ] : ['used' => null, 'total' => null]);
    }

    if ($method === 'GET' && $path === '/social/scheduled') {
        $u = social_user();
        social_need_account($u, 'instagram');
        [$st, $j] = zernio('GET', '/posts', ['profileId' => $u['zernio_profile_id'], 'status' => 'scheduled', 'platform' => 'instagram', 'limit' => 50]);
        $list = [];
        foreach ($st < 400 ? zlist($j, ['posts', 'data']) : [] as $p) {
            if (!is_array($p)) continue;
            $list[] = [
                'id' => (string)zpick($p, '_id', 'id'),
                'caption' => (string)(zpick($p, 'content') ?? ''),
                'at' => zpick($p, 'scheduledFor'),
                'thumb' => zpick($p, 'mediaItems.0.thumbnailUrl', 'mediaItems.0.url'),
                'kind' => zpick($p, 'platforms.0.platformSpecificData.contentType') === 'story' ? 'story' : (zpick($p, 'mediaItems.0.type') === 'video' ? 'reel' : 'post'),
            ];
        }
        out(200, ['list' => $list]);
    }

    // C7 (24-12): a scheduled post at another time («بنداز برای فردا»)
    if (($method === 'DELETE' || $method === 'PATCH') && preg_match('#^/social/scheduled/([A-Za-z0-9_-]{6,64})$#', $path, $m)) {
        $u = social_user();
        team_need($u, 'publish');
        // only this user's own posts
        [$sg, $jg] = zernio('GET', '/posts/' . $m[1]);
        $owner = (string)(zpick($jg, 'post.profileId._id', 'post.profileId', 'profileId') ?? '');
        if ($sg >= 400 || $owner === '' || $owner !== (string)$u['zernio_profile_id']) fail(404, 'not_found', 'پیدا نشد');
        if ($method === 'PATCH') {
            $t = strtotime((string)(body()['at'] ?? ''));
            if (!$t || $t < time() + 600 || $t > time() + 75 * 86400) fail(422, 'bad_time', 'زمانش باید از ده دقیقه‌ی دیگه تا ۷۵ روز دیگه باشه');
            if ((string)(zpick($jg, 'post.status', 'status') ?? '') === 'published') fail(409, 'gone', 'این پست منتشر شده');
            [$st] = zernio('PUT', '/posts/' . $m[1], [], ['scheduledFor' => gmdate('Y-m-d\TH:i:s\Z', $t)]);
            if ($st >= 400) zfail($st, 'زمانش عوض نشد');
            out(200, ['ok' => true, 'at' => gmdate('Y-m-d\TH:i:s\Z', $t)]);
        }
        [$st] = zernio('DELETE', '/posts/' . $m[1]);
        if ($st >= 400) zfail($st, 'لغو نشد');
        out(200, ['ok' => true]);
    }

    // ── 19-12: a smart DM for the NEXT post / reel (not posted yet). Kept here until it's out,
    // then it becomes an ordinary rule on that post (social_next_bind, every minute + when the app looks)
    if ($method === 'POST' && $path === '/social/automations' && (string)(body()['postId'] ?? '') === 'next') {
        $u = social_user(true);
        social_need_business($u);
        team_need($u, 'automation');
        social_need_account($u, 'instagram');
        $b = body();
        $kind = in_array($b['postType'] ?? '', ['post', 'reel'], true) ? $b['postType'] : 'any';
        unset($b['postId'], $b['postTitle'], $b['thumb']);
        if ((int)val('SELECT COUNT(*) FROM social_next_rules WHERE user_id = ? AND bound_zid IS NULL', [$u['id']]) >= 5) fail(429, 'too_many', 'حداکثر ۵ قانون منتظر پست بعدی');
        $known = array_column(q('SELECT post_id FROM social_media_cache WHERE user_id = ?', [$u['id']])->fetchAll(), 'post_id');
        foreach ((array)($b['known'] ?? []) as $k) if (is_string($k) && $k !== '') $known[] = $k;
        unset($b['known']);
        // C5 (24-12): «از ساعت ۹ شب به بعد»: a post before that isn't the one
        $from = is_string($b['fromAt'] ?? null) ? strtotime($b['fromAt']) : false;
        unset($b['fromAt']);
        social_automation_body($b, ['zernio_account_id' => ''], '', true); // a mistake in it is said now, not when the post is out
        if ($from !== false && ($from < time() - 3600 || $from > time() + 30 * 86400)) $from = false;
        q('INSERT INTO social_next_rules (user_id, kind, body, known, created_at, from_at) VALUES (?, ?, ?, ?, ?, ?)',
            [$u['id'], $kind, json_encode($b, JSON_UNESCAPED_UNICODE), json_encode(array_values(array_unique($known))), now(), $from !== false ? date('Y-m-d H:i:s', $from) : null]);
        out(200, ['automation' => social_next_json(row('SELECT * FROM social_next_rules WHERE id = ?', [(int)db()->lastInsertId()]))]);
    }
    // C5: «این نبود»: off that post, and it waits for the next one again
    if ($method === 'POST' && preg_match('#^/social/automations/next-(\d+)/wrong$#', $path, $m)) {
        $u = social_user(true);
        social_need_business($u);
        team_need($u, 'automation');
        $r = row('SELECT * FROM social_next_rules WHERE id = ? AND user_id = ? AND bound_zid IS NOT NULL', [(int)$m[1], $u['id']]);
        if (!$r) fail(404, 'not_found', 'این قانون پیدا نشد');
        [$st] = zernio('DELETE', '/comment-automations/' . rawurlencode((string)$r['bound_zid']));
        if ($st >= 400 && $st !== 404) fail(502, 'failed', 'از روی اون پست برداشته نشد؛ دوباره امتحان کن');
        $known = json_decode((string)$r['known'], true) ?: [];
        $known[] = (string)$r['bound_post'];
        q('UPDATE social_next_rules SET bound_zid = NULL, bound_post = NULL, bound_at = NULL, known = ? WHERE id = ?', [json_encode(array_values(array_unique($known))), $r['id']]);
        out(200, ['automation' => social_next_json(row('SELECT * FROM social_next_rules WHERE id = ?', [$r['id']]))]);
    }
    if (preg_match('#^/social/automations/next-(\d+)$#', $path, $m) && in_array($method, ['PATCH', 'DELETE'], true)) {
        $u = social_user(false);
        team_need($u, 'automation');
        $r = row('SELECT * FROM social_next_rules WHERE id = ? AND user_id = ? AND bound_zid IS NULL', [(int)$m[1], $u['id']]);
        if (!$r) fail(404, 'not_found', 'این قانون دیگه منتظر نیست (به پست وصل شده یا پاک شده)');
        if ($method === 'DELETE') {
            q('DELETE FROM social_next_rules WHERE id = ?', [$r['id']]);
            out(200, ['ok' => true]);
        }
        $b = body();
        $old = json_decode((string)$r['body'], true) ?: [];
        if (array_key_exists('dms', $b)) {
            unset($b['postId'], $b['postTitle'], $b['thumb'], $b['known']);
            social_automation_body($b, ['zernio_account_id' => ''], '', true);
            $from = is_string($b['fromAt'] ?? null) ? strtotime($b['fromAt']) : false;
            unset($b['fromAt']);
            q('UPDATE social_next_rules SET from_at = ? WHERE id = ?', [$from !== false && $from < time() + 30 * 86400 ? date('Y-m-d H:i:s', $from) : null, $r['id']]);
            $old = $b;
        } else {
            $old['active'] = ($b['active'] ?? true) !== false;
        }
        q('UPDATE social_next_rules SET body = ? WHERE id = ?', [json_encode($old, JSON_UNESCAPED_UNICODE), $r['id']]);
        out(200, ['automation' => social_next_json(row('SELECT * FROM social_next_rules WHERE id = ?', [$r['id']]))]);
    }

    // ── smart DMs (comment → reply + DM), run by Zernio even when the phone is off ──
    if ($method === 'GET' && $path === '/social/automations') {
        $u = social_user();
        $a = social_need_account($u, 'instagram');
        [$st, $j] = zernio('GET', '/comment-automations', ['profileId' => $u['zernio_profile_id'], 'accountId' => $a['zernio_account_id']]);
        if ($st >= 400) zfail($st, 'قانون‌ها نیومدن؛ دوباره امتحان کن');
        $meta = [];
        foreach (q('SELECT * FROM social_automation_meta WHERE user_id = ?', [$u['id']]) as $m) $meta[$m['zid']] = $m;
        $list = [];
        foreach (zlist($j, ['automations', 'data']) as $x) {
            if (!is_array($x)) continue;
            $id = (string)zpick($x, 'id', '_id');
            $list[] = social_automation_json($x, $meta[$id] ?? null);
        }
        foreach (q('SELECT * FROM social_next_rules WHERE user_id = ? AND bound_zid IS NULL ORDER BY id', [$u['id']])->fetchAll() as $r) $list[] = social_next_json($r);
        out(200, ['list' => $list]);
    }

    // 29-12: who got this rule's DM (and why some didn't): for «what did it sell» and the failures
    if ($method === 'GET' && preg_match('#^/social/automations/([A-Za-z0-9_-]{6,64})/people$#', $path, $m)) {
        $u = social_user();
        social_need_business($u);
        $a = social_need_account($u, 'instagram');
        social_automation_mine($u, $a, $m[1]);
        $list = [];
        $more = false;
        for ($i = 0; $i < 4; $i++) {
            [$st, $j] = zernio('GET', '/comment-automations/' . rawurlencode($m[1]) . '/logs', ['limit' => 100, 'skip' => $i * 100]);
            if ($st >= 400) {
                if ($i === 0) zfail($st, 'لیست نیومد؛ دوباره امتحان کن');
                $more = true;
                break;
            }
            $l = zlist($j, ['logs', 'data']);
            foreach ($l as $x) {
                if (!is_array($x)) continue;
                $list[] = [
                    'id' => (string)(zpick($x, 'commenterId') ?? ''),
                    'user' => ltrim((string)(zpick($x, 'commenterUsername') ?? ''), '@'),
                    'name' => (string)(zpick($x, 'commenterName') ?? ''),
                    'at' => zpick($x, 'createdAt'),
                    'status' => (string)(zpick($x, 'status') ?? ''),
                    'clicked' => (int)(zpick($x, 'clickCount') ?? 0) > 0 || (bool)zpick($x, 'clickedAt'),
                    'error' => mb_substr(is_string($e = zpick($x, 'error', 'platformError.message', 'mediaError')) ? $e : '', 0, 200),
                ];
            }
            $more = (bool)zpick($j, 'pagination.hasMore');
            if (!$more) break;
        }
        out(200, ['list' => $list, 'more' => $more]);
    }

    if ($method === 'POST' && $path === '/social/automations') {
        $u = social_user(true);
        social_need_business($u);
        team_need($u, 'automation');
        $a = social_need_account($u, 'instagram');
        $b = body();
        if ((int)val("SELECT COUNT(*) FROM social_automation_meta WHERE user_id = ?", [$u['id']]) >= 200) fail(429, 'too_many', 'تعداد قانون‌ها زیاده');
        [$st, $j] = zernio('POST', '/comment-automations', [], social_automation_body($b, $a, (string)$u['zernio_profile_id'], true));
        $auto = zpick($j, 'automation') ?? $j;
        $id = (string)(zpick(is_array($auto) ? $auto : [], 'id', '_id') ?? '');
        if ($st >= 400 || $id === '') fail(502, 'save_failed', 'ذخیره نشد: ' . zerr($j));
        social_meta_save((int)$u['id'], $id, $b);
        out(200, ['automation' => social_automation_json($auto, row('SELECT * FROM social_automation_meta WHERE user_id = ? AND zid = ?', [$u['id'], $id]))]);
    }

    if (preg_match('#^/social/automations/([A-Za-z0-9_-]{6,64})$#', $path, $m) && in_array($method, ['PATCH', 'DELETE'], true)) {
        // turning one off or deleting it never needs a subscription
        $u = social_user($method === 'PATCH' && !empty(body()['active']));
        if ($method === 'PATCH' && (!empty(body()['active']) || array_key_exists('dms', body()))) social_need_business($u);
        team_need($u, 'automation');
        $a = social_need_account($u, 'instagram');
        $id = $m[1];
        social_automation_mine($u, $a, $id);
        if ($method === 'DELETE') {
            zernio('DELETE', '/comment-automations/' . rawurlencode($id));
            q('DELETE FROM social_automation_meta WHERE user_id = ? AND zid = ?', [$u['id'], $id]);
            out(200, ['ok' => true]);
        }
        $b = body();
        $patch = array_key_exists('dms', $b) ? social_automation_body($b, $a, (string)$u['zernio_profile_id'], false) : ['isActive' => ($b['active'] ?? true) !== false];
        [$st, $j, $kept] = social_automation_patch($id, $patch);
        if ($st >= 400) fail(502, 'save_failed', 'ذخیره نشد: ' . zerr($j));
        if (array_key_exists('dms', $b)) social_meta_save((int)$u['id'], $id, $b);
        $auto = zpick($j, 'automation') ?? $j;
        out(200, ['kept' => $kept, 'automation' => social_automation_json(is_array($auto) ? $auto : [], row('SELECT * FROM social_automation_meta WHERE user_id = ? AND zid = ?', [$u['id'], $id]))]);
    }

    // ── Instagram ice breakers: up to 4 questions a person can tap before writing ──
    if ($path === '/social/icebreakers') {
        $u = social_user();
        if ($method === 'GET') {
            $s = row('SELECT icebreakers FROM social_settings WHERE user_id = ? AND platform = ?', [$u['id'], 'instagram']);
            $list = json_decode((string)($s['icebreakers'] ?? '[]'), true);
            out(200, ['list' => is_array($list) ? $list : []]);
        }
        if ($method === 'PUT') {
            if (body()['list'] ?? []) social_need_business($u);
            $a = social_need_account($u, 'instagram');
            $in = (array)(body()['list'] ?? []);
            $list = [];
            foreach ($in as $x) {
                $q = mb_substr(trim((string)($x['q'] ?? '')), 0, 80);
                $ans = mb_substr(trim((string)($x['a'] ?? '')), 0, 900);
                if ($q !== '' && $ans !== '') $list[] = ['q' => $q, 'a' => $ans];
                if (count($list) >= 4) break;
            }
            if ($list) {
                $ib = [];
                foreach ($list as $i => $x) $ib[] = ['question' => $x['q'], 'payload' => 'INZO_IB_' . $i];
                [$st, $j] = zernio('PUT', '/accounts/' . rawurlencode((string)$a['zernio_account_id']) . '/instagram-ice-breakers', [], ['ice_breakers' => $ib]);
            } else {
                [$st, $j] = zernio('DELETE', '/accounts/' . rawurlencode((string)$a['zernio_account_id']) . '/instagram-ice-breakers');
                if ($st === 404) $st = 200;
            }
            if ($st >= 400) {
                social_problem('icebreakers HTTP ' . $st, mb_substr(json_encode($j, JSON_UNESCAPED_UNICODE) ?: '', 0, 2000));
                zfail($st, 'اینستاگرام سؤال‌ها رو نگرفت: ' . zerr($j));
            }
            q('INSERT INTO social_settings (user_id, platform, welcome_on, welcome_text, icebreakers) VALUES (?, ?, 0, \'\', ?)
               ON DUPLICATE KEY UPDATE icebreakers = VALUES(icebreakers)', [$u['id'], 'instagram', json_encode($list, JSON_UNESCAPED_UNICODE)]);
            out(200, ['list' => $list]);
        }
    }

    // ── welcome message for a first DM ──
    if ($path === '/social/settings') {
        $u = need_shop();
        if ($method === 'GET') {
            $platform = social_platform($_GET['platform'] ?? '');
            $s = row('SELECT * FROM social_settings WHERE user_id = ? AND platform = ?', [$u['id'], $platform]);
            out(200, ['welcomeOn' => (bool)($s['welcome_on'] ?? false), 'welcomeText' => (string)($s['welcome_text'] ?? '')]);
        }
        if ($method === 'POST') {
            $b = body();
            $platform = social_platform($b['platform'] ?? '');
            q('INSERT INTO social_settings (user_id, platform, welcome_on, welcome_text) VALUES (?, ?, ?, ?)
               ON DUPLICATE KEY UPDATE welcome_on = VALUES(welcome_on), welcome_text = VALUES(welcome_text)',
                [$u['id'], $platform, !empty($b['welcomeOn']) ? 1 : 0, mb_substr(trim((string)($b['welcomeText'] ?? '')), 0, 900)]);
            out(200, ['ok' => true]);
        }
    }
}

/** Zernio tells us about new DMs and comments the moment they arrive. */
function social_webhook(): void
{
    $raw = (string)file_get_contents('php://input');
    $secret = flag('zernio_webhook_secret', '');
    $sig = strtolower((string)($_SERVER['HTTP_X_ZERNIO_SIGNATURE'] ?? ''));
    if ($secret === '' || !hash_equals(hash_hmac('sha256', $raw, $secret), $sig)) out(401, ['ok' => false]);
    $e = json_decode($raw, true);
    if (!is_array($e)) out(200, ['ok' => true]);
    $event = (string)($e['event'] ?? '');
    $eid = (string)($e['id'] ?? ($_SERVER['HTTP_X_ZERNIO_EVENT_ID'] ?? ''));
    if ($event === 'webhook.test' || !empty($e['test'])) out(200, ['ok' => true]);

    $accId = (string)(zpick($e, 'account.accountId', 'account.id', 'message.accountId', 'comment.accountId') ?? '');
    $acc = $accId !== '' ? row("SELECT * FROM social_accounts WHERE zernio_account_id = ? ORDER BY status = 'active' DESC, id DESC LIMIT 1", [$accId]) : null;
    if (!$acc) out(200, ['ok' => true]);
    $userId = (int)$acc['user_id'];
    $platform = (string)$acc['platform'];

    if ($event === 'account.disconnected') {
        q("UPDATE social_accounts SET status = 'disconnected' WHERE id = ?", [$acc['id']]);
        social_event($userId, $platform, 'status', $eid, ['status' => 'disconnected']);
        out(200, ['ok' => true]);
    }

    $welcome = null;
    if (in_array($event, ['message.received', 'message.sent'], true)) {
        $msg = (array)($e['message'] ?? []);
        if (zpick($e, 'metadata.standby')) out(200, ['ok' => true]);
        $att = social_attachments(zpick($msg, 'attachments') ?? []);
        $story = null;
        foreach ($att as $a) {
            if ($a['kind'] === 'story_mention') $story = 'mention';
        }
        if (zpick($msg, 'storyReply')) $story = 'reply';
        $data = [
            'conv' => (string)(zpick($msg, 'conversationId') ?? zpick($e, 'conversation.id', 'conversation._id') ?? ''),
            'out' => $event === 'message.sent',
            'text' => mb_substr((string)(zpick($msg, 'text', 'message') ?? ''), 0, 1000),
            'att' => array_map(fn($a) => ['type' => $a['type'], 'kind' => $a['kind']], $att),
            'name' => (string)(zpick($msg, 'sender.name', 'sender.username') ?? zpick($e, 'conversation.participantName') ?? ''),
            'username' => (string)(zpick($msg, 'sender.username') ?? ''),
            'picture' => zpick($msg, 'sender.picture', 'sender.profilePicture'),
            'senderId' => (string)(zpick($msg, 'sender.id') ?? ''),
            // the customer's own id whichever way the message went (one chat per person in the app)
            'participant' => (string)(zpick($e, 'conversation.participantId', 'conversation.participant.id') ?? ($event === 'message.received' ? zpick($msg, 'sender.id') : zpick($msg, 'recipient.id', 'recipientId')) ?? ''),
            'at' => zpick($msg, 'sentAt'),
            'story' => $story,
        ];
        if ($data['conv'] !== '') social_conv_seen($userId, $platform, [$data['conv']]);
        $ok = social_event($userId, $platform, $story && $platform === 'instagram' && $event === 'message.received' ? 'story' : 'message', $eid, $data);
        // T7: the smart seller answers here when the phone is away (after Zernio has its answer)
        if ($ok && $platform === 'instagram' && !$story) {
            seller_media_note($acc, $data['conv'], $event === 'message.sent', $att);
            seller_later($acc, $data['conv'], $data['participant'] !== '' ? $data['participant'] : $data['senderId'], $event === 'message.sent', seller_dm_text(['text' => $data['text'], 'att' => $att]));
        }
        $known = fn(string $id) => q('INSERT IGNORE INTO social_contacts (user_id, platform, sender_id, first_at) VALUES (?, ?, ?, ?)', [$userId, $platform, mb_substr($id, 0, 80), now()])->rowCount() === 1;
        // someone you wrote to is no longer «new» (even if they never wrote since Inzo was connected)
        if ($ok && $event === 'message.sent') {
            if ($data['participant'] !== '') $known($data['participant']);
            if ($data['conv'] !== '') $known('c:' . $data['conv']);
        }
        // first DM from this person → the welcome message (if turned on): new by person AND by chat,
        // and (checked after answering Zernio) a chat with no earlier messages at all
        if ($ok && $event === 'message.received' && $data['senderId'] !== '' && $data['conv'] !== '') {
            $isNew = $known($data['senderId']);
            if ($data['participant'] !== '' && $data['participant'] !== $data['senderId']) $isNew = $known($data['participant']) && $isNew;
            $isNew = $known('c:' . $data['conv']) && $isNew;
            // v75: personal: neither the shop's welcome nor its starter answers
            $biz = !social_is_personal($userId);
            $s = $isNew && $biz ? row('SELECT * FROM social_settings WHERE user_id = ? AND platform = ? AND welcome_on = 1', [$userId, $platform]) : null;
            if ($s && trim((string)$s['welcome_text']) !== '') $welcome = [$data['conv'], (string)$s['welcome_text']];
            // a tapped ice breaker gets its own answer (instead of the welcome)
            if ($platform === 'instagram' && $biz) {
                $ib = row('SELECT icebreakers FROM social_settings WHERE user_id = ? AND platform = ?', [$userId, 'instagram']);
                $list = json_decode((string)($ib['icebreakers'] ?? '[]'), true);
                $payload = (string)(zpick($msg, 'postback.payload', 'payload', 'metadata.payload', 'quickReply.payload') ?? '');
                if (is_array($list) && $list) {
                    $hit = null;
                    if (preg_match('/^INZO_IB_(\d)$/', $payload, $pm)) $hit = $list[(int)$pm[1]] ?? null;
                    if (!$hit) {
                        foreach ($list as $x) {
                            if (trim((string)($x['q'] ?? '')) === trim($data['text'])) $hit = $x;
                        }
                    }
                    if ($hit && trim((string)($hit['a'] ?? '')) !== '') $welcome = [$data['conv'], (string)$hit['a'], 'ib'];
                }
            }
        }
    } elseif ($event === 'comment.received') {
        $c = (array)($e['comment'] ?? []);
        if (zpick($c, 'author.isOwnAccount')) out(200, ['ok' => true]);
        social_event($userId, $platform, 'comment', $eid, [
            'commentId' => (string)(zpick($c, 'id') ?? ''),
            'postId' => (string)(zpick($c, 'platformPostId', 'postId') ?? zpick($e, 'post.platformPostId', 'post.id') ?? ''),
            'text' => mb_substr((string)(zpick($c, 'text', 'message') ?? ''), 0, 1000),
            'user' => (string)(zpick($c, 'author.username') ?? ''),
            'name' => (string)(zpick($c, 'author.name') ?? ''),
            'picture' => zpick($c, 'author.picture'),
            'parent' => zpick($c, 'parentCommentId'),
            'isReply' => (bool)zpick($c, 'isReply'),
            'live' => (bool)zpick($c, 'isLive'),
            'ad' => zpick($c, 'ad') ? true : false,
            'thumb' => zpick($e, 'post.imageUrl'),
            'permalink' => zpick($e, 'post.permalink'),
            'caption' => mb_substr((string)(zpick($e, 'post.content') ?? ''), 0, 200),
            'at' => zpick($c, 'createdAt'),
        ]);
    } elseif ($event === 'message.read') {
        social_event($userId, $platform, 'read', $eid, ['conv' => (string)(zpick($e, 'message.conversationId', 'conversation.id') ?? '')]);
    }

    if ($welcome === null) out(200, ['ok' => true]);
    // answer Zernio right away, then send the welcome
    http_response_code(200);
    header('Content-Type: application/json');
    echo '{"ok":true}';
    if (function_exists('fastcgi_finish_request')) fastcgi_finish_request();
    if ($platform === 'whatsapp' && wa_used($userId) >= wa_cap()) exit;
    $GLOBALS['seller_skip'] = true;
    // an old contact whose earlier messages predate Inzo: the chat's own history says so
    // (an ice-breaker answer goes to anyone who tapped it)
    if (($welcome[2] ?? '') === 'ib') {
        zernio('POST', '/inbox/conversations/' . rawurlencode($welcome[0]) . '/messages', [], ['accountId' => $acc['zernio_account_id'], 'message' => $welcome[1]]);
        exit;
    }
    [$sh, $jh] = zernio('GET', '/inbox/conversations/' . rawurlencode($welcome[0]) . '/messages', ['accountId' => $acc['zernio_account_id'], 'limit' => 5, 'sortOrder' => 'desc'], null, [], 12);
    if ($sh >= 400 || count(array_filter(zlist($jh, ['messages', 'data']), 'is_array')) > 1) exit;
    [$st] = zernio('POST', '/inbox/conversations/' . rawurlencode($welcome[0]) . '/messages', [], ['accountId' => $acc['zernio_account_id'], 'message' => $welcome[1]]);
    if ($st < 400 && $platform === 'whatsapp') wa_count($userId);
    exit;
}

/** Stores one event for the app to pick up (duplicates from Zernio's retries are ignored). */
function social_event(int $userId, string $platform, string $kind, string $eid, array $data): bool
{
    $eid = $eid !== '' ? mb_substr($eid, 0, 64) : random_token(12);
    return q('INSERT IGNORE INTO social_events (user_id, platform, kind, zid, data, created_at) VALUES (?, ?, ?, ?, ?, ?)',
        [$userId, $platform, $kind, $eid, json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), now()])->rowCount() === 1;
}

/** Registers (or refreshes) Inzo's webhook at Zernio. Called from the admin panel. */
function zernio_register_webhook(): array
{
    $secret = flag('zernio_webhook_secret', '');
    if ($secret === '') {
        $secret = random_token(24);
        set_flag('zernio_webhook_secret', $secret);
    }
    $url = rtrim((string)cfg('api_url', ''), '/') . '/hooks/zernio';
    $body = [
        'name' => 'Inzo',
        'url' => $url,
        'secret' => $secret,
        'events' => ['message.received', 'message.sent', 'message.read', 'comment.received', 'account.connected', 'account.disconnected'],
        'isActive' => true,
    ];
    $id = flag('zernio_webhook_id', '');
    if ($id !== '') {
        [$st, $j] = zernio('PUT', '/webhooks/settings', [], $body + ['webhookId' => $id]);
        if ($st < 400) return ['ok' => true, 'id' => $id, 'url' => $url];
    }
    [$st, $j] = zernio('POST', '/webhooks/settings', [], $body);
    $id = (string)(zpick($j, 'webhook._id', 'webhook.id', '_id', 'id', 'data.id') ?? '');
    if ($st >= 400) return ['ok' => false, 'error' => zerr($j)];
    if ($id !== '') set_flag('zernio_webhook_id', $id);
    return ['ok' => true, 'id' => $id, 'url' => $url];
}

/** Hourly: smart DMs with an end date switch off; old events go. */
/** Disconnects one platform and drops what we kept about it (also used when the account is deleted). */
function social_forget(array $u, string $platform): void
{
    $a = social_account((int)$u['id'], $platform);
    if ($a) {
        if (meta_is($a)) {
            // Meta: stop the webhook for this page; the token is wiped below
            if ($a['meta_mode'] === 'fb') meta_call($a, 'DELETE', meta_node($a) . '/subscribed_apps', [], null, 8);
            q('UPDATE social_accounts SET meta_token = NULL WHERE id = ?', [$a['id']]);
        } elseif (zernio_ready()) {
            zernio('DELETE', '/accounts/' . rawurlencode((string)$a['zernio_account_id']));
        }
        q("UPDATE social_accounts SET status = 'removed' WHERE id = ?", [$a['id']]);
    }
    // what we kept about that account goes too (privacy policy: within 30 days — here, right away)
    q('DELETE FROM social_events WHERE user_id = ? AND platform = ?', [$u['id'], $platform]);
    q('DELETE FROM social_contacts WHERE user_id = ? AND platform = ?', [$u['id'], $platform]);
    q('DELETE FROM social_convs WHERE user_id = ? AND platform = ?', [$u['id'], $platform]);
    if ($platform === 'instagram') {
        try { q('DELETE FROM meta_convs WHERE user_id = ?', [$u['id']]); } catch (Throwable $e) {}
        q('DELETE FROM social_media_cache WHERE user_id = ?', [$u['id']]);
        q('DELETE FROM social_automation_meta WHERE user_id = ?', [$u['id']]);
    }
}

function social_cron(): array
{
    $done = ['ended' => 0];
    try {
        if (zernio_ready()) {
            foreach (q('SELECT * FROM social_automation_meta WHERE ended = 0 AND ends_at IS NOT NULL AND ends_at < ?', [now()])->fetchAll() as $m) {
                [$st] = zernio('PATCH', '/comment-automations/' . rawurlencode((string)$m['zid']), [], ['isActive' => false]);
                if ($st < 400 || $st === 404) {
                    q('UPDATE social_automation_meta SET ended = 1 WHERE user_id = ? AND zid = ?', [$m['user_id'], $m['zid']]);
                    $done['ended']++;
                }
            }
        }
        q('DELETE FROM social_events WHERE created_at < ?', [date('Y-m-d H:i:s', time() - 7 * 86400)]);
        // a connection nobody confirmed (opened from someone else's link): let go of it
        foreach (q("SELECT * FROM social_states WHERE pending IS NOT NULL AND created_at < ?", [date('Y-m-d H:i:s', time() - 7200)])->fetchAll() as $s) social_connect_drop($s);
        q('DELETE FROM social_states WHERE created_at < ?', [date('Y-m-d H:i:s', time() - 86400)]);
        meta_cron();
        $keep = (int)(val('SELECT id FROM zernio_log ORDER BY id DESC LIMIT 1 OFFSET 400') ?? 0);
        if ($keep > 0) q('DELETE FROM zernio_log WHERE id <= ?', [$keep]);
    } catch (Throwable $e) {
        $done['error'] = $e->getMessage();
    }
    return $done;
}


/** Instagram's photo links carry their expiry (oe=, hex seconds). */
function social_pic_expired(string $url): bool
{
    $q = [];
    parse_str((string)parse_url($url, PHP_URL_QUERY), $q);
    $oe = $q['oe'] ?? '';
    if (!is_string($oe) || !preg_match('/^[0-9a-f]{6,10}$/i', $oe)) return false;
    return hexdec($oe) < time() + 600;
}

/** A small picture from the web, or null. */
function social_pic_get(string $url): ?string
{
    $raw = safe_get($url, 3 * 1024 * 1024, 10)[0] ?? null;
    if (!is_string($raw) || strlen($raw) < 100) return null;
    return @getimagesizefromstring($raw) ? $raw : null;
}

function social_pic_out(string $f): void
{
    $info = @getimagesize($f);
    header('Content-Type: ' . (is_array($info) && !empty($info['mime']) ? $info['mime'] : 'image/jpeg'));
    header('Content-Length: ' . filesize($f));
    header('Cache-Control: private, max-age=86400');
    readfile($f);
    exit;
}

/** Shown once (with a count) in the admin's error list. */
function social_problem(string $what, ?string $detail = null): void
{
    try {
        q('INSERT INTO crashes (hash, message, stack, platform, versions, devices, count, users, first_at, last_at, resolved)
           VALUES (?, ?, ?, ?, ?, ?, 1, 1, NOW(), NOW(), 0)
           ON DUPLICATE KEY UPDATE count = count + 1, last_at = NOW(), resolved = 0, stack = COALESCE(VALUES(stack), stack)',
            [sha1('social|' . $what), mb_substr($what, 0, 480), $detail, 'server', 'server', '']);
    } catch (Throwable $e) {
    }
}

/** A waiting «next post» rule, shaped like any other rule for the app (postId «next»). */
function social_next_json(array $r): array
{
    $b = json_decode((string)$r['body'], true) ?: [];
    $vars = fn($l) => array_values(array_filter(array_map('strval', (array)$l), fn($x) => $x !== ''));
    return [
        'id' => 'next-' . $r['id'], 'name' => (string)($b['name'] ?? ''), 'trigger' => 'comment',
        'postId' => 'next', 'postTitle' => '', 'thumb' => null, 'postType' => $r['kind'] === 'any' ? null : $r['kind'],
        'keywords' => $vars($b['keywords'] ?? []), 'match' => (string)($b['match'] ?? 'contains'),
        'replies' => $vars($b['replies'] ?? []), 'dms' => $vars($b['dms'] ?? []),
        'buttonTitle' => (string)($b['buttonTitle'] ?? ''), 'buttonUrl' => (string)($b['buttonUrl'] ?? ''), 'imageUrl' => (string)($b['imageUrl'] ?? ''),
        'followersOnly' => !empty($b['followersOnly']), 'everyComment' => !empty($b['everyComment']), 'likeComment' => !empty($b['likeComment']),
        'alsoDm' => !empty($b['alsoDm']), 'active' => ($b['active'] ?? true) !== false, 'endsAt' => $b['endsAt'] ?? null,
        'exclude' => $vars($b['exclude'] ?? []), 'quick' => $vars($b['quick'] ?? []), 'pid' => (string)($b['pid'] ?? ''), 'gateText' => (string)($b['gateText'] ?? ''),
        'card' => is_array($b['card'] ?? null) && trim((string)($b['card']['title'] ?? '')) !== '' ? $b['card'] : null,
        'fromAt' => !empty($r['from_at']) ? date('c', strtotime((string)$r['from_at'])) : null,
        'stats' => ['triggered' => 0, 'sent' => 0, 'failed' => 0, 'people' => 0, 'clicks' => 0, 'uniqueClicks' => 0, 'gatePassed' => 0],
    ];
}

/**
 * 19-12: waiting «next post» rules → the first post / reel that came out after the rule was made
 * (not one the page had then) gets it as its own rule. [$items]: posts already fetched, newest first;
 * null = ask Zernio for the newest ones.
 */
function social_next_bind(array $u, array $acc, ?array $items = null): int
{
    if (mode_is_personal($u)) return 0; // v75: the rules wait with the shop
    $rules = q('SELECT * FROM social_next_rules WHERE user_id = ? AND bound_zid IS NULL ORDER BY id', [$u['id']])->fetchAll();
    if (!$rules) return 0;
    if ($items === null) {
        $items = [];
        [$sx, $jx] = zernio('POST', '/posts/sync-external', [], ['accountId' => (string)$acc['zernio_account_id']], [], 25);
        if ($sx >= 400) return 0;
        foreach ((array)(zpick($jx, 'posts') ?? []) as $m) {
            if (is_array($m)) $items[] = social_media_json($m);
        }
        usort($items, fn($x, $y) => strcmp((string)($y['at'] ?? ''), (string)($x['at'] ?? '')));
    }
    $done = 0;
    foreach ($rules as $r) {
        if (!(json_decode((string)$r['body'], true)['active'] ?? true)) continue;
        $known = array_flip(json_decode((string)$r['known'], true) ?: []);
        $pick = null;
        foreach (array_reverse($items) as $m) { // the oldest new one = the «next» post
            if ($m['id'] === '' || isset($known[$m['id']]) || $m['type'] === 'story') continue;
            if ($m['at'] && strtotime((string)$m['at']) && strtotime((string)$m['at']) < strtotime((string)$r['created_at']) - 120) continue;
            // «شب می‌ذارم»: what goes up before that hour isn't it
            if (!empty($r['from_at']) && (!$m['at'] ? time() : strtotime((string)$m['at'])) < strtotime((string)$r['from_at']) - 300) continue;
            $isReel = $m['type'] === 'reel' || $m['type'] === 'video';
            if ($r['kind'] === 'reel' && !$isReel) continue;
            if ($r['kind'] === 'post' && $isReel) continue;
            $pick = $m;
            break;
        }
        if (!$pick) continue;
        $b = json_decode((string)$r['body'], true) ?: [];
        $b['postId'] = $pick['id'];
        $b['postTitle'] = mb_substr((string)($pick['caption'] ?? ''), 0, 80);
        $b['thumb'] = $pick['thumb'] ?? '';
        $b['postType'] = $pick['type'];
        $b['trigger'] = 'comment';
        [$st, $j] = zernio('POST', '/comment-automations', [], social_automation_body($b, $acc, (string)$u['zernio_profile_id'], true, false));
        $auto = zpick($j, 'automation') ?? $j;
        $id = (string)(zpick(is_array($auto) ? $auto : [], 'id', '_id') ?? '');
        if ($st >= 400 || $id === '') {
            error_log('inzo next rule bind failed: ' . $st);
            continue;
        }
        social_meta_save((int)$u['id'], $id, $b);
        q('UPDATE social_next_rules SET bound_zid = ?, bound_post = ?, bound_at = ? WHERE id = ?', [$id, $pick['id'], now(), $r['id']]);
        $done++;
        // who commented in the first minutes, before the rule was on, isn't left out
        $late = 0;
        try {
            $late = social_next_catchup($acc, $b, (string)$pick['id']);
        } catch (Throwable $e) {
            error_log('inzo next catchup: ' . $e->getMessage());
        }
        social_event((int)$u['id'], 'instagram', 'next_bound', 'next' . $r['id'] . '-' . sha1((string)$pick['id']), ['rule' => (int)$r['id'], 'post' => $pick['id'], 'title' => $b['postTitle'], 'thumb' => $b['thumb'], 'late' => $late]);
    }
    return $done;
}

/** The comments that came before the rule was on (30 at most, the word in them, one DM each: Instagram allows one). */
function social_next_catchup(array $acc, array $b, string $post): int
{
    $dms = array_values(array_filter(array_map('strval', (array)($b['dms'] ?? [])), fn($x) => trim($x) !== ''));
    if (!$dms || !empty($b['followersOnly']) || ($b['active'] ?? true) === false) return 0; // (who follows can't be checked here)
    [$st, $j] = zernio('GET', '/inbox/comments/' . rawurlencode($post), ['accountId' => $acc['zernio_account_id'], 'limit' => 50]);
    if ($st >= 400) return 0;
    $words = array_values(array_filter(array_map(fn($x) => mb_strtolower(trim((string)$x)), (array)($b['keywords'] ?? [])), fn($x) => $x !== ''));
    $seen = [];
    $n = 0;
    foreach (zlist($j, ['comments', 'data']) as $c) {
        if (!is_array($c) || $n >= 30) break;
        $id = (string)zpick($c, 'id');
        $who = (string)(zpick($c, 'from.id', 'from.username') ?? '');
        $t = mb_strtolower(trim((string)(zpick($c, 'message', 'text') ?? '')));
        if ($id === '' || $who === '' || isset($seen[$who]) || zpick($c, 'from.isOwner') || $who === (string)($acc['username'] ?? '')) continue;
        $hit = !$words;
        foreach ($words as $w) $hit = $hit || (($b['match'] ?? '') === 'exact' ? $t === $w : str_contains($t, $w));
        if (!$hit) continue;
        $seen[$who] = true;
        $msg = $dms[$n % count($dms)];
        $bu = trim((string)($b['buttonUrl'] ?? ''));
        if ($bu !== '' && preg_match('#^https?://#i', $bu)) $msg .= "\n" . $bu;
        [$s1] = zernio('POST', '/inbox/comments/' . rawurlencode($post) . '/' . rawurlencode($id) . '/private-reply', [], ['accountId' => $acc['zernio_account_id'], 'message' => mb_substr($msg, 0, 900)]);
        if ($s1 >= 400) continue;
        $n++;
        if (!empty($b['replies'][0])) zernio('POST', '/inbox/comments/' . rawurlencode($post), [], ['accountId' => $acc['zernio_account_id'], 'commentId' => $id, 'message' => mb_substr((string)$b['replies'][0], 0, 300)]);
    }
    return $n;
}

/** Every minute (seller-cron.php), at most once a minute per page: waiting rules look for the new post. */
function social_next_cron(): int
{
    if (!zernio_ready()) return 0;
    $done = 0;
    foreach (q('SELECT DISTINCT user_id FROM social_next_rules WHERE bound_zid IS NULL AND created_at > ?', [date('Y-m-d H:i:s', time() - 60 * 86400)])->fetchAll() as $x) {
        $u = row('SELECT * FROM users WHERE id = ?', [$x['user_id']]);
        $acc = $u ? row("SELECT * FROM social_accounts WHERE user_id = ? AND platform = 'instagram' AND status = 'active' ORDER BY id DESC LIMIT 1", [$u['id']]) : null;
        if (!$u || !$acc) continue;
        // every 2 minutes per page is enough (Zernio is asked for the newest posts each time)
        $k = 'next_bind_' . $u['id'];
        if (strtotime(flag($k, '2000-01-01')) > time() - 110) continue;
        set_flag($k, now());
        try {
            $done += social_next_bind($u, $acc);
        } catch (Throwable $e) {
            error_log('inzo next cron: ' . $e->getMessage());
        }
    }
    return $done;
}
