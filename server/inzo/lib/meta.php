<?php
declare(strict_types=1);

/*
 * Instagram straight from Meta (Inzo's own Meta app) — the same /social/… routes the app
 * already uses, answered from Meta's Graph API instead of Zernio for pages connected
 * this way. WhatsApp stays on Zernio for now.
 *
 *   POST /social/connect {platform:'instagram'}  → Meta's login page (when 'ig_provider' => 'meta')
 *   GET  /meta/callback                          → Meta sends the seller back here (redirect URL)
 *   GET  /meta/webhook                           → Meta checks the webhook (verify token)
 *   POST /meta/webhook                           → new DMs, comments, reads (signed with the app secret)
 *   GET  /meta/f/<name>                          → a file the seller sent, for Instagram to fetch
 *
 * config.php: meta_app_id, meta_app_secret, meta_config_id, meta_verify_token,
 *             meta_graph (Graph API version), ig_provider ('meta' or 'zernio').
 * The app secret and the pages' tokens never leave the server; tokens are stored encrypted.
 *
 * Until Meta's App Review is done, only accounts with a role in the app (admins, Instagram
 * testers) can connect: that's Meta's rule, not Inzo's.
 */

require_once __DIR__ . '/crypto.php';

function meta_ready(): bool
{
    return trim((string)cfg('meta_app_id', '')) !== '' && trim((string)cfg('meta_app_secret', '')) !== '' && trim((string)cfg('meta_config_id', '')) !== '';
}

/** New Instagram connections go through Meta (config 'ig_provider' => 'meta'). */
function meta_on(): bool
{
    return meta_ready() && (string)cfg('ig_provider', flag('ig_provider', 'zernio')) === 'meta';
}

function meta_ver(): string
{
    $v = (string)cfg('meta_graph', 'v23.0');
    return preg_match('/^v\d+\.\d+$/', $v) ? $v : 'v23.0';
}

function meta_is(?array $acc): bool
{
    return $acc !== null && ($acc['provider'] ?? 'zernio') === 'meta';
}

function meta_redirect(): string
{
    return rtrim((string)cfg('api_url', ''), '/') . '/meta/callback';
}

/**
 * One Graph API call. Returns [httpStatus, json]. Failures are logged (without tokens)
 * in the same log as Zernio's, so they show in the admin panel.
 */
function meta_http(string $method, string $url, array $query = [], ?array $body = null, ?string $token = null, int $timeout = 20): array
{
    if ($token !== null) $query['access_token'] = $token;
    $full = $url . ($query ? (str_contains($url, '?') ? '&' : '?') . http_build_query($query) : '');
    $ch = curl_init($full);
    $headers = ['Accept: application/json'];
    $opts = [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_CONNECTTIMEOUT => 8,
        CURLOPT_TIMEOUT => $timeout,
        CURLOPT_PROTOCOLS => CURLPROTO_HTTPS,
    ];
    if ($body !== null) {
        $opts[CURLOPT_POSTFIELDS] = json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
        $headers[] = 'Content-Type: application/json';
    }
    $opts[CURLOPT_HTTPHEADER] = $headers;
    curl_setopt_array($ch, $opts);
    $raw = curl_exec($ch);
    $st = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    $j = is_string($raw) ? json_decode($raw, true) : null;
    if (!is_array($j)) $j = [];
    if ($st === 0) $st = 599; // no answer at all counts as a failure
    if ($st >= 400) {
        $path = (string)parse_url($url, PHP_URL_HOST) . (string)parse_url($url, PHP_URL_PATH);
        // never the token or the code in the log
        $safe = preg_replace('/(access_token|client_secret|code)=[^&"\s]+/i', '$1=…', is_string($raw) ? $raw : 'no answer');
        zernio_log($method, 'meta ' . $path, $st, (string)$safe);
    }
    return [$st, $j];
}

function meta_err(array $j): string
{
    return (string)($j['error']['message'] ?? $j['error']['error_user_msg'] ?? '');
}

function meta_token(array $acc): string
{
    return (string)decrypt_secret($acc['meta_token'] ?? null);
}

/** Facebook-login pages talk to graph.facebook.com with the Page's token; Instagram-login ones to graph.instagram.com. */
function meta_base(array $acc): string
{
    return ($acc['meta_mode'] === 'fb' ? 'https://graph.facebook.com/' : 'https://graph.instagram.com/') . meta_ver();
}

/** Where conversations and sending live: the Page (Facebook login) or «me» (Instagram login). */
function meta_node(array $acc): string
{
    return $acc['meta_mode'] === 'fb' ? (string)$acc['meta_page'] : 'me';
}

/** The Instagram account itself (media, stories, profile). */
function meta_ig(array $acc): string
{
    return $acc['meta_mode'] === 'fb' ? (string)$acc['zernio_account_id'] : 'me';
}

function meta_call(array $acc, string $method, string $path, array $query = [], ?array $body = null, int $timeout = 20): array
{
    return meta_http($method, meta_base($acc) . '/' . ltrim($path, '/'), $query, $body, meta_token($acc), $timeout);
}

/** Ids that mean «the page itself» (Instagram uses a few). */
function meta_own_ids(array $acc): array
{
    return array_values(array_filter(array_merge([(string)$acc['zernio_account_id']], explode(',', (string)($acc['meta_ids'] ?? '')))));
}

function meta_is_own(array $acc, $from): bool
{
    if (!is_array($from)) return false;
    $id = (string)($from['id'] ?? '');
    if ($id !== '' && in_array($id, meta_own_ids($acc), true)) return true;
    $un = strtolower((string)($from['username'] ?? ''));
    return $un !== '' && $un === strtolower((string)$acc['username']);
}

// ───────────── the customer behind a chat ─────────────

/** Chat id ↔ the customer's Instagram id (kept, so sending and webhooks need no extra call). */
function meta_remember(int $userId, string $sender, string $conv): void
{
    if ($sender === '' || $conv === '') return;
    q('INSERT INTO meta_convs (user_id, sender, conv) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE conv = VALUES(conv)', [$userId, mb_substr($sender, 0, 80), mb_substr($conv, 0, 191)]);
}

function meta_sender_of(array $acc, string $conv): string
{
    $s = val('SELECT sender FROM meta_convs WHERE user_id = ? AND conv = ?', [$acc['user_id'], $conv]);
    if (is_string($s) && $s !== '') return $s;
    [$st, $j] = meta_call($acc, 'GET', rawurlencode($conv), ['fields' => 'participants']);
    foreach ((array)($j['participants']['data'] ?? []) as $p) {
        if (is_array($p) && !meta_is_own($acc, $p)) {
            meta_remember((int)$acc['user_id'], (string)$p['id'], $conv);
            return (string)$p['id'];
        }
    }
    return '';
}

