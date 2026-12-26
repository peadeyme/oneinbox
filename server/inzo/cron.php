<?php
declare(strict_types=1);

/*
 * Scheduled jobs. cPanel › Cron Jobs › every hour (0 * * * *):
 *     php /home/USER/public_html/inzo/cron.php
 * (Or, if PHP can't run from cron: curl "https://api.inzochat.ir/cron?key=CRON_KEY")
 */

if (PHP_SAPI !== 'cli' && !defined('INZO_WEB_CRON')) {
    http_response_code(403);
    exit;
}
require_once __DIR__ . '/lib/bootstrap.php';
require_once __DIR__ . '/lib/jobs.php';
require_once __DIR__ . '/lib/social.php';
require_once __DIR__ . '/lib/tools.php';

$done = [];
$done['reminders'] = job_reminders();

// daily report once, after 22:00
if (flag('report_daily', '1') === '1' && (int)date('G') >= 22 && flag('last_report_day', '') !== date('Y-m-d')) {
    set_flag('last_report_day', date('Y-m-d'));
    $done['report'] = send_report(daily_report_text());
}

// weekly backup
$last = flag('last_backup', '');
if ($last === '' || strtotime($last) < time() - 7 * 86400) $done['backup'] = make_backup();

// SMS credit running low: one warning a day (the login codes depend on it)
$low = (int)flag('sms_low', '0');
if ($low > 0 && flag('sms_low_warned', '') !== date('Y-m-d') && ($credit = sms_credit(true)) && $credit['value'] < $low) {
    set_flag('sms_low_warned', date('Y-m-d'));
    $done['sms_low'] = send_report("⚠️ اعتبار پیامک Inzo کم شده: " . number_format((float)$credit['value']) . ' ' . $credit['unit'] . "\nبدون شارژ، کاربرها نمی‌تونن وارد بشن.");
}

// W13: fatal errors since the last run → the report bot
$done['errors'] = server_errors_report();

// Instagram smart DMs that reached their end date; old social events
$done['social'] = social_cron();
seller_cron();

// files kept for Nest API that are past their few minutes
tools_cleanup();

// what the law asks us to keep has its time; after that it's erased (lib/sync.php)
require_once __DIR__ . '/lib/sync.php';
$done['retention'] = retention_cron();
require_once __DIR__ . '/lib/shop.php';
$done['shop'] = shop_cron();
require_once __DIR__ . '/lib/holds.php';
$done['holds'] = holds_cron();

// 0.47: recurring costs, uptime checks, backup off the host (lib/ops.php)
require_once __DIR__ . '/lib/ops.php';
$done['ops'] = ops_cron();

// 0.50: businesses that stayed personal for seven days are erased (lib/mode.php)
require_once __DIR__ . '/lib/net.php';
require_once __DIR__ . '/lib/mode.php';
$done['mode'] = mode_cron();

// 0.51: Inzo's Telegram bot — renewal reminders, and whatever is left of a broadcast
$done['tg'] = tg_reminders();
$done['tg_send'] = tg_broadcast_tick(600);

// old login codes are not needed after a day
q('DELETE FROM login_codes WHERE created_at < ?', [date('Y-m-d H:i:s', time() - 86400)]);

set_flag('cron_last_run', now());
if (PHP_SAPI === 'cli') echo json_encode($done, JSON_UNESCAPED_UNICODE), "\n";
