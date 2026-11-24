<?php
declare(strict_types=1);

/* Scheduled work: renewal reminders, the daily report, weekly backups. Run by cron.php. */

/** SMS reminders before a package or the free trial ends. Each user gets one per end date. */
function job_reminders(): array
{
    $sent = ['sub' => 0, 'trial' => 0, 'failed' => 0];
    $hour = (int)date('G');
    if ($hour < 10 || $hour >= 21) return $sent; // no texts at night
    $log = cfg('sms_provider', 'log') === 'log';
    foreach (['sub' => 'remind_sub', 'trial' => 'remind_trial'] as $kind => $flag) {
        if (flag($flag, '1') !== '1') continue;
        $days = max(1, (int)flag($flag . '_days', $kind === 'sub' ? '3' : '2'));
        $template = (string)cfg($kind === 'sub' ? 'sms_template_sub' : 'sms_template_trial', '');
        if (!$log && $template === '') continue;
        $planCond = $kind === 'trial' ? "plan_id = 'trial'" : "plan_id <> 'trial'";
        $rows = q("SELECT id, phone, sub_ends FROM users WHERE deleted_at IS NULL AND suspended = 0 AND $planCond AND sub_ends > ? AND sub_ends <= ? LIMIT 300",
            [now(), date('Y-m-d H:i:s', time() + $days * 86400)])->fetchAll();
        foreach ($rows as $u) {
            if (val('SELECT id FROM reminders WHERE user_id = ? AND kind = ? AND for_end = ?', [$u['id'], $kind, $u['sub_ends']])) continue;
            $left = max(1, (int)ceil((strtotime((string)$u['sub_ends']) - time()) / 86400));
            $ok = $log ? true : send_sms_template((string)$u['phone'], $template, (string)cfg('sms_param_days', 'DAYS'), (string)$left);
            q('INSERT IGNORE INTO reminders (user_id, kind, for_end, sent_at, status) VALUES (?, ?, ?, ?, ?)', [$u['id'], $kind, $u['sub_ends'], now(), $log ? 'logged' : ($ok ? 'sent' : 'failed')]);
            $ok ? $sent[$kind]++ : $sent['failed']++;
        }
    }
    return $sent;
}

/** Today's numbers as a short text. */
function daily_report_text(): string
{
    $t0 = date('Y-m-d 00:00:00');
    $sales = (int)val("SELECT COALESCE(SUM(amount),0) FROM checkouts WHERE status = 'paid' AND paid_at >= ?", [$t0]);
    $count = (int)val("SELECT COUNT(*) FROM checkouts WHERE status = 'paid' AND paid_at >= ?", [$t0]);
    $failed = (int)val("SELECT COUNT(*) FROM checkouts WHERE status <> 'paid' AND created_at >= ?", [$t0]);
    $signups = (int)val('SELECT COUNT(*) FROM users WHERE created_at >= ?', [$t0]);
    $active = (int)val('SELECT COUNT(*) FROM users WHERE last_seen >= ?', [date('Y-m-d H:i:s', time() - 86400)]);
    $paid = (int)val("SELECT COUNT(*) FROM users WHERE plan_id <> 'trial' AND sub_ends > ? AND deleted_at IS NULL", [now()]);
    $month = (int)val("SELECT COALESCE(SUM(amount),0) FROM checkouts WHERE status = 'paid' AND paid_at >= ?", [date('Y-m-01 00:00:00')]);
    $tickets = (int)val("SELECT COUNT(*) FROM tickets WHERE status = 'open'");
    $crashes = (int)val('SELECT COUNT(*) FROM crashes WHERE last_at >= ? AND resolved = 0', [$t0]);
    $lines = [
        '📊 گزارش امروز Inzo — ' . fa_digits(date('Y/m/d')),
        '',
        '💰 فروش: ' . money_fa($sales) . ' (' . fa_digits($count) . ' خرید)',
        '🧾 پرداخت ناتمام: ' . fa_digits($failed),
        '👤 ثبت‌نام: ' . fa_digits($signups) . ' · فعال ۲۴ ساعت: ' . fa_digits($active),
        '⭐ اشتراک پولی فعال: ' . fa_digits($paid),
        '📅 فروش این ماه: ' . money_fa($month),
    ];
    if ($tickets) $lines[] = '💬 تیکت بی‌پاسخ: ' . fa_digits($tickets);
    if ($crashes) $lines[] = '⚠️ خطای برنامه امروز: ' . fa_digits($crashes);
    return implode("\n", $lines);
}

/** Sends a text to the owner's Telegram or Bale chat. */
function send_report(string $text): bool
{
    $bot = (string)cfg('report_bot', '');
    $token = (string)cfg('report_token', '');
    $chat = (string)cfg('report_chat', '');
    if (!$bot || !$token || !$chat) return false;
    $base = $bot === 'bale' ? 'https://tapi.bale.ai/bot' : 'https://api.telegram.org/bot';
    try {
        [$st, $b] = http_json('POST', $base . $token . '/sendMessage', ['chat_id' => $chat, 'text' => $text]);
        return $st === 200 && !empty($b['ok']);
    } catch (Throwable $e) {
        error_log('inzo report: ' . $e->getMessage());
        return false;
    }
}

function backup_dir(): string
{
    $d = __DIR__ . '/../backups';
    if (!is_dir($d)) {
        @mkdir($d, 0750, true);
        @file_put_contents($d . '/.htaccess', "Require all denied\n");
    }
    return $d;
}

/** Full database dump, gzipped, kept in inzo/backups (last 8). Returns the file name. */
function make_backup(): string
{
    $name = 'inzo-' . date('Ymd-His') . '.sql.gz';
    $path = backup_dir() . '/' . $name;
    $gz = gzopen($path, 'w6');
    gzwrite($gz, "-- Inzo backup " . date('c') . "\nSET NAMES utf8mb4;\nSET FOREIGN_KEY_CHECKS=0;\n\n");
    $pdo = db();
    foreach ($pdo->query('SHOW TABLES')->fetchAll(PDO::FETCH_COLUMN) as $t) {
        $create = $pdo->query('SHOW CREATE TABLE `' . $t . '`')->fetch(PDO::FETCH_NUM)[1];
        gzwrite($gz, "DROP TABLE IF EXISTS `$t`;\n$create;\n");
        $st = $pdo->query('SELECT * FROM `' . $t . '`');
        $batch = [];
        while ($r = $st->fetch(PDO::FETCH_NUM)) {
            $batch[] = '(' . implode(',', array_map(fn($v) => $v === null ? 'NULL' : $pdo->quote((string)$v), $r)) . ')';
            if (count($batch) >= 200) {
                gzwrite($gz, "INSERT INTO `$t` VALUES\n" . implode(",\n", $batch) . ";\n");
                $batch = [];
            }
        }
        if ($batch) gzwrite($gz, "INSERT INTO `$t` VALUES\n" . implode(",\n", $batch) . ";\n");
        gzwrite($gz, "\n");
    }
    gzwrite($gz, "SET FOREIGN_KEY_CHECKS=1;\n");
    gzclose($gz);
    $all = glob(backup_dir() . '/inzo-*.sql.gz');
    rsort($all);
    foreach (array_slice($all, 8) as $old) @unlink($old);
    set_flag('last_backup', now());
    return $name;
}

function list_backups(): array
{
    $out = [];
    foreach (glob(backup_dir() . '/inzo-*.sql.gz') ?: [] as $f) $out[] = ['name' => basename($f), 'size' => filesize($f), 'at' => filemtime($f) * 1000];
    usort($out, fn($a, $b) => $b['at'] <=> $a['at']);
    return $out;
}