function meta_conv_of(array $acc, string $sender): string
{
    $c = val('SELECT conv FROM meta_convs WHERE user_id = ? AND sender = ?', [$acc['user_id'], $sender]);
    if (is_string($c) && $c !== '') return $c;
    [$st, $j] = meta_call($acc, 'GET', meta_node($acc) . '/conversations', ['platform' => 'instagram', 'user_id' => $sender, 'fields' => 'id'], null, 8);
    $conv = (string)($j['data'][0]['id'] ?? '');
    if ($conv !== '') meta_remember((int)$acc['user_id'], $sender, $conv);
    return $conv;
}

/** Name, handle and photo of a customer (Instagram's user profile API). */
function meta_profile(array $acc, string $sender): array
{
    if ($sender === '') return [];
    [$st, $j] = meta_call($acc, 'GET', rawurlencode($sender), ['fields' => 'name,username,profile_pic,is_user_follow_business,follower_count,is_verified_user'], null, 8);
    return $st < 400 ? $j : [];
}

// ───────────── shapes the app already reads ─────────────

function meta_att_json(array $m): array
{
    $out = [];
    $i = 0;
    foreach ((array)($m['attachments']['data'] ?? $m['attachments'] ?? []) as $a) {
        if (!is_array($a)) continue;
        $img = $a['image_data'] ?? null;
        $vid = $a['video_data'] ?? null;
        $type = $img ? 'image' : ($vid ? 'video' : (($a['type'] ?? '') !== '' ? (string)$a['type'] : (isset($a['file_url']) ? 'file' : 'file')));
        $url = $img['url'] ?? $vid['url'] ?? $a['file_url'] ?? $a['payload']['url'] ?? null;
        $out[] = [
            'type' => in_array($type, ['image', 'video', 'audio', 'file'], true) ? $type : (str_contains((string)($a['mime_type'] ?? ''), 'audio') ? 'audio' : 'file'),
            'kind' => (string)($a['type'] ?? ''),
            'mime' => (string)($a['mime_type'] ?? ''),
            'url' => is_string($url) ? $url : null,
            'preview' => $img['preview_url'] ?? $vid['preview_url'] ?? null,
            'name' => $a['name'] ?? null,
            'title' => null,
            'subtitle' => null,
            'link' => null,
            'refresh' => true,
            'index' => $i++,
        ];
    }
    // a shared post / reel
    foreach ((array)($m['shares']['data'] ?? []) as $s) {
        if (!is_array($s)) continue;
        $out[] = ['type' => 'share', 'kind' => 'share', 'mime' => '', 'url' => null, 'preview' => null, 'name' => $s['name'] ?? null,
            'title' => $s['description'] ?? null, 'subtitle' => null, 'link' => $s['link'] ?? null, 'refresh' => false, 'index' => $i++];
    }
    return $out;
}

function meta_msg_json(array $acc, array $m): array
{
    $story = is_array($m['story'] ?? null) ? $m['story'] : [];
    $react = [];
    foreach ((array)($m['reactions']['data'] ?? []) as $r) {
        if (!is_array($r)) continue;
        foreach ((array)($r['users'] ?? []) as $who) {
            $react[] = ['emoji' => (string)($r['reaction'] ?? $r['emoji'] ?? '❤️'), 'mine' => meta_is_own($acc, $who)];
        }
    }
    $att = meta_att_json($m);
    return [
        'id' => (string)($m['id'] ?? ''),
        'out' => meta_is_own($acc, $m['from'] ?? null),
        'text' => (string)($m['message'] ?? ''),
        'at' => isset($m['created_time']) ? date('c', strtotime((string)$m['created_time'])) : null,
        'att' => $att,
        'storyReply' => isset($story['reply_to']) ? (string)($story['reply_to']['link'] ?? '') : null,
        'storyMention' => isset($story['mention']),
        'sender' => (string)($m['from']['username'] ?? ''),
        'deleted' => false,
        'read' => false,
        'status' => null,
        'quoted' => $m['reply_to']['mid'] ?? null,
        'edited' => false,
        'hidden' => !empty($m['is_unsupported']) && ($m['message'] ?? '') === '' && !$att,
        'reactions' => $react,
        'via' => null,
    ];
}

const META_MSG_FIELDS = 'id,created_time,from,to,message,attachments,shares,story,reactions,is_unsupported,reply_to';

// ───────────── /social/… for pages connected through Meta ─────────────

/** Instagram requests whose page is connected through Meta are answered here; anything else falls through to Zernio. */
function meta_social_routes(string $method, string $path): void
{
    // DM files: Zernio hosts them; without Zernio, Inzo's own server does
    if ($method === 'POST' && $path === '/social/upload' && !zernio_ready() && meta_ready()) {
        social_user();
        meta_upload();
    }
    $igOnly = (bool)preg_match('#^/social/(comments|media|lookup|tags|stories|insights|publish|scheduled|automations)#', $path);
    $platform = (string)($_GET['platform'] ?? '');
    if ($platform === '' && $method !== 'GET') {
        $b = body();
        $platform = (string)($b['platform'] ?? '');
    }
    if (!$igOnly && $platform !== 'instagram') return;

    // connecting a new page: through Meta when it's switched on
    if ($method === 'POST' && $path === '/social/connect') {
        if (!meta_on()) return;
        meta_connect();
    }
    if (in_array($path, ['/social/disconnect', '/social/events', '/social/settings'], true)) return;

    $u = need_shop();
    $a = social_account((int)$u['id'], 'instagram');
    if (!meta_is($a)) return;
    $u = social_user();

    switch (true) {
        case $method === 'GET' && $path === '/social/conversations':
            meta_conversations($u, $a);
        case $method === 'POST' && $path === '/social/enrich':
            meta_enrich($u, $a);
        case $method === 'GET' && $path === '/social/messages':
            meta_messages($a);
        case $method === 'GET' && $path === '/social/pic':
            meta_pic($u, $a);
        case $method === 'GET' && $path === '/social/att':
            meta_att($a);
        case $method === 'POST' && $path === '/social/send':
            team_need($u, 'reply');
            meta_send_route($a);
        case $method === 'POST' && $path === '/social/read':
            meta_read($a);
        case $method === 'POST' && $path === '/social/upload':
            meta_upload();
        case $method === 'GET' && $path === '/social/comments':
            meta_comments($u, $a);
        case $method === 'GET' && (bool)preg_match('#^/social/comments/([A-Za-z0-9_.:-]{3,80})$#', $path, $m):
            meta_post_comments($a, $m[1]);
        case $method === 'POST' && $path === '/social/comments/reply':
            team_need($u, 'reply');
            meta_comment_reply($a);
        case $method === 'POST' && $path === '/social/comments/hide':
            team_need($u, 'settings');
            $b = body();
            [$st] = meta_call($a, 'POST', rawurlencode((string)($b['commentId'] ?? '')), ['hide' => !empty($b['hide']) ? 'true' : 'false']);
            if ($st >= 400) fail(502, 'failed', 'انجام نشد');
            out(200, ['ok' => true]);
        case $method === 'POST' && $path === '/social/comments/delete':
            team_need($u, 'settings');
            [$st] = meta_call($a, 'DELETE', rawurlencode((string)(body()['commentId'] ?? '')));
            if ($st >= 400) fail(502, 'failed', 'حذف نشد');
            out(200, ['ok' => true]);
        case $method === 'GET' && $path === '/social/media':
            meta_media($u, $a);
    }
    // the rest (insights, publishing, smart DMs, tagged posts…) isn't built for Meta's API yet
    fail(501, 'not_yet', 'این بخش با اتصال مستقیم اینستاگرام هنوز آماده نیست');
}

