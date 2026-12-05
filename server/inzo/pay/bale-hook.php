<?php
declare(strict_types=1);

/* pay.inzochat.ir/bale-hook?s=SECRET — updates from Inzo's Bale bot (Bale Pay).
   Only Bale knows the secret (it is registered from the admin panel). */

require __DIR__ . '/../lib/bootstrap.php';

header('Content-Type: application/json');
if (!bale_ready() || !hash_equals(bale_hook_secret(), (string)($_GET['s'] ?? ''))) {
    http_response_code(404);
    echo '{}';
    exit;
}
$u = json_decode((string)file_get_contents('php://input'), true);
// paying twice is impossible: marking a checkout paid happens once (checkout_mark_paid)
if (is_array($u)) {
    try {
        bale_handle($u);
    } catch (Throwable $e) {
        error_log('inzo bale hook: ' . $e->getMessage());
        set_flag('bale_last_error', mb_substr($e->getMessage(), 0, 200));
    }
}
echo '{"ok":true}';
