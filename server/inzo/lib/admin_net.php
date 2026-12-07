<?php
declare(strict_types=1);

/*
 * Admin panel: Inzo to Inzo (0.49). Counts only — the panel cannot read any chat.
 * Reports: only the reported message (and the earlier ones the reporter added) is shown,
 * as the server opened it when the report was made. Decisions: warn · limit for days ·
 * ban · dismiss; ask either side for a screenshot / recording (through the INZO chat).
 */

if (!isset($me, $r)) exit;
require_once __DIR__ . '/net.php';

$netLabel = function (int $uid): array {
    $u = user_by_id($uid);
    $p = row('SELECT handle, title FROM net_profiles WHERE user_id = ?', [$uid]);
    return [
        'id' => (string)$uid,
        'phone' => $u ? phone_label($u['phone']) : '',
        'handle' => $p['handle'] ?? '',
        'title' => $p['title'] ?? ($u['shop_name'] ?? ''),
        'warned' => (int)($u['net_warned'] ?? 0),
        'limitedUntil' => !empty($u['net_limited_until']) && strtotime((string)$u['net_limited_until']) > time() ? ms($u['net_limited_until']) : null,
        'banned' => !empty($u['net_banned']),
        'reports' => (int)val('SELECT COUNT(*) FROM net_reports WHERE reported_id = ?', [$uid]),
    ];
};

$netTell = function (int $uid, string $title, string $body) use ($me): void {
    q('INSERT INTO messages (title, body, link, audience, user_id, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, NULL, ?, ?, ?, ?, 1, ?, ?)',
        [$title, $body, 'user', $uid, now(), date('Y-m-d H:i:s', time() + 30 * 86400), $me['name'], now()]);
};

if ($r === 'net') {
    need($me, 'owner', 'support');
    $days = [];
    for ($i = 13; $i >= 0; $i--) $days[date('Y-m-d', time() - $i * 86400)] = ['messages' => 0, 'links' => 0];
    foreach (q('SELECT DATE(created_at) d, COUNT(*) n FROM net_messages WHERE created_at >= ? GROUP BY d', [date('Y-m-d', time() - 13 * 86400)]) as $x) {
        if (isset($days[$x['d']])) $days[$x['d']]['messages'] = (int)$x['n'];
    }
    foreach (q("SELECT DATE(answered_at) d, COUNT(*) n FROM net_links WHERE status = 'accepted' AND answered_at >= ? GROUP BY d", [date('Y-m-d', time() - 13 * 86400)]) as $x) {
        if (isset($days[$x['d']])) $days[$x['d']]['links'] = (int)$x['n'];
    }
    $reports = [];
    foreach (q("SELECT * FROM net_reports ORDER BY status = 'open' DESC, id DESC LIMIT 150") as $x) {
        $reports[] = [
            'id' => (string)$x['id'], 'at' => ms($x['created_at']), 'reason' => $x['reason'], 'note' => $x['note'] ?? '',
            'text' => $x['text'] ?? '', 'verified' => (bool)$x['verified'], 'context' => $x['context'] ? json_decode((string)$x['context'], true) : [],
            'hasMedia' => (bool)val('SELECT media IS NOT NULL FROM net_messages WHERE id = ?', [$x['message_id']]),
            'status' => $x['status'], 'decisionNote' => $x['decision_note'] ?? '', 'decidedBy' => $x['decided_by'], 'decidedAt' => ms($x['decided_at']),
            'reporter' => $netLabel((int)$x['reporter_id']), 'reported' => $netLabel((int)$x['reported_id']),
        ];
    }
    $restricted = array_map(fn($x) => $netLabel((int)$x['id']), q('SELECT id FROM users WHERE net_banned = 1 OR net_limited_until > ? ORDER BY id DESC LIMIT 200', [now()])->fetchAll());
    out([
        'profiles' => (int)val('SELECT COUNT(*) FROM net_profiles'),
        'listed' => (int)val('SELECT COUNT(*) FROM net_profiles WHERE listed = 1'),
        'wholesale' => (int)val("SELECT COUNT(*) FROM net_profiles WHERE kind IN ('wholesale', 'both')"),
        'links' => (int)val("SELECT COUNT(*) FROM net_links WHERE status = 'accepted'"),
        'pending' => (int)val("SELECT COUNT(*) FROM net_links WHERE status = 'pending'"),
        'blocked' => (int)val("SELECT COUNT(*) FROM net_links WHERE status = 'blocked'"),
        'messages7' => (int)val('SELECT COUNT(*) FROM net_messages WHERE created_at >= ?', [date('Y-m-d H:i:s', time() - 7 * 86400)]),
        'adopted' => (int)val('SELECT COUNT(*) FROM net_adopt'),
        'openReports' => (int)val("SELECT COUNT(*) FROM net_reports WHERE status = 'open'"),
        'days' => array_map(fn($d, $v) => ['day' => $d] + $v, array_keys($days), array_values($days)),
        'reports' => $reports,
        'restricted' => $restricted,
    ]);
}