function meta_connect(): void
{
    $u = social_user();
    team_need($u, 'owner');
    if (!social_feature('instagram')) fail(403, 'off', 'این بخش فعلاً غیرفعاله');
    if (app_off($u, 'ig')) fail(403, 'app_off', 'اتصال این برنامه برای حسابت بسته شده؛ با پشتیبانی در تماس باش');
    $state = random_token(18);
    q('INSERT INTO social_states (state, user_id, platform, created_at) VALUES (?, ?, ?, ?)', [$state, $u['id'], 'instagram', now()]);
    $url = 'https://www.facebook.com/' . meta_ver() . '/dialog/oauth?' . http_build_query([
        'client_id' => cfg('meta_app_id'),
        'config_id' => cfg('meta_config_id'),
        'redirect_uri' => meta_redirect(),
        'state' => $state,
        'response_type' => 'code',
        'override_default_response_type' => 'true',
    ]);
    out(200, ['url' => $url]);
}

function meta_conversations(array $u, array $a): void
{
    $q = ['platform' => 'instagram', 'limit' => 50, 'fields' => 'id,updated_time,participants,messages.limit(1){message,from,created_time,attachments}'];
    $cursor = (string)($_GET['cursor'] ?? '');
    if ($cursor !== '') $q['after'] = $cursor;
    [$st, $j] = meta_call($a, 'GET', meta_node($a) . '/conversations', $q);
    if ($st >= 400) fail(502, 'meta', 'گفتگوها نیومدن؛ دوباره امتحان کن');
    $list = [];
    foreach ((array)($j['data'] ?? []) as $c) {
        if (!is_array($c)) continue;
        $other = [];
        foreach ((array)($c['participants']['data'] ?? []) as $p) {
            if (is_array($p) && !meta_is_own($a, $p)) $other = $p;
        }
        $id = (string)($c['id'] ?? '');
        if ($id === '') continue;
        meta_remember((int)$u['id'], (string)($other['id'] ?? ''), $id);
        $last = (array)($c['messages']['data'][0] ?? []);
        $list[] = [
            'id' => $id,
            'name' => (string)($other['name'] ?? $other['username'] ?? ''),
            'username' => (string)($other['username'] ?? ''),
            'picture' => null,
            'last' => (string)($last['message'] ?? ''),
            'lastOut' => $last ? meta_is_own($a, $last['from'] ?? null) : null,
            'at' => isset($c['updated_time']) ? date('c', strtotime((string)$c['updated_time'])) : null,
            'unread' => 0,
            'follows' => null,
            'followers' => null,
            'verified' => false,
            'url' => null,
            'status' => 'active',
            'participant' => (string)($other['id'] ?? ''),
        ];
    }
    out(200, ['list' => social_merge_profiles((int)$u['id'], 'instagram', $list), 'next' => $j['paging']['cursors']['after'] ?? null, 'now' => date('c')]);
}

function meta_enrich(array $u, array $a): void
{
    $ids = array_slice(array_values(array_filter(array_map('strval', (array)(body()['convs'] ?? [])), fn($x) => $x !== '' && strlen($x) <= 191)), 0, 8);
    $outList = [];
    $started = microtime(true);
    foreach ($ids as $conv) {
        if (microtime(true) - $started > 15) break;
        $row = ['conv' => $conv];
        $sender = meta_sender_of($a, $conv);
        $p = meta_profile($a, $sender);
        if ($p) {
            $row['name'] = (string)($p['name'] ?? '');
            $row['username'] = (string)($p['username'] ?? '');
            $row['picture'] = is_string($p['profile_pic'] ?? null) ? $p['profile_pic'] : null;
        }
        [$st, $j] = meta_call($a, 'GET', rawurlencode($conv) . '/messages', ['fields' => 'id,created_time,from,message,attachments,story', 'limit' => 1], null, 8);
        $m = $st < 400 ? ($j['data'][0] ?? null) : null;
        if (is_array($m)) {
            $mj = meta_msg_json($a, $m);
            $att = $mj['att'][0] ?? null;
            $row['last_text'] = mb_substr($mj['text'], 0, 290);
            $row['last_out'] = $mj['out'] ? 1 : 0;
            $row['last_kind'] = $mj['text'] !== '' ? 'text' : (string)($att ? ($att['kind'] !== '' ? $att['kind'] : $att['type']) : '');
            $row['last_at'] = $mj['at'];
        }
        q("INSERT INTO social_profiles (user_id, platform, conv, name, username, picture, last_text, last_out, last_kind, last_at, updated_at)
           VALUES (?, 'instagram', ?, ?, ?, ?, ?, ?, ?, ?, NOW())
           ON DUPLICATE KEY UPDATE
             name = COALESCE(NULLIF(VALUES(name), ''), name), username = COALESCE(NULLIF(VALUES(username), ''), username),
             picture = COALESCE(VALUES(picture), picture), last_text = VALUES(last_text), last_out = VALUES(last_out),
             last_kind = VALUES(last_kind), last_at = VALUES(last_at), updated_at = NOW()", [
            $u['id'], $conv, $row['name'] ?? null, $row['username'] ?? null, $row['picture'] ?? null,
            $row['last_text'] ?? null, $row['last_out'] ?? null, $row['last_kind'] ?? null, $row['last_at'] ?? null,
        ]);
        $outList[] = social_profile_json(array_merge(['name' => null, 'username' => null, 'picture' => null, 'last_text' => null, 'last_out' => null, 'last_kind' => null, 'last_at' => null], $row));
    }
    out(200, ['list' => $outList]);
}

function meta_messages(array $a): void
{
    $conv = (string)($_GET['conv'] ?? '');
    if ($conv === '') fail(422, 'bad_input', 'گفتگو مشخص نیست');
    $q = ['fields' => META_MSG_FIELDS, 'limit' => 50];
    $cursor = (string)($_GET['cursor'] ?? '');
    if ($cursor !== '') $q['after'] = $cursor;
    [$st, $j] = meta_call($a, 'GET', rawurlencode($conv) . '/messages', $q);
    if ($st >= 400) fail(502, 'meta', 'پیام‌ها نیومدن؛ دوباره امتحان کن');
    $msgs = array_reverse(array_map(fn($m) => meta_msg_json($a, $m), array_filter((array)($j['data'] ?? []), 'is_array')));
    out(200, ['list' => $msgs, 'next' => $j['paging']['cursors']['after'] ?? null]);
}

