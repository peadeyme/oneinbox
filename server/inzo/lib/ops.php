<?php
declare(strict_types=1);

/*
 * 0.47 — what the panel's new pages need from the app, and the jobs behind them.
 *
 * App (counts only, never message text):
 *   POST /events {events: [{n, k, v, num}]}   voice engine, model download, setup steps, feature use
 *   POST /nps {score, comment} · POST /nps/skip
 *   GET  /whatsnew?from=0.46.0               what changed since that version (panel › انتشار)
 *   GET  /help                               questions & answers for the support page
 *
 * Cron (ops_cron): recurring costs → expenses · server backup off the host (encrypted) ·
 *   uptime checks with an alert · old events cleared.
 */

const EVENT_NAMES = ['stt', 'stt_dl', 'stt_speed', 'setup', 'use', 'mode'];

/** The signed-in user when there is one (events also come from the sign-in screens). */
function ops_user(): ?array
{
    try {
        return session_user(bearer());
    } catch (Throwable $e) {
        return null;
    }
}

/** A feature's own daily cap per account (panel › صدا و هوش مصنوعی). */
function ai_feature_cap(int $uid, string $feature): void
{
    $caps = json_decode(flag('ai_caps', '{}'), true) ?: [];
    $cap = (int)($caps[$feature] ?? 0);
    if ($cap <= 0) return;
    $n = (int)val('SELECT COALESCE(SUM(n), 0) FROM ai_log WHERE user_id = ? AND feature = ? AND at >= CURDATE()', [$uid, $feature]);
    if ($n >= $cap) fail(429, 'feature_limit', 'سقف امروزِ این قابلیت پر شده؛ فردا دوباره امتحان کن');
}

