<?php
declare(strict_types=1);

/*
 * admin.inzochat.ir/api.php?r=ACTION — the admin panel's server side.
 * Every permission is checked here (the panel only hides what a role can't use).
 */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/totp.php';
require_once __DIR__ . '/../lib/crypto.php';
require __DIR__ . '/../lib/ai.php';
require __DIR__ . '/../lib/jobs.php';
require __DIR__ . '/../lib/tools.php';
require __DIR__ . '/../lib/assistant.php';
require __DIR__ . '/../lib/inzo_chat.php';
require __DIR__ . '/../lib/sync.php';

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
header('X-Frame-Options: DENY');
ini_set('display_errors', '0');

session_name('inzo_admin');
session_set_cookie_params(['lifetime' => 0, 'path' => '/', 'secure' => !empty($_SERVER['HTTPS']), 'httponly' => true, 'samesite' => 'Strict']);
session_start();

const ROLE_PAGES = [
    'owner' => ['dashboard', 'finance', 'money2', 'followups', 'receipts', 'coupons', 'partners', 'plans', 'users', 'growth', 'messages', 'bot', 'support', 'net', 'connections', 'features', 'release', 'voiceai', 'ai', 'crashes', 'stability', 'team', 'audit', 'settings'],
    'finance' => ['dashboard', 'finance', 'money2', 'followups', 'receipts', 'coupons', 'partners', 'plans', 'users', 'growth'],
    'support' => ['dashboard', 'followups', 'users', 'growth', 'messages', 'bot', 'support', 'net', 'connections', 'crashes'],
    'marketing' => ['dashboard', 'coupons', 'partners', 'growth', 'messages', 'bot'],
];
const ROLE_NAMES = ['owner' => 'مدیر کل', 'finance' => 'مالی', 'support' => 'پشتیبانی', 'marketing' => 'بازاریابی'];