function meta_pic(array $u, array $a): void
{
    $conv = (string)($_GET['conv'] ?? '');
    if ($conv === '' || strlen($conv) > 191) fail(422, 'bad_input', 'گفتگو مشخص نیست');
    $url = val("SELECT picture FROM social_profiles WHERE user_id = ? AND platform = 'instagram' AND conv = ?", [$u['id'], $conv]);
    $bytes = is_string($url) && $url !== '' && !social_pic_expired($url) ? social_pic_get($url) : null;
    if ($bytes === null) {
        $p = meta_profile($a, meta_sender_of($a, $conv));
        $fresh = is_string($p['profile_pic'] ?? null) ? $p['profile_pic'] : null;
        if ($fresh) {
            q("UPDATE social_profiles SET picture = ? WHERE user_id = ? AND platform = 'instagram' AND conv = ?", [$fresh, $u['id'], $conv]);
            $bytes = social_pic_get($fresh);
        }
    }
    if ($bytes === null) fail(404, 'no_pic', 'عکسی نیست');
    $info = @getimagesizefromstring($bytes);
    header('Content-Type: ' . (is_array($info) && !empty($info['mime']) ? $info['mime'] : 'image/jpeg'));
    header('Cache-Control: private, max-age=86400');
    echo $bytes;
    exit;
}

function meta_att(array $a): void
{
    $msg = (string)($_GET['msg'] ?? '');
    $i = max(0, (int)($_GET['i'] ?? 0));
    if ($msg === '') fail(422, 'bad_input', 'پیام مشخص نیست');
    [$st, $j] = meta_call($a, 'GET', rawurlencode($msg), ['fields' => 'attachments']);
    $att = meta_att_json($j);
    $url = $att[$i]['url'] ?? null;
    if ($st >= 400 || !is_string($url)) fail(404, 'gone', 'اینستاگرام دیگه این فایل رو نمی‌ده');
    out(200, ['url' => $url]);
}

/** Sends one message to a customer (by their Instagram id, or as a private reply to a comment). */
function meta_send(array $acc, array $recipient, array $message, bool $humanAgent = false): array
{
    $body = ['recipient' => $recipient, 'message' => $message];
    if ($humanAgent) {
        $body['messaging_type'] = 'MESSAGE_TAG';
        $body['tag'] = 'HUMAN_AGENT';
    }
    return meta_call($acc, 'POST', meta_node($acc) . '/messages', [], $body);
}

function meta_send_route(array $a): void
{
    $b = body();
    $conv = (string)($b['conv'] ?? '');
    $text = mb_substr(trim((string)($b['text'] ?? '')), 0, 1000);
    $url = trim((string)($b['url'] ?? ''));
    $sticker = ($b['sticker'] ?? '') === 'like_heart';
    $shared = preg_match('#^[0-9_]{5,40}$#', (string)($b['sharedMediaId'] ?? '')) ? (string)$b['sharedMediaId'] : '';
    if ($conv === '' || ($text === '' && $url === '' && !$sticker && $shared === '')) fail(422, 'bad_input', 'پیام خالیه');
    $to = meta_sender_of($a, $conv);
    if ($to === '') fail(502, 'send_failed', 'گیرنده پیدا نشد');
    $human = !empty($b['humanAgent']);
    $sent = [];
    $go = function (array $message) use ($a, $to, $human, &$sent) {
        [$st, $j] = meta_send($a, ['id' => $to], $message, $human);
        if ($st >= 400) {
            $m = meta_err($j);
            if (stripos($m, 'window') !== false || stripos($m, '24') !== false || (int)($j['error']['code'] ?? 0) === 10) fail(409, 'window', 'مهلت جواب دادن به این گفتگو تموم شده');
            // the real reason, for the panel and for the seller (format, size…)
            social_problem('meta send failed (' . (string)($message['attachment']['type'] ?? 'text') . '): ' . mb_substr($m, 0, 300));
            $why = match (true) {
                (bool)preg_match('/format|type|mime|codec|unsupported/i', $m) => 'این نوع فایل رو اینستاگرام قبول نمی‌کنه',
                (bool)preg_match('/size|large|too big|exceed/i', $m) => 'فایل برای اینستاگرام خیلی بزرگه',
                (bool)preg_match('/fetch|download|url|retriev/i', $m) => 'اینستاگرام نتونست فایل رو بگیره',
                $m !== '' => mb_substr($m, 0, 120),
                default => '',
            };
            fail(502, 'send_failed', 'پیام فرستاده نشد' . ($why !== '' ? ': ' . $why : ''));
        }
        $sent[] = (string)($j['message_id'] ?? '');
    };
    if ($sticker) $go(['attachment' => ['type' => 'like_heart']]);
    elseif ($shared !== '') $go(['attachment' => ['type' => 'MEDIA_SHARE', 'payload' => ['id' => $shared]]]);
    else {
        if (preg_match('#^https?://#i', $url)) {
            $type = in_array($b['type'] ?? '', ['image', 'video', 'audio', 'file'], true) ? $b['type'] : 'image';
            // 13-12 (Q1): a file on Inzo's own server is uploaded to Meta straight away (Meta
            // often can't fetch from our host); anything else goes by its link
            $local = meta_local_file($url);
            $att = $local !== null ? meta_attach_upload($a, $local, $type) : null;
            $go(['attachment' => ['type' => $type, 'payload' => $att !== null ? ['attachment_id' => $att] : ['url' => $url]]]);
        }
        if ($text !== '') $go(['text' => $text]);
    }
    out(200, ['ok' => true, 'id' => end($sent) ?: null]);
}

function meta_read(array $a): void
{
    $to = meta_sender_of($a, (string)(body()['conv'] ?? ''));
    if ($to !== '') meta_call($a, 'POST', meta_node($a) . '/messages', [], ['recipient' => ['id' => $to], 'sender_action' => 'mark_seen'], 8);
    out(200, ['ok' => true]);
}

/** Instagram fetches attachments from a link: the file waits on Inzo's server for 3 days. */
function meta_upload(): void
{
    $f = $_FILES['file'] ?? null;
    if (!$f || ($f['error'] ?? 1) !== UPLOAD_ERR_OK) fail(422, 'no_file', 'فایل نرسید');
    if ((int)$f['size'] > 25 * 1024 * 1024) fail(413, 'too_big', 'فایل خیلی بزرگه (حداکثر ۲۵ مگ)');
    $ext = strtolower(pathinfo((string)($f['name'] ?? ''), PATHINFO_EXTENSION));
    if (!in_array($ext, ['jpg', 'jpeg', 'png', 'gif', 'webp', 'mp4', 'mov', 'm4a', 'mp3', 'aac', 'wav', 'ogg', 'pdf'], true)) $ext = 'bin';
    $dir = meta_files_dir();
    $name = random_token(24) . '.' . $ext;
    if (!move_uploaded_file((string)$f['tmp_name'], $dir . '/' . $name)) fail(500, 'upload_failed', 'فایل آپلود نشد');
    out(200, ['url' => rtrim((string)cfg('api_url', 'https://api.inzochat.ir'), '/') . '/meta/f/' . $name]);
}