function ops_routes(string $method, string $path): void
{
    if ($method === 'POST' && $path === '/events') {
        $u = ops_user();
        $dev = device_headers();
        $list = array_slice((array)(body()['events'] ?? []), 0, 50);
        $n = 0;
        foreach ($list as $e) {
            if (!is_array($e)) continue;
            $name = (string)($e['n'] ?? '');
            if (!in_array($name, EVENT_NAMES, true)) continue;
            $k = mb_substr(preg_replace('/[^\p{L}\p{N}_.:\- ]/u', '', (string)($e['k'] ?? '')), 0, 40);
            $v = mb_substr(preg_replace('/[^\p{L}\p{N}_.:\- ]/u', '', (string)($e['v'] ?? '')), 0, 80);
            q('INSERT INTO app_events (user_id, dev, platform, version, model, n, k, v, num, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)', [
                $u ? (int)$u['id'] : null, $dev['device'] ? substr($dev['device'], 0, 16) : null, $dev['platform'], $dev['version'], $dev['model'],
                $name, $k, $v, max(-2000000000, min(2000000000, (int)($e['num'] ?? 0))), now(),
            ]);
            $n++;
        }
        out(200, ['ok' => true, 'n' => $n]);
    }

    // 0.65: a command the assistant didn't get (only when the user turned sharing on in the app)
    if ($method === 'POST' && $path === '/assistant/miss') {
        $u = need_user();
        $dev = device_headers();
        $b = body();
        $clean = fn($x, $n) => mb_substr(trim(preg_replace('/[\x00-\x1F]+/u', ' ', (string)$x)), 0, $n);
        $heard = $clean($b['heard'] ?? '', 200);
        if ($heard === '') out(200, ['ok' => true]);
        $kind = in_array($b['kind'] ?? '', ['unsure', 'fix', 'name', 'undo'], true) ? $b['kind'] : 'unsure';
        $fixed = isset($b['fixed']) ? $clean($b['fixed'], 200) : null;
        $labels = [];
        foreach (array_slice((array)($b['labels'] ?? []), 0, 20) as $l) {
            $l = $clean($l, 24);
            if ($l !== '') $labels[] = $l;
        }
        // a few a minute per account at most
        $recent = (int)val('SELECT COUNT(*) FROM asst_misses WHERE user_id = ? AND at >= NOW() - INTERVAL 1 MINUTE', [$u['id']]);
        if ($recent >= 6) out(200, ['ok' => true]);
        q('INSERT INTO asst_misses (user_id, platform, version, kind, lang, heard, fixed, labels, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)', [
            $u['id'], $dev['platform'], $dev['version'], $kind, ($b['lang'] ?? 'fa') === 'en' ? 'en' : 'fa', $heard, $fixed !== '' ? $fixed : null,
            $labels ? json_encode($labels, JSON_UNESCAPED_UNICODE) : null, now(),
        ]);
        out(200, ['ok' => true]);
    }

    // V2 (17-12): the 3 «صدای من» sentences (WAV, 16 kHz) + the sentence + what Shenava heard —
    // training data for Shenava. Said on the app's screen and in the terms. Kept under storage/
    // (not public), a few a day per account at most.
    if ($method === 'POST' && $path === '/assistant/voice-sample') {
        $u = need_user();
        $dev = device_headers();
        $f = $_FILES['file'] ?? null;
        if (!$f || ($f['error'] ?? 1) !== UPLOAD_ERR_OK || ($f['size'] ?? 0) < 1000 || $f['size'] > 3 * 1024 * 1024) out(400, ['error' => 'bad file']);
        $head = (string)file_get_contents($f['tmp_name'], false, null, 0, 12);
        if (substr($head, 0, 4) !== 'RIFF' || substr($head, 8, 4) !== 'WAVE') out(400, ['error' => 'not wav']);
        $dir = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/voice-samples/' . date('Y-m');
        if (!is_dir($dir)) @mkdir($dir, 0750, true);
        $idx = dirname($dir) . '/index.jsonl';
        // at most 12 a day per account
        $today = date('Y-m-d');
        $n = 0;
        foreach (glob($dir . '/u' . (int)$u['id'] . '-' . str_replace('-', '', $today) . '*.wav') ?: [] as $_) $n++;
        if ($n >= 12) out(200, ['ok' => true]);
        $name = 'u' . (int)$u['id'] . '-' . date('YmdHis') . '-' . bin2hex(random_bytes(3)) . '.wav';
        if (!move_uploaded_file($f['tmp_name'], "$dir/$name")) out(500, ['error' => 'save']);
        $clean = fn($x) => mb_substr(trim(preg_replace('/[\x00-\x1F]+/u', ' ', (string)$x)), 0, 300);
        file_put_contents($idx, json_encode([
            'file' => date('Y-m') . '/' . $name, 'user' => (int)$u['id'], 'expected' => $clean($_POST['expected'] ?? ''),
            'heard' => $clean($_POST['heard'] ?? ''), 'platform' => $dev['platform'], 'version' => $dev['version'], 'at' => now(),
        ], JSON_UNESCAPED_UNICODE) . "\n", FILE_APPEND | LOCK_EX);
        out(200, ['ok' => true]);
    }

    // «ضبط‌هام رو پاک کن»
    if ($method === 'DELETE' && $path === '/assistant/voice-sample') {
        out(200, ['ok' => true, 'gone' => voice_samples_forget((int)need_user()['id'])]);
    }

    if ($method === 'POST' && ($path === '/nps' || $path === '/nps/skip')) {
        $u = need_user();
        $dev = device_headers();
        $b = body();
        $score = $path === '/nps' && isset($b['score']) ? max(0, min(10, (int)$b['score'])) : null;
        $comment = $path === '/nps' ? mb_substr(trim((string)($b['comment'] ?? '')), 0, 500) : '';
        // a skip is kept too (no score): it counts as «asked», so the app doesn't ask again soon
        q('INSERT INTO nps (user_id, score, comment, platform, version, at) VALUES (?, ?, ?, ?, ?, ?)',
            [$u['id'], $score, $comment !== '' ? $comment : null, $dev['platform'], $dev['version'], now()]);
        out(200, ['ok' => true]);
    }

    if ($method === 'GET' && $path === '/whatsnew') {
        $dev = device_headers();
        $from = preg_match('/^[0-9][0-9.]{0,14}$/', (string)($_GET['from'] ?? '')) ? (string)$_GET['from'] : '0';
        $have = $dev['version'] ?? '999';
        $list = [];
        foreach (q('SELECT * FROM whatsnew WHERE active = 1 ORDER BY id DESC LIMIT 40') as $w) {
            if (!version_compare((string)$w['version'], $from, '>') || !version_compare((string)$w['version'], $have, '<=')) continue;
            if ($dev['platform'] && !in_array($dev['platform'], explode(',', (string)$w['platforms']), true)) continue;
            $list[] = ['version' => $w['version'], 'title' => $w['title'], 'body' => $w['body']];
        }
        usort($list, fn($a, $b) => version_compare($b['version'], $a['version']));
        out(200, ['list' => array_slice($list, 0, 6)]);
    }

    if ($method === 'GET' && $path === '/help') {
        header('Cache-Control: public, max-age=600');
        $list = array_map(fn($h) => ['q' => $h['q'], 'a' => $h['a']], q('SELECT q, a FROM help_items WHERE active = 1 ORDER BY sort, id')->fetchAll());
        out(200, ['list' => $list]);
    }
}