function out(array $d, int $status = 200): void
{
    http_response_code($status);
    $j = (string)json_encode($d, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    // marketing works with numbers of people, not with people's numbers
    if (($GLOBALS['ADMIN_ROLE'] ?? '') === 'marketing') $j = preg_replace('/(?<!\d)(09\d{2})\d{3}(\d{4})(?!\d)/', '$1•••$2', $j);
    echo $j;
    exit;
}

function err(string $msg, int $status = 400): void
{
    out(['error' => $msg], $status);
}

function input(): array
{
    $j = json_decode((string)file_get_contents('php://input'), true);
    return is_array($j) ? $j : [];
}

function ms(?string $dt): ?int
{
    return $dt ? strtotime($dt) * 1000 : null;
}

function from_ms($v): string
{
    return date('Y-m-d H:i:s', (int)floor(((int)$v) / 1000));
}

function me(): ?array
{
    // Tied to this browser (not to the internet address: mobile and Iranian networks change it
    // all the time, and that signed you out on every refresh). Still ends after 8 hours.
    $ua = sha1((string)($_SERVER['HTTP_USER_AGENT'] ?? ''));
    if (empty($_SESSION['aid']) || ($_SESSION['at'] ?? 0) < time() - 8 * 3600) return null;
    if (isset($_SESSION['ua']) ? $_SESSION['ua'] !== $ua : ($_SESSION['ip'] ?? '') !== client_ip()) return null;
    if (($_SESSION['ip'] ?? '') !== client_ip()) $_SESSION['ip'] = client_ip();
    $a = row('SELECT * FROM admins WHERE id = ? AND active = 1 AND deleted_at IS NULL', [$_SESSION['aid']]);
    // "sign out everywhere" bumps session_gen, which ends every older session of that member
    if (!$a || (int)($_SESSION['gen'] ?? 0) !== (int)$a['session_gen']) return null;
    if (strtotime((string)$a['last_seen']) < time() - 60) q('UPDATE admins SET last_seen = ? WHERE id = ?', [now(), $a['id']]);
    return $a;
}

/** Whoever can touch money or everything signs in with two steps, always. */
function admin_must_2fa(array $a): bool
{
    return in_array($a['role'], ['owner', 'finance'], true) && empty($a['totp_secret']);
}

/** What only the owner of the server can fix, shown on the dashboard until it's done. */
function security_todo(): array
{
    $l = [];
    $live = !in_array((string)parse_url((string)cfg('pay_url', ''), PHP_URL_HOST), ['', 'localhost', '127.0.0.1'], true);
    if (trim((string)cfg('review_phone', '')) !== '' && in_array((string)cfg('review_code', ''), ['', '12345'], true)) {
        $l[] = ['t' => 'کد حساب آزمایشی اپل/گوگل هنوز نمونه است', 'sub' => 'تا عوض نشه با اون شماره نمی‌شه وارد شد: review_code در config.php (و در فرم بررسی اپ‌استور)'];
    }
    if ($live && pay_state() === 'sandbox') $l[] = ['t' => 'درگاه پرداخت آزمایشیه', 'sub' => 'پرداخت آزمایشی چیزی رو فعال نمی‌کنه، جز برای شماره‌های test_phones در config.php'];
    if ($live && cfg('sms_provider', 'log') === 'log') $l[] = ['t' => 'پیامک ورود وصل نیست', 'sub' => 'کد ورود توی همین پنل دیده می‌شه؛ قبل از باز شدن برای همه باید وصل بشه'];
    if (trim((string)cfg('app_key', '')) === '') $l[] = ['t' => 'app_key در config.php خالیه', 'sub' => 'کلیدهای ذخیره‌شده با رمز دیتابیس قفل شدن؛ یه کلید جدا بهتره (قبل از عوض کردن به کلود بگو)'];
    $s = (string)cfg('storage_dir', __DIR__ . '/../storage');
    if (!is_file($s . '/.htaccess')) $l[] = ['t' => 'قفل پوشه‌ی storage ساخته نشد', 'sub' => 'PHP اجازه‌ی نوشتن توی این پوشه رو نداره'];
    if (cfg('admin_2fa_off', '') !== '') $l[] = ['t' => 'admin_2fa_off هنوز توی config.php هست', 'sub' => 'بعد از راه انداختن دوباره‌ی کد، پاکش کن'];
    return $l;
}

function admin_json(array $a): array
{
    return [
        'id' => (string)$a['id'], 'name' => $a['name'], 'username' => $a['username'], 'role' => $a['role'],
        'active' => (bool)$a['active'], 'lastSeen' => ms($a['last_seen']) ?? 0, 'twofa' => !empty($a['totp_secret']),
        'mustChange' => (bool)$a['must_change'], 'must2fa' => admin_must_2fa($a), 'pages' => ROLE_PAGES[$a['role']] ?? [],
        'createdAt' => ms($a['created_at'] ?? null) ?? 0,
    ];
}

/** Permanent record of who did what (there is no way to delete it from the panel). */
function audit(array $me, string $action, string $target = '', string $detail = '', ?int $userId = null): void
{
    q('INSERT INTO admin_log (at, action, user_id, ip, by_admin, target, detail) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [now(), mb_substr($action, 0, 200), $userId, client_ip(), $me['name'], mb_substr($target, 0, 120), mb_substr($detail, 0, 500)]);
}

/** Is this address on the panel's list? (an entry ending in * matches its start) */
function admin_ip_allowed(string $ip): bool
{
    foreach (json_decode(flag('admin_ips', '[]'), true) ?: [] as $x) {
        $x = (string)$x;
        if ($x === $ip || (str_ends_with($x, '*') && str_starts_with($ip, substr($x, 0, -1)))) return true;
    }
    return false;
}

function need(array $me, string ...$roles): void
{
    if (!in_array($me['role'], $roles, true)) err('دسترسی این کار رو نداری.', 403);
}

function phone_label(?string $p): string
{
    return $p ?: '—';
}

// Cross-site requests can't add this header, so together with SameSite=Strict it blocks CSRF.
if (($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'POST' && ($_SERVER['HTTP_X_INZO'] ?? '') !== '1') err('bad request', 400);

try {
    $r = (string)($_GET['r'] ?? '');
    $in = ($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'POST' ? input() : [];

    // ─────────────── login ───────────────
    if ($r === 'login') {
        $fails = (int)val("SELECT COUNT(*) FROM admin_log WHERE action = 'login_failed' AND ip = ? AND at > ?", [client_ip(), date('Y-m-d H:i:s', time() - 900)]);
        if ($fails >= 8) err('تلاش زیاد بود؛ ۱۵ دقیقه بعد دوباره امتحان کن.', 429);
        $user = trim((string)($in['username'] ?? ''));
        $pass = (string)($in['password'] ?? '');
        // many addresses trying one name: counted by the name too, before the password is looked at
        if (!rate_ok('adm|' . sha1(strtolower($user)), 40, 3600) || !rate_ok('admip|' . client_ip(), 40, 3600)) err('تلاش زیاد بود؛ یک ساعت بعد دوباره امتحان کن.', 429);

        // First login ever: the owner from config.php becomes the first team member.
        if ((int)val('SELECT COUNT(*) FROM admins') === 0 && cfg('admin_pass_hash')
            && hash_equals((string)cfg('admin_user'), $user) && password_verify($pass, (string)cfg('admin_pass_hash'))) {
            q('INSERT INTO admins (username, name, role, pass_hash, active, created_at) VALUES (?, ?, ?, ?, 1, ?)',
                [$user, 'مدیر کل', 'owner', (string)cfg('admin_pass_hash'), now()]);
        }

        $a = row('SELECT * FROM admins WHERE username = ? AND active = 1 AND deleted_at IS NULL', [$user]);
        if (!$a || !password_verify($pass, (string)$a['pass_hash'])) {
            q('INSERT INTO admin_log (at, action, ip, by_admin) VALUES (?, ?, ?, ?)', [now(), 'login_failed', client_ip(), mb_substr($user, 0, 80)]);
            usleep(600000);
            err('نام کاربری یا رمز اشتباهه.', 401);
        }
        // lost the phone with the codes: «admin_2fa_off» => 'username' in config.php (needs the host), then turn it on again
        if (!empty($a['totp_secret']) && (string)cfg('admin_2fa_off', '') !== (string)$a['username']) {
            $code = (string)($in['code'] ?? '');
            if ($code === '') out(['needCode' => true]);
            if (!rate_ok('adm2|' . $a['id'], 10, 900)) err('تلاش زیاد بود؛ ۱۵ دقیقه بعد دوباره امتحان کن.', 429);
            // each code opens the panel once
            if (!totp_check((string)$a['totp_secret'], $code) || !rate_ok('adm2u|' . $a['id'] . '|' . preg_replace('/\D/', '', $code), 1, 300)) {
                q('INSERT INTO admin_log (at, action, ip, by_admin) VALUES (?, ?, ?, ?)', [now(), 'login_failed', client_ip(), $a['name']]);
                err('کد دومرحله‌ای اشتباهه.', 401);
            }
        }
        // panel addresses (پایداری): only listed ones, or a note on the report bot for a new one
        $ipMode = flag('admin_ip_mode', 'alert');
        if ($ipMode === 'list' && !admin_ip_allowed(client_ip())) {
            q('INSERT INTO admin_log (at, action, ip, by_admin) VALUES (?, ?, ?, ?)', [now(), 'login_failed', client_ip(), $a['name'] . ' (IP)']);
            err('ورود از این آدرس اینترنتی مجاز نیست.', 403);
        }
        if ($ipMode === 'alert' && !(int)val('SELECT COUNT(*) FROM admin_logins WHERE admin_id = ? AND ip = ?', [$a['id'], client_ip()])) {
            require_once __DIR__ . '/../lib/jobs.php';
            send_report("🔐 ورود به پنل اینزو از آدرس جدید\n👤 {$a['name']}\n🌐 " . client_ip() . "\n🕒 " . date('Y-m-d H:i'));
        }
        session_regenerate_id(true);
        $_SESSION['aid'] = (int)$a['id'];
        $_SESSION['ip'] = client_ip();
        $_SESSION['ua'] = sha1((string)($_SERVER['HTTP_USER_AGENT'] ?? ''));
        $_SESSION['at'] = time();
        $_SESSION['gen'] = (int)$a['session_gen'];
        q('UPDATE admins SET last_seen = ? WHERE id = ?', [now(), $a['id']]);
        q('INSERT INTO admin_logins (admin_id, at, ip, ua) VALUES (?, ?, ?, ?)', [$a['id'], now(), client_ip(), mb_substr((string)($_SERVER['HTTP_USER_AGENT'] ?? ''), 0, 250)]);
        audit($a, 'ورود به پنل', 'پنل');
        out(['me' => admin_json($a)]);
    }

    if ($r === 'logout') {
        session_destroy();
        out(['ok' => true]);
    }

    $me = me();
    if ($r === 'me') out(['me' => $me ? admin_json($me) : null]);
    if (!$me) err('دوباره وارد شو.', 401);
    if (flag('admin_ip_mode', 'alert') === 'list' && !admin_ip_allowed(client_ip())) err('دسترسی از این آدرس اینترنتی مجاز نیست.', 403);
    // a new member (or a reset password) must pick their own password first
    if (!empty($me['must_change']) && $r !== 'password') err('اول رمزت رو عوض کن.', 403);
    // … and two-step sign-in comes before anything else for the owner and finance
    if (admin_must_2fa($me) && !in_array($r, ['password', 'twofaStart', 'twofaEnable'], true)) err('اول ورود دومرحله‌ای رو روشن کن.', 403);
    $GLOBALS['ADMIN_ROLE'] = $me['role'];
    $pages = ROLE_PAGES[$me['role']] ?? [];
    $money = in_array('finance', $pages, true);

    // ─────────────── everything the panel shows ───────────────
    if ($r === 'data') {
        $rates = [
            'vat' => (float)flag('vat_rate', '0.10'),
            'fees' => ['gateway' => (float)flag('fee_gateway', '0.01'), 'bale' => (float)flag('fee_bale', '0.01'), 'card' => (float)flag('fee_card', '0')],
        ];
        // devices: newest session per user, and which devices are shared between accounts
        $devs = [];
        $byDevice = [];
        foreach (q('SELECT user_id, platform, app_version, device_model, device_id, last_seen FROM sessions ORDER BY last_seen ASC') as $sx) {
            $devs[$sx['user_id']] = $sx;
            if ($sx['device_id']) $byDevice[$sx['device_id']][$sx['user_id']] = true;
        }
        $shared = [];
        foreach ($byDevice as $ids) if (count($ids) > 1) foreach (array_keys($ids) as $id) $shared[$id] = count($ids) - 1;
        $usage = [];
        foreach (q('SELECT user_id, day, data FROM usage_daily WHERE day >= ? ORDER BY day ASC', [date('Y-m-d', time() - 14 * 86400)]) as $ux) $usage[$ux['user_id']] = json_decode((string)$ux['data'], true) + ['day' => $ux['day']];
        $partnerNames = [];
        foreach (q('SELECT id, name FROM partners') as $px) $partnerNames[$px['id']] = $px['name'];
        // AI spend this month per account (Tomans)
        $aiCost = [];
        try {
            foreach (q("SELECT l.user_id, SUM(l.tokens_in * m.in_price + l.tokens_out * m.out_price) / 1000000 c FROM ai_log l JOIN ai_models m ON m.id = l.model
                        WHERE l.at >= DATE_FORMAT(NOW(), '%Y-%m-01') GROUP BY l.user_id") as $ax) $aiCost[$ax['user_id']] = (float)$ax['c'];
        } catch (Throwable $e) {
        }
        // teams: how many people each shop has, and whose shop a member works on
        $teamSize = [];
        $memberOf = [];
        try {
            foreach (q("SELECT t.owner_id, t.user_id, t.status, o.phone owner_phone FROM team_members t JOIN users o ON o.id = t.owner_id WHERE t.status IN ('invited', 'active')") as $tx) {
                $teamSize[$tx['owner_id']] = ($teamSize[$tx['owner_id']] ?? 0) + 1;
                if ($tx['status'] === 'active' && $tx['user_id']) $memberOf[$tx['user_id']] = $tx['owner_phone'];
            }
        } catch (Throwable $e) {
        }
        $users = [];
        foreach (q('SELECT * FROM users WHERE deleted_at IS NULL ORDER BY id DESC') as $u) {
            $u = roll_ai_month($u);
            $users[] = [
                'id' => (string)$u['id'], 'phone' => $u['phone'], 'plan' => $u['plan_id'], 'mode' => $u['mode'],
                'createdAt' => ms($u['created_at']), 'subStart' => ms($u['sub_started']), 'subEnd' => ms($u['sub_ends']),
                'suspended' => (bool)$u['suspended'], 'suspendReason' => $u['suspend_reason'], 'note' => $u['note'],
                'aiUsed' => (int)$u['ai_used'], 'aiExtra' => (int)$u['ai_extra'], 'aiQuota' => plan_ai_month((string)$u['plan_id']),
                'lastSeen' => ms($u['last_seen']), 'devices' => (int)val('SELECT COUNT(*) FROM sessions WHERE user_id = ?', [$u['id']]),
                'maxDevices' => isset($u['max_devices']) ? (int)$u['max_devices'] : null,
                'aiCost' => round($aiCost[$u['id']] ?? 0), 'aiCap' => ai_user_cap($u), 'aiCapOwn' => isset($u['ai_cost_cap']) ? (int)$u['ai_cost_cap'] : null,
                'syncOff' => !empty($u['sync_off']), 'legalHold' => !empty($u['legal_hold']),
                'teamSize' => $teamSize[$u['id']] ?? 0, 'memberOf' => $memberOf[$u['id']] ?? null,
                'platform' => $devs[$u['id']]['platform'] ?? null, 'appVersion' => $devs[$u['id']]['app_version'] ?? null, 'model' => $devs[$u['id']]['device_model'] ?? null,
                'modelName' => device_name($devs[$u['id']]['platform'] ?? null, $devs[$u['id']]['device_model'] ?? null),
                'tags' => array_values(array_filter(explode(',', (string)($u['tags'] ?? '')))),
                'appsOff' => array_values(array_filter(explode(',', (string)($u['apps_off'] ?? '')))),
                'sharedDevice' => $shared[$u['id']] ?? 0, 'usage' => $usage[$u['id']] ?? null,
                'partner' => $u['ref_partner'] ? ($partnerNames[$u['ref_partner']] ?? null) : null,
            ];
        }
        $txs = [];
        if ($money) {
            $vatOf = fn(int $a) => (int)round($a - $a / (1 + $rates['vat']));
            $seen = [];
            foreach (q("SELECT c.*, r.id AS rid FROM checkouts c LEFT JOIN refunds r ON r.checkout_token = c.token WHERE c.status = 'paid' ORDER BY c.paid_at ASC") as $c) {
                $isPkg = (item((string)$c['item'])['months'] ?? 0) > 0;
                $kind = 'sale';
                if ($isPkg) {
                    $kind = isset($seen[$c['user_id']]) ? 'renewal' : 'sale';
                    $seen[$c['user_id']] = true;
                }
                $amt = (int)$c['amount'];
                // paid through Bale's wallet: the checkout's gateway says so, the method stayed «gateway»
                $meth = ($c['gateway'] ?? '') === 'bale' ? 'bale' : $c['method'];
                $txs[] = [
                    'id' => 'c:' . $c['token'], 'at' => ms($c['paid_at']), 'kind' => $kind, 'amount' => $amt, 'method' => $meth,
                    'storeId' => (string)$c['user_id'], 'plan' => $c['item'], 'fee' => (int)round($amt * ($rates['fees'][$meth] ?? 0)),
                    'vat' => $vatOf($amt), 'ref' => $c['ref_id'] ?: null, 'by' => $c['by_admin'], 'note' => $c['note'], 'coupon' => $c['coupon'],
                    'listPrice' => $c['list_price'] !== null ? (int)$c['list_price'] : null, 'refunded' => $c['rid'] !== null,
                ];
            }
            foreach (q("SELECT r.*, c.user_id, c.item, IF(c.gateway = 'bale', 'bale', c.method) method, c.ref_id FROM refunds r JOIN checkouts c ON c.token = r.checkout_token") as $x) {
                $amt = (int)$x['amount'];
                $txs[] = [
                    'id' => 'r:' . $x['id'], 'at' => ms($x['at']), 'kind' => 'refund', 'amount' => $amt, 'method' => $x['method'],
                    'storeId' => (string)$x['user_id'], 'plan' => $x['item'], 'fee' => -(int)round($amt * ($rates['fees'][$x['method']] ?? 0)),
                    'vat' => $vatOf($amt), 'ref' => $x['ref_id'] ?: null, 'by' => $x['by_admin'], 'note' => $x['note'], 'of' => 'c:' . $x['checkout_token'],
                ];
            }
            foreach (q('SELECT * FROM expenses') as $e) {
                $txs[] = ['id' => 'e:' . $e['id'], 'at' => ms($e['at']), 'kind' => 'expense', 'amount' => (int)$e['amount'], 'fee' => 0, 'vat' => 0,
                    'category' => $e['category'], 'note' => $e['note'], 'ref' => $e['ref'], 'by' => $e['by_admin']];
            }
            usort($txs, fn($a, $b) => $b['at'] <=> $a['at']);
        }
        $data = ['users' => $users, 'txs' => $txs, 'rates' => $rates, 'money' => $money, 'now' => time() * 1000];
        if (in_array('coupons', $pages, true)) {
            $data['coupons'] = array_map(fn($c) => ['code' => $c['code'], 'percent' => (int)$c['percent'], 'maxUses' => (int)$c['max_uses'], 'uses' => (int)$c['uses'], 'until' => ms($c['until']), 'active' => (bool)$c['active'],
                'plans' => array_values(array_filter(explode(',', (string)($c['plans'] ?? '')))), 'firstOnly' => (bool)($c['first_only'] ?? 0), 'oncePerUser' => (bool)($c['once_per_user'] ?? 0),
                'batch' => $c['batch'] ?? null, 'note' => $c['note'] ?? null, 'createdAt' => ms($c['created_at'])],
                q('SELECT * FROM coupons ORDER BY created_at DESC')->fetchAll());
        }
        if ($me['role'] === 'owner') {
            $data['admins'] = array_map('admin_json', q('SELECT * FROM admins WHERE deleted_at IS NULL ORDER BY id')->fetchAll());
            $data['settings'] = [
                'review_demo' => flag('review_demo', '1') === '1', 'signups_open' => flag('signups_open', '1') === '1', 'web_sales' => flag('web_sales', '0') === '1', 'max_devices' => (int)flag('max_devices', '3'), 'sync_e2e' => sync_e2e(),
                'min_version' => flag('min_version', '0.20'), 'notice' => flag('notice', ''),
                'vat_rate' => $rates['vat'], 'fee_gateway' => $rates['fees']['gateway'], 'fee_bale' => $rates['fees']['bale'], 'fee_card' => $rates['fees']['card'],
                'sms' => (string)cfg('sms_provider', 'log'), 'zarinpal' => pay_state(), 'gateway' => pay_gateway(),
                'bale' => !bale_ready() ? 'missing' : (cfg('bale_test', true) ? 'test' : 'live'), 'bale_hook' => flag('bale_hook', '') === bale_hook_url() && bale_ready(), 'bale_bot' => (string)cfg('bale_bot_username', ''),
                'review_phone' => (string)cfg('review_phone'), 'php' => PHP_VERSION,
                'sale_alert' => flag('sale_alert', '1') === '1', 'sms_low' => (int)flag('sms_low', '0'), 'report' => (bool)cfg('report_token'),
            ];
            $data['smsCredit'] = sms_credit();
            $data['security'] = security_todo();
        }
        if (in_array($me['role'], ['owner', 'support'], true)) {
            // the code itself (only kept while no SMS is sent, for testing) opens the account: the owner's eyes only
            $data['codes'] = array_map(fn($c) => ['phone' => $c['phone'], 'code' => $me['role'] === 'owner' ? $c['code_hint'] : null, 'at' => ms($c['created_at']), 'used' => (bool)$c['used'], 'expired' => strtotime((string)$c['expires_at']) < time()],
                q('SELECT * FROM login_codes ORDER BY id DESC LIMIT 40')->fetchAll());
            $data['smsLog'] = cfg('sms_provider', 'log') === 'log';
        }
        $data['health'] = ['cron' => ms(flag('cron_last_run', '') ?: null), 'backup' => ms(flag('last_backup', '') ?: null)];
        $data['openTickets'] = in_array('support', $pages, true) ? (int)val("SELECT COUNT(*) FROM tickets WHERE status = 'open'") : 0;
        $data['newCrashes'] = in_array('crashes', $pages, true) ? (int)val('SELECT COUNT(*) FROM crashes WHERE resolved = 0 AND last_at >= ?', [date('Y-m-d H:i:s', time() - 7 * 86400)]) : 0;
        $data['receiptsOpen'] = in_array('receipts', $pages, true) ? (int)val("SELECT COUNT(*) FROM c2c_receipts WHERE status = 'open'") : 0;
        $data['sharedDevices'] = count($shared);
        $data['maxDevices'] = (int)flag('max_devices', '3');
        $data['followupsTodo'] = in_array('followups', $pages, true) ? (int)val("SELECT COUNT(DISTINCT c.user_id, c.item) FROM checkouts c WHERE c.status IN ('pending','failed') AND c.followup_at IS NULL AND c.created_at >= ? AND c.created_at <= ?
            AND NOT EXISTS (SELECT 1 FROM checkouts p WHERE p.user_id = c.user_id AND p.status = 'paid' AND p.paid_at >= c.created_at)", [date('Y-m-d H:i:s', time() - 7 * 86400), date('Y-m-d H:i:s', time() - 1800)]) : 0;
        out($data);
    }

    require __DIR__ . '/../lib/admin_more.php';
    require __DIR__ . '/../lib/admin_v4.php';
    require_once __DIR__ . '/../lib/shop.php';
    require __DIR__ . '/../lib/admin_v5.php';
    require __DIR__ . '/../lib/admin_net.php';
    require __DIR__ . '/../lib/admin_bot.php';

    if ($r === 'audit') {
        need($me, 'owner');
        $rows = q("SELECT * FROM admin_log WHERE action <> 'login_failed' ORDER BY id DESC LIMIT 1000")->fetchAll();
        out(['list' => array_map(fn($a) => ['id' => (string)$a['id'], 'at' => ms($a['at']), 'by' => $a['by_admin'] ?: 'سیستم', 'action' => $a['action'], 'target' => $a['target'] ?? '', 'detail' => $a['detail'] ?? '', 'userId' => $a['user_id'] ? (string)$a['user_id'] : null], $rows)]);
    }

    // ─────────────── users (subscriptions) ───────────────
    $uid = (int)($in['id'] ?? 0);
    $u = $uid ? user_by_id($uid) : null;
    $label = $u ? phone_label($u['phone']) : '';

    if ($r === 'extend') {
        need($me, 'owner', 'finance');
        if (!$u) err('کاربر پیدا نشد.');
        $plan = (string)($in['plan'] ?? '');
        $it = item($plan);
        if (!$it || $it['months'] <= 0) err('پکیج درست نیست.');
        $amount = max(0, (int)($in['amount'] ?? 0));
        $method = in_array($in['method'] ?? '', ['gateway', 'bale', 'card'], true) ? $in['method'] : 'card';
        $ref = mb_substr(trim((string)($in['ref'] ?? '')), 0, 60);
        $tok = null;
        if ($amount > 0) {
            $tok = random_token(18);
            q('INSERT INTO checkouts (token, user_id, item, amount, status, ref_id, created_at, paid_at, method, list_price, by_admin, note) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
                [$tok, $uid, $plan, $amount, 'paid', $ref ?: null, now(), now(), $method, $it['price'], $me['name'], 'ثبت دستی']);
        }
        apply_purchase($uid, $plan, $tok);
        q('UPDATE users SET suspended = 0, suspend_reason = NULL WHERE id = ?', [$uid]);
        audit($me, 'تمدید دستی', $label, $it['title'] . ($amount ? ' — ' . number_format($amount) . ' تومان' : ' — بدون پرداخت'), $uid);
        out(['ok' => true]);
    }

    if ($r === 'gift') {
        need($me, 'owner', 'finance', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        $days = max(1, min(365, (int)($in['days'] ?? 0)));
        $reason = mb_substr(trim((string)($in['reason'] ?? '')), 0, 200);
        if ($reason === '') err('دلیل رو بنویس.');
        $from = sub_active($u) ? strtotime((string)$u['sub_ends']) : time();
        q('UPDATE users SET sub_ends = ? WHERE id = ?', [date('Y-m-d H:i:s', $from + $days * 86400), $uid]);
        audit($me, 'هدیه‌ی روز رایگان', $label, "$days روز — $reason", $uid);
        out(['ok' => true]);
    }

    if ($r === 'aiGift') {
        need($me, 'owner', 'finance', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        $n = max(-100000, min(100000, (int)($in['n'] ?? 0)));
        q('UPDATE users SET ai_extra = GREATEST(0, ai_extra + ?) WHERE id = ?', [$n, $uid]);
        audit($me, 'پیام هوش مصنوعی', $label, ($n > 0 ? '+' : '') . $n, $uid);
        out(['ok' => true]);
    }

    // ───────────── Nest API tools: switches, usage, and a test bench (AI page) ─────────────
    if ($r === 'tools') {
        need($me, 'owner');
        $out = [];
        foreach (TOOLS as $k => $t) {
            $f = row('SELECT enabled FROM features WHERE k = ?', [$t['feature']]);
            $u = row("SELECT COUNT(*) n, SUM(ok) good, AVG(ms) ms FROM tool_usage WHERE tool = ? AND created_at >= NOW() - INTERVAL 7 DAY", [$k]) ?? [];
            $out[] = ['id' => $k, 'feature' => $t['feature'], 'name' => $t['name'], 'enabled' => (bool)($f['enabled'] ?? false), 'daily' => $t['daily'],
                'week' => (int)($u['n'] ?? 0), 'ok' => (int)($u['good'] ?? 0), 'ms' => (int)round((float)($u['ms'] ?? 0))];
        }
        out(['tools' => $out, 'base' => flag('nest_base', 'https://open.nestapi.ir')]);
    }

    // the assistant's voice, played right in the panel (same site, so the panel may load it)
    if ($r === 'voiceSave') {
        need($me, 'owner');
        $model = (string)($in['model'] ?? '');
        if ($model !== '' && !val('SELECT id FROM ai_models WHERE id = ?', [$model])) err('مدل پیدا نشد.');
        q("UPDATE ai_routes SET main = ? WHERE feature = 'speak'", [$model ?: null]);
        set_flag('tts_voice', mb_substr(trim((string)($in['voice'] ?? '')), 0, 80));
        audit($me, 'صدای دستیار', $model ?: 'Nest', (string)($in['voice'] ?? ''), null);
        out(['ok' => true]);
    }

    if ($r === 'toolSpeak') {
        need($me, 'owner');
        $lang = ($_GET['lang'] ?? '') === 'en' ? 'en' : 'fa';
        $model = (string)($_GET['model'] ?? '');
        if ($model !== '') {
            [$ok, $audio, $ms] = ai_speak((string)($_GET['text'] ?? ''), $lang, $model, (string)($_GET['voice'] ?? ''));
            if (!$ok) err('صدا ساخته نشد: ' . $audio, 502);
            header('Content-Type: audio/mpeg');
            header('Content-Length: ' . strlen($audio));
            echo $audio;
            exit;
        }
        [$ok, $audio, $ms] = tool_speak((string)($_GET['text'] ?? ''), $lang);
        if (!$ok) err('صدا ساخته نشد: ' . $audio, 502);
        header('Content-Type: audio/mpeg');
        header('Content-Length: ' . strlen($audio));
        echo $audio;
        exit;
    }

    if ($r === 'toolToggle') {
        need($me, 'owner');
        $tool = (string)($in['tool'] ?? '');
        if (!isset(TOOLS[$tool])) err('ابزار ناشناخته');
        q('UPDATE features SET enabled = 1 - enabled, updated_at = ? WHERE k = ?', [now(), TOOLS[$tool]['feature']]);
        $on = (bool)val('SELECT enabled FROM features WHERE k = ?', [TOOLS[$tool]['feature']]);
        audit($me, 'ابزار Nest API', TOOLS[$tool]['name'], $on ? 'روشن' : 'خاموش', null);
        out(['ok' => true, 'enabled' => $on]);
    }

    if ($r === 'toolTest') {
        need($me, 'owner');
        $tool = (string)($in['tool'] ?? '');
        if (!isset(TOOLS[$tool])) err('ابزار ناشناخته');
        $args = ['text' => (string)($in['text'] ?? ''), 'to' => (string)($in['to'] ?? ''), 'scale' => (string)($in['scale'] ?? '2'), 'language' => (string)($in['language'] ?? '')];
        $tmp = null;
        if (!empty($in['data'])) {
            $bin = base64_decode(preg_replace('#^data:[^,]*,#', '', (string)$in['data']), true);
            if ($bin === false || strlen($bin) > 15 * 1024 * 1024) err('فایل خراب یا بزرگ‌تر از ۱۵ مگابایته');
            $tmp = tempnam(sys_get_temp_dir(), 'inzo');
            file_put_contents($tmp, $bin);
            $args['path'] = $tmp;
            $args['mime'] = (string)($in['mime'] ?? '');
        }
        $raw = '';
        try {
            $r5 = tool_run($tool, $args);
            [$ok, $res, $ms, $code] = $r5;
            $raw = (string)($r5[4] ?? '');
        } catch (Throwable $e) {
            [$ok, $res, $ms, $code] = [false, $e->getMessage(), 0, 'ERROR'];
        } finally {
            if ($tmp) @unlink($tmp);
        }
        // the panel can't load pictures from other sites: bring the result here and send it inline
        $preview = null;
        if ($ok && in_array($tool, ['remove_bg', 'upscale'], true)) {
            $got = tool_fetch_result($res);
            if ($got) {
                $preview = 'data:' . $got[1] . ';base64,' . base64_encode((string)file_get_contents($got[0]));
                @unlink($got[0]);
            }
        }
        out(['ok' => $ok, 'result' => $res, 'ms' => $ms, 'code' => $code, 'raw' => $raw, 'preview' => $preview]);
    }

    // which apps this account may connect (tg, ig, wa, bl, rb, et)
    if ($r === 'appsOff') {
        need($me, 'owner', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        $known = ['tg', 'ig', 'wa', 'bl', 'rb', 'et'];
        $off = array_values(array_intersect($known, array_map('strval', (array)($in['off'] ?? []))));
        q('UPDATE users SET apps_off = ? WHERE id = ?', [$off ? implode(',', $off) : null, $uid]);
        audit($me, 'دسترسی برنامه‌ها', $label, $off ? 'بسته: ' . implode('، ', $off) : 'همه باز', $uid);
        out(['ok' => true]);
    }

    if ($r === 'suspend' || $r === 'unsuspend') {
        need($me, 'owner', 'finance', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        if ($r === 'suspend') {
            $reason = mb_substr(trim((string)($in['reason'] ?? '')), 0, 300);
            if ($reason === '') err('دلیل رو بنویس.');
            q('UPDATE users SET suspended = 1, suspend_reason = ? WHERE id = ?', [$reason, $uid]);
            q('DELETE FROM sessions WHERE user_id = ?', [$uid]);
            audit($me, 'تعلیق حساب', $label, $reason, $uid);
        } else {
            q('UPDATE users SET suspended = 0, suspend_reason = NULL WHERE id = ?', [$uid]);
            audit($me, 'رفع تعلیق', $label, '', $uid);
        }
        out(['ok' => true]);
    }

    if ($r === 'note') {
        need($me, 'owner', 'finance', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        $note = mb_substr(trim((string)($in['note'] ?? '')), 0, 500);
        q('UPDATE users SET note = ? WHERE id = ?', [$note, $uid]);
        audit($me, 'یادداشت', $label, $note, $uid);
        out(['ok' => true]);
    }

    // the devices a number is signed in on, and signing one out (support: no 14-day wait)
    if ($r === 'devices') {
        need($me, 'owner', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        out(['list' => array_map(fn($x) => device_json($x), device_sessions($uid)), 'limit' => device_limit($u)]);
    }
    if ($r === 'dropDevice') {
        need($me, 'owner', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        $sid = (string)($in['sid'] ?? '');
        $s = row('SELECT * FROM sessions WHERE user_id = ? AND token_hash LIKE ?', [$uid, preg_replace('/[^0-9a-f]/', '', $sid) . '%']);
        if (!$s || device_drop($uid, $sid) !== true) err('این دستگاه دیگه وارد نیست.');
        audit($me, 'خروج دستگاه', $label, device_name($s['platform'] ?? null, $s['device_model'] ?? null) ?? 'دستگاه', $uid);
        out(['ok' => true]);
    }

    // a shop's team (as its owner sees it), for the user's page
    if ($r === 'team') {
        need($me, 'owner', 'support', 'finance');
        if (!$u) err('کاربر پیدا نشد.');
        $list = [];
        try {
            $list = q("SELECT * FROM team_members WHERE owner_id = ? AND status IN ('invited', 'active') ORDER BY id", [$uid])->fetchAll();
        } catch (Throwable $e) {
        }
        out(['list' => array_map(fn($m) => team_member_json($m, true) + ['lastSeenMs' => ms($m['last_seen'])], $list), 'max' => team_max()]);
    }
    // remove someone from a shop's team (support, e.g. a lost phone)
    if ($r === 'teamRevoke') {
        need($me, 'owner', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        $id = (int)preg_replace('/\D/', '', (string)($in['member'] ?? ''));
        $m = row('SELECT * FROM team_members WHERE id = ? AND owner_id = ?', [$id, $uid]);
        if (!$m) err('پیدا نشد.');
        q("UPDATE team_members SET status = 'revoked' WHERE id = ?", [$id]);
        audit($me, 'حذف عضو تیم', $label, $m['name'] . ' · ' . $m['phone'], $uid);
        out(['ok' => true]);
    }

    // keep everything of this account (sealed copies, logs) past its usual time, for a court order
    if ($r === 'legalHold') {
        need($me, 'owner');
        if (!$u) err('کاربر پیدا نشد.');
        $on = !empty($in['on']);
        q('UPDATE users SET legal_hold = ? WHERE id = ?', [$on ? 1 : 0, $uid]);
        audit($me, $on ? 'حفظ داده برای دستور قضایی' : 'پایان حفظ قضایی', $label, '', $uid);
        out(['ok' => true]);
    }

    // this account's monthly AI spend cap in Tomans (null = its package's; 0 = no cap)
    if ($r === 'aiCap') {
        need($me, 'owner');
        if (!$u) err('کاربر پیدا نشد.');
        $cap = ($in['cap'] ?? null) === null ? null : max(0, min(1000000000, (int)$in['cap']));
        q('UPDATE users SET ai_cost_cap = ? WHERE id = ?', [$cap, $uid]);
        audit($me, 'سقف هزینه‌ی هوش مصنوعی', $label, $cap === null ? 'طبق پکیج' : ($cap === 0 ? 'بدون سقف' : number_format($cap) . ' تومان'), $uid);
        out(['ok' => true]);
    }

    // how many devices this number may be signed in on (0 = the default for everyone)
    if ($r === 'maxDevices') {
        need($me, 'owner', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        $n = max(0, min(20, (int)($in['n'] ?? 0)));
        q('UPDATE users SET max_devices = ? WHERE id = ?', [$n ?: null, $uid]);
        audit($me, 'تعداد دستگاه', $label, $n ? fa_digits($n) . ' دستگاه' : 'پیش‌فرض', $uid);
        out(['ok' => true]);
    }

    if ($r === 'signout') {
        need($me, 'owner', 'support');
        if (!$u) err('کاربر پیدا نشد.');
        q('DELETE FROM sessions WHERE user_id = ?', [$uid]);
        audit($me, 'خروج از همه‌ی دستگاه‌ها', $label, '', $uid);
        out(['ok' => true]);
    }

    // ─────────────── finance ───────────────
    if ($r === 'addExpense') {
        need($me, 'owner', 'finance');
        $amount = (int)($in['amount'] ?? 0);
        $cat = mb_substr(trim((string)($in['category'] ?? '')), 0, 60);
        if ($amount <= 0 || $cat === '') err('مبلغ و دسته لازمه.');
        q('INSERT INTO expenses (at, amount, category, note, ref, by_admin, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [from_ms($in['at'] ?? time() * 1000), $amount, $cat, mb_substr(trim((string)($in['note'] ?? '')), 0, 300), mb_substr(trim((string)($in['ref'] ?? '')), 0, 80) ?: null, $me['name'], now()]);
        audit($me, 'ثبت هزینه', $cat, trim((string)($in['note'] ?? '')) . ' — ' . number_format($amount) . ' تومان');
        out(['ok' => true]);
    }

    if ($r === 'deleteTx') {
        need($me, 'owner', 'finance');
        $id = (string)($in['txId'] ?? '');
        if (!preg_match('/^e:(\d+)$/', $id, $m)) err('فقط هزینه‌ها قابل حذف‌اند.');
        $e = row('SELECT * FROM expenses WHERE id = ?', [(int)$m[1]]);
        if (!$e) err('پیدا نشد.');
        q('DELETE FROM expenses WHERE id = ?', [(int)$m[1]]);
        audit($me, 'حذف هزینه', $e['category'], $e['note'] . ' — ' . number_format((int)$e['amount']) . ' تومان');
        out(['ok' => true]);
    }

    if ($r === 'refund') {
        need($me, 'owner', 'finance');
        $id = (string)($in['txId'] ?? '');
        $note = mb_substr(trim((string)($in['note'] ?? '')), 0, 300);
        if (!preg_match('/^c:([A-Za-z0-9_-]{10,64})$/', $id, $m)) err('این تراکنش قابل بازپرداخت نیست.');
        $c = row("SELECT * FROM checkouts WHERE token = ? AND status = 'paid'", [$m[1]]);
        if (!$c) err('پیدا نشد.');
        if (val('SELECT id FROM refunds WHERE checkout_token = ?', [$c['token']])) err('قبلاً بازپرداخت شده.');
        $pdo = db();
        $pdo->beginTransaction();
        q('INSERT INTO refunds (checkout_token, at, amount, note, by_admin) VALUES (?, ?, ?, ?, ?)', [$c['token'], now(), (int)$c['amount'], $note, $me['name']]);
        // take back what was bought
        $it = item((string)$c['item']);
        $cu = user_by_id((int)$c['user_id']);
        if ($it && $cu) {
            if ($it['months'] > 0) {
                // take back only this purchase's months; the days that were there before it (trial or
                // gift) stay — and so does the plan it had, when no other paid package is left
                $ends = max(time(), strtotime('-' . $it['months'] . ' months', strtotime((string)$cu['sub_ends'])));
                if (!empty($c['prev_ends'])) $ends = max($ends, strtotime((string)$c['prev_ends']));
                $plan = $cu['plan_id'];
                $otherPaid = (int)val("SELECT COUNT(*) FROM checkouts c LEFT JOIN refunds r ON r.checkout_token = c.token
                    WHERE c.user_id = ? AND c.status = 'paid' AND c.token <> ? AND r.id IS NULL AND c.item IN ('" . implode("','", array_keys(array_filter(INZO_ITEMS, fn($x) => $x['months'] > 0))) . "')", [$cu['id'], $c['token']]);
                if (!empty($c['prev_plan']) && !$otherPaid) $plan = $c['prev_plan'];
                q('UPDATE users SET sub_ends = ?, plan_id = ? WHERE id = ?', [date('Y-m-d H:i:s', $ends), $plan, $cu['id']]);
                if (!empty($c['prev_site']) || $it['site_months'] > 0) {
                    // the website's part of a pack goes back; the trial's free days it had stay
                    $se = $it['site_months'] > 0 ? strtotime('-' . $it['site_months'] . ' months', (int)strtotime((string)($cu['site_ends'] ?? 'now'))) : (int)strtotime((string)($cu['site_ends'] ?? 'now'));
                    if (!empty($c['prev_site'])) $se = max($se, (int)strtotime((string)$c['prev_site']));
                    if ($it['site_months'] > 0) q('UPDATE users SET site_ends = ? WHERE id = ?', [date('Y-m-d H:i:s', max(time(), $se)), $cu['id']]);
                }
            } elseif ($it['site_months'] > 0) {
                // the shop website: back by this purchase's months, never before what it had before
                $ends = strtotime('-' . $it['site_months'] . ' months', (int)strtotime((string)($cu['site_ends'] ?? 'now')));
                if (!empty($c['prev_ends'])) $ends = max($ends, (int)strtotime((string)$c['prev_ends']));
                q('UPDATE users SET site_ends = ? WHERE id = ?', [$ends > time() ? date('Y-m-d H:i:s', $ends) : now(), $cu['id']]);
            } else {
                q('UPDATE users SET ai_extra = GREATEST(0, ai_extra - ?) WHERE id = ?', [$it['ai'], $cu['id']]);
            }
        }
        $pdo->commit();
        audit($me, 'بازپرداخت', $cu ? phone_label($cu['phone']) : '', number_format((int)$c['amount']) . ' تومان — ' . $note, $cu ? (int)$cu['id'] : null);
        out(['ok' => true]);
    }

    // ─────────────── coupons ───────────────
    if ($r === 'addCoupon' || $r === 'editCoupon') {
        need($me, 'owner', 'finance', 'marketing');
        $p = (int)($in['percent'] ?? 0);
        $max = (int)($in['maxUses'] ?? 0);
        $plans = array_values(array_filter(array_map('strval', (array)($in['plans'] ?? [])), fn($x) => item($x) !== null));
        $rules = [implode(',', $plans) ?: null, !empty($in['firstOnly']) ? 1 : 0, !empty($in['oncePerUser']) ? 1 : 0, mb_substr(trim((string)($in['note'] ?? '')), 0, 200) ?: null];
        if ($p < 1 || $p > 100 || $max < 1) err('درصد (۱ تا ۱۰۰) و تعداد استفاده لازمه.');
        $until = from_ms($in['until'] ?? 0);
        $ruleText = ($plans ? ' — فقط ' . implode('، ', $plans) : '') . ($rules[1] ? ' — خرید اول' : '') . ($rules[2] ? ' — هر نفر یک بار' : '');
        if ($r === 'editCoupon') {
            $code = (string)($in['code'] ?? '');
            if (!val('SELECT code FROM coupons WHERE code = ?', [$code])) err('پیدا نشد.');
            q('UPDATE coupons SET percent = ?, max_uses = ?, until = ?, plans = ?, first_only = ?, once_per_user = ?, note = ? WHERE code = ?', [$p, $max, $until, ...$rules, $code]);
            audit($me, 'ویرایش کد تخفیف', $code, "$p٪ — حداکثر $max بار" . $ruleText);
            out(['ok' => true]);
        }
        // a batch: N unique codes (PREFIX-XXXXX), each usable $max times
        $count = max(1, min(1000, (int)($in['count'] ?? 1)));
        if ($count > 1) {
            $prefix = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string)($in['code'] ?? '')));
            if (!preg_match('/^[A-Z0-9]{2,10}$/', $prefix)) err('یه پیشوند ۲ تا ۱۰ حرفی انگلیسی بنویس.');
            $batch = $prefix . '-' . date('ymd-His');
            $made = [];
            $alpha = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
            while (count($made) < $count) {
                $c = $prefix;
                for ($i = 0; $i < 6; $i++) $c .= $alpha[random_int(0, strlen($alpha) - 1)];
                if (isset($made[$c]) || val('SELECT code FROM coupons WHERE code = ?', [$c])) continue;
                q('INSERT INTO coupons (code, percent, max_uses, uses, until, active, created_at, plans, first_only, once_per_user, note, batch) VALUES (?, ?, ?, 0, ?, 1, ?, ?, ?, ?, ?, ?)', [$c, $p, $max, $until, now(), ...$rules, $batch]);
                $made[$c] = true;
            }
            audit($me, 'ساخت دسته‌ای کد تخفیف', $batch, "$count کد — $p٪" . $ruleText);
            out(['ok' => true, 'codes' => array_keys($made), 'batch' => $batch]);
        }
        $code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string)($in['code'] ?? '')));
        if (!preg_match('/^[A-Z0-9]{3,20}$/', $code)) err('کد باید ۳ تا ۲۰ حرف و عدد انگلیسی باشه.');
        if (val('SELECT code FROM coupons WHERE code = ?', [$code]) || val('SELECT id FROM partners WHERE code = ?', [$code])) err('این کد قبلاً ساخته شده.');
        q('INSERT INTO coupons (code, percent, max_uses, uses, until, active, created_at, plans, first_only, once_per_user, note) VALUES (?, ?, ?, 0, ?, 1, ?, ?, ?, ?, ?)', [$code, $p, $max, $until, now(), ...$rules]);
        audit($me, 'ساخت کد تخفیف', $code, "$p٪ — حداکثر $max بار" . $ruleText);
        out(['ok' => true]);
    }

    if ($r === 'toggleCoupon') {
        need($me, 'owner', 'finance', 'marketing');
        $code = (string)($in['code'] ?? '');
        $c = row('SELECT * FROM coupons WHERE code = ?', [$code]);
        if (!$c) err('پیدا نشد.');
        q('UPDATE coupons SET active = ? WHERE code = ?', [$c['active'] ? 0 : 1, $code]);
        audit($me, $c['active'] ? 'غیرفعال کردن کد' : 'فعال کردن کد', $code);
        out(['ok' => true]);
    }

    // a code (or a whole batch) gone for good — the purchases that used it keep its name (owner only)
    if ($r === 'deleteCoupon') {
        need($me, 'owner');
        if (!empty($in['batch'])) {
            $b = (string)$in['batch'];
            $n = (int)val('SELECT COUNT(*) FROM coupons WHERE batch = ?', [$b]);
            if (!$n) err('پیدا نشد.');
            q('DELETE FROM coupons WHERE batch = ?', [$b]);
            audit($me, 'حذف دسته‌ی کد تخفیف', $b, "$n کد");
            out(['ok' => true]);
        }
        $code = (string)($in['code'] ?? '');
        $c = row('SELECT * FROM coupons WHERE code = ?', [$code]);
        if (!$c) err('پیدا نشد.');
        q('DELETE FROM coupons WHERE code = ?', [$code]);
        audit($me, 'حذف کد تخفیف', $code, (int)$c['uses'] . ' بار استفاده شده بود');
        out(['ok' => true]);
    }

    // ─────────────── team ───────────────
    if ($r === 'saveAdmin') {
        need($me, 'owner');
        $name = mb_substr(trim((string)($in['name'] ?? '')), 0, 80);
        $username = strtolower(trim((string)($in['username'] ?? '')));
        $role = (string)($in['role'] ?? 'support');
        if ($name === '' || !preg_match('/^[a-z0-9._-]{3,40}$/', $username) || !isset(ROLE_PAGES[$role])) err('نام، نام کاربری (انگلیسی) و نقش لازمه.');
        $id = (int)($in['id'] ?? 0);
        $dup = val('SELECT id FROM admins WHERE username = ? AND id <> ?', [$username, $id]);
        if ($dup) err('این نام کاربری قبلاً هست.');
        $pw = (string)($in['password'] ?? '');
        if ($id) {
            $a = row('SELECT * FROM admins WHERE id = ?', [$id]);
            if (!$a) err('پیدا نشد.');
            if ((int)$a['id'] === (int)$me['id'] && ($role !== 'owner' || empty($in['active']))) err('نقش یا وضعیت خودت رو نمی‌تونی عوض کنی.');
            if ((string)$a['role'] !== $role) q('UPDATE admins SET session_gen = session_gen + 1 WHERE id = ?', [$id]);
            q('UPDATE admins SET name = ?, username = ?, role = ?, active = ? WHERE id = ?', [$name, $username, $role, !empty($in['active']) ? 1 : 0, $id]);
            if ($pw !== '') {
                if (mb_strlen($pw) < 10) err('رمز باید دست‌کم ۱۰ حرف باشه.');
                q('UPDATE admins SET pass_hash = ?, must_change = 1, session_gen = session_gen + 1 WHERE id = ?', [password_hash($pw, PASSWORD_DEFAULT), $id]);
            }
            if (!empty($in['resetTwofa'])) q('UPDATE admins SET totp_secret = NULL WHERE id = ?', [$id]);
            audit($me, 'ویرایش عضو تیم', $name, ROLE_NAMES[$role] . (!empty($in['active']) ? '' : ' — غیرفعال') . ($pw !== '' ? ' — رمز جدید' : '') . (!empty($in['resetTwofa']) ? ' — حذف کد دومرحله‌ای' : ''));
        } else {
            if (mb_strlen($pw) < 10) err('رمز اولیه باید دست‌کم ۱۰ حرف باشه.');
            q('INSERT INTO admins (username, name, role, pass_hash, active, must_change, created_at) VALUES (?, ?, ?, ?, 1, 1, ?)',
                [$username, $name, $role, password_hash($pw, PASSWORD_DEFAULT), now()]);
            audit($me, 'افزودن عضو تیم', $name, ROLE_NAMES[$role] . ' — ' . $username);
        }
        out(['ok' => true]);
    }

    // ─────────────── my account ───────────────
    if ($r === 'password') {
        if (!password_verify((string)($in['current'] ?? ''), (string)$me['pass_hash'])) err('رمز فعلی اشتباهه.');
        $pw = (string)($in['next'] ?? '');
        if (mb_strlen($pw) < 10) err('رمز جدید باید دست‌کم ۱۰ حرف باشه.');
        if ($pw === (string)$in['current']) err('رمز جدید باید با رمز فعلی فرق داشته باشه.');
        // every other browser signed in with the old password is out
        q('UPDATE admins SET pass_hash = ?, must_change = 0, session_gen = session_gen + 1 WHERE id = ?', [password_hash($pw, PASSWORD_DEFAULT), $me['id']]);
        $_SESSION['gen'] = (int)$me['session_gen'] + 1;
        audit($me, 'تغییر رمز', $me['name']);
        out(['ok' => true]);
    }

    if ($r === 'twofaStart') {
        if (!empty($me['totp_secret'])) err('ورود دومرحله‌ای همین الان روشنه؛ اول خاموشش کن.');
        $secret = totp_secret();
        $_SESSION['totp_pending'] = $secret;
        $label = rawurlencode('Inzo Admin:' . $me['username']);
        out(['secret' => $secret, 'url' => "otpauth://totp/$label?secret=$secret&issuer=Inzo%20Admin&digits=6&period=30"]);
    }

    if ($r === 'twofaEnable') {
        $secret = (string)($_SESSION['totp_pending'] ?? '');
        if (!empty($me['totp_secret'])) err('ورود دومرحله‌ای همین الان روشنه.');
        if ($secret === '' || !totp_check($secret, (string)($in['code'] ?? ''))) err('کد درست نیست؛ ساعت گوشی رو هم چک کن.');
        q('UPDATE admins SET totp_secret = ? WHERE id = ?', [$secret, $me['id']]);
        unset($_SESSION['totp_pending']);
        audit($me, 'فعال کردن ورود دومرحله‌ای', $me['name']);
        out(['ok' => true]);
    }

    if ($r === 'twofaDisable') {
        if (!rate_ok('adm2|' . $me['id'], 10, 900)) err('تلاش زیاد بود؛ ۱۵ دقیقه بعد دوباره امتحان کن.', 429);
        if (!password_verify((string)($in['password'] ?? ''), (string)$me['pass_hash'])) err('رمز اشتباهه.');
        // a browser left open isn't enough: the code too
        if ((string)cfg('admin_2fa_off', '') !== (string)$me['username'] && !totp_check((string)$me['totp_secret'], (string)($in['code'] ?? ''))) err('کد ۶ رقمی درست نیست (گوشیت رو گم کردی؟ راهش توی config.sample.php هست).');
        q('UPDATE admins SET totp_secret = NULL WHERE id = ?', [$me['id']]);
        audit($me, 'خاموش کردن ورود دومرحله‌ای', $me['name']);
        out(['ok' => true]);
    }

    // ─────────────── settings ───────────────
    if ($r === 'settings') {
        need($me, 'owner');
        $changes = [];
        foreach (['review_demo', 'signups_open', 'web_sales', 'sale_alert'] as $k) {
            if (array_key_exists($k, $in)) {
                set_flag($k, !empty($in[$k]) ? '1' : '0');
                $changes[] = $k;
            }
        }
        foreach (['min_version' => 20, 'notice' => 400] as $k => $len) {
            if (array_key_exists($k, $in)) {
                set_flag($k, mb_substr(trim((string)$in[$k]), 0, $len));
                $changes[] = $k;
            }
        }
        if (array_key_exists('sync_e2e', $in)) {
            need($me, 'owner');
            sync_set_e2e(!empty($in['sync_e2e']));
            $changes[] = 'sync_e2e';
        }
        if (array_key_exists('max_devices', $in)) {
            set_flag('max_devices', (string)max(1, min(20, (int)$in['max_devices'])));
            $changes[] = 'max_devices';
        }
        if (array_key_exists('sms_low', $in)) {
            set_flag('sms_low', (string)max(0, (int)$in['sms_low']));
            $changes[] = 'sms_low';
        }
        foreach (['vat_rate', 'fee_gateway', 'fee_bale', 'fee_card'] as $k) {
            if (array_key_exists($k, $in)) {
                $v = (float)$in[$k];
                if ($v < 0 || $v > 0.5) err('نرخ باید بین ۰ تا ۰٫۵ باشه.');
                set_flag($k, (string)$v);
                $changes[] = $k;
            }
        }
        audit($me, 'تغییر تنظیمات', 'تنظیمات', implode('، ', $changes));
        out(['ok' => true]);
    }

    err('not found', 404);
} catch (Throwable $e) {
    if (db()->inTransaction()) db()->rollBack();
    error_log('inzo admin: ' . $e->getMessage());
    err('خطای سرور؛ دوباره امتحان کن.', 500);
}
