<?php
declare(strict_types=1);
/*
 * Security tests of the server, against a real database and a stand-in for Zernio:
 *   php server/tests/security.php
 * Needs MariaDB/MySQL: env DB_DSN (server only, e.g. «mysql:host=127.0.0.1»), DB_USER, DB_PASS.
 * Every hole found in the 22-12 review has a test here that failed before it was closed.
 */
$root = dirname(__DIR__);
$tmp = sys_get_temp_dir() . '/inzo-sec-' . getmypid();
$dsn = getenv('DB_DSN') ?: 'mysql:host=127.0.0.1';
$dbu = getenv('DB_USER') ?: 'root';
$dbp = (string)getenv('DB_PASS');
exec('cp -r ' . escapeshellarg("$root/inzo") . ' ' . escapeshellarg($tmp));
$pdo = new PDO($dsn . ';charset=utf8mb4', $dbu, $dbp, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
$pdo->exec('DROP DATABASE IF EXISTS inzo_sec');
$pdo->exec('CREATE DATABASE inzo_sec CHARACTER SET utf8mb4');
$pdo->exec('USE inzo_sec');
foreach (array_filter(array_map('trim', explode(";\n", preg_replace('/^\s*--.*$/m', '', (string)file_get_contents("$root/inzo/install/schema.sql"))))) as $s) $pdo->exec($s);
$cfg = ['db_host' => '', 'db_name' => 'inzo_sec', 'db_user' => $dbu, 'db_pass' => $dbp, 'api_url' => 'http://127.0.0.1:8101', 'pay_url' => 'https://pay.inzochat.ir', 'shop_url' => 'https://inzoshop.ir',
    'sms_provider' => 'log', 'zernio_key' => 'k', 'zernio_base' => 'http://127.0.0.1:8109', 'shop_zibal_base' => 'http://127.0.0.1:8109', 'shop_zarinpal_base' => 'http://127.0.0.1:8109', 'app_key' => 'test-app-key', 'review_phone' => '09000000000', 'review_code' => '12345', 'pay_gateway' => 'zibal', 'zibal_sandbox' => true,
    'test_phones' => ['09120000009'], 'admin_user' => 'boss', 'admin_pass_hash' => password_hash('correct horse battery', PASSWORD_BCRYPT, ['cost' => 4]), 'trial_days' => 15, 'trial_ai' => 50, 'timezone' => 'Asia/Tehran'];
file_put_contents("$tmp/config.php", '<?php return ' . var_export($cfg, true) . ';');
$env = ['INZO_TEST_DSN' => $dsn . ';dbname=inzo_sec;charset=utf8mb4', 'PHP_CLI_SERVER_WORKERS' => '12', 'MOCK_STATE' => "$tmp/mock.json", 'PATH' => getenv('PATH'), 'NO_PROXY' => '*', 'no_proxy' => '*'];
$procs = [];
$router = "$tmp/router.php";
// what .htaccess does on the host: everything that isn't a file goes to one script
file_put_contents($router, '<?php $d = getenv("ROOT"); $p = parse_url($_SERVER["REQUEST_URI"], PHP_URL_PATH); if (is_file($d . $p) && $p !== "/") { if (str_ends_with($p, ".php")) { chdir($d); $_SERVER["SCRIPT_FILENAME"] = $d . $p; require $d . $p; return true; } return false; } $m = json_decode(getenv("MAP"), true); foreach ($m as $k => $f) if ($p === $k) { chdir($d); require "$d/$f"; return true; } chdir($d); require "$d/index.php";');
$start = function (int $port, string $dir, array $map = [], ?string $file = null) use (&$procs, $env, $router, $tmp) {
    $cmd = ['php', '-d', 'post_max_size=40M', '-d', 'error_log=' . "$tmp/err-$port.log", '-d', 'log_errors=1', '-S', "127.0.0.1:$port", $file ?? $router];
    $procs[] = proc_open($cmd, [1 => ['file', "$tmp/out-$port.log", 'a'], 2 => ['file', "$tmp/out-$port.log", 'a']], $x, $dir, $env + ['ROOT' => $dir, 'MAP' => json_encode($map ?: new stdClass())]);
};
$start(8109, $tmp, [], __DIR__ . '/zernio-mock.php');
$start(8101, "$tmp/api");
$start(8102, "$tmp/pay", ['/social' => 'social.php', '/checkout' => 'index.php', '/callback' => 'callback.php', '/buy' => 'buy.php']);
$start(8103, "$tmp/admin");
$start(8104, "$tmp/shop");
register_shutdown_function(function () use (&$procs, $tmp) {
    foreach ($procs as $p) { $s = proc_get_status($p); exec('pkill -TERM -P ' . (int)$s['pid']); proc_terminate($p); }
    if (getenv('KEEP')) echo "kept: $tmp\n"; else exec('rm -rf ' . escapeshellarg($tmp));
});
for ($i = 0; $i < 50 && !@fsockopen('127.0.0.1', 8103); $i++) usleep(100000);
usleep(300000);

// ───────── helpers ─────────
$ok = 0; $bad = [];
function t(string $name, bool $pass, $info = null): void
{
    global $ok, $bad;
    if ($pass) { $ok++; echo "  ✓ $name\n"; }
    else { $bad[] = $name; echo "  ✗ $name" . ($info !== null ? '  ← ' . mb_substr(json_encode($info, JSON_UNESCAPED_UNICODE), 0, 400) : '') . "\n"; }
}
function h2(string $s): void { echo "\n$s\n"; }
function req(string $m, string $url, $body = null, array $h = [], ?array &$hdr = null)
{
    $ch = mk($m, $url, $body, $h);
    $hdr = [];
    curl_setopt($ch, CURLOPT_HEADERFUNCTION, function ($c, $l) use (&$hdr) { $hdr[] = trim($l); return strlen($l); });
    $r = (string)curl_exec($ch);
    $s = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    return ['s' => $s, 'j' => json_decode($r, true), 'raw' => $r];
}
function mk(string $m, string $url, $body, array $h)
{
    $ch = curl_init($url);
    $hs = [];
    foreach ($h as $k => $v) $hs[] = "$k: $v";
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $m, CURLOPT_PROXY => '', CURLOPT_TIMEOUT => 40]);
    if (is_array($body) && !isset($body['__form'])) { curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_UNICODE)); $hs[] = 'Content-Type: application/json'; }
    elseif (is_array($body)) { unset($body['__form']); curl_setopt($ch, CURLOPT_POSTFIELDS, http_build_query($body)); }
    curl_setopt($ch, CURLOPT_HTTPHEADER, $hs);
    return $ch;
}
function burst(array $reqs): array
{
    $mh = curl_multi_init(); $cs = [];
    foreach ($reqs as $r) { $c = mk(...$r); curl_multi_add_handle($mh, $c); $cs[] = $c; }
    do { curl_multi_exec($mh, $run); curl_multi_select($mh, 0.2); } while ($run);
    return array_map(fn($c) => ['s' => curl_getinfo($c, CURLINFO_HTTP_CODE), 'j' => json_decode((string)curl_multi_getcontent($c), true)], $cs);
}
const API = 'http://127.0.0.1:8101';
function site_share_t(int $paid): int { return (int)round($paid * 3600000 / 8800000); }
function api(string $m, string $p, ?string $tok = null, $b = null, array $h = []) { return req($m, API . $p, $b, ['X-Inzo-Platform' => 'android', 'X-Inzo-Version' => '0.83.0'] + ($tok ? ['Authorization' => 'Bearer ' . $tok] : []) + $h); }
function one(string $sql, array $a = []) { global $pdo; $s = $pdo->prepare($sql); $s->execute($a); $v = $s->fetchColumn(); return $v === false ? null : $v; }
function run(string $sql, array $a = []): void { global $pdo; $pdo->prepare($sql)->execute($a); }
function code_for(string $phone): string { return (string)one('SELECT code_hint FROM login_codes WHERE phone = ? AND used = 0 ORDER BY id DESC LIMIT 1', [$phone]); }
function calm(): void { run('DELETE FROM rate_hits'); run("UPDATE login_codes SET created_at = created_at - INTERVAL 2 MINUTE"); }
function login(string $phone, string $dev = 'd1'): string
{
    calm();
    api('POST', '/auth/code', null, ['phone' => $phone]);
    $r = api('POST', '/auth/verify', null, ['phone' => $phone, 'code' => code_for($phone)], ['X-Inzo-Device' => $dev]);
    if (empty($r['j']['token'])) { echo json_encode($r, JSON_UNESCAPED_UNICODE), "\n"; exit("login of $phone failed\n"); }
    return $r['j']['token'];
}
function mock(?array $set = null): array { $r = req($set === null ? 'GET' : 'POST', 'http://127.0.0.1:8109/_state', $set); return $r['j'] ?? []; }
$KEY = random_bytes(32);
function seal(array $d): string { global $KEY; $iv = random_bytes(12); $c = openssl_encrypt(json_encode($d, JSON_UNESCAPED_UNICODE), 'aes-256-gcm', $KEY, OPENSSL_RAW_DATA, $iv, $tag); return base64_encode($iv . $c . $tag); }
function unseal(?string $s): ?array { global $KEY; if (!$s) return null; $r = base64_decode((string)$s); $p = openssl_decrypt(substr($r, 12, -16), 'aes-256-gcm', $KEY, OPENSSL_RAW_DATA, substr($r, 0, 12), substr($r, -16)); return $p === false ? null : json_decode($p, true); }
function push(string $tok, string $kind, string $id, ?array $d): array { global $KEY; return api('POST', '/sync', $tok, ['check' => hash('sha256', $KEY . 'inzo-sync-check'), 'items' => [['k' => $kind, 'id' => $id] + ($d === null ? ['del' => true] : ['d' => seal($d)])]]); }
function pull(string $tok, int $since = 0): array { $o = []; foreach (api('GET', "/sync?since=$since", $tok)['j']['items'] ?? [] as $i) $o[$i['k'] . '|' . $i['id']] = $i['del'] ? null : unseal($i['d']); return $o; }
function stored(int $owner, string $kind, string $id): ?array { return unseal(one('SELECT data FROM sync_items WHERE user_id = ? AND kind = ? AND item_id = ? AND deleted = 0', [$owner, $kind, $id])); }
function luhn(string $p): string { for ($i = 0; $i < 10; $i++) { $s = 0; $d = $p . $i; for ($k = 0; $k < 16; $k++) { $x = (int)$d[$k]; if ($k % 2 === 0 && ($x *= 2) > 9) $x -= 9; $s += $x; } if ($s % 10 === 0) return $d; } return ''; }

// ═════════ accounts ═════════
h2('Login codes');
api('GET', '/config');
$ph = '09121110001';
$r = burst(array_fill(0, 10, ['POST', API . '/auth/code', ['phone' => $ph], ['X-Inzo-Version' => '0.83.0', 'X-Inzo-Platform' => 'ios']]));
t('ten «send me a code» at once → one message', (int)one('SELECT COUNT(*) FROM login_codes WHERE phone = ?', [$ph]) === 1, array_column($r, 's'));
$c = code_for($ph);
t('six digits for the new app', strlen($c) === 6, $c);
$tries = [];
for ($i = 0; $i < 40; $i++) $tries[] = ['POST', API . '/auth/verify', ['phone' => $ph, 'code' => (string)(100000 + $i)], []];
$r = burst($tries);
t('forty guesses at once → five are looked at', (int)one('SELECT attempts FROM login_codes WHERE phone = ? ORDER BY id DESC LIMIT 1', [$ph]) === 5 && count(array_filter($r, fn($x) => ($x['j']['error'] ?? '') === 'wrong_code')) <= 5, array_count_values(array_map(fn($x) => $x['j']['error'] ?? '?', $r)));
t('… and the right code is dead after them', api('POST', '/auth/verify', null, ['phone' => $ph, 'code' => $c])['s'] !== 200);
calm();
api('POST', '/auth/code', null, ['phone' => $ph]);
$c = code_for($ph);
$r = burst(array_fill(0, 8, ['POST', API . '/auth/verify', ['phone' => $ph, 'code' => $c], []]));
t('one code, eight doors at once → one opens', count(array_filter($r, fn($x) => $x['s'] === 200)) === 1, array_column($r, 's'));
calm();
req('POST', API . '/auth/code', ['phone' => '09121110002'], ['X-Inzo-Version' => '0.82.1', 'X-Inzo-Platform' => 'android']);
t('the app from before still gets five digits (its box has five)', strlen(code_for('09121110002')) === 5);
$wrong = 0;
for ($k = 0; $k < 6; $k++) { run("UPDATE login_codes SET created_at = created_at - INTERVAL 2 MINUTE"); run("DELETE FROM rate_hits WHERE k NOT LIKE 'wrong|%'"); api('POST', '/auth/code', null, ['phone' => '09121110003']); for ($i = 0; $i < 4; $i++) if ((api('POST', '/auth/verify', null, ['phone' => '09121110003', 'code' => '000001'])['j']['error'] ?? '') === 'wrong_code') $wrong++; }
t('guessing code after code stops after a dozen', $wrong <= 12, $wrong);
calm();
t('the reviewers\' sample code 12345 opens nothing', api('POST', '/auth/verify', null, ['phone' => '09000000000', 'code' => '12345'])['s'] === 401);