/** Every «صدای من» recording of one account, and its lines in the index, off the server. */
function voice_samples_forget(int $uid): int
{
    $base = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/voice-samples';
    $n = 0;
    foreach (glob($base . '/*/u' . $uid . '-*.wav') ?: [] as $f) $n += @unlink($f) ? 1 : 0;
    $idx = $base . '/index.jsonl';
    if (!is_file($idx) || !($h = @fopen($idx, 'c+'))) return $n;
    if (flock($h, LOCK_EX)) {
        $all = (string)stream_get_contents($h);
        $keep = implode('', array_filter(preg_split('/(?<=\n)/', $all) ?: [], fn($l) => $l !== '' && (int)(json_decode($l, true)['user'] ?? 0) !== $uid));
        if ($keep !== $all) {
            rewind($h);
            ftruncate($h, 0);
            fwrite($h, $keep);
        }
        flock($h, LOCK_UN);
    }
    fclose($h);
    return $n;
}

// ───────────────────────── money helpers ─────────────────────────

/** Toman for one unit of a currency (panel › مالی پیشرفته › نرخ‌ها). */
function fx_rate(string $cur): float
{
    $cur = strtoupper($cur);
    if ($cur === 'IRT') return 1.0;
    if ($cur === 'IRR') return 0.1;
    $r = json_decode(flag('fx_rates', '{}'), true) ?: [];
    return (float)($r[$cur] ?? 0);
}

