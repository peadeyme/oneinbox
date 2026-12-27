<?php
declare(strict_types=1);

/*
 * W1 (19-12): the smart seller's queue. cPanel › Cron Jobs › every minute (* * * * *):
 *     php /home/USER/public_html/inzo/seller-cron.php
 * Runs ~55 s, answering Instagram DMs that waited a few seconds (while the phone is away).
 * Without it the server answers the old way (holding a PHP worker for a few seconds).
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit;
}
require_once __DIR__ . '/lib/bootstrap.php';
require_once __DIR__ . '/lib/social.php';
require_once __DIR__ . '/lib/crypto.php';
require_once __DIR__ . '/lib/ai.php';
require_once __DIR__ . '/lib/assistant.php';
ensure_schema();
// 19-12: «next post» smart DMs find their post here too (a few seconds, only pages that have one)
echo social_next_cron(), " next-post rules bound\n";
echo social_mode_cron(), " mode switches finished\n";
echo sale_nudges(), " reminders\n";
// 24-12: buyers who paid (or not) at a shop's own gateway and never came back to its site
try {
    require_once __DIR__ . '/lib/shop.php';
    echo shop_pay_cron(), " site payments looked at\n";
} catch (Throwable $e) {
    error_log('inzo shop pay: ' . $e->getMessage());
}
echo seller_queue_run(50), " answered\n";