h2('Devices and leaving');
$O = login('09120000001', 'own1');
$oid = (int)one("SELECT id FROM users WHERE phone = '09120000001'");
$O2 = login('09120000001', 'own2');
t('a sign-in on a new phone is told to the owner', (int)one("SELECT COUNT(*) FROM messages WHERE user_id = ? AND title LIKE '%دستگاه جدید%'", [$oid]) === 1);
t('deleting the account needs a code from the number', api('DELETE', '/account', $O2)['s'] === 428 && one('SELECT deleted_at FROM users WHERE id = ?', [$oid]) === null);
t('… a wrong one doesn\'t do', api('DELETE', '/account', $O2, ['code' => '111111'])['s'] >= 400 && one('SELECT deleted_at FROM users WHERE id = ?', [$oid]) === null);
$D = login('09121110009');
calm(); api('POST', '/auth/code', null, ['phone' => '09121110009']);
t('… the right one does', api('DELETE', '/account', $D, ['code' => code_for('09121110009')])['s'] === 200 && api('GET', '/me', $D)['s'] === 401);

// ═════════ a shop, its team, its data ═════════
$chk = hash('sha256', $KEY . 'inzo-sync-check');
api('PUT', '/sync/key', $O, ['check' => $chk, 'key' => base64_encode($KEY)]);
$own = luhn('603799751234567'); $evil = luhn('621986100000001');
$settings = ['cardNumber' => $own, 'cardHolder' => 'صاحب', 'sheba' => '', 'botTokens' => ['bl' => 'SECRET-BOT'], 'welcomeMsg' => 'خوش اومدی', 'hiddenMsgs' => ['m0'], 'proxies' => [], 'personal' => false];
push($O, 'settings', 'main', $settings);
push($O, 'customer', 'ig:c1', ['id' => 'ig:c1', 'name' => 'مشتری', 'phone' => '09351234567', 'address' => 'تهران، خیابان یک', 'postal' => '1234567890', 'note' => '']);
push($O, 'product', 'p1', ['id' => 'p1', 'name' => 'کفش', 'price' => 900, 'cost' => 500, 'stock' => ['' => 10]]);
push($O, 'order', 'o1', ['id' => 'o1', 'number' => 1, 'customerId' => 'ig:c1', 'items' => [['productId' => 'p1', 'name' => 'کفش', 'price' => 900, 'qty' => 1, 'cost' => 500]], 'status' => 'pending', 'shipPhone' => '09351234567', 'shipAddress' => 'تهران، خیابان یک', 'shipPostal' => '1234567890', 'by' => 'o' . $oid]);
$inv = function (string $phone, string $role, array $perms, string $name) use ($O): array {
    calm();
    api('POST', '/team/invite', $O, ['phone' => $phone, 'name' => $name, 'role' => $role, 'perms' => $perms]);
    $id = (int)one("SELECT id FROM team_members WHERE phone = ? AND status = 'invited' ORDER BY id DESC LIMIT 1", [$phone]);
    $t = login($phone, 'dev' . $phone);
    api('POST', '/team/accept', $t, ['id' => 'm' . $id]);
    return [$t, $id];
};
[$M, $mid] = $inv('09120000002', 'operator', ['reply', 'orders'], 'اپراتور');
[$S, $sid] = $inv('09120000003', 'stock', ['stock'], 'انباردار');
[$C, $cid] = $inv('09120000004', 'content', ['publish'], 'محتوا');
[$A, $aid] = $inv('09120000005', 'admin', [], 'مدیر');

h2('What a member\'s phone is given');
$p = pull($M);
t('the operator can still work: settings, products, orders, customers come', isset($p['settings|main'], $p['product|p1'], $p['order|o1'], $p['customer|ig:c1']), array_keys($p));
t('customers\' phone and address aren\'t on their phone', $p['customer|ig:c1']['phone'] === '' && $p['customer|ig:c1']['address'] === '' && $p['order|o1']['shipPhone'] === '' && $p['order|o1']['shipAddress'] === '', $p['customer|ig:c1']);
t('purchase prices aren\'t either', !isset($p['product|p1']['cost']) && !isset($p['order|o1']['items'][0]['cost']));
t('bot tokens go only to whoever answers customers', ($p['settings|main']['botTokens']['bl'] ?? '') === 'SECRET-BOT' && empty(pull($S)['settings|main']['botTokens']));
t('the owner gets everything', pull($O)['customer|ig:c1']['phone'] === '09351234567' && pull($O)['product|p1']['cost'] === 500);
t('the manager sees numbers', pull($A)['customer|ig:c1']['phone'] === '09351234567');

run("DELETE FROM flags WHERE k = 'shield_$oid'"); $head = (int)api('GET', '/sync?since=0', $O)['j']['head'];
$p = pull($M, $head);
t('phones that already hold the numbers from before are given them again, blank', ($p['customer|ig:c1']['phone'] ?? 'x') === '' && !isset($p['product|p1']['cost']), $p);
t('… once', pull($M, (int)api('GET', '/sync?since=0', $O)['j']['head']) === []);

h2('What a member\'s phone may change (with an app someone has tampered with)');
$x = pull($M)['settings|main'];
$r = push($M, 'settings', 'main', ['cardNumber' => $evil, 'welcomeMsg' => 'هک'] + $x);
t('the shop\'s card stays the shop\'s', stored($oid, 'settings', 'main')['cardNumber'] === $own && stored($oid, 'settings', 'main')['welcomeMsg'] === 'خوش اومدی', $r['j']);
t('… their app isn\'t stuck: it\'s answered, and given the real one again', ($r['j']['ok'] ?? []) === ['settings|main'] && pull($M, (int)one("SELECT rev - 1 FROM sync_items WHERE user_id = $oid AND kind = 'settings'"))['settings|main']['cardNumber'] === $own);
push($A, 'settings', 'main', ['cardNumber' => $evil, 'botTokens' => ['bl' => 'x'], 'welcomeMsg' => 'سلام تازه'] + $settings);
$s = stored($oid, 'settings', 'main');
t('the manager changes the texts, never the card or the tokens', $s['welcomeMsg'] === 'سلام تازه' && $s['cardNumber'] === $own && $s['botTokens']['bl'] === 'SECRET-BOT', $s);
push($A, 'settings', 'main', ['welcomeMsg' => 'واریز به ' . implode(' ', str_split($evil, 4))] + $settings);
t('… and can\'t hide another card in a text', stored($oid, 'settings', 'main')['welcomeMsg'] === 'سلام تازه' && (int)one("SELECT COUNT(*) FROM team_audit WHERE owner_id = $oid AND action = 'foreign_card'") >= 1);
push($A, 'settings', 'main', ['welcomeMsg' => 'واریز به ' . $own] + $settings);
t('… the shop\'s own card in a text is fine', str_contains(stored($oid, 'settings', 'main')['welcomeMsg'], $own));
push($M, 'customer', 'ig:c1', ['note' => 'خوش‌حساب'] + pull($M)['customer|ig:c1']);
$s = stored($oid, 'customer', 'ig:c1');
t('a note on a customer is kept and their number isn\'t wiped', $s['note'] === 'خوش‌حساب' && $s['phone'] === '09351234567', $s);
push($M, 'customer', 'ig:c1', null);
t('… nor the customer deleted', stored($oid, 'customer', 'ig:c1') !== null);
$o = pull($M)['order|o1'];
push($M, 'order', 'o1', ['status' => 'paid', 'tracking' => 'T1'] + $o);
$s = stored($oid, 'order', 'o1');
t('no «paid» without the receipts permission; address and cost stay', $s['status'] === 'pending' && $s['tracking'] === 'T1' && $s['shipAddress'] !== '' && ($s['items'][0]['cost'] ?? 0) === 500 && $s['by'] === 'o' . $oid, $s);
push($M, 'order', 'o1', ['status' => 'canceled'] + $o);
t('a canceled order is written in the team log', stored($oid, 'order', 'o1')['status'] === 'canceled' && (int)one("SELECT COUNT(*) FROM team_audit WHERE owner_id = $oid AND action = 'order_cancel'") === 1);
push($M, 'order', 'o1', null);
t('an order isn\'t deleted by a member', stored($oid, 'order', 'o1') !== null);
push($M, 'order', 'o2', ['id' => 'o2', 'number' => 2, 'items' => [['productId' => 'p1', 'name' => 'کفش', 'price' => 900, 'qty' => 1]], 'status' => 'pending', 'shipPhone' => '09301112233', 'by' => 'o' . $oid]);
$s = stored($oid, 'order', 'o2');
t('a member\'s new order: signed as theirs, with the real cost', $s['by'] === 'm' . $mid && $s['items'][0]['cost'] === 500, $s);
t('… and they keep seeing the number they typed', pull($M)['order|o2']['shipPhone'] === '09301112233');
push($M, 'order', 'o3', ['id' => 'o3', 'number' => 3, 'items' => [], 'status' => 'pending', 'by' => 'ai']); push($M, 'order', 'o4', ['id' => 'o4', 'number' => 4, 'items' => [], 'status' => 'pending', 'by' => 'site', 'siteCode' => 'NOSUCH']);
t('… the smart seller\'s keeps its mark; a made-up site order doesn\'t', stored($oid, 'order', 'o3')['by'] === 'ai' && stored($oid, 'order', 'o4')['by'] === 'm' . $mid);
push($M, 'product', 'p1', ['id' => 'p1', 'name' => 'ارزون', 'price' => 1, 'stock' => ['' => 9]]);
$s = stored($oid, 'product', 'p1');
t('an order takes stock down, but doesn\'t change a price', $s['price'] === 900 && $s['stock'][''] === 9 && $s['cost'] === 500, $s);
push($M, 'product', 'p1', null); push($M, 'product', 'px', ['id' => 'px', 'name' => 'x', 'price' => 1]);
t('… nor delete or add a product', stored($oid, 'product', 'p1') !== null && stored($oid, 'product', 'px') === null);
push($S, 'product', 'p1', ['price' => 950] + pull($S)['product|p1']);
t('the stock keeper does', stored($oid, 'product', 'p1')['price'] === 950);
push($S, 'order', 'o9', ['id' => 'o9', 'status' => 'paid']); push($S, 'reply', 'r1', ['id' => 'r1', 'text' => 'x']); push($M, 'site', 'main', ['name' => 'x']);
t('kinds that aren\'t their work don\'t get in', stored($oid, 'order', 'o9') === null && stored($oid, 'reply', 'r1') === null && stored($oid, 'site', 'main') === null);
push($M, 'reply', 'r2', ['id' => 'r2', 'text' => 'کارت: ' . $evil]);
t('a ready reply with another card doesn\'t either', stored($oid, 'reply', 'r2') === null);
api('POST', '/sync', $M, ['items' => [['k' => 'customer', 'id' => 'ig:c1', 'd' => base64_encode(random_bytes(60))]]]);
t('garbage in place of an item is refused', stored($oid, 'customer', 'ig:c1') !== null);
push($A, 'settings', 'main', ['hiddenMsgs' => ['m0', 'm1']] + $settings);
t('messages aren\'t taken away without «پاک کردن» — not even by the manager', stored($oid, 'settings', 'main')['hiddenMsgs'] === ['m0']);
t('… a manager from before has it off too', !in_array('delete', api('GET', '/team', $A)['j']['perms'], true) && in_array('settings', api('GET', '/team', $A)['j']['perms'], true));
api('POST', '/team/update', $O, ['id' => 'm' . $aid, 'role' => 'admin', 'perms' => ['delete']]);
push($A, 'settings', 'main', ['hiddenMsgs' => ['m0', 'a', 'b', 'c', 'd', 'e']] + $settings);
t('with it on they are, it\'s logged, and many in a row reach the owner', count(stored($oid, 'settings', 'main')['hiddenMsgs']) === 6 && (int)one("SELECT COUNT(*) FROM team_audit WHERE owner_id = $oid AND action = 'msg_delete'") === 5 && (int)one("SELECT COUNT(*) FROM messages WHERE user_id = $oid AND title LIKE '%پاک شد%'") === 1);
$rev = (int)api('GET', '/sync?since=0', $M)['j']['head'];
api('POST', '/team/update', $O, ['id' => 'm' . $mid, 'perms' => ['reply', 'orders', 'customerPhone']]);
t('a permission given: the numbers come by themselves', (pull($M, $rev)['customer|ig:c1']['phone'] ?? '') === '09351234567');
api('POST', '/team/update', $O, ['id' => 'm' . $mid, 'perms' => ['reply', 'orders']]);
t('… and taken: they go', (pull($M, $rev)['customer|ig:c1']['phone'] ?? 'x') === '');
push($M, 'note', 'n1', ['id' => 'n1', 'c' => 'ig:conv1', 't' => 'سلام', 'b' => 'o' . $oid, 'a' => 1]);
t('a team note can\'t be written in someone else\'s name', stored($oid, 'note', 'n1')['b'] === 'm' . $mid);
t('only the owner lets a new device in', api('GET', '/sync/pair?code=123456', $M)['s'] === 403 && api('POST', '/sync/pair/seal', $M, ['code' => '1', 'sealed' => str_repeat('A', 80)])['s'] === 403 && api('POST', '/sync/wipe', $A)['s'] === 403);