/** A link to a file that sits on this server's /meta/f/ → its path (or null). */
function meta_local_file(string $url): ?string
{
    if (!preg_match('#/meta/f/([A-Za-z0-9_-]{20,40}\.[a-z0-9]{2,4})$#', $url, $m)) return null;
    $f = meta_files_dir() . '/' . $m[1];
    return is_file($f) ? $f : null;
}

/** Uploads a file to Meta (Attachment Upload API) → attachment id, or null to fall back to the link. */
function meta_attach_upload(array $acc, string $file, string $type): ?string
{
    $types = ['jpg' => 'image/jpeg', 'jpeg' => 'image/jpeg', 'png' => 'image/png', 'gif' => 'image/gif', 'webp' => 'image/webp', 'mp4' => 'video/mp4',
        'mov' => 'video/quicktime', 'm4a' => 'audio/mp4', 'mp3' => 'audio/mpeg', 'aac' => 'audio/aac', 'wav' => 'audio/wav', 'ogg' => 'audio/ogg', 'pdf' => 'application/pdf'];
    $mime = $types[strtolower(pathinfo($file, PATHINFO_EXTENSION))] ?? 'application/octet-stream';
    $url = meta_base($acc) . '/' . meta_node($acc) . '/message_attachments?access_token=' . rawurlencode(meta_token($acc));
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_POST => true,
        CURLOPT_CONNECTTIMEOUT => 8,
        CURLOPT_TIMEOUT => 90,
        CURLOPT_PROTOCOLS => CURLPROTO_HTTPS,
        CURLOPT_HTTPHEADER => ['Accept: application/json'],
        CURLOPT_POSTFIELDS => [
            'platform' => 'instagram',
            'message' => json_encode(['attachment' => ['type' => $type, 'payload' => ['is_reusable' => false]]]),
            'filedata' => new CURLFile($file, $mime, basename($file)),
        ],
    ]);
    $raw = curl_exec($ch);
    $st = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    $j = is_string($raw) ? json_decode($raw, true) : null;
    $id = is_array($j) ? (string)($j['attachment_id'] ?? '') : '';
    if ($st >= 400 || $id === '') {
        $safe = preg_replace('/(access_token)=[^&"\s]+/i', '$1=…', is_string($raw) ? $raw : 'no answer');
        zernio_log('POST', 'meta message_attachments', $st ?: 599, (string)$safe);
        return null;
    }
    return $id;
}

function meta_files_dir(): string
{
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/meta_files';
    if (!is_dir($d)) @mkdir($d, 0700, true);
    return $d;
}

function meta_comment_json(array $c, array $acc): array
{
    return [
        'id' => (string)($c['id'] ?? ''),
        'text' => (string)($c['text'] ?? ''),
        'at' => isset($c['timestamp']) ? date('c', strtotime((string)$c['timestamp'])) : null,
        'user' => (string)($c['username'] ?? $c['from']['username'] ?? ''),
        'name' => (string)($c['from']['username'] ?? $c['username'] ?? ''),
        'picture' => null,
        'likes' => (int)($c['like_count'] ?? 0),
        'hidden' => !empty($c['hidden']),
        'canReply' => true,
        'canHide' => !meta_is_own($acc, $c['from'] ?? ['username' => $c['username'] ?? '']),
        'replies' => array_map(fn($r) => meta_comment_json($r, $acc), array_filter((array)($c['replies']['data'] ?? []), 'is_array')),
    ];
}

const META_MEDIA_FIELDS = 'id,caption,media_type,media_product_type,media_url,thumbnail_url,permalink,timestamp,comments_count,like_count';

function meta_comments(array $u, array $a): void
{
    // as they arrived (webhook), newest first
    $rows = q("SELECT id, data, created_at FROM social_events WHERE user_id = ? AND platform = 'instagram' AND kind IN ('comment', 'story') ORDER BY id DESC LIMIT 200", [$u['id']])->fetchAll();
    $list = [];
    $seen = [];
    foreach ($rows as $r) {
        $d = json_decode((string)$r['data'], true) ?: [];
        $d['eventId'] = (int)$r['id'];
        $seen[(string)($d['commentId'] ?? '')] = true;
        $list[] = $d;
    }
    // older ones: the newest posts that have comments, straight from Instagram
    [$sp, $jp] = meta_call($a, 'GET', meta_ig($a) . '/media', ['fields' => META_MEDIA_FIELDS, 'limit' => 20], null, 15);
    $posts = $sp < 400 ? array_values(array_filter((array)($jp['data'] ?? []), fn($p) => is_array($p) && (int)($p['comments_count'] ?? 0) > 0)) : [];
    foreach (array_slice($posts, 0, 6) as $p) {
        $pm = social_media_json($p);
        [$sc, $jc] = meta_call($a, 'GET', rawurlencode((string)$p['id']) . '/comments', ['fields' => 'id,text,timestamp,username,from', 'limit' => 25], null, 15);
        if ($sc >= 400) continue;
        foreach ((array)($jc['data'] ?? []) as $c) {
            if (!is_array($c) || meta_is_own($a, $c['from'] ?? ['username' => $c['username'] ?? ''])) continue;
            $cid = (string)($c['id'] ?? '');
            if ($cid === '' || isset($seen[$cid])) continue;
            $seen[$cid] = true;
            $list[] = [
                'commentId' => $cid, 'postId' => (string)$p['id'],
                'text' => mb_substr((string)($c['text'] ?? ''), 0, 1000),
                'user' => (string)($c['username'] ?? ''), 'name' => (string)($c['username'] ?? ''), 'picture' => null,
                'at' => isset($c['timestamp']) ? date('c', strtotime((string)$c['timestamp'])) : null,
                'thumb' => $pm['thumb'], 'postType' => $pm['type'], 'permalink' => $pm['permalink'],
                'caption' => mb_substr($pm['caption'], 0, 200), 'old' => true,
            ];
        }
    }
    usort($list, fn($x, $y) => strcmp((string)($y['at'] ?? ''), (string)($x['at'] ?? '')));
    out(200, ['list' => array_slice($list, 0, 300)]);
}

