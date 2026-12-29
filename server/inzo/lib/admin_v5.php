<?php
declare(strict_types=1);

/*
 * Admin panel v0.5 actions (included by admin/api.php after admin_v4.php).
 *   رشد: funnel · feature use · health score · personal mode · NPS · segments · store reviews
 *   انتشار: min version per platform · gradual release · what's new · help · emergency banner
 *   صدا و هوش مصنوعی: voice engine · model downloads · speed per phone · model version · cost & caps
 *   مالی پیشرفته: recurring costs · profit per customer · partner shares · ZarinPal reconciliation ·
 *                 tax invoices (مؤدیان) · accountant export
 *   اتصال‌ها: Meta / Zernio connections · shop sites and domains
 *   پایداری: off-site backup · uptime · panel IPs · sync key log · errors by version and phone
 */

if (!isset($me, $r)) exit;
require_once __DIR__ . '/ops.php';

$isOwner = $me['role'] === 'owner';
$canMoney = in_array($me['role'], ['owner', 'finance'], true);
$canGrow = in_array($me['role'], ['owner', 'marketing', 'support'], true);
$day = fn(int $n) => date('Y-m-d H:i:s', time() - $n * 86400);

// ───────────────────────────── رشد ─────────────────────────────

if ($r === 'growth') {
    if (!$canGrow && !$canMoney) err('دسترسی این کار رو نداری.', 403);
    $since = $day(max(7, min(365, (int)($_GET['days'] ?? 30))));
    $users = (int)val('SELECT COUNT(*) FROM users WHERE deleted_at IS NULL AND created_at >= ?', [$since]);
    // setup steps: how many of the period's new accounts finished each one
    $steps = [];
    foreach (q("SELECT e.k, COUNT(DISTINCT e.user_id) c FROM app_events e JOIN users u ON u.id = e.user_id
                WHERE e.n = 'setup' AND u.created_at >= ? GROUP BY e.k", [$since]) as $x) $steps[$x['k']] = (int)$x['c'];
    // features: from the daily counts + taps
    $feat = [];
    foreach (q('SELECT user_id, data FROM usage_daily WHERE day >= ?', [substr($since, 0, 10)]) as $x) {
        $d = json_decode((string)$x['data'], true) ?: [];
        foreach ((array)($d['features'] ?? []) as $k => $n) {
            if ((int)$n <= 0) continue;
            $feat[$k]['uses'] = ($feat[$k]['uses'] ?? 0) + (int)$n;
            $feat[$k]['users'][$x['user_id']] = true;
        }
    }
    foreach (q("SELECT k, COUNT(*) c, COUNT(DISTINCT user_id) u FROM app_events WHERE n = 'use' AND at >= ? GROUP BY k", [$since]) as $x) {
        $feat[$x['k']]['uses'] = ($feat[$x['k']]['uses'] ?? 0) + (int)$x['c'];
        $feat[$x['k']]['n2'] = (int)$x['u'];
    }
    $features = [];
    foreach ($feat as $k => $f) $features[] = ['key' => (string)$k, 'uses' => (int)($f['uses'] ?? 0), 'users' => max(count($f['users'] ?? []), (int)($f['n2'] ?? 0))];
    usort($features, fn($a, $b) => $b['users'] <=> $a['users']);
    // personal mode
    $personal = [
        'personal' => (int)val("SELECT COUNT(*) FROM users WHERE deleted_at IS NULL AND mode = 'personal'"),
        'business' => (int)val("SELECT COUNT(*) FROM users WHERE deleted_at IS NULL AND mode = 'business'"),
        'upgraded' => (int)val("SELECT COUNT(DISTINCT user_id) FROM app_events WHERE n = 'mode' AND k = 'business' AND v = 'from_personal' AND at >= ?", [$since]),
        'aiUsed' => (int)val("SELECT COALESCE(SUM(ai_used), 0) FROM users WHERE mode = 'personal' AND deleted_at IS NULL"),
        'replyUsed' => (int)val("SELECT COALESCE(SUM(reply_used), 0) FROM users WHERE mode = 'personal' AND deleted_at IS NULL"),
        'freeAi' => (int)flag('personal_ai', '80'), 'freeReply' => (int)flag('personal_replies', '500'),
    ];
    // NPS: last answer per person in the period
    $last = [];
    foreach (q('SELECT user_id, score, comment, at, platform, version FROM nps WHERE at >= ? AND score IS NOT NULL ORDER BY at', [$since]) as $x) $last[$x['user_id']] = $x;
    $pro = count(array_filter($last, fn($x) => (int)$x['score'] >= 9));
    $det = count(array_filter($last, fn($x) => (int)$x['score'] <= 6));
    $nps = [
        'answers' => count($last), 'score' => $last ? (int)round(100 * ($pro - $det) / count($last)) : null, 'promoters' => $pro, 'detractors' => $det,
        'skipped' => (int)val('SELECT COUNT(*) FROM nps WHERE at >= ? AND score IS NULL', [$since]), 'every' => (int)flag('nps_days', '90'),
        'comments' => array_map(fn($x) => ['userId' => (string)$x['user_id'], 'score' => (int)$x['score'], 'comment' => $x['comment'], 'at' => ms($x['at'])],
            array_slice(array_reverse(array_values(array_filter($last, fn($x) => $x['comment'] !== null && $x['comment'] !== ''))), 0, 40)),
    ];
    out(['newUsers' => $users, 'steps' => $steps, 'features' => array_slice($features, 0, 40), 'personal' => $personal, 'nps' => $nps]);
}

// health: who is drifting away (last seen, use, renewal)
if ($r === 'health') {
    if (!$canGrow && !$canMoney) err('دسترسی این کار رو نداری.', 403);
    $use = [];
    foreach (q('SELECT user_id, data FROM usage_daily WHERE day >= ?', [date('Y-m-d', time() - 14 * 86400)]) as $x) {
        $d = json_decode((string)$x['data'], true) ?: [];
        $use[$x['user_id']] = ($use[$x['user_id']] ?? 0) + (int)($d['msgs_out'] ?? 0) + (int)($d['orders'] ?? 0) * 3;
    }
    $list = [];
    foreach (q("SELECT id, phone, plan_id, sub_ends, last_seen, created_at, mode FROM users WHERE deleted_at IS NULL AND suspended = 0") as $u) {
        $seen = $u['last_seen'] ? (time() - strtotime((string)$u['last_seen'])) / 86400 : 99;
        $left = (strtotime((string)$u['sub_ends']) - time()) / 86400;
        $sRecent = $seen <= 1 ? 40 : ($seen <= 3 ? 32 : ($seen <= 7 ? 20 : ($seen <= 14 ? 8 : 0)));
        $sUse = min(40, (int)round(($use[$u['id']] ?? 0) / 5));
        $sRenew = $left > 14 ? 20 : ($left > 3 ? 12 : ($left > 0 ? 6 : 0));
        $score = $sRecent + $sUse + $sRenew;
        $list[] = ['id' => (string)$u['id'], 'phone' => $u['phone'], 'plan' => $u['plan_id'], 'mode' => $u['mode'], 'score' => $score,
            'seenDays' => (int)floor($seen), 'daysLeft' => (int)floor($left), 'use14' => (int)($use[$u['id']] ?? 0)];
    }
    usort($list, fn($a, $b) => $a['score'] <=> $b['score']);
    $buckets = ['good' => 0, 'watch' => 0, 'risk' => 0];
    foreach ($list as $x) $buckets[$x['score'] >= 60 ? 'good' : ($x['score'] >= 30 ? 'watch' : 'risk')]++;
    out(['list' => array_slice($list, 0, 300), 'buckets' => $buckets]);
}

if ($r === 'npsSettings') {
    need($me, 'owner', 'marketing');
    set_flag('nps_days', (string)max(0, min(365, (int)($in['every'] ?? 90))));
    audit($me, 'تنظیم نظرسنجی', 'NPS', 'هر ' . (int)($in['every'] ?? 90) . ' روز');
    out(['ok' => true]);
}

/** Users matching a segment from the panel. */
function segment_users(array $s): array
{
    $now = time();
    $plat = [];
    foreach (q('SELECT user_id, platform FROM sessions ORDER BY last_seen ASC') as $x) $plat[$x['user_id']] = $x['platform'];
    $ig = array_flip(array_map('intval', q("SELECT DISTINCT user_id FROM social_accounts WHERE platform = 'instagram' AND status = 'active'")->fetchAll(PDO::FETCH_COLUMN)));
    $out = [];
    foreach (q('SELECT * FROM users WHERE deleted_at IS NULL AND suspended = 0') as $u) {
        $active = strtotime((string)$u['sub_ends']) > $now;
        $trial = $u['plan_id'] === 'trial';
        $st = (string)($s['status'] ?? 'all');
        if ($st === 'paid' && !($active && !$trial)) continue;
        if ($st === 'trial' && !($active && $trial)) continue;
        if ($st === 'expired' && $active) continue;
        if (!empty($s['platform']) && ($plat[$u['id']] ?? '') !== $s['platform']) continue;
        if (!empty($s['mode']) && $u['mode'] !== $s['mode']) continue;
        if (!empty($s['instagram']) && !isset($ig[(int)$u['id']])) continue;
        $idle = (int)($s['idleDays'] ?? 0);
        if ($idle > 0 && $u['last_seen'] && strtotime((string)$u['last_seen']) > $now - $idle * 86400) continue;
        $exp = (int)($s['endsInDays'] ?? 0);
        if ($exp > 0 && (!$active || strtotime((string)$u['sub_ends']) > $now + $exp * 86400)) continue;
        if (!empty($s['tag']) && !in_array((string)$s['tag'], explode(',', (string)($u['tags'] ?? '')), true)) continue;
        $out[] = $u;
    }
    return $out;
}

if ($r === 'segmentPreview') {
    if (!$canGrow) err('دسترسی این کار رو نداری.', 403);
    $list = segment_users((array)($in['segment'] ?? []));
    out(['count' => count($list), 'sample' => array_map(fn($u) => ['id' => (string)$u['id'], 'phone' => $u['phone']], array_slice($list, 0, 8))]);
}

if ($r === 'segmentSend') {
    need($me, 'owner', 'marketing');
    $title = mb_substr(trim((string)($in['title'] ?? '')), 0, 120);
    $body = mb_substr(trim((string)($in['body'] ?? '')), 0, 1000);
    $link = trim((string)($in['link'] ?? ''));
    if ($title === '' || $body === '') err('عنوان و متن پیام رو بنویس.');
    if ($link !== '' && !preg_match('#^https://#', $link)) err('لینک باید با https:// شروع بشه.');
    $list = segment_users((array)($in['segment'] ?? []));
    if (count($list) > 5000) err('این گروه خیلی بزرگه؛ دقیق‌ترش کن.');
    $days = max(1, min(60, (int)($in['days'] ?? 14)));
    foreach ($list as $u) {
        q('INSERT INTO messages (title, body, link, audience, user_id, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?)',
            [$title, $body, $link ?: null, 'user', $u['id'], now(), date('Y-m-d H:i:s', time() + $days * 86400), $me['name'], now()]);
    }
    audit($me, 'پیام به گروه', $title, count($list) . ' نفر');
    out(['ok' => true, 'sent' => count($list)]);
}

// store reviews (entered or pasted from Bazaar, Myket, Google Play, App Store)
if ($r === 'reviews') {
    if (!$canGrow) err('دسترسی این کار رو نداری.', 403);
    out(['list' => array_map(fn($x) => ['id' => (string)$x['id'], 'store' => $x['store'], 'author' => $x['author'], 'rating' => $x['rating'] !== null ? (int)$x['rating'] : null,
        'body' => $x['body'], 'reply' => $x['reply'], 'at' => ms($x['at']), 'repliedAt' => ms($x['replied_at'])],
        q('SELECT * FROM store_reviews ORDER BY at DESC LIMIT 300')->fetchAll())]);
}
if ($r === 'reviewSave') {
    if (!$canGrow) err('دسترسی این کار رو نداری.', 403);
    $store = (string)($in['store'] ?? '');
    if (!in_array($store, ['bazaar', 'myket', 'play', 'appstore'], true)) err('فروشگاه رو انتخاب کن.');
    $body = mb_substr(trim((string)($in['body'] ?? '')), 0, 3000);
    if ($body === '') err('متن نظر خالیه.');
    $reply = trim((string)($in['reply'] ?? ''));
    $rating = isset($in['rating']) && $in['rating'] !== null ? max(1, min(5, (int)$in['rating'])) : null;
    $at = !empty($in['at']) ? from_ms($in['at']) : now();
    if (!empty($in['id'])) {
        $old = (string)(val('SELECT reply FROM store_reviews WHERE id = ?', [(int)$in['id']]) ?? '');
        $repliedNow = $reply !== '' && $reply !== $old;
        q('UPDATE store_reviews SET store = ?, author = ?, rating = ?, body = ?, reply = ?, at = ?, replied_at = IF(?, ?, replied_at) WHERE id = ?',
            [$store, mb_substr((string)($in['author'] ?? ''), 0, 80), $rating, $body, $reply ?: null, $at, $repliedNow ? 1 : 0, now(), (int)$in['id']]);
    } else {
        q('INSERT INTO store_reviews (store, author, rating, body, reply, at, replied_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
            [$store, mb_substr((string)($in['author'] ?? ''), 0, 80), $rating, $body, $reply ?: null, $at, $reply ? now() : null, now()]);
    }
    out(['ok' => true]);
}
if ($r === 'reviewDel') {
    need($me, 'owner', 'marketing', 'support');
    q('DELETE FROM store_reviews WHERE id = ?', [(int)($in['id'] ?? 0)]);
    out(['ok' => true]);
}

// ───────────────────────────── انتشار ─────────────────────────────

if ($r === 'release') {
    need($me, 'owner');
    $vers = [];
    foreach (q('SELECT platform, app_version, COUNT(DISTINCT user_id) c FROM sessions WHERE last_seen >= ? AND app_version IS NOT NULL GROUP BY platform, app_version', [$day(30)]) as $x) {
        $vers[] = ['platform' => $x['platform'], 'version' => $x['app_version'], 'users' => (int)$x['c']];
    }
    out([
        'min' => ['all' => flag('min_version', '0.20'), 'ios' => flag('min_version_ios', ''), 'android' => flag('min_version_android', ''), 'windows' => flag('min_version_windows', '')],
        'notice' => flag('notice', ''), 'noticeLevel' => flag('notice_level', 'info'),
        'versions' => $vers,
        'features' => array_map(fn($f) => ['key' => $f['k'], 'name' => $f['name'], 'enabled' => (bool)$f['enabled'], 'percent' => (int)($f['percent'] ?? 100)], q('SELECT * FROM features ORDER BY name')->fetchAll()),
        'whatsnew' => array_map(fn($w) => ['id' => (string)$w['id'], 'version' => $w['version'], 'platforms' => array_values(array_filter(explode(',', (string)$w['platforms']))),
            'title' => $w['title'], 'body' => $w['body'], 'active' => (bool)$w['active'], 'at' => ms($w['created_at'])], q('SELECT * FROM whatsnew ORDER BY id DESC LIMIT 60')->fetchAll()),
        'help' => array_map(fn($h) => ['id' => (string)$h['id'], 'q' => $h['q'], 'a' => $h['a'], 'sort' => (int)$h['sort'], 'active' => (bool)$h['active']], q('SELECT * FROM help_items ORDER BY sort, id')->fetchAll()),
    ]);
}
if ($r === 'releaseSave') {
    need($me, 'owner');
    $ch = [];
    foreach (['all' => 'min_version', 'ios' => 'min_version_ios', 'android' => 'min_version_android', 'windows' => 'min_version_windows'] as $k => $flag) {
        if (!array_key_exists($k, (array)($in['min'] ?? []))) continue;
        $v = trim((string)$in['min'][$k]);
        if ($v !== '' && !preg_match('/^[0-9][0-9.]{0,14}$/', $v)) err('نسخه درست نیست (مثل 0.46.0).');
        if ($k === 'all' && $v === '') $v = '0.20';
        set_flag($flag, $v);
        $ch[] = "$flag=$v";
    }
    if (array_key_exists('notice', $in)) {
        set_flag('notice', mb_substr(trim((string)$in['notice']), 0, 400));
        set_flag('notice_level', in_array($in['noticeLevel'] ?? '', ['info', 'warn', 'down'], true) ? (string)$in['noticeLevel'] : 'info');
        $ch[] = 'notice';
    }
    audit($me, 'تنظیم انتشار', 'انتشار', implode('، ', $ch));
    out(['ok' => true]);
}
if ($r === 'featurePercent') {
    need($me, 'owner');
    $k = (string)($in['key'] ?? '');
    $p = max(0, min(100, (int)($in['percent'] ?? 100)));
    if (!row('SELECT 1 FROM features WHERE k = ?', [$k])) err('پیدا نشد.');
    q('UPDATE features SET percent = ?, updated_at = ? WHERE k = ?', [$p, now(), $k]);
    audit($me, 'انتشار تدریجی', $k, "{$p}٪ دستگاه‌ها");
    out(['ok' => true]);
}
if ($r === 'whatsnewSave') {
    need($me, 'owner');
    $v = trim((string)($in['version'] ?? ''));
    if (!preg_match('/^[0-9][0-9.]{0,14}$/', $v)) err('نسخه درست نیست.');
    $title = mb_substr(trim((string)($in['title'] ?? '')), 0, 120);
    $body = mb_substr(trim((string)($in['body'] ?? '')), 0, 4000);
    if ($title === '' || $body === '') err('عنوان و متن رو بنویس.');
    $plats = implode(',', array_values(array_intersect(['ios', 'android', 'windows'], (array)($in['platforms'] ?? ['ios', 'android', 'windows'])))) ?: 'ios,android,windows';
    if (!empty($in['id'])) q('UPDATE whatsnew SET version = ?, platforms = ?, title = ?, body = ?, active = ? WHERE id = ?', [$v, $plats, $title, $body, !empty($in['active']) ? 1 : 0, (int)$in['id']]);
    else q('INSERT INTO whatsnew (version, platforms, title, body, active, created_at) VALUES (?, ?, ?, ?, 1, ?)', [$v, $plats, $title, $body, now()]);
    audit($me, 'چه خبر', $v, $title);
    out(['ok' => true]);
}
if ($r === 'whatsnewDel') {
    need($me, 'owner');
    q('DELETE FROM whatsnew WHERE id = ?', [(int)($in['id'] ?? 0)]);
    out(['ok' => true]);
}
if ($r === 'helpSave') {
    need($me, 'owner', 'support');
    $qq = mb_substr(trim((string)($in['q'] ?? '')), 0, 200);
    $aa = mb_substr(trim((string)($in['a'] ?? '')), 0, 4000);
    if ($qq === '' || $aa === '') err('سؤال و جواب رو بنویس.');
    if (!empty($in['id'])) q('UPDATE help_items SET q = ?, a = ?, sort = ?, active = ?, updated_at = ? WHERE id = ?', [$qq, $aa, (int)($in['sort'] ?? 0), !empty($in['active']) ? 1 : 0, now(), (int)$in['id']]);
    else q('INSERT INTO help_items (q, a, sort, active, updated_at) VALUES (?, ?, ?, 1, ?)', [$qq, $aa, (int)($in['sort'] ?? 0), now()]);
    out(['ok' => true]);
}
if ($r === 'helpDel') {
    need($me, 'owner', 'support');
    q('DELETE FROM help_items WHERE id = ?', [(int)($in['id'] ?? 0)]);
    out(['ok' => true]);
}

// ───────────────────────────── صدا و هوش مصنوعی ─────────────────────────────

if ($r === 'voiceAi') {
    need($me, 'owner');
    $since = $day(max(1, min(90, (int)($_GET['days'] ?? 30))));
    $eng = q("SELECT k, COUNT(*) c FROM app_events WHERE n = 'stt' AND at >= ? GROUP BY k", [$since])->fetchAll(PDO::FETCH_KEY_PAIR);
    $why = q("SELECT v, COUNT(*) c FROM app_events WHERE n = 'stt' AND k IN ('server', 'phone') AND v <> '' AND at >= ? GROUP BY v ORDER BY c DESC", [$since])->fetchAll(PDO::FETCH_KEY_PAIR);
    $usersEng = q("SELECT k, COUNT(DISTINCT COALESCE(user_id, dev)) c FROM app_events WHERE n = 'stt' AND at >= ? GROUP BY k", [$since])->fetchAll(PDO::FETCH_KEY_PAIR);
    $dl = q("SELECT k, COUNT(DISTINCT COALESCE(user_id, dev)) c, COALESCE(SUM(num), 0) mb FROM app_events WHERE n = 'stt_dl' AND at >= ? GROUP BY k", [$since])->fetchAll();
    $speed = [];
    foreach (q("SELECT model, platform, COUNT(*) c, AVG(num) ms, AVG(CAST(v AS UNSIGNED)) audio FROM app_events WHERE n = 'stt_speed' AND at >= ? AND model IS NOT NULL GROUP BY model, platform HAVING c >= 2 ORDER BY ms DESC LIMIT 60", [$since]) as $x) {
        $speed[] = ['model' => $x['model'], 'name' => device_name($x['platform'], $x['model']) ?? $x['model'], 'platform' => $x['platform'], 'n' => (int)$x['c'],
            'ms' => (int)round((float)$x['ms']), 'audioMs' => (int)round((float)$x['audio'])];
    }
    // AI money per feature, this month and last
    $cost = [];
    foreach (['this' => "l.at >= DATE_FORMAT(NOW(), '%Y-%m-01')", 'last' => "l.at >= DATE_FORMAT(NOW() - INTERVAL 1 MONTH, '%Y-%m-01') AND l.at < DATE_FORMAT(NOW(), '%Y-%m-01')"] as $p => $w) {
        foreach (q("SELECT l.feature, SUM(l.n) n, COUNT(DISTINCT l.user_id) u, SUM(l.tokens_in * IFNULL(m.in_price, 0) + l.tokens_out * IFNULL(m.out_price, 0)) / 1000000 c
                    FROM ai_log l LEFT JOIN ai_models m ON m.id = l.model WHERE $w GROUP BY l.feature") as $x) {
            $cost[$x['feature']][$p] = ['n' => (int)$x['n'], 'users' => (int)$x['u'], 'cost' => (int)round((float)$x['c'])];
        }
    }
    $caps = json_decode(flag('ai_caps', '{}'), true) ?: [];
    // today's heaviest users per feature (unusual use)
    $heavy = [];
    foreach (q('SELECT l.user_id, l.feature, SUM(l.n) n, u.phone FROM ai_log l JOIN users u ON u.id = l.user_id WHERE l.at >= CURDATE() GROUP BY l.user_id, l.feature HAVING n >= 20 ORDER BY n DESC LIMIT 30') as $x) {
        $heavy[] = ['userId' => (string)$x['user_id'], 'phone' => $x['phone'], 'feature' => $x['feature'], 'n' => (int)$x['n'], 'cap' => (int)($caps[$x['feature']] ?? 0)];
    }
    $have = is_file(__DIR__ . '/../api/stt/shenava-koochik-int8.onnx');
    // what the assistant didn't get (phones that agreed to share): most common first
    $misses = [];
    try {
        foreach (q("SELECT heard, fixed, kind, COUNT(*) c, COUNT(DISTINCT user_id) u, MAX(at) last, MAX(labels) labels FROM asst_misses
                    WHERE done = 0 AND at >= ? GROUP BY heard, fixed, kind ORDER BY c DESC, last DESC LIMIT 80", [$since]) as $x) {
            $misses[] = ['heard' => $x['heard'], 'fixed' => $x['fixed'], 'kind' => $x['kind'], 'n' => (int)$x['c'], 'users' => (int)$x['u'],
                'last' => strtotime((string)$x['last']) * 1000, 'labels' => json_decode((string)($x['labels'] ?? '[]'), true) ?: []];
        }
    } catch (Throwable $e) {
        $misses = [];
    }
    // C43: how fast the smart seller answers (server / phone), and why it stayed out
    $seller = ['rows' => [], 'avg' => []];
    try {
        foreach (q('SELECT src, COUNT(*) c, AVG(wait_ms) w, AVG(ai_ms) a, AVG(total_ms) t, MAX(total_ms) mx FROM seller_log WHERE sent = 1 AND at >= ? GROUP BY src', [$since]) as $x) {
            $seller['avg'][] = ['src' => $x['src'], 'n' => (int)$x['c'], 'wait' => (int)$x['w'], 'ai' => (int)$x['a'], 'total' => (int)$x['t'], 'max' => (int)$x['mx']];
        }
        foreach (q('SELECT l.*, u.phone FROM seller_log l JOIN users u ON u.id = l.user_id WHERE l.at >= ? ORDER BY l.id DESC LIMIT 40', [$since]) as $x) {
            $seller['rows'][] = ['phone' => $x['phone'], 'src' => $x['src'], 'wait' => (int)$x['wait_ms'], 'ai' => (int)$x['ai_ms'], 'total' => (int)$x['total_ms'], 'sent' => (int)$x['sent'] === 1, 'why' => (string)$x['why'], 'at' => strtotime((string)$x['at']) * 1000];
        }
    } catch (Throwable $e) {
    }
    out([
        'seller' => $seller,
        'misses' => $misses,
        'engines' => array_map('intval', $eng), 'engineUsers' => array_map('intval', $usersEng), 'why' => array_map('intval', $why),
        'downloads' => array_map(fn($x) => ['state' => $x['k'], 'users' => (int)$x['c'], 'mb' => (int)$x['mb']], $dl),
        'speed' => $speed, 'cost' => $cost, 'caps' => $caps, 'heavy' => $heavy,
        'fixes' => json_decode(flag('stt_fixes', '[]'), true) ?: [],
        'voice' => ['version' => asst_voice_config()['v'] ?? 0, 'missing' => asst_voice_missing(), 'fixes' => json_decode(flag('voice_fixes', '[]'), true) ?: []],
        'tiny' => tiny_asr_config(),
        'model' => ['version' => (int)flag('shenava_ver', '1'), 'onServer' => $have, 'mb' => $have ? round(filesize(__DIR__ . '/../api/stt/shenava-koochik-int8.onnx') / 1048576) : 0,
            'at' => $have ? filemtime(__DIR__ . '/../api/stt/shenava-koochik-int8.onnx') * 1000 : null],
    ]);
}
if ($r === 'asstMissDone') {
    need($me, 'owner');
    q('UPDATE asst_misses SET done = 1 WHERE heard = ? AND (fixed <=> ?)', [mb_substr((string)($in['heard'] ?? ''), 0, 200), isset($in['fixed']) && $in['fixed'] !== '' ? mb_substr((string)$in['fixed'], 0, 200) : null]);
    out(['ok' => true]);
}
// X6: a miss becomes a fix every phone applies at once («heard» → «fixed»), until the next model learns it
if ($r === 'sttFix') {
    need($me, 'owner');
    $fixes = json_decode(flag('stt_fixes', '[]'), true) ?: [];
    $h = trim(mb_substr((string)($in['heard'] ?? ''), 0, 60));
    $f = trim(mb_substr((string)($in['fixed'] ?? ''), 0, 60));
    $fixes = array_values(array_filter($fixes, fn($x) => ($x['h'] ?? '') !== $h));
    if (!empty($in['remove'])) {
        set_flag('stt_fixes', json_encode($fixes, JSON_UNESCAPED_UNICODE));
        out(['ok' => true, 'fixes' => $fixes]);
    }
    if ($h === '' || $f === '' || $h === $f) err('کلمه‌ی اشتباه و درستش رو بنویس.');
    $fixes[] = ['h' => $h, 'f' => $f];
    set_flag('stt_fixes', json_encode(array_slice($fixes, -300), JSON_UNESCAPED_UNICODE));
    audit($me, 'اصلاح کلمه‌ی تشخیص صدا', 'شنوا', "$h → $f");
    out(['ok' => true, 'fixes' => $fixes]);
}
// v74: a word the assistant's voice reads wrong → how it's to be said (written as it sounds)
if ($r === 'voiceFix') {
    need($me, 'owner');
    $fixes = json_decode(flag('voice_fixes', '[]'), true) ?: [];
    $h = trim(mb_substr((string)($in['word'] ?? ''), 0, 60));
    $f = trim(mb_substr((string)($in['said'] ?? ''), 0, 80));
    $fixes = array_values(array_filter($fixes, fn($x) => ($x['h'] ?? '') !== $h));
    if (empty($in['remove'])) {
        if ($h === '' || $f === '' || $h === $f) err('کلمه و شکل خونده شدنش رو بنویس.');
        $fixes[] = ['h' => $h, 'f' => $f];
        audit($me, 'تلفظ صدای دستیار', 'صدا', "$h → $f");
    }
    set_flag('voice_fixes', json_encode(array_slice($fixes, -300), JSON_UNESCAPED_UNICODE));
    out(['ok' => true, 'fixes' => $fixes]);
}
if ($r === 'voicePublish') {
    need($me, 'owner');
    if ($m = asst_voice_missing()) err('این فایل‌ها هنوز توی پوشه‌ی api/stt نیست: ' . implode('، ', $m));
    $v = (int)flag('voice_ver', '1') + 1;
    set_flag('voice_ver', (string)$v);
    audit($me, 'انتشار نسخه‌ی جدید صدای دستیار', 'صدا', "نسخه‌ی $v");
    out(['ok' => true, 'version' => $v]);
}
if ($r === 'aiCaps') {
    need($me, 'owner');
    $caps = [];
    foreach ((array)($in['caps'] ?? []) as $k => $v) {
        if (preg_match('/^[a-zA-Z]{2,20}$/', (string)$k) && (int)$v > 0) $caps[$k] = min(100000, (int)$v);
    }
    set_flag('ai_caps', json_encode($caps));
    audit($me, 'سقف روزانه‌ی قابلیت‌های هوش مصنوعی', 'هوش مصنوعی', json_encode($caps));
    out(['ok' => true]);
}
// TinyASR on or off for every phone (off: back to Shenava at the next start)
if ($r === 'tinyAsr') {
    need($me, 'owner');
    $c = tiny_asr_config();
    if (!$c) err('اول tiny-fa.tzf و tiny-vad.onnx رو در پوشه‌ی api/stt بذار.');
    if (!empty($in['publish'])) set_flag('tiny_ver', (string)($c['v'] + 1));
    else set_flag('tiny_asr', !empty($in['on']) ? '1' : '0');
    audit($me, !empty($in['publish']) ? 'انتشار نسخه‌ی جدید مدل صدا' : 'مدل صدای کوچک', 'TinyASR', !empty($in['publish']) ? 'نسخه‌ی ' . ($c['v'] + 1) : (!empty($in['on']) ? 'روشن' : 'خاموش'));
    out(['ok' => true]);
}
// the new model files were put in api/stt/ (cPanel): every phone fetches them again on Wi-Fi
if ($r === 'sttPublish') {
    need($me, 'owner');
    if (!is_file(__DIR__ . '/../api/stt/shenava-koochik-int8.onnx')) err('اول فایل‌های مدل رو در پوشه‌ی api/stt بذار.');
    $v = (int)flag('shenava_ver', '1') + 1;
    set_flag('shenava_ver', (string)$v);
    audit($me, 'انتشار نسخه‌ی جدید مدل صدا', 'شنوا', "نسخه‌ی $v");
    out(['ok' => true, 'version' => $v]);
}

// ───────────────────────────── مالی پیشرفته ─────────────────────────────

if ($r === 'money2') {
    if (!$canMoney) err('دسترسی این کار رو نداری.', 403);
    $rc = array_map(fn($c) => ['id' => (string)$c['id'], 'title' => $c['title'], 'category' => $c['category'], 'amount' => (float)$c['amount'], 'currency' => $c['currency'],
        'every' => $c['every'], 'next' => $c['next_at'], 'active' => (bool)$c['active'], 'note' => $c['note'], 'toman' => (int)round((float)$c['amount'] * fx_rate((string)$c['currency']))],
        q('SELECT * FROM recurring_costs ORDER BY active DESC, next_at')->fetchAll());
    out(['recurring' => $rc, 'rates' => json_decode(flag('fx_rates', '{}'), true) ?: (object)[], 'ratesAt' => ms(flag('fx_rates_at', '') ?: null),
        'shares' => json_decode(flag('share_parts', '[]'), true) ?: [], 'smsPrice' => (int)flag('sms_price', '0')]);
}
if ($r === 'recurringSave') {
    need($me, 'owner', 'finance');
    $title = mb_substr(trim((string)($in['title'] ?? '')), 0, 120);
    $cat = mb_substr(trim((string)($in['category'] ?? '')), 0, 60);
    $amt = (float)($in['amount'] ?? 0);
    $cur = strtoupper((string)($in['currency'] ?? 'IRT'));
    $every = ($in['every'] ?? 'month') === 'year' ? 'year' : 'month';
    $next = (string)($in['next'] ?? '');
    if ($title === '' || $cat === '' || $amt <= 0) err('عنوان، دسته و مبلغ رو کامل کن.');
    if (!in_array($cur, ['IRT', 'USD', 'EUR'], true)) err('واحد پول درست نیست.');
    if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $next)) err('تاریخ بعدی درست نیست.');
    if (!empty($in['id'])) q('UPDATE recurring_costs SET title = ?, category = ?, amount = ?, currency = ?, every = ?, next_at = ?, active = ?, note = ? WHERE id = ?',
        [$title, $cat, $amt, $cur, $every, $next, !empty($in['active']) ? 1 : 0, mb_substr((string)($in['note'] ?? ''), 0, 300), (int)$in['id']]);
    else q('INSERT INTO recurring_costs (title, category, amount, currency, every, next_at, active, note, created_at) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)',
        [$title, $cat, $amt, $cur, $every, $next, mb_substr((string)($in['note'] ?? ''), 0, 300), now()]);
    audit($me, 'هزینه‌ی تکرارشونده', $title, "$amt $cur / $every");
    out(['ok' => true]);
}
if ($r === 'recurringDel') {
    need($me, 'owner', 'finance');
    q('DELETE FROM recurring_costs WHERE id = ?', [(int)($in['id'] ?? 0)]);
    out(['ok' => true]);
}
if ($r === 'moneySettings') {
    need($me, 'owner', 'finance');
    if (isset($in['rates'])) {
        $rates = [];
        foreach (['USD', 'EUR'] as $c) if (isset($in['rates'][$c]) && (float)$in['rates'][$c] > 0) $rates[$c] = (float)$in['rates'][$c];
        set_flag('fx_rates', json_encode($rates));
        set_flag('fx_rates_at', now());
    }
    if (isset($in['shares'])) {
        $parts = [];
        $sum = 0;
        foreach ((array)$in['shares'] as $p) {
            $n = mb_substr(trim((string)($p['name'] ?? '')), 0, 60);
            $pc = round((float)($p['percent'] ?? 0), 2);
            if ($n === '' || $pc <= 0) continue;
            $parts[] = ['name' => $n, 'percent' => $pc];
            $sum += $pc;
        }
        if ($sum > 100.001) err('جمع سهم‌ها از ۱۰۰٪ بیشتره.');
        set_flag('share_parts', json_encode($parts, JSON_UNESCAPED_UNICODE));
    }
    if (isset($in['smsPrice'])) set_flag('sms_price', (string)max(0, (int)$in['smsPrice']));
    audit($me, 'تنظیمات مالی پیشرفته', 'مالی');
    out(['ok' => true]);
}

// profit per customer: what they paid − refunds − gateway fee − their AI − their SMS
if ($r === 'customerProfit') {
    if (!$canMoney) err('دسترسی این کار رو نداری.', 403);
    $from = from_ms($_GET['from'] ?? (time() - 90 * 86400) * 1000);
    $to = from_ms($_GET['to'] ?? time() * 1000);
    $fee = (float)flag('fee_gateway', '0.01');
    $sms = (int)flag('sms_price', '0');
    $paid = q("SELECT user_id, SUM(amount) a, COUNT(*) n FROM checkouts WHERE status = 'paid' AND paid_at BETWEEN ? AND ? GROUP BY user_id", [$from, $to])->fetchAll(PDO::FETCH_UNIQUE);
    $ref = q('SELECT c.user_id, SUM(r.amount) a FROM refunds r JOIN checkouts c ON c.token = r.checkout_token WHERE r.at BETWEEN ? AND ? GROUP BY c.user_id', [$from, $to])->fetchAll(PDO::FETCH_KEY_PAIR);
    $ai = q('SELECT l.user_id, SUM(l.tokens_in * IFNULL(m.in_price, 0) + l.tokens_out * IFNULL(m.out_price, 0)) / 1000000 c FROM ai_log l LEFT JOIN ai_models m ON m.id = l.model WHERE l.at BETWEEN ? AND ? GROUP BY l.user_id', [$from, $to])->fetchAll(PDO::FETCH_KEY_PAIR);
    $smsN = q('SELECT u.id, COUNT(*) c FROM sms_log s JOIN users u ON u.phone = s.phone WHERE s.at BETWEEN ? AND ? GROUP BY u.id', [$from, $to])->fetchAll(PDO::FETCH_KEY_PAIR);
    $ids = array_unique(array_merge(array_keys($paid), array_keys($ai), array_keys($smsN)));
    $phones = $ids ? q('SELECT id, phone, plan_id FROM users WHERE id IN (' . implode(',', array_map('intval', $ids)) . ')')->fetchAll(PDO::FETCH_UNIQUE) : [];
    $list = [];
    $byPlan = [];
    foreach ($ids as $id) {
        $rev = (int)($paid[$id]['a'] ?? 0);
        $r2 = (int)($ref[$id] ?? 0);
        $aiC = (int)round((float)($ai[$id] ?? 0));
        $smsC = (int)($smsN[$id] ?? 0) * $sms;
        $net = $rev - $r2 - (int)round(($rev - $r2) * $fee) - $aiC - $smsC;
        $plan = (string)($phones[$id]['plan_id'] ?? '');
        $list[] = ['id' => (string)$id, 'phone' => $phones[$id]['phone'] ?? '', 'plan' => $plan, 'revenue' => $rev, 'refunds' => $r2, 'ai' => $aiC, 'sms' => $smsC, 'net' => $net];
        $byPlan[$plan]['revenue'] = ($byPlan[$plan]['revenue'] ?? 0) + $rev - $r2;
        $byPlan[$plan]['cost'] = ($byPlan[$plan]['cost'] ?? 0) + $aiC + $smsC;
        $byPlan[$plan]['users'] = ($byPlan[$plan]['users'] ?? 0) + 1;
    }
    usort($list, fn($a, $b) => $a['net'] <=> $b['net']);
    $plans = [];
    foreach ($byPlan as $p => $x) $plans[] = ['plan' => $p, 'revenue' => $x['revenue'], 'cost' => $x['cost'], 'users' => $x['users'], 'net' => $x['revenue'] - $x['cost']];
    out(['list' => $list, 'plans' => $plans, 'smsPrice' => $sms]);
}

// partner shares for one month: profit = paid − refunds − fees − expenses
if ($r === 'shares') {
    if (!$canMoney) err('دسترسی این کار رو نداری.', 403);
    $ym = preg_match('/^\d{4}-\d{2}$/', (string)($_GET['month'] ?? '')) ? (string)$_GET['month'] : date('Y-m');
    $from = "$ym-01 00:00:00";
    $to = date('Y-m-01 00:00:00', strtotime("$from +1 month"));
    $rev = (int)val("SELECT COALESCE(SUM(amount), 0) FROM checkouts WHERE status = 'paid' AND paid_at >= ? AND paid_at < ?", [$from, $to]);
    $refd = (int)val('SELECT COALESCE(SUM(amount), 0) FROM refunds WHERE at >= ? AND at < ?', [$from, $to]);
    $fees = (int)round(($rev - $refd) * (float)flag('fee_gateway', '0.01'));
    $exp = (int)val('SELECT COALESCE(SUM(amount), 0) FROM expenses WHERE at >= ? AND at < ?', [$from, $to]);
    $vat = (int)round(($rev - $refd) * (float)flag('vat_rate', '0.10') / (1 + (float)flag('vat_rate', '0.10')));
    $profit = $rev - $refd - $fees - $exp - $vat;
    $parts = json_decode(flag('share_parts', '[]'), true) ?: [];
    $out = [];
    foreach ($parts as $p) $out[] = ['name' => $p['name'], 'percent' => (float)$p['percent'], 'amount' => $profit > 0 ? (int)round($profit * (float)$p['percent'] / 100) : 0];
    out(['month' => $ym, 'revenue' => $rev, 'refunds' => $refd, 'fees' => $fees, 'expenses' => $exp, 'vat' => $vat, 'profit' => $profit, 'parts' => $out]);
}

// ZarinPal settlement file (parsed in the panel): which payments match, which don't
if ($r === 'reconcile') {
    if (!$canMoney) err('دسترسی این کار رو نداری.', 403);
    $rows = array_slice((array)($in['rows'] ?? []), 0, 5000);
    $refs = [];
    foreach ($rows as $x) {
        $ref = preg_replace('/\D/', '', (string)($x['ref'] ?? ''));
        if ($ref !== '') $refs[$ref] = (int)($x['amount'] ?? 0);
    }
    $from = from_ms($in['from'] ?? (time() - 31 * 86400) * 1000);
    $to = from_ms($in['to'] ?? time() * 1000);
    $ours = q("SELECT token, user_id, amount, ref_id, paid_at FROM checkouts WHERE status = 'paid' AND IFNULL(method, 'gateway') = 'gateway' AND paid_at BETWEEN ? AND ?", [$from, $to])->fetchAll();
    $matched = [];
    $wrongAmount = [];
    $missingInFile = [];
    $seen = [];
    $unit = (string)($in['unit'] ?? 'rial');
    foreach ($ours as $c) {
        $ref = preg_replace('/\D/', '', (string)$c['ref_id']);
        if ($ref !== '' && isset($refs[$ref])) {
            $seen[$ref] = true;
            $fileToman = $unit === 'rial' ? intdiv($refs[$ref], 10) : $refs[$ref];
            if ($refs[$ref] > 0 && abs($fileToman - (int)$c['amount']) > 1) $wrongAmount[] = ['ref' => $ref, 'ours' => (int)$c['amount'], 'file' => $fileToman, 'userId' => (string)$c['user_id']];
            else $matched[] = $ref;
        } else {
            $missingInFile[] = ['ref' => $c['ref_id'], 'amount' => (int)$c['amount'], 'at' => ms($c['paid_at']), 'userId' => (string)$c['user_id']];
        }
    }
    $onlyInFile = [];
    foreach ($refs as $ref => $amt) if (!isset($seen[$ref])) $onlyInFile[] = ['ref' => (string)$ref, 'amount' => $unit === 'rial' ? intdiv($amt, 10) : $amt];
    audit($me, 'تطبیق تسویه‌ی زرین‌پال', 'مالی', count($matched) . ' جور، ' . count($wrongAmount) . ' مبلغ متفاوت، ' . count($missingInFile) . ' نبود');
    out(['matched' => count($matched), 'wrongAmount' => $wrongAmount, 'missingInFile' => $missingInFile, 'onlyInFile' => array_slice($onlyInFile, 0, 500)]);
}

// tax invoices (سامانه‌ی مؤدیان): one per paid purchase, ready to send
if ($r === 'taxInvoices') {
    if (!$canMoney) err('دسترسی این کار رو نداری.', 403);
    $vat = (float)flag('vat_rate', '0.10');
    // every paid purchase gets its invoice line once
    foreach (q("SELECT c.token, c.user_id, c.amount FROM checkouts c LEFT JOIN tax_invoices t ON t.checkout_token = c.token
                WHERE c.status = 'paid' AND t.id IS NULL AND c.paid_at >= ? LIMIT 2000", [$day(400)])->fetchAll() as $c) {
        q('INSERT IGNORE INTO tax_invoices (checkout_token, user_id, amount, vat, status, created_at) VALUES (?, ?, ?, ?, ?, ?)',
            [$c['token'], $c['user_id'], (int)$c['amount'], (int)round((int)$c['amount'] * $vat / (1 + $vat)), 'ready', now()]);
    }
    $list = q('SELECT t.*, c.paid_at, c.item, c.ref_id, u.phone FROM tax_invoices t JOIN checkouts c ON c.token = t.checkout_token LEFT JOIN users u ON u.id = t.user_id ORDER BY c.paid_at DESC LIMIT 1000')->fetchAll();
    out(['list' => array_map(fn($t) => ['id' => (string)$t['id'], 'at' => ms($t['paid_at']), 'phone' => $t['phone'], 'item' => $t['item'], 'amount' => (int)$t['amount'], 'vat' => (int)$t['vat'],
        'status' => $t['status'], 'taxId' => $t['tax_id'], 'buyerName' => $t['buyer_name'], 'buyerCode' => $t['buyer_code'], 'ref' => $t['ref_id'], 'sentAt' => ms($t['sent_at'])], $list),
        'seller' => ['name' => (string)cfg('tax_seller_name', ''), 'code' => (string)cfg('tax_seller_code', ''), 'memory' => (string)cfg('tax_memory_id', '') !== '']]);
}
if ($r === 'taxMark') {
    need($me, 'owner', 'finance');
    $ids = in_ids($in);
    if (!$ids) err('چیزی انتخاب نشده.');
    $st = in_array($in['status'] ?? '', ['ready', 'sent', 'accepted', 'rejected', 'skip'], true) ? (string)$in['status'] : 'sent';
    foreach ($ids as $id) {
        q('UPDATE tax_invoices SET status = ?, tax_id = COALESCE(?, tax_id), sent_at = IF(? IN (\'sent\', \'accepted\'), IFNULL(sent_at, ?), sent_at), buyer_name = COALESCE(?, buyer_name), buyer_code = COALESCE(?, buyer_code) WHERE id = ?',
            [$st, ($in['taxId'] ?? '') !== '' ? mb_substr((string)$in['taxId'], 0, 40) : null, $st, now(),
                ($in['buyerName'] ?? '') !== '' ? mb_substr((string)$in['buyerName'], 0, 120) : null, ($in['buyerCode'] ?? '') !== '' ? preg_replace('/\D/', '', (string)$in['buyerCode']) : null, $id]);
    }
    audit($me, 'صورت‌حساب مؤدیان', $st, count($ids) . ' مورد');
    out(['ok' => true]);
}

// ───────────────────────────── اتصال‌ها و سایت‌ها ─────────────────────────────

if ($r === 'connections') {
    need($me, 'owner', 'support');
    $acc = q("SELECT a.*, u.phone FROM social_accounts a LEFT JOIN users u ON u.id = a.user_id ORDER BY a.connected_at DESC LIMIT 1000")->fetchAll();
    $metaReady = (string)cfg('meta_app_secret', '') !== '';
    out([
        'provider' => (string)cfg('ig_provider', 'zernio'), 'metaReady' => $metaReady,
        'list' => array_map(fn($a) => ['id' => (string)$a['id'], 'userId' => (string)$a['user_id'], 'phone' => $a['phone'], 'platform' => $a['platform'],
            'username' => $a['username'], 'status' => $a['status'], 'provider' => $a['provider'] ?? 'zernio', 'connectedAt' => ms($a['connected_at']),
            'tokenOk' => ($a['provider'] ?? 'zernio') === 'meta' ? !empty($a['meta_token']) : true,
            'error' => $a['last_error'] ?? null, 'errorAt' => ms($a['last_error_at'] ?? null), 'askedAt' => ms($a['reconnect_at'] ?? null)], $acc),
    ]);
}
// ask the shop (in-app message) to connect again — e.g. to move from Zernio to Inzo's own Meta app
if ($r === 'reconnectAsk') {
    need($me, 'owner', 'support');
    $ids = in_ids($in);
    $n = 0;
    foreach ($ids as $id) {
        $a = row('SELECT * FROM social_accounts WHERE id = ?', [$id]);
        if (!$a) continue;
        $name = $a['platform'] === 'whatsapp' ? 'واتس‌اپ' : 'اینستاگرام';
        q('INSERT INTO messages (title, body, link, audience, user_id, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, NULL, ?, ?, ?, ?, 1, ?, ?)', [
            "اتصال دوباره‌ی $name",
            "برای اینکه پیام‌های $name" . ($a['username'] ? " (@{$a['username']})" : '') . " بدون وقفه برسه، یه بار از «تنظیمات › اتصال‌ها» دوباره وصلش کن. چند ثانیه بیشتر طول نمی‌کشه.",
            'user', $a['user_id'], now(), date('Y-m-d H:i:s', time() + 14 * 86400), $me['name'], now(),
        ]);
        q('UPDATE social_accounts SET reconnect_at = ? WHERE id = ?', [now(), $id]);
        $n++;
    }
    audit($me, 'درخواست اتصال دوباره', 'اتصال‌ها', "$n حساب");
    out(['ok' => true, 'n' => $n]);
}

if ($r === 'sites') {
    need($me, 'owner', 'support');
    $orders = q('SELECT owner_id, COUNT(*) c, MAX(created_at) last FROM shop_orders GROUP BY owner_id')->fetchAll(PDO::FETCH_UNIQUE);
    $reports = q("SELECT owner_id, COUNT(*) c FROM shop_reports WHERE kind <> 'track' AND done = 0 GROUP BY owner_id")->fetchAll(PDO::FETCH_KEY_PAIR);
    // the website's time, and what was paid for it (refunds taken off; a pack counts with its website part)
    $ids = array_keys(array_filter(INZO_ITEMS, fn($x) => !empty($x['site_months'])));
    $money = $buys = [];
    $month = 0;
    foreach (q("SELECT c.user_id, c.item, c.amount, c.paid_at, COALESCE((SELECT SUM(r.amount) FROM refunds r WHERE r.checkout_token = c.token), 0) back
        FROM checkouts c WHERE c.status = 'paid' AND c.item IN ('" . implode("','", $ids) . "')") as $c) {
        $v = site_share((string)$c['item'], max(0, (int)$c['amount'] - (int)$c['back']));
        $money[$c['user_id']] = ($money[$c['user_id']] ?? 0) + $v;
        if ($v > 0) $buys[$c['user_id']] = ($buys[$c['user_id']] ?? 0) + 1;
        if (strtotime((string)$c['paid_at']) > time() - 30 * 86400) $month += $v;
    }
    $list = [];
    // the sites, and whoever paid for one (or was given one) and hasn't built it yet
    foreach (q('SELECT u.id, u.phone, u.plan_id, u.sub_ends, u.site_ends, s.owner_id, s.sub, s.published, s.updated_at, s.domain, s.taken_down, s.takedown_reason, s.domain_added, s.data
        FROM users u LEFT JOIN shops s ON s.owner_id = u.id WHERE u.deleted_at IS NULL AND (s.owner_id IS NOT NULL OR (u.site_ends > ? AND u.plan_id IS NOT NULL)) ORDER BY s.updated_at DESC', [now()]) as $s) {
        $d = json_decode((string)$s['data'], true) ?: [];
        $st = site_state($s);
        $id = $s['id'];
        // the trial's leftover days aren't a site: shown only once it's built or paid for
        if (!$s['owner_id'] && empty($money[$id]) && !val('SELECT id FROM site_days WHERE user_id = ? LIMIT 1', [$id])) continue;
        $list[] = ['userId' => (string)$id, 'phone' => $s['phone'], 'sub' => $s['sub'], 'url' => $s['sub'] ? shop_url((string)$s['sub']) : null, 'name' => (string)($d['name'] ?? $d['title'] ?? ''),
            'published' => (bool)$s['published'], 'takenDown' => (bool)$s['taken_down'], 'reason' => $s['takedown_reason'], 'domain' => $s['domain'], 'domainAdded' => (bool)$s['domain_added'],
            'orders' => (int)($orders[$id]['c'] ?? 0), 'lastOrder' => ms($orders[$id]['last'] ?? null), 'updatedAt' => ms($s['updated_at']),
            'products' => is_array($d['products'] ?? null) ? count($d['products']) : 0, 'reports' => (int)($reports[$id] ?? 0),
            'plan' => $st['state'], 'until' => $st['until'] ? $st['until'] * 1000 : null, 'erase' => $st['erase'] ? $st['erase'] * 1000 : null,
            'built' => $st['built'], 'paid' => $money[$id] ?? 0, 'buys' => $buys[$id] ?? 0];
    }
    out(['list' => $list, 'income' => array_sum($money), 'income30' => $month, 'host' => (string)cfg('shop_host', 'inzoshop.ir')]);
}

// 26-12: days of the website given or taken back by hand
if ($r === 'siteDays') {
    need($me, 'owner', 'finance', 'support');
    $uid = (int)($in['userId'] ?? 0);
    $days = (int)($in['days'] ?? 0);
    $reason = mb_substr(trim((string)($in['reason'] ?? '')), 0, 200);
    if ($days === 0 || abs($days) > 365) err('تعداد روز باید بین ۱ تا ۳۶۵ باشه.');
    if ($reason === '') err('دلیل رو بنویس.');
    $u = user_by_id($uid);
    if (!$u) err('کاربر پیدا نشد.');
    // the free trial's own days are the subscription's; the website can't end before them
    $floor = $u['plan_id'] === 'trial' ? max(time(), (int)strtotime((string)$u['sub_ends'])) : time();
    $from = max($floor, !empty($u['site_ends']) ? (int)strtotime((string)$u['site_ends']) : 0);
    $to = date('Y-m-d H:i:s', max(time(), $from + $days * 86400));
    q('UPDATE users SET site_ends = ? WHERE id = ?', [$to, $uid]);
    if ($days > 0) q('UPDATE shops SET closed_at = NULL WHERE owner_id = ?', [$uid]);
    q('INSERT INTO site_days (user_id, days, reason, by_admin, until, at) VALUES (?, ?, ?, ?, ?, ?)', [$uid, $days, $reason, $me['name'], $to, now()]);
    audit($me, $days > 0 ? 'هدیه‌ی روز سایت' : 'کم کردن روز سایت', phone_label((string)$u['phone']), $days . ' روز — ' . $reason, $uid);
    if ($days > 0) {
        q('INSERT INTO messages (title, body, link, audience, user_id, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, NULL, ?, ?, ?, ?, 1, ?, ?)',
            ['🎁 ' . fa_digits((string)$days) . ' روز به زمان سایتت اضافه شد', 'از طرف اینزو. زمان تازه رو توی «اشتراک‌های من» ببین.', 'user', $uid, now(), date('Y-m-d H:i:s', time() + 14 * 86400), $me['name'], now()]);
    }
    out(['ok' => true, 'until' => ms($to)]);
}

// what one shop bought or was given for its website
if ($r === 'siteHistory') {
    need($me, 'owner', 'finance', 'support');
    $uid = (int)($in['userId'] ?? $_GET['userId'] ?? 0);
    $ids = array_keys(array_filter(INZO_ITEMS, fn($x) => !empty($x['site_months'])));
    $list = [];
    foreach (q("SELECT c.item, c.amount, c.paid_at, c.ref_id, (SELECT SUM(r.amount) FROM refunds r WHERE r.checkout_token = c.token) back FROM checkouts c
        WHERE c.user_id = ? AND c.status = 'paid' AND c.item IN ('" . implode("','", $ids) . "')", [$uid]) as $c) {
        $list[] = ['kind' => $c['back'] ? 'refund' : 'buy', 'title' => INZO_ITEMS[$c['item']]['title'], 'amount' => (int)$c['amount'], 'site' => site_share((string)$c['item'], (int)$c['amount']), 'ref' => $c['ref_id'], 'at' => ms($c['paid_at'])];
    }
    foreach (q('SELECT * FROM site_days WHERE user_id = ?', [$uid]) as $g) $list[] = ['kind' => 'days', 'days' => (int)$g['days'], 'title' => $g['reason'], 'by' => $g['by_admin'], 'until' => ms($g['until']), 'at' => ms($g['at'])];
    usort($list, fn($a, $b) => $b['at'] <=> $a['at']);
    out(['list' => $list]);
}
if ($r === 'siteTakedown') {
    need($me, 'owner', 'support');
    $uid = (int)($in['userId'] ?? 0);
    $down = !empty($in['down']);
    $reason = mb_substr(trim((string)($in['reason'] ?? '')), 0, 200);
    if ($down && $reason === '') err('دلیلش رو بنویس.');
    q('UPDATE shops SET taken_down = ?, takedown_reason = ? WHERE owner_id = ?', [$down ? 1 : 0, $down ? $reason : null, $uid]);
    if ($down) {
        q('INSERT INTO messages (title, body, link, audience, user_id, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, NULL, ?, ?, ?, ?, 1, ?, ?)',
            ['سایت فروشگاهت غیرفعال شد', "سایتت به‌خاطر «{$reason}» موقتاً غیرفعال شده. برای فعال شدن دوباره با پشتیبانی اینزو در تماس باش.", 'user', $uid, now(), date('Y-m-d H:i:s', time() + 30 * 86400), $me['name'], now()]);
    }
    audit($me, $down ? 'پایین آوردن سایت فروشگاه' : 'برگردوندن سایت فروشگاه', (string)$uid, $reason, $uid);
    out(['ok' => true]);
}
// «گزارش تخلف» from shops' websites
if ($r === 'siteReports') {
    need($me, 'owner', 'support');
    $list = [];
    foreach (q("SELECT r.id, r.owner_id, r.kind, r.text, r.contact, r.done, r.at, s.sub FROM shop_reports r LEFT JOIN shops s ON s.owner_id = r.owner_id
                WHERE r.kind <> 'track' ORDER BY r.done, r.id DESC LIMIT 200") as $x) {
        $list[] = ['id' => (int)$x['id'], 'userId' => (string)$x['owner_id'], 'sub' => $x['sub'], 'url' => $x['sub'] ? shop_url((string)$x['sub']) : null,
            'kind' => $x['kind'], 'text' => $x['text'], 'contact' => $x['contact'], 'done' => (bool)$x['done'], 'at' => ms($x['at'])];
    }
    out(['list' => $list]);
}
if ($r === 'siteReportDone') {
    need($me, 'owner', 'support');
    q('UPDATE shop_reports SET done = 1 WHERE id = ?', [(int)($in['id'] ?? 0)]);
    audit($me, 'بررسی گزارش تخلف سایت', (string)($in['id'] ?? ''), '', null);
    out(['ok' => true]);
}
if ($r === 'domainAdded') {
    need($me, 'owner', 'support');
    q('UPDATE shops SET domain_added = ? WHERE owner_id = ?', [!empty($in['added']) ? 1 : 0, (int)($in['userId'] ?? 0)]);
    out(['ok' => true]);
}

// ───────────────────────────── پایداری ─────────────────────────────

if ($r === 'stability') {
    need($me, 'owner');
    $up = [];
    foreach (uptime_targets() as $name => $url) {
        $last = row('SELECT ok, ms, note, at FROM uptime_log WHERE target = ? ORDER BY id DESC LIMIT 1', [$name]);
        $d = row('SELECT COUNT(*) n, SUM(ok) good, AVG(ms) ms FROM uptime_log WHERE target = ? AND at >= ?', [$name, $day(1)]);
        $w = row('SELECT COUNT(*) n, SUM(ok) good FROM uptime_log WHERE target = ? AND at >= ?', [$name, $day(7)]);
        $up[] = ['name' => $name, 'url' => $url, 'ok' => $last ? (bool)$last['ok'] : null, 'ms' => $last ? (int)$last['ms'] : null, 'note' => $last['note'] ?? null, 'at' => ms($last['at'] ?? null),
            'day' => (int)$d['n'] ? round(100 * (int)$d['good'] / (int)$d['n'], 1) : null, 'week' => (int)$w['n'] ? round(100 * (int)$w['good'] / (int)$w['n'], 1) : null, 'avgMs' => (int)round((float)($d['ms'] ?? 0))];
    }
    // errors by version and by phone (from the crash groups)
    $byVer = [];
    $byModel = [];
    foreach (q('SELECT versions, devices, count, platform FROM crashes WHERE last_at >= ? AND resolved = 0', [$day(30)]) as $c) {
        foreach (array_filter(array_map('trim', explode(',', (string)$c['versions']))) as $v) $byVer[$v] = ($byVer[$v] ?? 0) + (int)$c['count'];
        foreach (array_filter(array_map('trim', explode(',', (string)$c['devices']))) as $m) {
            $nm = device_name($c['platform'], $m) ?? $m;
            $byModel[$nm] = ($byModel[$nm] ?? 0) + (int)$c['count'];
        }
    }
    arsort($byVer);
    arsort($byModel);
    $users = [];
    foreach (q('SELECT platform, app_version, COUNT(DISTINCT user_id) c FROM sessions WHERE last_seen >= ? GROUP BY platform, app_version', [$day(30)]) as $x) $users[$x['app_version'] ?? '?'] = ($users[$x['app_version'] ?? '?'] ?? 0) + (int)$x['c'];
    $keylog = array_map(fn($k) => ['userId' => (string)$k['user_id'], 'phone' => $k['phone'], 'what' => $k['what'], 'device' => $k['device'], 'ip' => $k['ip'], 'at' => ms($k['at']), 'member' => (int)$k['by_user'] !== (int)$k['user_id']],
        q('SELECT k.*, u.phone FROM sync_key_log k LEFT JOIN users u ON u.id = k.user_id ORDER BY k.id DESC LIMIT 100')->fetchAll());
    $escrow = row('SELECT COUNT(*) n, SUM(key_escrow IS NOT NULL) kept FROM sync_state WHERE key_check IS NOT NULL');
    out([
        'backup' => ['last' => ms(flag('last_backup', '') ?: null), 'offsiteOn' => flag('offsite_on', '0') === '1', 'offsite' => json_decode(flag('offsite_last', 'null'), true),
            'bot' => (string)cfg('report_bot', ''), 'botReady' => cfg('report_token') && (cfg('backup_chat') || cfg('report_chat')),
            'keyWhere' => preg_match('/^[0-9a-f]{64}$/i', (string)cfg('backup_key', '')) ? 'config' : 'file'],
        'uptime' => $up, 'uptimeOn' => flag('uptime_on', '1') === '1', 'uptimeUrls' => json_decode(flag('uptime_urls', '[]'), true) ?: [],
        'ip' => ['mode' => flag('admin_ip_mode', 'alert'), 'list' => json_decode(flag('admin_ips', '[]'), true) ?: [], 'mine' => client_ip()],
        'sync' => ['e2e' => sync_e2e(), 'master' => sync_master_where(), 'accounts' => (int)($escrow['n'] ?? 0), 'kept' => (int)($escrow['kept'] ?? 0), 'log' => $keylog],
        'errors' => ['byVersion' => array_map(fn($k, $v) => ['version' => (string)$k, 'count' => $v, 'users' => $users[$k] ?? 0], array_keys(array_slice($byVer, 0, 15, true)), array_slice($byVer, 0, 15, true)),
            'byModel' => array_map(fn($k, $v) => ['model' => (string)$k, 'count' => $v], array_keys(array_slice($byModel, 0, 15, true)), array_slice($byModel, 0, 15, true))],
        'report' => ['on' => flag('report_daily', '1') === '1', 'ready' => (bool)(cfg('report_bot') && cfg('report_token') && cfg('report_chat'))],
    ]);
}
if ($r === 'stabilitySave') {
    need($me, 'owner');
    $ch = [];
    if (array_key_exists('offsiteOn', $in)) {
        set_flag('offsite_on', !empty($in['offsiteOn']) ? '1' : '0');
        $ch[] = 'offsite';
    }
    if (array_key_exists('uptimeOn', $in)) {
        set_flag('uptime_on', !empty($in['uptimeOn']) ? '1' : '0');
        $ch[] = 'uptime';
    }
    if (array_key_exists('uptimeUrls', $in)) {
        $urls = array_values(array_filter(array_map('trim', (array)$in['uptimeUrls']), fn($u) => preg_match('#^https://[^\s]{4,200}$#', $u)));
        set_flag('uptime_urls', json_encode(array_slice($urls, 0, 8)));
        $ch[] = 'urls';
    }
    if (array_key_exists('ipMode', $in)) {
        $mode = in_array($in['ipMode'], ['off', 'alert', 'list'], true) ? (string)$in['ipMode'] : 'off';
        $list = array_values(array_filter(array_map('trim', (array)($in['ipList'] ?? [])), fn($ip) => preg_match('/^[0-9a-f:.]{3,45}\*?$/i', $ip)));
        // never lock yourself out: your own address joins the list
        if ($mode === 'list' && !in_array(client_ip(), $list, true)) $list[] = client_ip();
        set_flag('admin_ip_mode', $mode);
        set_flag('admin_ips', json_encode(array_slice($list, 0, 30)));
        $ch[] = "ip=$mode";
    }
    if (array_key_exists('reportOn', $in)) {
        set_flag('report_daily', !empty($in['reportOn']) ? '1' : '0');
        $ch[] = 'report';
    }
    audit($me, 'تنظیمات پایداری', 'پایداری', implode('، ', $ch));
    out(['ok' => true]);
}
if ($r === 'offsiteNow') {
    need($me, 'owner');
    $prev = flag('offsite_on', '0');
    set_flag('offsite_on', '1');
    $res = offsite_backup();
    set_flag('offsite_on', $prev);
    audit($me, 'پشتیبان بیرون از هاست', 'پشتیبان', $res);
    if ($res !== 'sent') err(match ($res) { 'no_bot' => 'اول ربات گزارش (report_bot/report_token/report_chat) رو در config.php بذار.', 'too_big' => 'فایل پشتیبان از ۴۵ مگ بیشتره؛ ربات نمی‌فرسته.', default => 'ارسال نشد؛ جزئیات زیر «آخرین ارسال».' });
    out(['ok' => true]);
}
if ($r === 'uptimeNow') {
    need($me, 'owner');
    out(['result' => uptime_check()]);
}
// the backup key, shown only to the owner (to keep somewhere safe, off this server)
if ($r === 'backupKey') {
    need($me, 'owner');
    if (empty($me['totp_secret'])) err('برای دیدن کلید، اول ورود دومرحله‌ای رو روشن کن.');
    if (!totp_check((string)$me['totp_secret'], (string)($in['code'] ?? ''))) err('کد دومرحله‌ای اشتباهه.');
    audit($me, 'دیدن کلید پشتیبان', 'پشتیبان');
    // both are needed to bring a backup back on a new server: keep them off this server
    out(['key' => bin2hex(backup_key()), 'syncMaster' => bin2hex(sync_master())]);
}