if ($r === 'netDecide') {
    need($me, 'owner', 'support');
    $x = row('SELECT * FROM net_reports WHERE id = ?', [(int)($in['id'] ?? 0)]);
    if (!$x) err('پیدا نشد.');
    $act = (string)($in['action'] ?? '');
    $note = mb_substr(trim((string)($in['note'] ?? '')), 0, 500);
    $uid = (int)$x['reported_id'];
    $days = max(1, min(90, (int)($in['days'] ?? 7)));
    $label = $netLabel($uid);
    switch ($act) {
        case 'warn':
            q('UPDATE users SET net_warned = net_warned + 1 WHERE id = ?', [$uid]);
            $netTell($uid, 'هشدار درباره‌ی پیام به فروشگاه‌ها', 'یکی از پیام‌هات در «اینزو به اینزو» گزارش شده' . ($note !== '' ? ": {$note}" : '') . '. لطفاً قوانین ارتباط با فروشگاه‌ها رو رعایت کن؛ تکرارش باعث محدود شدن می‌شه.');
            break;
        case 'limit':
            q('UPDATE users SET net_limited_until = ? WHERE id = ?', [date('Y-m-d H:i:s', time() + $days * 86400), $uid]);
            $netTell($uid, 'ارتباط با فروشگاه‌ها محدود شد', "به‌خاطر گزارش‌ها تا {$days} روز نمی‌تونی در «اینزو به اینزو» پیام یا درخواست تازه بفرستی." . ($note !== '' ? "\nدلیل: {$note}" : ''));
            break;
        case 'ban':
            need($me, 'owner');
            q('UPDATE users SET net_banned = 1 WHERE id = ?', [$uid]);
            q('DELETE FROM net_profiles WHERE user_id = ?', [$uid]);
            $netTell($uid, 'دسترسی «اینزو به اینزو» بسته شد', 'به‌خاطر گزارش‌ها دسترسی‌ت به ارتباط با فروشگاه‌ها بسته شد.' . ($note !== '' ? "\nدلیل: {$note}" : '') . "\nبقیه‌ی اینزو مثل قبل کار می‌کنه. اگه فکر می‌کنی اشتباه شده، همین‌جا بنویس.");
            break;
        case 'dismiss':
            break;
        default:
            err('تصمیم مشخص نیست.');
    }
    $st = ['warn' => 'warned', 'limit' => 'limited', 'ban' => 'banned', 'dismiss' => 'dismissed'][$act];
    q('UPDATE net_reports SET status = ?, decision_note = ?, decided_by = ?, decided_at = ? WHERE id = ?', [$st, $note ?: null, $me['name'], now(), $x['id']]);
    audit($me, 'رسیدگی به گزارش اینزو به اینزو', $label['handle'] ?: $label['phone'], $st . ($act === 'limit' ? " ({$days} روز)" : '') . ($note !== '' ? ' — ' . $note : ''), $uid);
    out(['ok' => true]);
}

if ($r === 'netAsk') {
    need($me, 'owner', 'support');
    $x = row('SELECT * FROM net_reports WHERE id = ?', [(int)($in['id'] ?? 0)]);
    if (!$x) err('پیدا نشد.');
    $who = ($in['who'] ?? '') === 'reported' ? (int)$x['reported_id'] : (int)$x['reporter_id'];
    $text = mb_substr(trim((string)($in['text'] ?? '')), 0, 800);
    if ($text === '') $text = 'برای بررسی گزارشی که در «اینزو به اینزو» ثبت شده، لطفاً اسکرین‌شات یا فیلم صفحه‌ی گفتگو رو همین‌جا بفرست.';
    $netTell($who, 'بررسی گزارش', $text);
    audit($me, 'درخواست مدرک برای گزارش', (string)$x['id'], ($in['who'] ?? '') === 'reported' ? 'از گزارش‌شده' : 'از گزارش‌دهنده', $who);
    out(['ok' => true]);
}

if ($r === 'netLift') {
    need($me, 'owner');
    $uid = (int)($in['userId'] ?? 0);
    q('UPDATE users SET net_banned = 0, net_limited_until = NULL WHERE id = ?', [$uid]);
    $netTell($uid, 'محدودیت برداشته شد', 'دوباره می‌تونی در «اینزو به اینزو» با فروشگاه‌ها در ارتباط باشی. شناسه‌ت رو اگه لازمه از تنظیمات دوباره بساز.');
    audit($me, 'برداشتن محدودیت اینزو به اینزو', (string)$uid, '', $uid);
    out(['ok' => true]);
}

// the picture / voice of a reported message only (opened here, never stored open)
if ($r === 'netReportMedia') {
    need($me, 'owner', 'support');
    $x = row('SELECT * FROM net_reports WHERE id = ?', [(int)($in['id'] ?? 0)]);
    if (!$x) err('پیدا نشد.');
    $m = row('SELECT * FROM net_messages WHERE id = ?', [$x['message_id']]);
    $l = $m ? row('SELECT * FROM net_links WHERE id = ?', [$m['link_id']]) : null;
    if (!$m || !$l || !$m['media']) err('این پیام فایلی نداره.');
    $file = net_media_dir() . '/' . $m['media'];
    $key = sync_unwrap($l['chat_key']);
    if (!is_file($file) || !$key || filesize($file) > 12 * 1024 * 1024) err('فایل در دسترس نیست.');
    $raw = (string)file_get_contents($file);
    $p = openssl_decrypt(substr($raw, 12, -16), 'aes-256-gcm', $key, OPENSSL_RAW_DATA, substr($raw, 0, 12), substr($raw, -16));
    if ($p === false) err('فایل باز نشد.');
    audit($me, 'دیدن فایل پیام گزارش‌شده', (string)$x['id']);
    $mime = $m['kind'] === 'voice' ? 'audio/ogg' : 'image/jpeg';
    out(['kind' => $m['kind'] === 'voice' ? 'audio' : 'image', 'data' => 'data:' . $mime . ';base64,' . base64_encode($p)]);
}