function meta_post_comments(array $a, string $post): void
{
    $q = ['fields' => 'id,text,timestamp,username,from,like_count,hidden,replies{id,text,timestamp,username,from,like_count,hidden}', 'limit' => 50];
    $cursor = (string)($_GET['cursor'] ?? '');
    if ($cursor !== '') $q['after'] = $cursor;
    [$st, $j] = meta_call($a, 'GET', rawurlencode($post) . '/comments', $q);
    if ($st >= 400) fail(502, 'meta', 'کامنت‌ها نیومدن؛ دوباره امتحان کن');
    [, $p] = meta_call($a, 'GET', rawurlencode($post), ['fields' => 'thumbnail_url,media_url,caption,permalink'], null, 10);
    out(200, [
        'list' => array_map(fn($c) => meta_comment_json($c, $a), array_filter((array)($j['data'] ?? []), 'is_array')),
        'post' => $p ? ['thumb' => $p['thumbnail_url'] ?? $p['media_url'] ?? null, 'caption' => $p['caption'] ?? null, 'permalink' => $p['permalink'] ?? null] : null,
        'next' => $j['paging']['cursors']['after'] ?? null,
    ]);
}

function meta_comment_reply(array $a): void
{
    $b = body();
    $cid = (string)($b['commentId'] ?? '');
    $text = mb_substr(trim((string)($b['text'] ?? '')), 0, 2000);
    if ($cid === '' || $text === '') fail(422, 'bad_input', 'متن جواب خالیه');
    if (!empty($b['private'])) {
        [$st, $j] = meta_send($a, ['comment_id' => $cid], ['text' => $text]);
        if ($st >= 400 && stripos(meta_err($j), 'already') !== false) fail(409, 'used', 'به این کامنت قبلاً یه بار دایرکت داده شده (اینستاگرام فقط یه بار اجازه می‌ده)');
    } else {
        [$st] = meta_call($a, 'POST', rawurlencode($cid) . '/replies', ['message' => $text]);
    }
    if ($st >= 400) fail(502, 'reply_failed', 'جواب فرستاده نشد');
    out(200, ['ok' => true]);
}

function meta_media(array $u, array $a): void
{
    $items = [];
    $after = '';
    for ($page = 0; $page < 3; $page++) {
        $q = ['fields' => META_MEDIA_FIELDS, 'limit' => 50];
        if ($after !== '') $q['after'] = $after;
        [$st, $j] = meta_call($a, 'GET', meta_ig($a) . '/media', $q, null, 20);
        if ($st >= 400) break;
        foreach ((array)($j['data'] ?? []) as $m) {
            if (is_array($m)) $items[] = social_media_json($m);
        }
        $after = (string)($j['paging']['cursors']['after'] ?? '');
        if ($after === '' || empty($j['paging']['next'])) break;
    }
    $stories = [];
    [$ss, $js] = meta_call($a, 'GET', meta_ig($a) . '/stories', ['fields' => 'id,media_type,media_url,thumbnail_url,permalink,timestamp'], null, 15);
    if ($ss < 400) {
        foreach ((array)($js['data'] ?? []) as $m) {
            if (is_array($m)) $stories[] = social_media_json($m, 'story');
        }
    }
    [, $pj] = meta_call($a, 'GET', meta_ig($a), ['fields' => 'followers_count,media_count,username'], null, 10);
    foreach (array_merge($items, $stories) as $m) {
        q('INSERT INTO social_media_cache (user_id, post_id, post_type, thumb, caption, updated_at) VALUES (?, ?, ?, ?, ?, ?)
           ON DUPLICATE KEY UPDATE post_type = VALUES(post_type), thumb = VALUES(thumb), caption = VALUES(caption), updated_at = VALUES(updated_at)',
            [$u['id'], $m['id'], $m['type'], mb_substr((string)$m['thumb'], 0, 1000) ?: null, mb_substr($m['caption'], 0, 300), now()]);
    }
    out(200, ['posts' => $items, 'stories' => $stories, 'username' => $a['username'],
        'followers' => isset($pj['followers_count']) ? (int)$pj['followers_count'] : null,
        'mediaCount' => isset($pj['media_count']) ? (int)$pj['media_count'] : count($items)]);
}

// ───────────── /meta/… (Meta calls these) ─────────────

function meta_routes(string $method, string $path): void
{
    if (!str_starts_with($path, '/meta/')) return;
    if ($path === '/meta/callback' && $method === 'GET') meta_callback();
    if ($path === '/meta/webhook') meta_webhook($method);
    if ($method === 'GET' && preg_match('#^/meta/f/([A-Za-z0-9_-]{20,40}\.[a-z0-9]{2,4})$#', $path, $m)) {
        $f = meta_files_dir() . '/' . $m[1];
        if (!is_file($f) || filemtime($f) < time() - 3 * 86400) fail(404, 'gone', 'نیست');
        $types = ['jpg' => 'image/jpeg', 'jpeg' => 'image/jpeg', 'png' => 'image/png', 'gif' => 'image/gif', 'webp' => 'image/webp', 'mp4' => 'video/mp4',
            'mov' => 'video/quicktime', 'm4a' => 'audio/mp4', 'mp3' => 'audio/mpeg', 'aac' => 'audio/aac', 'wav' => 'audio/wav', 'ogg' => 'audio/ogg', 'pdf' => 'application/pdf'];
        header('Content-Type: ' . ($types[pathinfo($f, PATHINFO_EXTENSION)] ?? 'application/octet-stream'));
        header('Content-Length: ' . filesize($f));
        readfile($f);
        exit;
    }
    fail(404, 'not_found', 'نیست');
}