// ═════════ Instagram ═════════
h2('Instagram: whose page');
$V = login('09120000007'); $vid = (int)one("SELECT id FROM users WHERE phone = '09120000007'");
run("UPDATE users SET zernio_profile_id = 'prof-own' WHERE id = ?", [$oid]); run("UPDATE users SET zernio_profile_id = 'prof-bad' WHERE id = ?", [$vid]);
run("INSERT INTO social_accounts (user_id, platform, zernio_account_id, username, status, connected_at) VALUES (?, 'instagram', 'ACC-OWN', 'shop', 'active', NOW())", [$oid]);
mock(['calls' => [], 'accounts' => [['_id' => 'ACC-OWN', 'profileId' => 'prof-own', 'platform' => 'instagram', 'username' => 'shop'], ['_id' => 'ACC-NEW', 'profileId' => 'prof-bad', 'platform' => 'instagram', 'username' => 'newpage']],
    'autos' => [['id' => 'auto-own-1', 'profileId' => 'prof-own', 'accountId' => 'ACC-OWN']], 'convs' => [['id' => 'conv1', 'accountId' => 'ACC-OWN', 'participantId' => 'u1', 'participantName' => 'ف'], ['id' => 'conv2', 'accountId' => 'ACC-OWN', 'participantId' => 'u2', 'participantName' => 'ق']],
    'posts' => ['postown1' => ['profileId' => 'prof-own'], 'postnone1' => ['x' => 1]]]);
$PAY = 'http://127.0.0.1:8102';
api('POST', '/social/connect', $V, ['platform' => 'instagram']);
$st = (string)one('SELECT state FROM social_states WHERE user_id = ?', [$vid]);
$r = req('GET', "$PAY/social?s=$st&accountId=ACC-OWN&username=shop");
t('writing another shop\'s page id in the address takes nothing', (int)one("SELECT user_id FROM social_accounts WHERE zernio_account_id = 'ACC-OWN'") === $oid && str_contains($r['raw'], 'انجام نشد'));
api('POST', '/social/connect', $V, ['platform' => 'instagram']);
$st = (string)one('SELECT state FROM social_states WHERE user_id = ?', [$vid]);
$r = req('GET', "$PAY/social?s=$st&accountId=ACC-NEW");
t('one\'s own page: first asks, showing which Inzo account', str_contains($r['raw'], '۰۹۱۲***') && str_contains($r['raw'], '@newpage') && !one("SELECT 1 FROM social_accounts WHERE zernio_account_id = 'ACC-NEW'"), mb_substr($r['raw'], -900));
preg_match('/name="k" value="([^"]+)"/', $r['raw'], $k);
t('… a «yes» without that page\'s key isn\'t one', !str_contains(req('POST', "$PAY/social?s=$st", ['__form' => 1, 'ok' => '1', 'k' => 'x'])['raw'], 'وصل شد'));
req('POST', "$PAY/social?s=$st", ['__form' => 1, 'ok' => '1', 'k' => $k[1] ?? '']);
t('… and «yes» connects it', (int)one("SELECT user_id FROM social_accounts WHERE zernio_account_id = 'ACC-NEW' AND status = 'active'") === $vid);
api('POST', '/social/connect', $V, ['platform' => 'instagram']);
$st = (string)one('SELECT state FROM social_states WHERE user_id = ?', [$vid]);
run("UPDATE social_accounts SET status = 'removed' WHERE zernio_account_id = 'ACC-NEW'");
$r = req('GET', "$PAY/social?s=$st&accountId=ACC-NEW"); preg_match('/name="k" value="([^"]+)"/', $r['raw'], $k);
req('POST', "$PAY/social?s=$st", ['__form' => 1, 'ok' => '0', 'k' => $k[1] ?? '']);
t('… «no» gives the access back', in_array(['DELETE', '/accounts/ACC-NEW'], array_map(fn($c) => [$c[0], $c[1]], mock()['calls']), true) && !one("SELECT 1 FROM social_accounts WHERE zernio_account_id = 'ACC-NEW' AND status = 'active'"));
run("UPDATE social_accounts SET status = 'active' WHERE zernio_account_id = 'ACC-NEW'");
t('a member isn\'t told the page\'s id', !str_contains(api('GET', '/social', $M)['raw'], 'ACC-OWN') && str_contains(api('GET', '/social', $O)['raw'], 'ACC-OWN'));

h2('Instagram: other shops\' things');
api('GET', '/social/conversations?platform=instagram', $O);
$before = count(mock()['calls']);
t('another shop\'s chat doesn\'t open, even with its id', api('GET', '/social/messages?platform=instagram&conv=conv1', $V)['s'] === 404 && api('POST', '/social/send', $V, ['platform' => 'instagram', 'conv' => 'conv1', 'text' => 'x'])['s'] === 404 && count(mock()['calls']) === $before);
foreach (['..', '.', "a b", "x\ny"] as $w) $bad1[] = api('GET', '/social/messages?platform=instagram&conv=' . rawurlencode($w), $O)['s'];
t('ids that could bend the address are refused', array_unique($bad1) === [422], $bad1);
t('another shop\'s smart DM can\'t be changed or deleted', api('DELETE', '/social/automations/auto-own-1', $V)['s'] === 404 && api('PATCH', '/social/automations/auto-own-1', $V, ['active' => false])['s'] === 404);
t('… one\'s own can', api('PATCH', '/social/automations/auto-own-1', $O, ['active' => false])['s'] === 200);
t('another shop\'s scheduled post stays', api('PATCH', '/social/scheduled/postown1', $V, ['at' => gmdate('c', time() + 86400)])['s'] === 404 && api('DELETE', '/social/scheduled/postown1', $V)['s'] === 404 && api('DELETE', '/social/scheduled/postnone1', $V)['s'] === 404);