/** Recurring costs that are due become ordinary expenses; next date moves on. */
function recurring_due(): int
{
    $n = 0;
    foreach (q('SELECT * FROM recurring_costs WHERE active = 1 AND next_at <= CURDATE()')->fetchAll() as $c) {
        $rate = fx_rate((string)$c['currency']);
        if ($rate <= 0) continue; // no rate yet for this currency: wait (the panel says so)
        $toman = (int)round((float)$c['amount'] * $rate);
        $note = $c['title'] . ($c['currency'] !== 'IRT' ? ' — ' . rtrim(rtrim(number_format((float)$c['amount'], 2, '.', ''), '0'), '.') . ' ' . $c['currency'] . ' × ' . number_format($rate) : '') . ' (خودکار)';
        q('INSERT INTO expenses (at, amount, category, note, ref, by_admin, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [$c['next_at'] . ' 09:00:00', $toman, $c['category'], mb_substr($note, 0, 300), 'rc:' . $c['id'], 'سیستم', now()]);
        $next = date('Y-m-d', strtotime($c['next_at'] . ($c['every'] === 'year' ? ' +1 year' : ' +1 month')));
        q('UPDATE recurring_costs SET next_at = ? WHERE id = ?', [$next, $c['id']]);
        $n++;
    }
    return $n;
}

// ───────────────────────── backup off the host ─────────────────────────

/** The key that locks backups sent off the host. Config «backup_key» (64 hex), else a file made once. */
function backup_key(): string
{
    $c = (string)cfg('backup_key', '');
    if (preg_match('/^[0-9a-f]{64}$/i', $c)) return hex2bin($c);
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/keys';
    $f = $d . '/backup.key';
    if (!is_file($f)) {
        if (!is_dir($d)) @mkdir($d, 0700, true);
        @file_put_contents($d . '/.htaccess', "Require all denied\nDeny from all\n");
        file_put_contents($f, bin2hex(random_bytes(32)), LOCK_EX);
        @chmod($f, 0600);
    }
    return hex2bin(trim((string)file_get_contents($f)));
}

/**
 * The newest backup, locked (AES-256-GCM, chunked) and sent as a file to the report bot's chat.
 * Format: "INZOBK1" + per chunk [4-byte length][12 iv][16 tag][cipher]. Open it with install/unlock-backup.php (CLI).
 */
function offsite_backup(): string
{
    if (flag('offsite_on', '0') !== '1') return 'off';
    $bot = (string)cfg('report_bot', '');
    $token = (string)cfg('report_token', '');
    $chat = (string)(cfg('backup_chat', '') ?: cfg('report_chat', ''));
    if (!$bot || !$token || !$chat) return 'no_bot';
    $src = make_backup();
    if (!is_file($src)) $src = backup_dir() . '/' . basename($src);
    if (!is_file($src)) return 'no_file';
    $dst = $src . '.locked';
    $in = fopen($src, 'rb');
    $out = fopen($dst, 'wb');
    fwrite($out, 'INZOBK1');
    $key = backup_key();
    while (!feof($in)) {
        $chunk = fread($in, 1048576);
        if ($chunk === '' || $chunk === false) break;
        $iv = random_bytes(12);
        $tag = '';
        $c = openssl_encrypt($chunk, 'aes-256-gcm', $key, OPENSSL_RAW_DATA, $iv, $tag);
        fwrite($out, pack('N', strlen($c)) . $iv . $tag . $c);
    }
    fclose($in);
    fclose($out);
    $size = filesize($dst);
    if ($size > 45 * 1048576) {
        @unlink($dst);
        set_flag('offsite_last', json_encode(['at' => now(), 'ok' => false, 'why' => 'too_big', 'mb' => round($size / 1048576, 1)]));
        return 'too_big';
    }
    $base = $bot === 'bale' ? 'https://tapi.bale.ai/bot' : 'https://api.telegram.org/bot';
    $ok = false;
    $why = '';
    try {
        $ch = curl_init($base . $token . '/sendDocument');
        curl_setopt_array($ch, [
            CURLOPT_POST => true, CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 120,
            CURLOPT_POSTFIELDS => ['chat_id' => $chat, 'caption' => '🗄 پشتیبان اینزو ' . date('Y-m-d H:i') . ' (قفل‌شده)',
                'document' => new CURLFile($dst, 'application/octet-stream', basename($dst))],
        ]);
        $res = curl_exec($ch);
        $st = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);
        $j = json_decode((string)$res, true);
        $ok = $st === 200 && !empty($j['ok']);
        if (!$ok) $why = 'http ' . $st . ' ' . mb_substr((string)($j['description'] ?? ''), 0, 120);
    } catch (Throwable $e) {
        $why = mb_substr($e->getMessage(), 0, 150);
    }
    @unlink($dst);
    set_flag('offsite_last', json_encode(['at' => now(), 'ok' => $ok, 'why' => $why, 'mb' => round($size / 1048576, 1)], JSON_UNESCAPED_UNICODE));
    return $ok ? 'sent' : 'failed';
}