/** Back from Meta's login: exchange the code, find the Instagram account, save it, back to the app. */
function meta_callback(): void
{
    $state = (string)($_GET['state'] ?? '');
    $payBack = rtrim((string)cfg('pay_url', ''), '/') . '/social?';
    $st = preg_match('/^[A-Za-z0-9_-]{10,64}$/', $state) ? row('SELECT * FROM social_states WHERE state = ?', [$state]) : null;
    $go = function (array $q) use ($payBack) {
        header('Location: ' . $payBack . http_build_query($q), true, 302);
        exit;
    };
    if (!$st || strtotime((string)$st['created_at']) < time() - 3600) $go(['s' => $state, 'error' => 'bad_state']);
    if (isset($_GET['error']) || !isset($_GET['code'])) {
        $go(['s' => $state, 'error' => ($_GET['error_reason'] ?? '') === 'user_denied' ? 'oauth_denied' : 'failed']);
    }
    $userId = (int)$st['user_id'];
    $fb = 'https://graph.facebook.com/' . meta_ver();
    [$s1, $j1] = meta_http('GET', $fb . '/oauth/access_token', [
        'client_id' => cfg('meta_app_id'), 'client_secret' => cfg('meta_app_secret'),
        'redirect_uri' => meta_redirect(), 'code' => (string)$_GET['code'],
    ]);
    $token = (string)($j1['access_token'] ?? '');
    if ($s1 >= 400 || $token === '') {
        social_problem('meta connect: code exchange failed', meta_err($j1));
        $go(['s' => $state, 'error' => 'failed']);
    }

    $found = null;
    // 1) Facebook login: a Page with an Instagram account linked (Page token for messaging)
    [$s2, $j2] = meta_http('GET', $fb . '/me/accounts', ['fields' => 'id,name,access_token,instagram_business_account{id,username,name,profile_picture_url}'], null, $token);
    foreach ((array)($j2['data'] ?? []) as $p) {
        $ig = is_array($p) ? ($p['instagram_business_account'] ?? null) : null;
        if (is_array($ig) && !empty($ig['id']) && !empty($p['access_token'])) {
            $found = ['mode' => 'fb', 'id' => (string)$ig['id'], 'ids' => '', 'page' => (string)$p['id'], 'token' => (string)$p['access_token'],
                'username' => (string)($ig['username'] ?? ''), 'name' => (string)($ig['name'] ?? $p['name'] ?? ''), 'picture' => $ig['profile_picture_url'] ?? null];
            break;
        }
    }
    // 2) Instagram login (token for graph.instagram.com)
    if (!$found) {
        [$s3, $j3] = meta_http('GET', 'https://graph.instagram.com/' . meta_ver() . '/me', ['fields' => 'id,user_id,username,name,profile_picture_url'], null, $token);
        if ($s3 < 400 && !empty($j3['username'])) {
            $id = (string)($j3['user_id'] ?? $j3['id']);
            $found = ['mode' => 'ig', 'id' => $id, 'ids' => implode(',', array_unique(array_filter([(string)($j3['id'] ?? ''), (string)($j3['user_id'] ?? '')]))), 'page' => null,
                'token' => $token, 'username' => (string)$j3['username'], 'name' => (string)($j3['name'] ?? ''), 'picture' => $j3['profile_picture_url'] ?? null];
        }
    }
    if (!$found) {
        social_problem('meta connect: no Instagram account found after login', 'me/accounts: ' . mb_substr((string)json_encode($j2), 0, 400));
        $go(['s' => $state, 'error' => 'no_instagram']);
    }

    // one page per subscription: a new connection replaces the old one (Zernio's goes from Zernio too)
    foreach (q("SELECT * FROM social_accounts WHERE user_id = ? AND platform = 'instagram' AND status = 'active' AND zernio_account_id <> ?", [$userId, $found['id']])->fetchAll() as $old) {
        if (!meta_is($old) && zernio_ready()) zernio('DELETE', '/accounts/' . rawurlencode((string)$old['zernio_account_id']));
        q("UPDATE social_accounts SET status = 'removed' WHERE id = ?", [$old['id']]);
    }
    q("INSERT INTO social_accounts (user_id, platform, zernio_account_id, username, name, picture, status, connected_at, provider, meta_token, meta_mode, meta_page, meta_ids)
       VALUES (?, 'instagram', ?, ?, ?, ?, 'active', ?, 'meta', ?, ?, ?, ?)
       ON DUPLICATE KEY UPDATE user_id = VALUES(user_id), username = VALUES(username), name = VALUES(name), picture = VALUES(picture), status = 'active',
         connected_at = VALUES(connected_at), provider = 'meta', meta_token = VALUES(meta_token), meta_mode = VALUES(meta_mode), meta_page = VALUES(meta_page), meta_ids = VALUES(meta_ids)",
        [$userId, $found['id'], mb_substr($found['username'], 0, 80), mb_substr($found['name'], 0, 120), is_string($found['picture']) ? mb_substr($found['picture'], 0, 1000) : null,
            now(), encrypt_secret($found['token']), $found['mode'], $found['page'], mb_substr($found['ids'], 0, 200)]);
    $acc = row("SELECT * FROM social_accounts WHERE platform = 'instagram' AND zernio_account_id = ?", [$found['id']]);
    // new DMs and comments come to Inzo's webhook
    if ($acc) meta_subscribe($acc);
    q("UPDATE social_states SET platform = 'instagram' WHERE state = ?", [$state]);
    $go(['s' => $state, 'accountId' => $found['id'], 'provider' => 'meta']);
}

function meta_subscribe(array $acc): void
{
    if ($acc['meta_mode'] === 'fb') {
        [$st] = meta_call($acc, 'POST', meta_node($acc) . '/subscribed_apps', ['subscribed_fields' => 'messages,messaging_postbacks,message_reactions,messaging_seen']);
        if ($st >= 400) meta_call($acc, 'POST', meta_node($acc) . '/subscribed_apps', ['subscribed_fields' => 'feed']);
    } else {
        meta_call($acc, 'POST', 'me/subscribed_apps', ['subscribed_fields' => 'messages,comments,message_reactions,messaging_seen']);
    }
}