h2('Instagram: the team');
push($O, 'settings', 'main', ['cardNumber' => luhn('610433771234567')] + stored($oid, 'settings', 'main')); push($O, 'settings', 'main', ['cardNumber' => $own] + stored($oid, 'settings', 'main'));
t('a new card for the shop is told to the owner', (int)one("SELECT COUNT(*) FROM messages WHERE user_id = $oid AND title LIKE '%عوض شد%'") === 2);
push($O, 'conv', 'ig:conv2', ['as' => 'm' . $aid]);
$l = fn($t) => array_column(api('GET', '/social/conversations?platform=instagram', $t)['j']['list'] ?? [], 'id');
t('the owner sees both chats, the operator not the one given to someone else', $l($O) === ['conv1', 'conv2'] && $l($M) === ['conv1'], [$l($O), $l($M)]);
t('… whoever it was given to does', $l($A) === ['conv1', 'conv2']);
t('… the stock keeper sees none', $l($S) === [] && api('GET', '/social/messages?platform=instagram&conv=conv1', $S)['s'] === 403);
t('that chat is closed to the operator by address too', api('GET', '/social/messages?platform=instagram&conv=conv2', $M)['s'] === 403 && api('POST', '/social/send', $M, ['platform' => 'instagram', 'conv' => 'conv2', 'text' => 'x'])['s'] === 403 && api('POST', '/social/enrich', $M, ['platform' => 'instagram', 'convs' => ['conv2']])['s'] === 403);
run("INSERT INTO social_events (user_id, platform, kind, zid, data, created_at) VALUES ($oid, 'instagram', 'message', 'z1', '{\"conv\":\"conv2\",\"participant\":\"u2\",\"text\":\"محرمانه\"}', NOW()), ($oid, 'instagram', 'message', 'z2', '{\"conv\":\"conv2-alias\",\"participant\":\"u2\",\"text\":\"محرمانه\"}', NOW()), ($oid, 'instagram', 'message', 'z3', '{\"conv\":\"conv1\",\"participant\":\"u1\",\"text\":\"باز\"}', NOW())");
$e = api('GET', '/social/events?after=0', $M);
t('its new messages don\'t reach them either (also under the chat\'s other id)', !str_contains($e['raw'], 'محرمانه') && str_contains($e['raw'], 'باز') && count($e['j']['list']) === 3, $e['j']);
push($M, 'conv', 'ig:conv2', ['as' => 'm' . $mid]); push($M, 'conv', 'ig:conv2', null);
t('… and writing their own name on it doesn\'t open it', stored($oid, 'conv', 'ig:conv2')['as'] === 'm' . $aid && api('GET', '/social/messages?platform=instagram&conv=conv2', $M)['s'] === 403);
push($M, 'conv', 'ig:conv1', ['as' => 'm' . $mid]);
t('a chat of nobody\'s they may take', stored($oid, 'conv', 'ig:conv1')['as'] === 'm' . $mid);
$send = fn($t, $x) => api('POST', '/social/send', $t, ['platform' => 'instagram', 'conv' => 'conv1', 'text' => $x]);
t('answering works', $send($M, 'سلام، بفرمایید')['s'] === 200);
$fa = strtr($evil, array_combine(range(0, 9), ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹']));
t('another card isn\'t sent: plain, spaced, Persian, line by line', array_unique([$send($M, $evil)['s'], $send($M, implode(' ', str_split($evil, 4)))['s'], $send($M, 'به این بزن ' . $fa)['s'], $send($M, implode("\n", mb_str_split($fa, 4)))['s'], $send($A, implode('_', str_split($evil)))['s']]) === [403]);
t('the shop\'s own card is; so is a tracking number', $send($M, 'کارت: ' . $own)['s'] === 200 && $send($M, 'کد رهگیری پست: 123456789012345678901234')['s'] === 200);
t('the owner sends what they like', $send($O, $evil)['s'] === 200);
t('… and hears about it', (int)one("SELECT COUNT(*) FROM messages WHERE user_id = $oid AND title LIKE '%غریبه%'") >= 1);
t('nor through a caption, a comment, a welcome or a smart DM', api('POST', '/social/publish', $C, ['kind' => 'post', 'media' => [['url' => 'https://x.ir/a.jpg']], 'caption' => $evil])['s'] === 403 && api('POST', '/social/comments/reply', $M, ['postId' => 'p', 'commentId' => 'c', 'text' => $evil])['s'] === 403
    && api('POST', '/social/settings', $A, ['platform' => 'instagram', 'welcomeOn' => true, 'welcomeText' => $evil])['s'] === 403 && api('POST', '/social/automations', $A, ['dms' => ['x ' . $evil], 'postId' => 'next'])['s'] === 403 && api('PUT', '/social/icebreakers', $A, ['list' => [['q' => 'a', 'a' => $evil]]])['s'] === 403);
t('the content maker publishes, and does nothing else', api('POST', '/social/publish', $C, ['kind' => 'post', 'media' => [['url' => 'https://x.ir/a.jpg']], 'caption' => 'سلام'])['s'] === 200 && $send($C, 'x')['s'] === 403 && api('POST', '/social/automations', $C, ['dms' => ['x']])['s'] === 403 && $l($C) === []);
// the table of routes: a member with nothing gets nothing; a new route is closed until someone opens it
[$N] = $inv('09120000006', 'operator', [], 'هیچ');
$src = (string)file_get_contents("$root/inzo/lib/social.php") . file_get_contents("$root/inzo/lib/meta.php");
preg_match_all("~'(/social/[a-z/]+)'~", $src, $mm);
$open = [];
foreach (array_unique($mm[1]) as $path) foreach (['GET', 'POST', 'PUT', 'PATCH', 'DELETE'] as $me) {
    $r = api($me, $path . ($me === 'GET' ? '?platform=instagram&conv=conv1&msg=m&username=x' : ''), $N, $me === 'GET' ? null : ['platform' => 'instagram', 'conv' => 'conv1', 'text' => 'x']);
    if ($r['s'] < 400 && !in_array("$me $path", ['GET /social/conversations', 'GET /social/events'], true)) $open[] = "$me $path";
}
t('a member with no permission: every /social address is closed (' . count(array_unique($mm[1])) . ' addresses × 5)', $open === [], $open);
t('… unknown ones too', api('POST', '/social/something-new', $M)['s'] === 403);

h2('The shop\'s website');
$site = ['name' => 'فروشگاه', 'card' => ['number' => $own, 'holder' => 'صاحب'], 'cod' => true, 'products' => [['id' => 'p1', 'name' => 'کفش', 'price' => 900, 'stock' => ['' => 5]]]];
t('the owner publishes', api('PUT', '/shop', $O, ['sub' => 'myshop', 'data' => $site])['s'] === 200);
t('the manager may too', api('PUT', '/shop', $A, ['sub' => 'myshop', 'data' => ['name' => 'فروشگاه نو', 'card' => ['number' => $evil, 'holder' => 'من']] + $site])['s'] === 200);
$d = json_decode((string)one("SELECT data FROM shops WHERE owner_id = $oid"), true);
t('… but the card stays the owner\'s', $d['card']['number'] === $own && $d['name'] === 'فروشگاه نو', $d['card']);
t('… and it isn\'t written elsewhere on the site', api('PUT', '/shop', $A, ['sub' => 'myshop', 'data' => ['tagline' => 'کارت ' . $evil] + $site])['s'] === 403);
t('… nor the address changed or the site taken down', api('PUT', '/shop', $A, ['sub' => 'othername', 'data' => $site])['s'] === 403 && api('DELETE', '/shop', $A)['s'] === 403);
run("INSERT INTO shop_orders (owner_id, code, data, created_at, status, who) VALUES ($oid, 'AB12CD', ?, NOW(), 'new', '')", [json_encode(['name' => 'خریدار', 'phone' => '09367778899', 'address' => 'شیراز، کوچه دو', 'postal' => '9876543210', 'items' => [], 'total' => 900], JSON_UNESCAPED_UNICODE)]);
$g = api('GET', '/shop/orders', $M)['j']['list'][0]['data'] ?? [];
t('a site order reaches the operator without the buyer\'s number', ($g['phone'] ?? '') === '0936•••8899' && $g['address'] === '', $g);
push($M, 'order', 'o5', ['id' => 'o5', 'number' => 5, 'items' => [], 'status' => 'pending', 'siteCode' => 'AB12CD', 'by' => 'site', 'shipPhone' => $g['phone'], 'shipAddress' => '', 'shipPostal' => '']);
push($M, 'customer', 'site:0936•••8899', ['id' => 'site:0936•••8899', 'name' => 'خریدار', 'phone' => $g['phone'], 'address' => '', 'postal' => '']);
$s = stored($oid, 'order', 'o5');
t('… and the shop still has it', $s['shipPhone'] === '09367778899' && $s['shipAddress'] === 'شیراز، کوچه دو' && stored($oid, 'customer', 'site:0936•••8899')['phone'] === '09367778899' && pull($M)['order|o5']['shipPhone'] === '', $s);
// the shop's own online gateway (24-12)
$SHOP = 'http://127.0.0.1:8104/myshop';
$buy = fn(string $pay, int $qty = 1) => req('POST', "$SHOP/order", ['__form' => 1, 'name' => 'خریدار نو', 'phone' => '09351110000', 'address' => 'تهران، خیابان یک، پلاک دو', 'pay' => $pay, 'items' => json_encode([['id' => 'p1', 'qty' => $qty]])]);
$left = fn() => json_decode((string)one("SELECT data FROM shops WHERE owner_id = $oid"), true)['products'][0]['stock'][''];
$site['products'][0]['price'] = 900000;
api('PUT', '/shop', $O, ['sub' => 'myshop', 'data' => $site]);
$was = $left();
t('no gateway → no online payment', $buy('online')['s'] === 422 && $left() === $was);
t('a member can\'t put a gateway on the shop', api('PUT', '/shop/gate', $A, ['gate' => 'zibal', 'merchant' => 'goodmerchant1234'])['s'] === 403 && api('DELETE', '/shop/gate', $A)['s'] === 403);
t('a code the gateway doesn\'t know isn\'t taken', api('PUT', '/shop/gate', $O, ['gate' => 'zibal', 'merchant' => 'wrongmerchant1234'])['s'] === 422 && api('PUT', '/shop/gate', $O, ['gate' => 'zibal', 'merchant' => 'zibal'])['s'] === 422);
$r = api('PUT', '/shop/gate', $O, ['gate' => 'zibal', 'merchant' => 'goodmerchant1234']);
t('the owner\'s is, and only its end is ever shown', $r['s'] === 200 && $r['j']['gate']['tail'] === '1234' && !str_contains(api('GET', '/shop', $O)['raw'], 'goodmerchant') && !str_contains((string)one("SELECT merchant FROM shop_gates WHERE owner_id = $oid"), 'goodmerchant'), $r);
$b = $buy('online', 2);
$c1 = (string)($b['j']['code'] ?? '');
$tr = (string)one("SELECT pay_track FROM shop_orders WHERE code = '$c1'");
t('an online order goes to the bank and holds its stock', str_starts_with((string)($b['j']['pay'] ?? ''), 'https://gateway.zibal.ir/start/') && $left() === $was - 2, $b);
$list = fn() => array_column(api('GET', '/shop/orders', $O)['j']['list'] ?? [], null, 'code');
t('… the shop isn\'t told before it\'s paid', !isset($list()[$c1]));
t('… a made-up return address is nothing', req('GET', "$SHOP/paid?c=$c1&trackId=1&success=1")['s'] === 404 && one("SELECT pay_state FROM shop_orders WHERE code = '$c1'") === 'wait');
$ms = function (array $add) { $s = json_decode((string)file_get_contents($GLOBALS['tmp'] . '/mock.json'), true) ?: []; file_put_contents($GLOBALS['tmp'] . '/mock.json', json_encode($add + $s)); };
$ms(['down' => true]);
$r = req('GET', "$SHOP/paid?c=$c1&trackId=$tr&success=1");
t('… the gateway doesn\'t answer: nobody says paid or not', str_contains($r['raw'], 'در حال بررسی') && one("SELECT pay_state FROM shop_orders WHERE code = '$c1'") === 'wait');
$ms(['down' => false, 'paid' => [$tr => 2 * 900000 * 10]]);
$r = req('GET', "$SHOP/paid?c=$c1&trackId=$tr&success=0");
$o = $list()[$c1]['data'] ?? [];
t('… paid: the server heard it from the gateway', str_contains($r['raw'], 'پرداختت انجام شد') && ($o['payRef'] ?? '') === "REF$tr" && ($o['pay'] ?? '') === 'online' && $left() === $was - 2, $o);
req('GET', "$SHOP/paid?c=$c1&trackId=$tr&success=1");
t('… looking again changes nothing', count($list()) === count(array_unique(array_keys($list()))) && $left() === $was - 2);
push($M, 'order', 'o6', ['id' => 'o6', 'number' => 6, 'items' => [], 'status' => 'pending', 'siteCode' => $c1, 'by' => 'site', 'payRef' => 'mine']);
$s = stored($oid, 'order', 'o6');
t('… it\'s paid in the app too, with the bank\'s own number, whoever\'s phone brings it', $s['status'] === 'paid' && $s['payRef'] === "REF$tr", $s);
push($M, 'order', 'o7', ['id' => 'o7', 'number' => 7, 'items' => [], 'status' => 'paid', 'siteCode' => 'AB12CD', 'by' => 'site']);
t('… a card-to-card one isn\'t', stored($oid, 'order', 'o7')['status'] === 'pending');
$c2 = (string)$buy('online')['j']['code'];
$tr2 = (string)one("SELECT pay_track FROM shop_orders WHERE code = '$c2'");
$r = req('GET', "$SHOP/paid?c=$c2&trackId=$tr2&success=1");
t('not paid: the stock is back and the buyer\'s details are gone', str_contains($r['raw'], 'پرداخت انجام نشد') && $left() === $was - 2 && one("SELECT data FROM shop_orders WHERE code = '$c2'") === null);
$ms(['paid' => [$tr => 18000000, $tr2 => 9000000]]);
t('… paid after that isn\'t taken (the gateway gives it back)', str_contains(req('GET', "$SHOP/paid?c=$c2&trackId=$tr2&success=1")['raw'], 'پرداخت انجام نشد') && $left() === $was - 2);
$c3 = (string)$buy('online')['j']['code'];
$tr3 = (string)one("SELECT pay_track FROM shop_orders WHERE code = '$c3'");
$ms(['paid' => [$tr3 => 10000]]);
t('a smaller amount isn\'t the price', str_contains(req('GET', "$SHOP/paid?c=$c3&trackId=$tr3&success=1")['raw'], 'پرداخت انجام نشد'));
$c4 = (string)$buy('online')['j']['code'];
$c5 = (string)$buy('online')['j']['code'];
t('tries again: only the last try holds stock', one("SELECT pay_state FROM shop_orders WHERE code = '$c4'") === 'fail' && $left() === $was - 3);
$c4 = $c5;
run("UPDATE shop_orders SET created_at = DATE_SUB(created_at, INTERVAL 40 MINUTE) WHERE code = '$c4'");
$list();
t('never came back from the bank: the stock is back by itself', one("SELECT pay_state FROM shop_orders WHERE code = '$c4'") === 'fail' && $left() === $was - 2);
api('PUT', '/shop/gate', $O, ['on' => false]);
t('switched off: no more online orders', $buy('online')['s'] === 422 && !str_contains(req('GET', "$SHOP/")['raw'], '"online":true'));
t('ZarinPal\'s code has its own form', api('PUT', '/shop/gate', $O, ['gate' => 'zarinpal', 'merchant' => 'good'])['s'] === 422);
t('the owner takes it off', api('DELETE', '/shop/gate', $O)['s'] === 200 && one("SELECT COUNT(*) FROM shop_gates WHERE owner_id = $oid") == 0);
t('Inzo to Inzo: only whoever answers customers', api('POST', '/net/send', $S, ['link' => 1, 'body' => 'eA=='])['s'] === 403 && api('POST', '/net/delete', $M, ['id' => 1])['s'] === 403);
h2('Cards in photos, voices and pieces');
run('DELETE FROM rate_hits'); run('DELETE FROM team_digits');
$parts = str_split($evil, 4); $codes = [];
foreach ($parts as $x) $codes[] = $send($M, $x)['s'];
t('a card in four messages: the last one doesn\'t go', $codes === [200, 200, 200, 403], $codes);
t('… the owner is told, and nothing is kept readable', (int)one("SELECT COUNT(*) FROM team_audit WHERE owner_id = $oid AND detail LIKE '%pieces'") === 1 && !str_contains((string)one('SELECT GROUP_CONCAT(digits) FROM team_digits'), $parts[1]));
run('DELETE FROM team_digits'); $codes = [];
foreach (str_split($own, 4) as $x) $codes[] = $send($M, $x)['s'];
t('… the shop\'s own card in pieces is fine', $codes === [200, 200, 200, 200], $codes);
run('DELETE FROM team_digits'); $codes = [];
foreach ($parts as $x) $codes[] = $send($O, $x)['s'];
t('… and the owner isn\'t held back', $codes === [200, 200, 200, 200], $codes);
$im = imagecreatetruecolor(40, 40); ob_start(); imagejpeg($im); $jpg = base64_encode((string)ob_get_clean());
$r = api('POST', '/team/look', $M, ['pic' => $jpg]);
t('a photo that can\'t be read says so', $r['s'] === 200 && $r['j']['read'] === false, $r['j']);
api('POST', '/team/hold', $M, ['mid' => 'm1', 'kind' => 'photo', 'tail' => '', 'customer' => 'مشتری', 'seen' => '6219', 'pic' => $jpg]);
$h = api('GET', '/team/holds', $O)['j']['list'] ?? [];
t('one that looks like a card waits, and the owner sees it', count($h) === 1 && $h[0]['pic'] === $jpg && $h[0]['who'] === 'اپراتور', $h);
t('… only the owner lets it go', api('POST', '/team/hold/decide', $M, ['id' => $h[0]['id'], 'ok' => 1])['s'] === 403 && api('POST', '/team/hold/decide', $A, ['id' => $h[0]['id'], 'ok' => 1])['s'] === 403 && api('POST', '/team/hold/decide', $V, ['id' => $h[0]['id'], 'ok' => 1])['s'] === 404);
api('POST', '/team/hold/decide', $O, ['id' => $h[0]['id'], 'ok' => 1]);
t('… the member\'s phone hears «yes», and the picture is gone from the server', (api('GET', '/team/holds', $M)['j']['list'][0]['state'] ?? '') === 'yes' && one('SELECT pic FROM team_holds LIMIT 1') === null);
api('POST', '/team/unread', $M, ['kind' => 'voice', 'customer' => 'مشتری']);
t('one that couldn\'t be read: the owner is told', (int)one("SELECT COUNT(*) FROM messages WHERE user_id = $oid AND title LIKE '%نتونست بخونه%'") === 1);

api('POST', '/team/revoke', $O, ['id' => 'm' . $mid]);
t('a removed member is out at once', !isset(pull($M)['order|o1']) && api('GET', '/social', $M)['j']['instagram'] === null);

h2('Payments on test');
$tok = 'tok' . bin2hex(random_bytes(8));
run("INSERT INTO checkouts (token, user_id, item, amount, status, authority, gateway, created_at) VALUES (?, ?, 'm1', 1000, 'pending', '55', 'zibal', NOW())", [$tok, $vid]);
$php = fn(string $c) => trim((string)shell_exec('INZO_TEST_DSN=' . escapeshellarg($env['INZO_TEST_DSN']) . ' php -r ' . escapeshellarg("require '$tmp/lib/bootstrap.php'; $c")));
t('a test payment buys nothing on the real site', $php("var_export(checkout_mark_paid('$tok', '1'));") === 'false' && one('SELECT status FROM checkouts WHERE token = ?', [$tok]) === 'failed');
$T = login('09120000009'); $tid = (int)one("SELECT id FROM users WHERE phone = '09120000009'"); $tok2 = $tok . 'b';
run("INSERT INTO checkouts (token, user_id, item, amount, status, authority, gateway, created_at) VALUES (?, ?, 'm1', 1000, 'pending', '56', 'zibal', NOW())", [$tok2, $tid]);
t('… except for Inzo\'s own test number', $php("var_export(checkout_mark_paid('$tok2', '1'));") === 'true');
run("INSERT INTO checkouts (token, user_id, item, amount, status, created_at) VALUES (?, ?, 'm1', 1000, 'review', NOW())", [$tok . 'c', $vid]);
t('card-to-card, looked at by a person, still works', $php("var_export(checkout_mark_paid('{$tok}c', 'C2C-7'));") === 'true');

h2('Addresses the server fetches');
$pub = fn(string $u) => $php('var_export(url_public(' . var_export($u, true) . ') !== null);') === 'true';
$no = array_filter(['http://1.1.1.1/', 'https://127.0.0.1/', 'https://10.0.0.5/', 'https://169.254.169.254/latest', 'https://192.168.1.1/', 'https://[::1]/', 'https://localhost/', 'https://u:p@1.1.1.1/', 'https://1.1.1.1:3306/', 'file:///etc/passwd', 'gopher://1.1.1.1/', 'https://0.0.0.0/', 'https://[::ffff:127.0.0.1]/'], $pub);
t('inside addresses and other protocols: no', $no === [], array_values($no));
t('the open internet: yes', $pub('https://1.1.1.1/x'));

h2('Private folders');
t('storage locks itself', str_contains((string)@file_get_contents("$tmp/storage/.htaccess"), 'Require all denied'));
unlink("$tmp/storage/.htaccess"); api('GET', '/config');
t('… again whenever the lock is missing', is_file("$tmp/storage/.htaccess"));
t('the voice test page is gone', req('GET', 'http://127.0.0.1:8103/asr-test.php')['s'] === 404);

h2('The admin panel');
$jar = ''; $ADM = 'http://127.0.0.1:8103/api.php?r=';
$adm = function (string $r, $b = null, ?string &$j = null) use (&$jar, $ADM) {
    $c = $j ?? $jar;
    $x = req($b === null ? 'GET' : 'POST', $ADM . $r, $b, ['X-Inzo' => '1', 'User-Agent' => 'T'] + ($c !== '' ? ['Cookie' => $c] : []), $h);
    foreach ($h as $l) if (preg_match('/^Set-Cookie: (inzo_admin=[^;]+)/i', $l, $m)) { if ($j !== null) $j = $m[1]; else $jar = $m[1]; }
    return $x;
};
run('DELETE FROM rate_hits');
$r = $adm('login', ['username' => 'boss', 'password' => 'correct horse battery']);
t('the owner signs in', $r['s'] === 200 && $r['j']['me']['must2fa'] === true, $r['j']);
t('… and sees nothing before two-step sign-in is on', $adm('data')['s'] === 403 && $adm('audit')['s'] === 403 && $adm('settings', ['notice' => 'x'])['s'] === 403);
$sec = $adm('twofaStart', [])['j']['secret'] ?? '';
$totp = fn(int $d = 0) => $php("require '$tmp/lib/totp.php'; echo totp_at('$sec', intdiv(time(), 30) + $d);");
$adm('twofaEnable', ['code' => $totp()]);
$d = $adm('data');
t('… then everything', $d['s'] === 200 && count($d['j']['users']) > 3 && count(array_filter($d['j']['security'], fn($x) => str_contains($x['t'], 'آزمایشی'))) >= 1, $d['j']['error'] ?? null);
t('turning it off needs the code too, not only the password', $adm('twofaDisable', ['password' => 'correct horse battery'])['s'] === 400);
foreach (['support', 'marketing', 'finance'] as $ro) $adm('saveAdmin', ['name' => $ro, 'username' => $ro, 'role' => $ro, 'password' => 'first password 1']);
$as = function (string $u) use ($adm): string { $j = 'x=1'; $adm('login', ['username' => $u, 'password' => 'first password 1'], $j); $adm('password', ['current' => 'first password 1', 'next' => 'second password 2'], $j); return $j; };
$js = $as('support'); $jm = $as('marketing'); $jf = $as('finance');
$j2 = 'x=1'; $adm('login', ['username' => 'support', 'password' => 'second password 2'], $j2);
calm(); api('POST', '/auth/code', null, ['phone' => '09121110077']);
$d = $adm('data', null, $js);
t('support doesn\'t see login codes', $d['s'] === 200 && array_filter(array_column($d['j']['codes'], 'code')) === [] && !str_contains($d['raw'], code_for('09121110077')));
$d = $adm('data', null, $jm);
t('marketing sees people without their numbers', $d['s'] === 200 && !preg_match('/09\d{9}/', $d['raw']) && str_contains($d['raw'], '•••'));
t('… and no shop\'s team', $adm('team', ['id' => $oid], $jm)['s'] === 403);
t('finance needs two steps too', $adm('data', null, $jf)['s'] === 403);
$adm('password', ['current' => 'second password 2', 'next' => 'third password 33'], $js);
t('a new password signs the other browsers out, not this one', $adm('data', null, $j2)['s'] === 401 && $adm('data', null, $js)['s'] === 200);
$s = 0; for ($i = 0; $i < 12; $i++) $s = req('POST', $ADM . 'login', ['username' => 'support', 'password' => 'nope'], ['X-Inzo' => '1'])['s'];
t('guessing passwords stops', $s === 429, $s);
run("DELETE FROM admin_log WHERE action = 'login_failed'"); run('DELETE FROM rate_hits');
$code = $totp();
$a = 'x=1'; $b = 'x=1';
$r1 = $adm('login', ['username' => 'boss', 'password' => 'correct horse battery', 'code' => $code], $a)['s']; $r2 = $adm('login', ['username' => 'boss', 'password' => 'correct horse battery', 'code' => $code], $b)['s'];
t('one two-step code opens the panel once', $r1 === 200 && $r2 === 401, [$r1, $r2]);

h2('The smart seller: whose turn it is, and what the AI sees');
file_put_contents("$tmp/seller-try.php", <<<'PHP'
<?php
require __DIR__ . '/lib/bootstrap.php';
foreach (['social', 'meta', 'seller'] as $x) if (is_file(__DIR__ . "/lib/$x.php")) require_once __DIR__ . "/lib/$x.php";
$uid = (int)$argv[1];
$acc = ['user_id' => $uid, 'id' => 0, 'zernio_account_id' => 'x'];
$r = [];
q('INSERT INTO seller_packs (user_id, data, updated_at) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE data = VALUES(data)', [$uid, json_encode(['store' => 's', 'facts' => '', 'maxOff' => 0, 'ships' => [], 'freeOver' => 0, 'tell' => false, 'mode' => 'buy', 'products' => []]), now()]);
$row = fn($c) => row('SELECT * FROM seller_chats WHERE user_id = ? AND conv = ?', [$uid, $c]);
// the app's seller spoke: two answers, echoes in the wrong order
seller_note_said($uid, 'c1', 'سلام، موجوده'); seller_note_said($uid, 'c1', "خلاصه\nجمع: ۱۰۰");
seller_on_dm($acc, 'c1', 'u1', true, 'سلام، موجوده'); seller_on_dm($acc, 'c1', 'u1', true, "خلاصه\nجمع: ۱۰۰");
$r['echo'] = $row('c1')['seller_at'] === null && count(seller_hist_open($row('c1')['hist'])) === 2;
// the shop itself wrote: out for half an hour, and a chat it had given to the seller is on the usual rules again
q('UPDATE seller_chats SET owner = "ai", handed = 1 WHERE user_id = ? AND conv = "c1"', [$uid]);
seller_on_dm($acc, 'c1', 'u1', true, 'خودم جواب می‌دم');
$r['shop'] = $row('c1')['seller_at'] !== null && $row('c1')['owner'] === null && (int)$row('c1')['handed'] === 0;
seller_on_dm($acc, 'c1', 'u1', false, 'قیمتش چنده؟', true);
$r['quiet'] = $row('c1')['why'] === 'shop wrote < 30 min';
q('UPDATE seller_chats SET seller_at = ? WHERE user_id = ? AND conv = "c1"', [date('Y-m-d H:i:s', time() - 1860), $uid]);
seller_on_dm($acc, 'c1', 'u1', false, 'قیمت این یکی چنده؟', true);
$r['why'] = $row('c1')['why'];
$r['back'] = $row('c1')['why'] !== 'shop wrote < 30 min' && $row('c1')['why'] !== 'shop took over';
$p = seller_prompt(['store' => 's', 'facts' => '', 'maxOff' => 0, 'ships' => [], 'freeOver' => 0, 'products' => []], [['w' => 'c', 't' => 'شمارم 09121234567 تهران خیابان آزادی کوچه گل پلاک ۴']]);
$r['mask'] = !str_contains($p, '0912') && !str_contains($p, 'کوچه گل') && str_contains($p, '[آدرس]');
// v74 (26-12): passwords, login codes and refusals (lib/ai/private_words.dart has the same rules)
$r['maskPassword'] = seller_mask('رمزش Pedram@1234 هست') === 'رمزش [رمز] هست' && seller_mask('پسورد اپل آیدی: hellokitty') === 'پسورد اپل آیدی: [رمز]' && seller_mask("رمز:\nabcdefgh\nمرسی") === "رمز:\n[رمز]\nمرسی";
$r['maskCode'] = seller_mask('کد تایید ۱۲۳۴۵ اومد') === 'کد تایید [رمز] اومد' && seller_mask('Your login code: 48219') === 'Your login code: [رمز]' && seller_mask('۴۸۲۱۹', true) === '[رمز]' && seller_mask('ali.r@gmail.com') === '[ایمیل]';
$r['maskLeavesTheRest'] = array_filter(['قرمز سایز ۴۲ دارید؟ ۴۵۰۰۰۰ تومن', 'کد رهگیری ۱۲۳۴۵۶۷۸', 'کد تخفیف OFF20', 'مدل iPhone15ProMax دارید', 'لینک https://x.com/Ab12Cd34', 'رمزارز ۲۰ تا'], fn($x) => seller_mask($x) !== $x) === [];
$r['refused'] = ai_refused('این مشخصات حساس اپل آیدی هست و نمی‌تونم انجام بدم') && ai_refused("I'm sorry, I can't assist with that request.") && ai_refused('به عنوان یک هوش مصنوعی اجازه ندارم') && !ai_refused('متأسفانه این رنگ موجود نیست') && !ai_refused('فردا نمی‌تونم بفرستم، پس‌فردا می‌فرستم');
$r['voiceNotHere'] = asst_voice_config() === null && asst_voice_missing() === ASST_VOICE_FILES;
require_once __DIR__ . '/lib/assistant.php';
$r['editorOnly'] = str_contains(ASSISTANT_EDIT, 'ویرایشگر') && !str_contains(ASSISTANT_EDIT, 'محصول');
$r['maskPhone'] = seller_mask('شمارم ۰۹۱۲ ۱۲۳ ۴۵۶۷') === 'شمارم [شماره]' && seller_mask('قیمت ۱۲۵۰۰۰۰ تومن') === 'قیمت ۱۲۵۰۰۰۰ تومن';
$r['person'] = !seller_wants_person('سلام ادمین جان، قیمتش؟') && seller_wants_person('اپراتور') && seller_wants_person('می‌خوام با یه آدم واقعی صحبت کنم') && !seller_wants_person('این برای انسان قد بلند خوبه؟');
echo json_encode($r);
PHP);
$pr = proc_open(['php', "$tmp/seller-try.php", (string)$oid], [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pp, $tmp, $env);
$so = stream_get_contents($pp[1]); $se = stream_get_contents($pp[2]); proc_close($pr);
$sr = json_decode((string)$so, true) ?: [];
foreach (['echo' => 'what the app\'s seller said isn\'t taken for the shop', 'shop' => 'the shop\'s own answer takes the chat for a while, not for good', 'quiet' => '… the seller stays out for half an hour', 'back' => '… then it\'s back',
    'mask' => 'the AI never sees a customer\'s phone or address', 'maskPhone' => '… also with spaces and Persian digits; prices stay', 'person' => '«سلام ادمین جان» isn\'t asking for a person',
    'maskPassword' => 'v74: a password never reaches the AI', 'maskCode' => '… nor a login code or an e-mail', 'maskLeavesTheRest' => '… sizes, prices, tracking codes and models stay', 'refused' => 'the model refusing is told apart from a shop saying no',
    'voiceNotHere' => 'phones aren\'t told of a voice whose files aren\'t here', 'editorOnly' => '«بهترش کن» has an editor\'s rules of its own'] as $k => $n) t($n, !empty($sr[$k]), $sr ?: $so . $se);

h2('A whole sale on the server while Inzo is closed (0.85)');
file_put_contents("$tmp/sale-try.php", <<<'PHP'
<?php
require __DIR__ . '/lib/bootstrap.php';
foreach (['crypto', 'social', 'meta', 'seller'] as $x) if (is_file(__DIR__ . "/lib/$x.php")) require_once __DIR__ . "/lib/$x.php";
$uid = (int)$argv[1];
$acc = ['user_id' => $uid, 'id' => 0, 'zernio_account_id' => 'x'];
$pack = ['store' => 's', 'facts' => '', 'maxOff' => 10, 'ships' => [['id' => 'post', 'price' => 85000, 'time' => '']], 'freeOver' => 0, 'tell' => false, 'mode' => 'buy', 'level' => 'sell', 'inPerson' => 'deposit', 'depositPct' => 30, 'hold' => 48, 'back' => 30, 'nudge' => true, 'bot' => false, 'news' => [],
    'card' => encrypt_secret(json_encode(['n' => '1111222233334444', 'h' => 'صاحب فروشگاه'])),
    'products' => [['p' => 'P1', 'id' => 'a', 'name' => 'مانتو', 'price' => 1000000, 'desc' => '', 'imgs' => [], 'pickup' => false, 'v' => [['c' => 'کرم', 's' => '38', 'n' => 1]]],
        ['p' => 'P2', 'id' => 'b', 'name' => 'میز', 'price' => 2005000, 'desc' => '', 'imgs' => [], 'pickup' => true, 'v' => [['c' => '', 's' => '', 'n' => 3]]]]];
$put = fn($p) => q('INSERT INTO seller_packs (user_id, data, updated_at) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE data = VALUES(data)', [$uid, json_encode($p), now()]);
$put($pack);
$stage = fn($c) => sale_get($uid, $c)['stage'] ?? null;
$said = function ($c) use ($uid) { $h = seller_hist_open(val('SELECT hist FROM seller_chats WHERE user_id = ? AND conv = ?', [$uid, $c])); $l = array_values(array_filter($h, fn($x) => $x['w'] === 's')); return $l ? end($l)['t'] : ''; };
$start = function ($c, $act) use (&$pack, $acc) { sale_begin($acc, $c, 'u', $pack, seller_draft($pack, $act), ''); };
$dm = fn($c, $t) => seller_on_dm($acc, $c, 'u', false, $t, true);
$one = ['items' => [['p' => 'P1', 'color' => 'کرم', 'size' => '38', 'qty' => 1]], 'ship' => 'post', 'off' => 0];
$r = [];
foreach (['s1', 's2', 's3', 's4', 's5'] as $c) seller_note_said($uid, $c, 'سلام');
$start('s1', $one);
$r['asks'] = $stage('s1') === 'address';
$dm('s1', 'شمارم ۰۹۱۲۱۲۳۴۵۶۷');
$r['half'] = $stage('s1') === 'address' && str_contains($said('s1'), 'آدرس') && !str_contains($said('s1'), 'موبایل');
$dm('s1', 'تهران خیابان آزادی کوچه گل پلاک ۴');
$r['summary'] = $stage('s1') === 'confirm' && str_contains($said('s1'), '۱,۰۸۵,۰۰۰');
$r['sumText'] = $said('s1');
$raw = (string)val('SELECT data FROM seller_sales WHERE user_id = ? AND conv = "s1"', [$uid]);
$r['sealed'] = $raw !== '' && !str_contains($raw, '0912') && !str_contains($raw, 'آزادی') && !str_contains((string)val('SELECT hist FROM seller_chats WHERE user_id = ? AND conv = "s1"', [$uid]), 'آزادی') && !str_contains((string)val('SELECT data FROM seller_packs WHERE user_id = ?', [$uid]), '1111222');
$dm('s1', 'تأیید');
$r['pay'] = $stage('s1') === 'pay' && str_contains($said('s1'), '۱۱۱۱ ۲۲۲۲ ۳۳۳۳ ۴۴۴۴');
// one piece only: the next customer can't have it
// the phone and the address in two messages, only the second one answered
$start('s2', $one); seller_on_dm($acc, 's2', 'u', false, '09121112233', true, false); $dm('s2', 'تهران خیابان آزادی کوچه یاس پلاک ۵');
$r['two'] = $stage('s2') === 'confirm'; $dm('s2', 'بله ممنون');
$r['last'] = $stage('s2') === null && str_contains($said('s2'), 'تموم شد');
$dm('s1', 'واریز کردم');
$r['ask'] = $stage('s1') === 'pay' && str_contains($said('s1'), 'رسید');
$start('s1', $one);
$r['second'] = $stage('s1') === 'pay' && (int)val('SELECT handed FROM seller_chats WHERE user_id = ? AND conv = "s1"', [$uid]) === 1;
q('UPDATE seller_chats SET handed = 0 WHERE user_id = ? AND conv = "s1"', [$uid]);
$dm('s1', '[عکس]');
$r['receipt'] = $stage('s1') === 'receipt' && str_contains($said('s1'), 'مدیریت فروشگاه') && !str_contains($said('s1'), 'تأیید شد');
// in person: a deposit, no address
$tab = ['items' => [['p' => 'P2', 'qty' => 1]], 'ship' => 'post', 'off' => 0];
$start('s3', $tab); $dm('s3', '09123334455');
$r['deposit'] = $stage('s3') === 'confirm' && sale_get($uid, 's3')['d']['due'] === 602000 && sale_get($uid, 's3')['d']['total'] === 2005000;
$dm('s3', 'نه');
$r['no'] = $stage('s3') === null;
$pack['inPerson'] = 'cod'; $put($pack);
$start('s4', $tab); $dm('s4', '09123334455'); $dm('s4', 'بله');
$r['cod'] = $stage('s4') === 'placed' && !str_contains($said('s4'), '۱۱۱۱');
$pay = 'شماره کارت: ۱۱۱۱ ۲۲۲۲ ۳۳۳۳ ۴۴۴۴';
$r['cardMask'] = !str_contains(seller_prompt($pack, [['w' => 's', 't' => $pay]]), '۲۲۲۲');
$r['words'] = sale_yes('بله ممنون') && !sale_yes('بله ولی سایز ۴۰') && !sale_yes('درسته؟') && sale_no('نه ممنون') && !sale_no('نه سایز ۴۰ می‌خوام');
$r['photoWord'] = seller_dm_text(['text' => '', 'att' => [['type' => 'image', 'kind' => 'image']]]) === '[عکس]' && seller_dm_text(['text' => '', 'att' => [['type' => 'image', 'kind' => 'ig_reel']]]) === '';
echo json_encode($r, JSON_UNESCAPED_UNICODE);
PHP);
$pr = proc_open(['php', "$tmp/sale-try.php", (string)$oid], [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pp, $tmp, $env);
$so = stream_get_contents($pp[1]); $se = stream_get_contents($pp[2]); proc_close($pr);
$sr = json_decode((string)$so, true) ?: [];
foreach (['asks' => 'it asks for the phone and address first', 'half' => '… only for what\'s still missing', 'summary' => '… then the summary, with the real total', 'two' => 'phone and address in two quick messages', 'sealed' => 'phone, address and card are sealed in the database',
    'pay' => '«تأیید» places it and sends the card', 'last' => 'the last piece isn\'t sold twice', 'second' => 'a second order never overwrites the first', 'ask' => '«واریز کردم» asks for the receipt', 'receipt' => 'the receipt goes to the management; nothing is called paid',
    'deposit' => 'in person: a deposit, no address', 'no' => '«نه» ends it', 'cod' => 'on delivery: no card is sent', 'cardMask' => 'the AI never sees the shop\'s card number', 'words' => 'a clear yes and a clear no', 'photoWord' => 'a shared reel isn\'t a receipt'] as $k => $n) t($n, !empty($sr[$k]), $sr ?: $so . $se);

// ═════════ 26-12: the website's plan ═════════
h2('The website\'s plan');
file_put_contents("$tmp/plan-try.php", <<<'PHP'
<?php
require __DIR__ . '/lib/bootstrap.php';
foreach (['sync', 'shop', 'crypto', 'social', 'holds'] as $x) require_once __DIR__ . "/lib/$x.php";
$r = [];
$mk = function (string $phone, array $set): int { q('DELETE FROM users WHERE phone = ?', [$phone]); q("INSERT INTO users (phone, created_at, plan_id, sub_started, sub_ends, ai_month_start) VALUES (?, ?, 'trial', ?, ?, ?)", [$phone, now(), now(), now(), now()]); $id = (int)val('SELECT id FROM users WHERE phone = ?', [$phone]); foreach ($set as $k => $v) q("UPDATE users SET $k = ? WHERE id = ?", [$v, $id]); return $id; };
$day = fn(float $d) => date('Y-m-d H:i:s', (int)(time() + $d * 86400));
$left = fn(?string $e) => $e ? (int)round((strtotime($e) - time()) / 86400) : 0;
$site = function (int $id) { q('DELETE FROM shops WHERE owner_id = ?', [$id]); q('INSERT INTO shops (owner_id, sub, data, published, updated_at) VALUES (?, ?, ?, 1, ?)', [$id, 't' . $id, '{"name":"x"}', now()]); };
$has = fn(int $id) => val('SELECT COUNT(*) FROM shops WHERE owner_id = ?', [$id]) > 0;
$buy = function (int $id, string $item, string $tok) { $it = item($item); q("INSERT INTO checkouts (token, user_id, item, amount, status, created_at, paid_at) VALUES (?, ?, ?, ?, 'paid', ?, ?)", [$tok, $id, $item, $it['price'], now(), now()]); apply_purchase($id, $item, $tok); return user_by_id($id); };
// 1. a site made in the trial, then only the subscription
$a = $mk('09170000001', ['sub_ends' => $day(10)]); $site($a);
$u = $buy($a, 'm3', 'plantry-0001');
$r['stays'] = site_active($u) && $left($u['site_ends']) === 10 && $u['plan_id'] === 'm3';
site_plan_cron(); $r['staysCron'] = $has($a);
q('UPDATE users SET site_ends = ? WHERE id = ?', [$day(-1), $a]); site_plan_cron();
$r['closed'] = $has($a) && val('SELECT closed_at FROM shops WHERE owner_id = ?', [$a]) !== null && site_state(user_by_id($a))['state'] === 'closed';
q('UPDATE users SET site_ends = ? WHERE id = ?', [$day(-400), $a]); site_plan_cron(); $r['from'] = $has($a);
q('UPDATE shops SET closed_at = ? WHERE owner_id = ?', [$day(-29), $a]); site_plan_cron(); $r['day29'] = $has($a);
$u = $buy($a, 'site3', 'plantry-0002'); site_plan_cron();
$r['back'] = site_active($u) && val('SELECT closed_at FROM shops WHERE owner_id = ?', [$a]) === null;
q('UPDATE users SET site_ends = ? WHERE id = ?', [$day(-31), $a]); q('UPDATE shops SET closed_at = ? WHERE owner_id = ?', [$day(-31), $a]); site_plan_cron(); $r['erased'] = !$has($a);
// someone hurt before: the time is empty in the database
$b = $mk('09170000002', ['plan_id' => 'm3', 'sub_ends' => $day(60), 'site_ends' => null]); $site($b); site_plan_cron(); $r['empty'] = $has($b);
// 10. the pack
$r['prices'] = item('pack3')['price'] === 4500000 && item('pack6')['price'] === 7920000 && item('pack12')['price'] === 13950000 && item('pack3')['list'] === 5000000;
$r['lists'] = !array_filter(catalog(), fn($x) => str_starts_with($x['id'], 'pack')) && !array_filter(site_catalog(), fn($x) => str_starts_with($x['id'], 'pack')) && count(pack_catalog()) === 3;
$c = $mk('09170000003', ['sub_ends' => $day(5)]); $u = $buy($c, 'pack6', 'plantry-0003');
$r['one'] = $u['sub_ends'] === $u['site_ends'] && $u['plan_id'] === 'm6' && $left($u['sub_ends']) > 180;
$d = $mk('09170000004', ['plan_id' => 'm3', 'sub_ends' => $day(20), 'site_ends' => $day(5)]); $u = $buy($d, 'pack3', 'plantry-0004');
$r['joined'] = $u['sub_ends'] === $u['site_ends'] && $left($u['sub_ends']) >= 108;
$e = $mk('09170000005', ['plan_id' => 'm12', 'sub_ends' => $day(300), 'site_ends' => null]); $u = $buy($e, 'pack3', 'plantry-0005');
$r['apart'] = $left($u['sub_ends']) >= 388 && $left($u['site_ends']) <= 93;
$r['share'] = site_share('pack3', 4500000) === 1890000 && site_share('site3', 2100000) === 2100000 && site_share('m3', 5) === 0;
// 9. told inside Inzo, once for each step
if ((int)date('G') >= 9 && (int)date('G') < 22) {
    $f = $mk('09170000006', ['plan_id' => 'm6', 'sub_ends' => $day(90), 'site_ends' => $day(6.5)]); $site($f);
    $msgs = fn() => (int)val('SELECT COUNT(*) FROM messages WHERE user_id = ?', [$f]);
    site_plan_cron(); site_plan_cron(); $x = $msgs(); q('UPDATE users SET site_ends = ? WHERE id = ?', [$day(-0.1), $f]); site_plan_cron(); site_plan_cron(); $y = $msgs();
    q('UPDATE shops SET closed_at = ? WHERE owner_id = ?', [$day(-24), $f]); site_plan_cron(); site_plan_cron(); $z = $msgs();
    $r['told'] = [$x, $y, $z] === [1, 2, 3];
} else $r['told'] = true;
// 4. digits in pieces
$card = '6219861000000016'; for ($i = 0; $i < 10; $i++) if (luhn_ok('621986100000001' . $i)) $card = '621986100000001' . $i;
$sh = 'IR050170000000123456789012';
$p = str_split($card, 4);
$r['pieces'] = pay_numbers_in_pieces($p) === [$card] && pay_numbers_in_pieces(['کارتم ' . $p[0], $p[1] . ' بعدش', 'و ' . $p[2], $p[3] . ' همینه']) === [$card] && pay_numbers_in_pieces(str_split($card)) === [$card]
    && pay_numbers_in_pieces(['IR05', '0170000000', '123456789012']) === [$sh] && pay_numbers_in_pieces(['سفارش 1024', 'قیمت 1,250,000', 'سایز 42 یا 44', '09121234567']) === [];
echo json_encode($r, JSON_UNESCAPED_UNICODE);
PHP);
$pr = proc_open(['php', "$tmp/plan-try.php"], [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pp, $tmp, $env);
$so = stream_get_contents($pp[1]); $se = stream_get_contents($pp[2]); proc_close($pr);
$sr = json_decode((string)$so, true) ?: [];
foreach (['stays' => 'made in the free trial, then only a subscription: the site keeps the trial\'s days', 'staysCron' => '… and the next cron doesn\'t erase it', 'closed' => 'its time over: closed, not erased', 'from' => 'the 30 days count from the day it closed',
    'day29' => 'on day 29 it\'s there', 'back' => '… a renewal brings it back', 'erased' => 'after 30 days it goes', 'empty' => 'no date in the database never means «erase now»', 'prices' => 'the pack\'s prices: 4.5, 7.92 and 13.95 million', 'lists' => 'apps from before don\'t see the pack',
    'one' => 'the pack: one end date', 'joined' => '… also when the two were a few days apart, and no day is lost', 'apart' => '… months apart, each keeps its own', 'share' => 'the website\'s share of a pack\'s money', 'told' => 'told before the end, when it closes, before it\'s erased — once each', 'pieces' => 'a card or Sheba in pieces is found; prices and phones aren\'t cards'] as $k => $n) t($n, !empty($sr[$k]), $sr[$k] ?? mb_substr($so . $se, 0, 600));
run('DELETE FROM rate_hits');
$P = login('09170000007');
$pid = (int)one("SELECT id FROM users WHERE phone = '09170000007'"); run("REPLACE INTO flags (k, v) VALUES ('web_sales', '1')");
$c = api('GET', '/config')['j'];
t('the app gets the pack on its own', count($c['packs'] ?? []) === 3 && !str_contains(json_encode($c['plans']), 'pack') && $c['packs'][0]['price'] === 4500000, $c['packs'] ?? null);
$r = api('POST', '/checkout', $P, ['item' => 'pack3']);
$px = function (array $o): array { run("REPLACE INTO flags (k, v) VALUES ('prices', ?)", [json_encode($o)]); return array_column(api('GET', '/config')['j']['packs'] ?? [], 'price', 'id'); };
$q1 = $px(['m3' => ['price' => 3900000]]); $q2 = $px(['site3' => ['price' => 2100000, 'active' => false]]); $q3 = $px(['m6' => ['price' => 5200000, 'sale' => 4200000]]); $px([]);
t('a price changed in the panel changes the pack; one that\'s off takes its pack off; a sale counts', $q1['pack3'] === 5400000 && !isset($q2['pack3']) && isset($q2['pack6']) && $q3['pack6'] === 7020000, [$q1, $q2, $q3]);
t('it\'s bought without a running subscription', $r['s'] === 200, $r['j']);
run("UPDATE users SET mode = 'personal' WHERE id = ?", [$pid]);
t('… but not in the personal mode', api('POST', '/checkout', $P, ['item' => 'pack3'])['j']['error'] === 'business_only');
run("UPDATE users SET mode = 'business' WHERE id = ?", [$pid]);
$tok = (string)one('SELECT token FROM checkouts WHERE user_id = ? ORDER BY created_at DESC LIMIT 1', [$pid]);
$pg = req('GET', 'http://127.0.0.1:8102/checkout?t=' . $tok);
t('the payment page says until when both run', str_contains($pg['raw'], 'اشتراک تا') && str_contains($pg['raw'], 'سایت فروشگاه تا'), mb_substr(strip_tags($pg['raw']), 0, 300));
$m = api('GET', '/me', $P)['j']['user']['site'] ?? null;
t('the account says how its website stands', ($m['state'] ?? '') === 'trial' && $m['built'] === false, $m);
t('the buying page shows the pack', str_contains(req('GET', 'http://127.0.0.1:8102/buy?plan=pack6')['raw'], 'اشتراک + سایت'));
$a = $adm('sites');
$row = array_values(array_filter($a['j']['list'] ?? [], fn($x) => $x['phone'] === '09170000003'))[0] ?? null;
t('the panel: status, end and money of every site', $row && $row['plan'] === 'active' && $row['until'] > time() * 1000 && $row['paid'] === site_share_t(7920000) && $a['j']['income'] > 0, $row ?? $a['j']);
t('days need a reason', $adm('siteDays', ['userId' => $row['userId'], 'days' => 5, 'reason' => ''])['s'] === 400);
$b4 = strtotime((string)one('SELECT site_ends FROM users WHERE id = ?', [$row['userId']]));
$adm('siteDays', ['userId' => $row['userId'], 'days' => 5, 'reason' => 'جبران قطعی']); $af = strtotime((string)one('SELECT site_ends FROM users WHERE id = ?', [$row['userId']]));
$adm('siteDays', ['userId' => $row['userId'], 'days' => -3, 'reason' => 'اشتباه بود']); $af2 = strtotime((string)one('SELECT site_ends FROM users WHERE id = ?', [$row['userId']]));
t('given, taken back, and in the log', $af - $b4 === 5 * 86400 && $af - $af2 === 3 * 86400 && (int)one("SELECT COUNT(*) FROM admin_log WHERE action LIKE '%روز سایت%'") === 2, [$b4, $af, $af2]);
t('support can, marketing can\'t', $adm('siteDays', ['userId' => $row['userId'], 'days' => 1, 'reason' => 'x'], $jm)['s'] === 403);
$hi = $adm('siteHistory&userId=' . $row['userId'])['j']['list'] ?? [];
t('one site\'s history: what was bought, what was given', count($hi) === 3 && in_array('buy', array_column($hi, 'kind'), true) && in_array('days', array_column($hi, 'kind'), true), $hi);
$adm('refund', ['txId' => 'c:plantry-0003', 'note' => 'تست']);
$u = $pdo->query('SELECT plan_id, sub_ends, site_ends FROM users WHERE id = ' . (int)$row['userId'])->fetch();
t('a refunded pack takes both back, to what was there', $u['plan_id'] === 'trial' && abs(strtotime($u['sub_ends']) - time() - 5 * 86400) < 90000 && strtotime($u['site_ends']) < time() + 4 * 86400, $u);
$adm('savePlan', ['id' => 'pack3', 'active' => true, 'percent' => 20]);
t('the percent is set in the panel', (api('GET', '/config')['j']['packs'][0]['price'] ?? 0) === 4000000);
$adm('savePlan', ['id' => 'pack3', 'active' => true, 'percent' => 10]);

h2('The assistant\'s voice (v74)');
$adm('voiceFix', ['word' => 'مانا', 'said' => 'مانّا']);
$adm('voiceFix', ['word' => 'مانا', 'said' => 'مانآ']);
$adm('voiceFix', ['word' => 'رها', 'said' => 'رَها']);
$adm('voiceFix', ['word' => 'رها', 'remove' => true]);
t('no files here: phones hear of no voice', (api('GET', '/config')['j']['asst_voice'] ?? null) === null);
t('… and it can\'t be published', $adm('voicePublish', [])['s'] !== 200);
@mkdir("$tmp/api/stt", 0755, true);
foreach (['inzo-voice.onnx' => 'abc', 'inzo-voice.txt' => 'de', 'inzo-g2p.bin' => 'f'] as $f => $x) file_put_contents("$tmp/api/stt/$f", $x);
$v = api('GET', '/config')['j']['asst_voice'] ?? [];
t('with them: the version, each size, and the words fixed in the panel', ($v['v'] ?? 0) === 1 && ($v['sizes'] ?? []) === ['inzo-voice.onnx' => 3, 'inzo-voice.txt' => 2, 'inzo-g2p.bin' => 1] && ($v['fixes'] ?? []) === [['h' => 'مانا', 'f' => 'مانآ']], $v);
$adm('voicePublish', []);
t('a new version is told to every phone', (api('GET', '/config')['j']['asst_voice']['v'] ?? 0) === 2);

h2('Personal mode (v75): nothing of the shop answers anyone');
calm();
$Q = login('09170000075');
$qid = (int)one("SELECT id FROM users WHERE phone = '09170000075'");
run("UPDATE users SET zernio_profile_id = 'prof-me', sub_ends = NOW() + INTERVAL 20 DAY WHERE id = ?", [$qid]);
run("INSERT INTO social_accounts (user_id, platform, zernio_account_id, username, status, connected_at) VALUES (?, 'instagram', 'ACC-ME', 'me', 'active', NOW())", [$qid]);
run("INSERT INTO social_settings (user_id, platform, welcome_on, welcome_text, icebreakers) VALUES (?, 'instagram', 1, 'به فروشگاه ما خوش اومدی', ?)", [$qid, json_encode([['q' => 'قیمت؟', 'a' => 'دایرکت بده']], JSON_UNESCAPED_UNICODE)]);
run("REPLACE INTO flags (k, v) VALUES ('zernio_webhook_secret', 'hooksecret')");
$autos = [['id' => 'auto-me-on', 'profileId' => 'prof-me', 'accountId' => 'ACC-ME', 'isActive' => true], ['id' => 'auto-me-off', 'profileId' => 'prof-me', 'accountId' => 'ACC-ME', 'isActive' => false]];
$fresh = fn(array $more = []) => mock(['calls' => [], 'accounts' => [], 'autos' => $autos, 'convs' => [], 'posts' => []] + $more);
$dm = function (string $who, string $text) {
    $raw = json_encode(['id' => 'ev-' . $who, 'event' => 'message.received', 'account' => ['id' => 'ACC-ME'], 'conversation' => ['id' => 'cv-' . $who, 'participantId' => $who], 'message' => ['conversationId' => 'cv-' . $who, 'text' => $text, 'sentAt' => date('c'), 'sender' => ['id' => $who, 'name' => 'x']]], JSON_UNESCAPED_UNICODE);
    $c = curl_init('http://127.0.0.1:8101/hooks/zernio');
    curl_setopt_array($c, [CURLOPT_POSTFIELDS => $raw, CURLOPT_RETURNTRANSFER => true, CURLOPT_HTTPHEADER => ['Content-Type: application/json', 'X-Zernio-Signature: ' . hash_hmac('sha256', $raw, 'hooksecret')]]);
    curl_exec($c); curl_close($c); usleep(600000);
    return array_values(array_filter(mock()['calls'], fn($x) => $x[0] === 'POST' && $x[1] === '/inbox/conversations/cv-' . $who . '/messages'));
};
$cron = function () use ($tmp, $env) { exec('cd ' . escapeshellarg($tmp) . ' && ' . implode(' ', array_map(fn($k) => $k . '=' . escapeshellarg((string)$env[$k]), array_keys($env))) . ' php seller-cron.php 2>&1', $o); return implode("\n", $o); };
$state = fn() => array_column(mock()['autos'], 'isActive', 'id');
$fresh();
t('a shop: a new person gets the welcome', count($dm('new1', 'سلام')) === 1);
$fresh();
api('POST', '/me/mode', $Q, ['mode' => 'personal']);
$calls = array_map(fn($x) => [$x[0], $x[1]], mock()['calls']);
t('personal: its smart DMs are paused at Instagram\'s side, the one that was off isn\'t touched', $state() === ['auto-me-on' => false, 'auto-me-off' => false] && !in_array(['PATCH', '/comment-automations/auto-me-off'], $calls, true), $state());
t('… and the starter questions are taken off the page', in_array(['DELETE', '/accounts/ACC-ME/instagram-ice-breakers'], $calls, true), $calls);
t('… a new person gets no welcome from a shop', $dm('new2', 'سلام') === []);
t('… nor a starter answer', $dm('new3', 'قیمت؟') === []);
run("UPDATE users SET sub_ends = NOW() + INTERVAL 5 DAY WHERE id = ?", [$qid]);
t('… and no new smart DM', (api('POST', '/social/automations', $Q, ['postId' => 'next', 'dms' => ['x']])['j']['error'] ?? '') === 'business_only');
t('… turning one off still works', api('PATCH', '/social/automations/auto-me-on', $Q, ['active' => false])['s'] === 200);
$m = mock(); $m['calls'] = []; mock($m);
api('POST', '/me/mode', $Q, ['mode' => 'business']);
t('back to business: what was paused is on again, what was off stays off', $state() === ['auto-me-on' => true, 'auto-me-off' => false] && in_array(['PUT', '/accounts/ACC-ME/instagram-ice-breakers'], array_map(fn($x) => [$x[0], $x[1]], mock()['calls']), true), $state());
t('… nothing left to do', (int)one('SELECT biz_sync FROM users WHERE id = ?', [$qid]) === 0 && one('SELECT biz_paused FROM users WHERE id = ?', [$qid]) === null);
$fresh(['failPatch' => true]);
$r = api('POST', '/me/mode', $Q, ['mode' => 'personal']);
t('Zernio down: the switch still works, the rest is written down', $r['s'] === 200 && $r['j']['user']['mode'] === 'personal' && (int)one('SELECT biz_sync FROM users WHERE id = ?', [$qid]) === 1 && $state()['auto-me-on'] === true);
$m = mock(); unset($m['failPatch']); mock($m);
$o = $cron();
t('… and the cron finishes it', $state()['auto-me-on'] === false && (int)one('SELECT biz_sync FROM users WHERE id = ?', [$qid]) === 0, $o);
file_put_contents("$tmp/sys-try.php", '<?php require "lib/bootstrap.php"; require_once "lib/assistant.php"; $o = ""; foreach (["", "write", "explain"] as $k) foreach ([true, false] as $v) $o .= assistant_system(true, $k, false, $v, "fa") . assistant_system(true, $k, false, $v, "en"); echo json_encode([preg_match("/فروشنده|seller|محصولات نیست/u", $o), str_contains(assistant_system(false, "write", false, true, "fa"), "فروشنده")]);');
exec('cd ' . escapeshellarg($tmp) . ' && INZO_TEST_DSN=' . escapeshellarg($env['INZO_TEST_DSN']) . ' php sys-try.php 2>&1', $so2);
t('personal: the assistant isn\'t told it works for a seller; a shop\'s is', end($so2) === '[0,true]', $so2);

// ═════════ 29-12 (0.89): smart DMs, page numbers, the cash book ═════════
h2('0.89: smart DMs save what the app says, or say what stayed');
$fresh();
api('POST', '/me/mode', $Q, ['mode' => 'business']);
run("UPDATE users SET sub_ends = NOW() + INTERVAL 20 DAY WHERE id = ?", [$qid]);
$autos = [['id' => 'auto-me-on', 'profileId' => 'prof-me', 'accountId' => 'ACC-ME', 'isActive' => true, 'commentReply' => 'دایرکتتو ببین', 'dmMedia' => ['type' => 'image', 'url' => 'https://x.ir/a.jpg'], 'dmMessage' => 'x', 'followGate' => ['message' => 'فالو کن بعد «فالو کردم» رو بزن']]];
$put = fn(array $more = []) => mock($more + ['calls' => [], 'accounts' => [], 'autos' => $autos, 'convs' => [], 'posts' => []]);
$rule = ['name' => 'قیمت', 'trigger' => 'comment', 'keywords' => ['قیمت'], 'match' => 'contains', 'replies' => [], 'dms' => ['سلام'], 'buttonTitle' => '', 'buttonUrl' => '', 'imageUrl' => '', 'exclude' => ['ارزون‌تر'], 'quick' => [], 'card' => null];
$last = fn(string $m) => (array_values(array_filter(mock()['calls'], fn($c) => $c[0] === $m && str_starts_with($c[1], '/comment-automations')))[0] ?? [null, null, null, []])[3];
$put();
$r = api('PATCH', '/social/automations/auto-me-on', $Q, $rule);
$b = $last('PATCH');
t('an emptied public reply and photo are taken off', $r['s'] === 200 && $b['commentReply'] === '' && $b['commentReplyVariations'] === [] && array_key_exists('dmMedia', $b) && $b['dmMedia'] === null && $r['j']['kept'] === [], $r);
t('… «not these words» goes too', $b['excludeKeywords'] === ['ارزون‌تر'] && $r['j']['automation']['exclude'] === ['ارزون‌تر']);
t('… the «follow first» text comes back to the app', $r['j']['automation']['gateText'] === 'فالو کن بعد «فالو کردم» رو بزن');
$put(['noClear' => true]);
$r = api('PATCH', '/social/automations/auto-me-on', $Q, $rule);
t('Zernio won\'t take them off: the rest is saved, and it says what stayed', $r['s'] === 200 && $r['j']['kept'] === ['replies', 'image'] && $r['j']['automation']['keywords'] === ['قیمت'], $r);
$put();
$old = $rule; unset($old['exclude'], $old['quick'], $old['card']);
api('PATCH', '/social/automations/auto-me-on', $Q, $old);
t('an older app doesn\'t wipe what it doesn\'t know', !array_key_exists('excludeKeywords', $last('PATCH')) && !array_key_exists('template', $last('PATCH')) && !array_key_exists('quickReplies', $last('PATCH')));
$long = str_repeat('ا', 641);
$btn = ['buttonTitle' => 'خرید', 'buttonUrl' => 'https://x.ir'];
t('641 letters with a button is refused, in any version', api('POST', '/social/automations', $Q, ['dms' => [$long]] + $btn + $rule)['j']['error'] === 'dm_long' && api('POST', '/social/automations', $Q, ['dms' => ['سلام', $long]] + $btn + $rule)['j']['error'] === 'dm_long');
t('… an emoji counts as two', api('POST', '/social/automations', $Q, ['dms' => [str_repeat('🌸', 321)]] + $btn + $rule)['j']['error'] === 'dm_long' && api('POST', '/social/automations', $Q, ['dms' => [str_repeat('🌸', 320)]] + $btn + $rule)['s'] === 200);
t('… for the next post it\'s said now too', api('POST', '/social/automations', $Q, ['postId' => 'next', 'dms' => [$long]] + $btn + $rule)['j']['error'] === 'dm_long');
$put();
t('… without a button it goes whole', api('POST', '/social/automations', $Q, ['dms' => [$long]] + $rule)['s'] === 200 && $last('POST')['dmMessage'] === $long);
$put();
$r = api('POST', '/social/automations', $Q, ['card' => ['title' => 'مانتو کتان', 'sub' => '۴۹۰٬۰۰۰ تومن · موجود', 'image' => 'https://x.ir/m.jpg'], 'pid' => 'p77'] + $btn + $rule);
$b = $last('POST');
t('a product card: one shape, its button inside', $r['s'] === 200 && $b['template']['elements'][0]['title'] === 'مانتو کتان' && $b['template']['elements'][0]['buttons'][0]['url'] === 'https://x.ir' && !isset($b['buttons']) && !isset($b['quickReplies']) && $b['dmMessage'] === 'سلام', $b);
t('… and the app knows whose card it is', $r['j']['automation']['pid'] === 'p77' && $r['j']['automation']['card']['title'] === 'مانتو کتان' && $r['j']['automation']['buttonUrl'] === 'https://x.ir', $r['j']);
$put();
$r = api('PATCH', '/social/automations/auto-me-on', $Q, ['quick' => ['قیمت چنده؟', 'سایز دارید؟', '']] + $rule);
$b = $last('PATCH');
t('ready answers: no button, no card with them', array_column($b['quickReplies'], 'title') === ['قیمت چنده؟', 'سایز دارید؟'] && $b['buttons'] === [] && $b['template'] === null && $r['j']['automation']['quick'] === ['قیمت چنده؟', 'سایز دارید؟']);

h2('0.89: who got it, and the page\'s numbers');
$logs = []; for ($i = 0; $i < 130; $i++) $logs[] = ['id' => "l$i", 'commenterId' => "u$i", 'commenterUsername' => "user$i", 'status' => $i % 2 ? 'sent' : 'failed', 'error' => $i % 2 ? null : 'outside window', 'createdAt' => gmdate('c')];
$put(['logs' => ['auto-me-on' => $logs]]);
$r = api('GET', '/social/automations/auto-me-on/people', $Q);
t('every page of the list comes', $r['s'] === 200 && count($r['j']['list']) === 130 && $r['j']['more'] === false && $r['j']['list'][0]['error'] === 'outside window' && $r['j']['list'][1]['user'] === 'user1', $r['s']);
t('… not another shop\'s', api('GET', '/social/automations/auto-me-on/people', $V)['s'] === 404);
$r = api('GET', '/social/insights', $Q);
$in = array_values(array_filter(mock()['calls'], fn($c) => str_ends_with($c[1], 'account-insights')));
t('profile views are asked for by name', str_contains((string)$in[0][2]['metrics'], 'profile_views') && $r['j']['insights']['metrics']['profile_views']['total'] === 7);
t('… these 30 days, and the 30 before, not one day twice', $in[0][2]['toDate'] === date('Y-m-d') && $in[0][2]['fromDate'] === date('Y-m-d', time() - 29 * 86400) && $in[1][2]['toDate'] === date('Y-m-d', time() - 30 * 86400) && $in[1][2]['fromDate'] === date('Y-m-d', time() - 59 * 86400));
$put(['noMetrics' => true]);
t('… a refusal of the names still gives the usual four', api('GET', '/social/insights', $Q)['j']['insights']['metrics']['reach']['total'] === 5);

h2('0.89: the cash book is for who sees the reports');
run("UPDATE users SET sub_ends = NOW() + INTERVAL 20 DAY WHERE id = ?", [$oid]);
[$M, $mid] = $inv('09120000089', 'operator', ['reply', 'orders'], 'اپراتور ۸۹');
$kid = fn(array $p) => api('POST', '/team/update', $O, ['id' => 'm' . $mid, 'perms' => $p]);
$kid(['reply', 'orders']);
push($O, 'book', 'b1', ['id' => 'b1', 'k' => 'out', 'amount' => 500000, 'note' => 'اجاره']);
$rev0 = (int)api('GET', '/sync?since=0', $M)['j']['head'];
$got = pull($M);
t('without «گزارش‌ها»: not a line of it', array_key_exists('book|b1', $got) && $got['book|b1'] === null);
push($M, 'book', 'b2', ['id' => 'b2', 'amount' => 1]); push($M, 'book', 'b1', null);
t('… nor may they write or delete', stored($oid, 'book', 'b2') === null && stored($oid, 'book', 'b1') !== null);
$kid(['reply', 'orders', 'reports']);
t('… given the permission, it comes by itself', (pull($M, $rev0)['book|b1']['amount'] ?? 0) === 500000);
push($M, 'book', 'b3', ['id' => 'b3', 'amount' => 70000, 'by' => 'o1']); push($M, 'book', 'b1', null);
t('… they write under their own name, and don\'t delete the owner\'s', stored($oid, 'book', 'b3')['by'] === 'm' . $mid && stored($oid, 'book', 'b1') !== null);
push($M, 'book', 'b3', null);
t('… their own they may', stored($oid, 'book', 'b3') === null);
push($O, 'order', 'om1', ['id' => 'om1', 'number' => 91, 'status' => 'paid', 'paidAt' => '2026-12-01T10:00:00', 'items' => [], 'shipCost' => 45000]);
push($M, 'order', 'om1', ['id' => 'om1', 'number' => 91, 'status' => 'paid', 'items' => [], 'restAt' => '2026-12-02T10:00:00', 'returns' => [['refund' => 900000]], 'shipCost' => 45000]);
$x = stored($oid, 'order', 'om1');
t('money that came or went back needs «تأیید رسید»', !isset($x['restAt']) && !isset($x['returns']) && ($x['paidAt'] ?? '') !== '' && $x['shipCost'] === 45000, $x);
$kid(['reply', 'orders', 'receipts']);
push($M, 'order', 'om1', ['id' => 'om1', 'number' => 91, 'status' => 'paid', 'paidAt' => '2026-12-01T10:00:00', 'items' => [], 'returns' => [['refund' => 900000]]]);
$x = stored($oid, 'order', 'om1');
t('… with it they do; the real shipping cost they can\'t see stays', ($x['returns'][0]['refund'] ?? 0) === 900000 && $x['shipCost'] === 45000 && !isset(pull($M)['order|om1']['shipCost']), $x);

h2('0.89: the small voice model');
$cfgOf = fn() => api('GET', '/config')['j'];
t('its files aren\'t here: phones are told nothing', $cfgOf()['tiny_asr'] === null);
foreach (['tiny-fa.tzf' => 200001, 'tiny-vad.onnx' => 150000] as $f => $n) { @mkdir("$tmp/api/stt", 0777, true); file_put_contents("$tmp/api/stt/$f", str_repeat('x', $n)); }
$c = $cfgOf()['tiny_asr'];
t('… here: on, with each size', $c['on'] === true && $c['v'] === 1 && $c['sizes'] === ['tiny-fa.tzf' => 200001, 'tiny-vad.onnx' => 150000], $c);
run("REPLACE INTO flags (k, v) VALUES ('tiny_asr', '0')");
t('… the panel\'s switch reaches phones', $cfgOf()['tiny_asr']['on'] === false);

// nothing broke quietly
$errs = '';
foreach (glob("$tmp/err-*.log") as $f) $errs .= file_get_contents($f);
$errs = implode("\n", array_filter(explode("\n", $errs), fn($l) => $l !== '' && !str_contains($l, 'a test payment was refused')));
t('no PHP errors along the way', $errs === '', mb_substr($errs, 0, 1500));
echo "\n" . $ok . ' passed, ' . count($bad) . " failed\n";
foreach ($bad as $b) echo "  ✗ $b\n";
exit($bad ? 1 : 0);
