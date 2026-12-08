<?php
declare(strict_types=1);

/*
 * Admin panel (0.51): card-to-card receipts, and Inzo's Telegram bot for users
 * (settings, the latest APK, broadcasts with filters by device, version, subscription and mode).
 */

if (!isset($me, $r)) exit;

$in = $in ?? input();

// ─────────────── card-to-card ───────────────
if ($r === 'receipts') {
    need($me, 'owner', 'finance');
    $list = [];
    foreach (q("SELECT r.*, c.item, u.phone FROM c2c_receipts r JOIN checkouts c ON c.token = r.token JOIN users u ON u.id = r.user_id
                ORDER BY (r.status = 'open') DESC, r.id DESC LIMIT 80")->fetchAll() as $x) {
        $it = item((string)$x['item']);
        $list[] = [
            'id' => (int)$x['id'], 'at' => ms($x['created_at']), 'userId' => (string)$x['user_id'], 'phone' => phone_label((string)$x['phone']),
            'item' => $it['title'] ?? $x['item'], 'amount' => (int)$x['amount'], 'last4' => (string)$x['last4'], 'time' => (string)($x['paid_time'] ?? ''),
            'status' => $x['status'], 'reason' => (string)($x['reason'] ?? ''), 'decidedBy' => $x['decided_by'], 'decidedAt' => ms($x['decided_at']),
        ];
    }
    $c = c2c_cfg();
    out(['list' => $list, 'settings' => ['on' => !empty($c['on']), 'card' => (string)$c['card'], 'holder' => (string)$c['holder'], 'bank' => (string)$c['bank']],
        'ready' => c2c_ready(), 'open' => count(array_filter($list, fn($x) => $x['status'] === 'open'))]);
}
if ($r === 'receiptImg') {
    need($me, 'owner', 'finance');
    $x = row('SELECT file FROM c2c_receipts WHERE id = ?', [(int)($in['id'] ?? 0)]);
    $f = $x && $x['file'] ? c2c_dir() . '/' . basename((string)$x['file']) : '';
    if (!$f || !is_file($f)) err('عکس پیدا نشد.');
    $mime = ['jpg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp'][pathinfo($f, PATHINFO_EXTENSION)] ?? 'image/jpeg';
    out(['data' => 'data:' . $mime . ';base64,' . base64_encode((string)file_get_contents($f))]);
}
if ($r === 'receiptDecide') {
    need($me, 'owner', 'finance');
    $id = (int)($in['id'] ?? 0);
    $ok = !empty($in['ok']);
    $reason = trim((string)($in['reason'] ?? ''));
    if (!$ok && $reason === '') err('دلیل رد کردن رو بنویس؛ برای خریدار فرستاده می‌شه.');
    $x = row('SELECT r.*, u.phone FROM c2c_receipts r JOIN users u ON u.id = r.user_id WHERE r.id = ?', [$id]);
    if ($e = c2c_decide($id, $ok, $reason, (string)$me['name'])) err($e);
    audit($me, $ok ? 'تأیید رسید کارت‌به‌کارت' : 'رد رسید کارت‌به‌کارت', $x ? phone_label((string)$x['phone']) : '', number_format((int)($x['amount'] ?? 0)) . ' تومان' . ($reason !== '' ? ' — ' . $reason : ''), $x ? (int)$x['user_id'] : null);
    out(['ok' => true]);
}
if ($r === 'c2cSave') {
    need($me, 'owner');
    $card = preg_replace('/\D/', '', strtr((string)($in['card'] ?? ''), ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']));
    $holder = mb_substr(trim((string)($in['holder'] ?? '')), 0, 80);
    $bank = mb_substr(trim((string)($in['bank'] ?? '')), 0, 40);
    $on = !empty($in['on']);
    if ($on && (strlen($card) !== 16 || $holder === '')) err('برای روشن کردن، شماره کارت ۱۶ رقمی و نام صاحب کارت لازمه.');
    set_flag('c2c', json_encode(['on' => $on, 'card' => $card, 'holder' => $holder, 'bank' => $bank], JSON_UNESCAPED_UNICODE));
    audit($me, 'تنظیم کارت‌به‌کارت', '', ($on ? 'روشن' : 'خاموش') . ($card ? ' — کارت ****' . substr($card, -4) : ''));
    out(['ok' => true]);
}

// ─────────────── Inzo's Telegram bot ───────────────
if ($r === 'bot') {
    need($me, 'owner', 'support', 'marketing');
    $hook = null;
    if (tg_ready()) {
        [$ok, $res] = tg_call('getWebhookInfo');
        $want = rtrim((string)cfg('api_url'), '/') . '/tg/hook';
        $hook = $ok ? ['set' => ($res['url'] ?? '') === $want, 'url' => (string)($res['url'] ?? ''), 'pending' => (int)($res['pending_update_count'] ?? 0),
            'lastError' => (string)($res['last_error_message'] ?? ''), 'lastErrorAt' => !empty($res['last_error_date']) ? (int)$res['last_error_date'] * 1000 : null] : ['set' => false, 'url' => '', 'error' => (string)$res];
    }
    $bc = [];
    foreach (q('SELECT * FROM bot_broadcasts ORDER BY id DESC LIMIT 20')->fetchAll() as $b) {
        $bc[] = ['id' => (int)$b['id'], 'text' => $b['text'], 'button' => $b['button'], 'url' => $b['url'], 'filters' => json_decode((string)$b['filters'], true),
            'total' => (int)$b['total'], 'sent' => (int)$b['sent'], 'failed' => (int)$b['failed'], 'status' => $b['status'], 'by' => $b['created_by'], 'at' => ms($b['created_at']), 'doneAt' => ms($b['done_at'])];
    }
    $byPlat = [];
    foreach (['android', 'ios', 'windows'] as $p) $byPlat[$p] = count(tg_audience(['platform' => $p]));
    out([
        'ready' => tg_ready(), 'username' => tg_username(), 'hook' => $hook,
        'linked' => (int)val('SELECT COUNT(*) FROM tg_links WHERE blocked = 0'), 'blocked' => (int)val('SELECT COUNT(*) FROM tg_links WHERE blocked = 1'),
        'users' => (int)val('SELECT COUNT(*) FROM users WHERE deleted_at IS NULL'), 'byPlatform' => $byPlat,
        'apk' => ['url' => flag('apk_url', ''), 'version' => flag('apk_version', '')], 'remind' => flag('tg_remind', '1') === '1',
        'broadcasts' => $bc,
    ]);
}
if ($r === 'botWebhook') {
    need($me, 'owner');
    if (!tg_ready()) err("اول توکن ربات رو در config.php بذار: 'user_bot_token' => '…'");
    [$ok, $res] = tg_call('setWebhook', ['url' => rtrim((string)cfg('api_url'), '/') . '/tg/hook', 'secret_token' => tg_secret(),
        'allowed_updates' => ['message'], 'drop_pending_updates' => true, 'max_connections' => 20]);
    if (!$ok) err('تلگرام قبول نکرد: ' . $res);
    tg_call('setMyCommands', ['commands' => [
        ['command' => 'start', 'description' => 'شروع و اتصال حساب'], ['command' => 'status', 'description' => 'وضعیت اشتراک'],
        ['command' => 'app', 'description' => 'دانلود آخرین نسخه'], ['command' => 'support', 'description' => 'پشتیبانی'],
    ]]);
    audit($me, 'اتصال ربات تلگرام', '', '@' . tg_username());
    out(['ok' => true]);
}
if ($r === 'botSettings') {
    need($me, 'owner');
    $url = trim((string)($in['apkUrl'] ?? ''));
    if ($url !== '' && !preg_match('#^https://[^\s]+$#', $url)) err('لینک دانلود باید با https شروع بشه.');
    $ver = trim((string)($in['apkVersion'] ?? ''));
    if ($ver !== '' && !preg_match('/^\d+(\.\d+){0,3}$/', $ver)) err('نسخه مثل 0.51 یا 0.51.0 باشه.');
    set_flag('apk_url', $url);
    set_flag('apk_version', $ver);
    set_flag('tg_remind', !empty($in['remind']) ? '1' : '0');
    audit($me, 'تنظیم ربات و آپدیت', '', ($ver ?: '—') . ' ' . $url);
    out(['ok' => true]);
}
$botFilters = function (array $f): array {
    return [
        'platform' => in_array($f['platform'] ?? '', ['android', 'ios', 'windows'], true) ? $f['platform'] : '',
        'below' => preg_match('/^\d+(\.\d+){0,3}$/', (string)($f['below'] ?? '')) ? (string)$f['below'] : '',
        'sub' => in_array($f['sub'] ?? '', ['active', 'inactive'], true) ? $f['sub'] : '',
        'mode' => in_array($f['mode'] ?? '', ['business', 'personal'], true) ? $f['mode'] : '',
    ];
};
if ($r === 'botPreview') {
    need($me, 'owner', 'support', 'marketing');
    out(['count' => count(tg_audience($botFilters((array)($in['filters'] ?? []))))]);
}
if ($r === 'botSend') {
    need($me, 'owner', 'marketing');
    if (!tg_ready()) err('ربات تلگرام هنوز تنظیم نشده.');
    $text = trim((string)($in['text'] ?? ''));
    if ($text === '' || mb_strlen($text) > 3500) err('متن پیام لازمه (حداکثر ۳۵۰۰ حرف).');
    $button = mb_substr(trim((string)($in['button'] ?? '')), 0, 40);
    $url = trim((string)($in['url'] ?? ''));
    if ($button !== '' && !preg_match('#^https://[^\s]+$#', $url)) err('برای دکمه، لینک https لازمه.');
    if ($button === '') $url = '';
    $f = $botFilters((array)($in['filters'] ?? []));
    $who = tg_audience($f);
    if (!$who) err('با این فیلترها کسی پیام رو نمی‌گیره.');
    q('INSERT INTO bot_broadcasts (text, button, url, filters, total, status, created_by, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [$text, $button ?: null, $url ?: null, json_encode($f), count($who), 'sending', $me['name'], now()]);
    $bid = (int)db()->lastInsertId();
    foreach (array_chunk($who, 300) as $part) {
        $ph = implode(',', array_fill(0, count($part), '(?, ?, ?)'));
        $args = [];
        foreach ($part as $w) array_push($args, $bid, (int)$w['id'], (int)$w['chat_id']);
        q('INSERT IGNORE INTO bot_queue (broadcast_id, user_id, chat_id) VALUES ' . $ph, $args);
    }
    audit($me, 'ارسال پیام در ربات', '', count($who) . ' نفر — ' . mb_substr($text, 0, 80));
    out(['ok' => true, 'id' => $bid, 'total' => count($who)]);
}
if ($r === 'botTick') {
    need($me, 'owner', 'support', 'marketing');
    tg_broadcast_tick(25);
    $b = row('SELECT * FROM bot_broadcasts WHERE id = ?', [(int)($in['id'] ?? 0)]);
    out(['sent' => (int)($b['sent'] ?? 0), 'failed' => (int)($b['failed'] ?? 0), 'total' => (int)($b['total'] ?? 0), 'status' => (string)($b['status'] ?? 'done')]);
}
if ($r === 'botStop') {
    need($me, 'owner', 'marketing');
    q("UPDATE bot_broadcasts SET status = 'stopped', done_at = ? WHERE id = ? AND status = 'sending'", [now(), (int)($in['id'] ?? 0)]);
    out(['ok' => true]);
}