function meta_webhook(string $method): void
{
    if ($method === 'GET') {
        // Meta checks the address once: answer with its challenge if the verify token matches
        $tok = (string)cfg('meta_verify_token', '');
        if ($tok !== '' && ($_GET['hub_mode'] ?? '') === 'subscribe' && hash_equals($tok, (string)($_GET['hub_verify_token'] ?? ''))) {
            header('Content-Type: text/plain');
            echo (string)($_GET['hub_challenge'] ?? '');
            exit;
        }
        out(403, ['ok' => false]);
    }
    $raw = (string)file_get_contents('php://input');
    $sig = (string)($_SERVER['HTTP_X_HUB_SIGNATURE_256'] ?? '');
    $secret = (string)cfg('meta_app_secret', '');
    if ($secret === '' || !hash_equals('sha256=' . hash_hmac('sha256', $raw, $secret), $sig)) out(401, ['ok' => false]);
    $e = json_decode($raw, true);
    if (!is_array($e) || !in_array($e['object'] ?? '', ['instagram', 'page'], true)) out(200, ['ok' => true]);

    $welcome = [];
    foreach ((array)($e['entry'] ?? []) as $entry) {
        if (!is_array($entry)) continue;
        $eid = (string)($entry['id'] ?? '');
        $acc = $eid !== '' ? row("SELECT * FROM social_accounts WHERE platform = 'instagram' AND provider = 'meta' AND status = 'active'
              AND (zernio_account_id = ? OR FIND_IN_SET(?, meta_ids) OR meta_page = ?) ORDER BY id DESC LIMIT 1", [$eid, $eid, $eid]) : null;
        if (!$acc) continue;
        $userId = (int)$acc['user_id'];
        foreach ((array)($entry['messaging'] ?? []) as $ev) {
            if (!is_array($ev)) continue;
            $w = meta_on_messaging($acc, $ev);
            if ($w) $welcome[] = $w;
        }
        foreach ((array)($entry['changes'] ?? []) as $ch) {
            if (!is_array($ch) || !in_array($ch['field'] ?? '', ['comments', 'live_comments'], true)) continue;
            $v = (array)($ch['value'] ?? []);
            if (meta_is_own($acc, $v['from'] ?? null)) continue;
            $postId = (string)($v['media']['id'] ?? '');
            $meta = $postId !== '' ? row('SELECT post_type, thumb, caption FROM social_media_cache WHERE user_id = ? AND post_id = ?', [$userId, $postId]) : null;
            social_event($userId, 'instagram', 'comment', 'c' . sha1((string)($v['id'] ?? '')), [
                'commentId' => (string)($v['id'] ?? ''),
                'postId' => $postId,
                'text' => mb_substr((string)($v['text'] ?? ''), 0, 1000),
                'user' => (string)($v['from']['username'] ?? ''),
                'name' => (string)($v['from']['username'] ?? ''),
                'picture' => null,
                'parent' => $v['parent_id'] ?? null,
                'isReply' => !empty($v['parent_id']),
                'live' => ($ch['field'] ?? '') === 'live_comments',
                'ad' => false,
                'thumb' => $meta['thumb'] ?? null,
                'postType' => $meta['post_type'] ?? null,
                'permalink' => null,
                'caption' => mb_substr((string)($meta['caption'] ?? ''), 0, 200),
                'at' => date('c', (int)($entry['time'] ?? time())),
            ]);
        }
    }
    if (!$welcome) out(200, ['ok' => true]);
    // answer Meta right away, then send the welcome messages
    http_response_code(200);
    header('Content-Type: application/json');
    echo '{"ok":true}';
    if (function_exists('fastcgi_finish_request')) fastcgi_finish_request();
    foreach ($welcome as [$acc, $to, $text]) meta_send($acc, ['id' => $to], ['text' => $text]);
    exit;
}

/** One DM event. Returns [account, customer id, text] when a welcome message should go out. */
function meta_on_messaging(array $acc, array $ev): ?array
{
    $userId = (int)$acc['user_id'];
    $sender = (string)($ev['sender']['id'] ?? '');
    $recipient = (string)($ev['recipient']['id'] ?? '');
    if (isset($ev['read'])) {
        $conv = meta_conv_of($acc, $sender);
        social_event($userId, 'instagram', 'read', 'r' . sha1($sender . (string)($ev['timestamp'] ?? '')), ['conv' => $conv]);
        return null;
    }
    $msg = $ev['message'] ?? null;
    if (!is_array($msg) || !empty($msg['is_deleted'])) return null;
    $out = !empty($msg['is_echo']);
    $customer = $out ? $recipient : $sender;
    if ($customer === '') return null;
    $conv = meta_conv_of($acc, $customer);
    if ($conv === '') social_problem('meta webhook: chat of a new DM not found (the app picks it up on the next refresh)');
    $att = [];
    $story = null;
    foreach ((array)($msg['attachments'] ?? []) as $x) {
        if (!is_array($x)) continue;
        $t = (string)($x['type'] ?? 'file');
        if ($t === 'story_mention') $story = 'mention';
        $att[] = ['type' => in_array($t, ['image', 'video', 'audio', 'file'], true) ? $t : 'file', 'kind' => $t];
    }
    if (isset($msg['reply_to']['story'])) $story = 'reply';
    // who: from the saved chat details, else Instagram's profile API (once)
    $prof = $conv !== '' ? row("SELECT name, username, picture FROM social_profiles WHERE user_id = ? AND platform = 'instagram' AND conv = ?", [$userId, $conv]) : null;
    if (!$out && (!$prof || ($prof['username'] ?? '') === '')) {
        $p = meta_profile($acc, $customer);
        if ($p && $conv !== '') {
            q("INSERT INTO social_profiles (user_id, platform, conv, name, username, picture, updated_at) VALUES (?, 'instagram', ?, ?, ?, ?, NOW())
               ON DUPLICATE KEY UPDATE name = COALESCE(NULLIF(VALUES(name), ''), name), username = COALESCE(NULLIF(VALUES(username), ''), username), picture = COALESCE(VALUES(picture), picture), updated_at = NOW()",
                [$userId, $conv, (string)($p['name'] ?? ''), (string)($p['username'] ?? ''), is_string($p['profile_pic'] ?? null) ? $p['profile_pic'] : null]);
        }
        $prof = ['name' => $p['name'] ?? '', 'username' => $p['username'] ?? '', 'picture' => $p['profile_pic'] ?? null];
    }
    $data = [
        'conv' => $conv,
        'out' => $out,
        'text' => mb_substr((string)($msg['text'] ?? ''), 0, 1000),
        'att' => $att,
        'name' => (string)($prof['name'] ?? ''),
        'username' => (string)($prof['username'] ?? ''),
        'picture' => $prof['picture'] ?? null,
        'senderId' => $customer,
        'participant' => $customer,
        'at' => date('c', (int)(((int)($ev['timestamp'] ?? 0)) / 1000) ?: time()),
        'story' => $story,
    ];
    $ok = social_event($userId, 'instagram', $story && !$out ? 'story' : 'message', 'm' . sha1((string)($msg['mid'] ?? '')), $data);
    // T7: the smart seller answers here when the phone is away (after Meta has its answer)
    if ($ok && !$story && function_exists('seller_later')) seller_later($acc, $conv, $customer, $out, $data['text']);
    // someone you wrote to is no longer «new»
    if ($ok && $out) q('INSERT IGNORE INTO social_contacts (user_id, platform, sender_id, first_at) VALUES (?, ?, ?, ?)', [$userId, 'instagram', mb_substr($customer, 0, 80), now()]);
    if (!$ok || $out) return null;
    // first DM from this person → the welcome message (if turned on)
    $isNew = q('INSERT IGNORE INTO social_contacts (user_id, platform, sender_id, first_at) VALUES (?, ?, ?, ?)', [$userId, 'instagram', mb_substr($customer, 0, 80), now()])->rowCount() === 1;
    // and the chat's own history has nothing before this message (an old contact from before Inzo)
    if ($isNew && $conv !== '') {
        [$sh, $jh] = meta_call($acc, 'GET', rawurlencode($conv) . '/messages', ['fields' => 'id', 'limit' => 3], null, 8);
        if ($sh >= 400 || count((array)($jh['data'] ?? [])) > 1) $isNew = false;
    }
    $s = $isNew ? row("SELECT * FROM social_settings WHERE user_id = ? AND platform = 'instagram' AND welcome_on = 1", [$userId]) : null;
    if ($s && trim((string)$s['welcome_text']) !== '') {
        $GLOBALS['seller_skip'] = true;
        return [$acc, $customer, (string)$s['welcome_text']];
    }
    return null;
}

/** Hourly: files sent to Instagram are kept for 3 days. */
function meta_cron(): void
{
    foreach ((array)glob(meta_files_dir() . '/*') as $f) {
        if (is_string($f) && is_file($f) && filemtime($f) < time() - 3 * 86400) @unlink($f);
    }
}