// ───────────────────────── is it up? ─────────────────────────

/** What the monitor checks (panel can add more): name → URL. */
function uptime_targets(): array
{
    $t = ['api' => rtrim((string)cfg('api_url', ''), '/') . '/config'];
    if ($p = (string)cfg('pay_url', '')) $t['pay'] = rtrim($p, '/') . '/';
    foreach (json_decode(flag('uptime_urls', '[]'), true) ?: [] as $i => $u) {
        if (is_string($u) && str_starts_with($u, 'https://')) $t['url' . ($i + 1)] = $u;
    }
    return array_filter($t, fn($u) => str_starts_with($u, 'https://'));
}

/** Checks every target; two failures in a row → one alert, and one more when it's back. */
function uptime_check(): array
{
    $res = [];
    $down = json_decode(flag('uptime_down', '{}'), true) ?: [];
    foreach (uptime_targets() as $name => $url) {
        $t0 = microtime(true);
        $ok = false;
        $note = null;
        try {
            if (url_public($url) === null) throw new RuntimeException('address is not a public https one');
            $ch = curl_init($url);
            curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 15, CURLOPT_FOLLOWLOCATION => true, CURLOPT_MAXREDIRS => 3,
                CURLOPT_PROTOCOLS => CURLPROTO_HTTPS, CURLOPT_REDIR_PROTOCOLS => CURLPROTO_HTTPS]);
            curl_exec($ch);
            $st = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
            $err = curl_error($ch);
            curl_close($ch);
            $ok = $st >= 200 && $st < 400;
            if (!$ok) $note = $err !== '' ? mb_substr($err, 0, 150) : 'HTTP ' . $st;
        } catch (Throwable $e) {
            $note = mb_substr($e->getMessage(), 0, 150);
        }
        $ms = (int)round((microtime(true) - $t0) * 1000);
        q('INSERT INTO uptime_log (target, ok, ms, note, at) VALUES (?, ?, ?, ?, ?)', [$name, $ok ? 1 : 0, $ms, $note, now()]);
        $prev = (int)($down[$name] ?? 0);
        if (!$ok) {
            $down[$name] = $prev + 1;
            if ($down[$name] === 2) send_report("🔴 اینزو: «{$name}» جواب نمی‌ده\n$url\n" . ($note ?? ''));
        } else {
            if ($prev >= 2) send_report("🟢 اینزو: «{$name}» دوباره کار می‌کنه ($ms ms)");
            unset($down[$name]);
        }
        $res[$name] = $ok;
    }
    set_flag('uptime_down', json_encode($down));
    return $res;
}

/** Everything ops needs from the cron. */
function ops_cron(): array
{
    $done = [];
    try {
        $done['recurring'] = recurring_due();
    } catch (Throwable $e) {
        $done['recurring'] = 'error';
    }
    // uptime: at most every 5 minutes
    if (flag('uptime_on', '1') === '1' && (int)flag('uptime_last', '0') < time() - 290) {
        set_flag('uptime_last', (string)time());
        try {
            $done['uptime'] = uptime_check();
        } catch (Throwable $e) {
        }
    }
    // off-site backup: once a day, after 3 at night
    if (flag('offsite_on', '0') === '1' && (int)date('G') >= 3 && flag('offsite_day', '') !== date('Y-m-d')) {
        set_flag('offsite_day', date('Y-m-d'));
        try {
            $done['offsite'] = offsite_backup();
        } catch (Throwable $e) {
            $done['offsite'] = 'error';
        }
    }
    // counts older than 6 months aren't needed
    if ((int)date('G') === 4) {
        q('DELETE FROM app_events WHERE at < ?', [date('Y-m-d H:i:s', time() - 180 * 86400)]);
        q('DELETE FROM uptime_log WHERE at < ?', [date('Y-m-d H:i:s', time() - 30 * 86400)]);
    }
    return $done;
}
