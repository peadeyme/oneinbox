<?php
declare(strict_types=1);

/*
 * admin.inzochat.ir — Inzo admin panel.
 * Pages (?p=): dash, users, user&id=, payments, codes, flags, hash, login, logout
 */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/page.php';

session_name('inzo_admin');
session_set_cookie_params(['lifetime' => 0, 'path' => '/', 'secure' => !empty($_SERVER['HTTPS']), 'httponly' => true, 'samesite' => 'Strict']);
session_start();

$p = (string)($_GET['p'] ?? 'dash');
$post = ($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'POST';

function csrf(): string
{
    if (empty($_SESSION['csrf'])) $_SESSION['csrf'] = random_token(24);
    return '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '">';
}

function csrf_ok(): bool
{
    return isset($_POST['csrf'], $_SESSION['csrf']) && hash_equals((string)$_SESSION['csrf'], (string)$_POST['csrf']);
}

function logged_in(): bool
{
    return !empty($_SESSION['admin']) && ($_SESSION['ip'] ?? '') === client_ip() && ($_SESSION['at'] ?? 0) > time() - 8 * 3600;
}

function log_admin(string $action, ?int $userId = null): void
{
    try {
        q('INSERT INTO admin_log (at, action, user_id, ip) VALUES (?, ?, ?, ?)', [now(), mb_substr($action, 0, 200), $userId, client_ip()]);
    } catch (Throwable $e) {
    }
}

function go(string $to): void
{
    header('Location: ?' . $to, true, 303);
    exit;
}

function flash(?string $msg = null): ?string
{
    if ($msg !== null) {
        $_SESSION['flash'] = $msg;
        return null;
    }
    $m = $_SESSION['flash'] ?? null;
    unset($_SESSION['flash']);
    return $m;
}

// ───────────── password hash helper (only while no password is set) ─────────────
if ($p === 'hash') {
    page_head('ساخت رمز ادمین', admin_css());
    echo '<div class="login"><div class="card">';
    if (cfg('admin_pass_hash')) {
        echo '<h2>رمز ادمین قبلاً تنظیم شده</h2><p class="muted">برای عوض کردنش، مقدار admin_pass_hash رو تو config.php خالی کن و این صفحه رو دوباره باز کن.</p>';
    } elseif ($post && strlen((string)($_POST['pw'] ?? '')) >= 10) {
        $hash = password_hash((string)$_POST['pw'], PASSWORD_DEFAULT);
        echo '<h2>این متن رو کپی کن</h2><p class="muted">تو config.php جلوی <span class="ltr">admin_pass_hash</span> بین دو تا \' بذار و ذخیره کن.</p>';
        echo '<textarea readonly rows="3" class="ltr" style="width:100%;direction:ltr" onclick="this.select()">' . h($hash) . '</textarea>';
    } else {
        if ($post) echo '<p style="color:var(--red)">رمز باید دست‌کم ۱۰ حرف باشه.</p>';
        echo '<h2>یه رمز قوی برای پنل انتخاب کن</h2><form method="post"><label>رمز (دست‌کم ۱۰ حرف)</label><input type="password" name="pw" autocomplete="new-password" required minlength="10"><br><br><button class="btn">ساختن</button></form>';
    }
    echo '</div></div>';
    page_foot();
    exit;
}

// ───────────── login / logout ─────────────
if ($p === 'logout') {
    session_destroy();
    go('p=login');
}

if (!logged_in()) {
    $err = null;
    if ($post) {
        $fails = (int)val("SELECT COUNT(*) FROM admin_log WHERE action = 'login_failed' AND ip = ? AND at > ?", [client_ip(), date('Y-m-d H:i:s', time() - 900)]);
        if ($fails >= 8) {
            $err = 'تلاش زیاد بود؛ ۱۵ دقیقه بعد دوباره امتحان کن.';
        } elseif (!cfg('admin_pass_hash')) {
            $err = 'اول رمز ادمین رو بساز: ?p=hash';
        } elseif (hash_equals((string)cfg('admin_user'), (string)($_POST['u'] ?? '')) && password_verify((string)($_POST['pw'] ?? ''), (string)cfg('admin_pass_hash'))) {
            session_regenerate_id(true);
            $_SESSION['admin'] = 1;
            $_SESSION['ip'] = client_ip();
            $_SESSION['at'] = time();
            log_admin('login');
            go('p=dash');
        } else {
            log_admin('login_failed');
            usleep(600000);
            $err = 'نام کاربری یا رمز اشتباهه.';
        }
    }
    page_head('ورود · پنل Inzo', admin_css());
    echo '<div class="login"><div class="brand"><img src="assets/icon.png" alt=""><b class="ltr">Inzo</b> <span class="muted">پنل مدیریت</span></div><div class="card">';
    if ($err) echo '<p style="color:var(--red);margin-top:0">' . h($err) . '</p>';
    echo '<form method="post"><label>نام کاربری</label><input name="u" autocomplete="username" class="ltr" style="width:100%" required>';
    echo '<label>رمز</label><input type="password" name="pw" autocomplete="current-password" required><br><br><button class="btn">ورود</button></form>';
    echo '</div></div>';
    page_foot();
    exit;
}

// ───────────── actions (POST) ─────────────
if ($post) {
    if (!csrf_ok()) {
        flash('نشست منقضی شد؛ دوباره امتحان کن.');
        go('p=' . urlencode($p));
    }
    $a = (string)($_POST['a'] ?? '');
    $uid = (int)($_POST['id'] ?? 0);
    if ($a === 'extend' && $uid) {
        $days = max(-365, min(3650, (int)($_POST['days'] ?? 0)));
        $u = user_by_id($uid);
        if ($u && $days !== 0) {
            $from = sub_active($u) ? strtotime((string)$u['sub_ends']) : time();
            q('UPDATE users SET sub_ends = ? WHERE id = ?', [date('Y-m-d H:i:s', $from + $days * 86400), $uid]);
            log_admin("extend $days days", $uid);
            flash(fa_digits($days) . ' روز به اشتراک اضافه شد.');
        }
        go('p=user&id=' . $uid);
    }
    if ($a === 'plan' && $uid) {
        $plan = (string)($_POST['plan'] ?? '');
        if ($plan === 'trial' || (item($plan)['months'] ?? 0) > 0) {
            q('UPDATE users SET plan_id = ? WHERE id = ?', [$plan, $uid]);
            log_admin("plan → $plan", $uid);
            flash('پکیج عوض شد.');
        }
        go('p=user&id=' . $uid);
    }
    if ($a === 'ai' && $uid) {
        $n = max(-100000, min(100000, (int)($_POST['n'] ?? 0)));
        q('UPDATE users SET ai_extra = GREATEST(0, ai_extra + ?) WHERE id = ?', [$n, $uid]);
        log_admin("ai extra $n", $uid);
        flash('پیام هوش مصنوعی به‌روز شد.');
        go('p=user&id=' . $uid);
    }
    if ($a === 'note' && $uid) {
        q('UPDATE users SET note = ? WHERE id = ?', [mb_substr(trim((string)($_POST['note'] ?? '')), 0, 500), $uid]);
        flash('یادداشت ذخیره شد.');
        go('p=user&id=' . $uid);
    }
    if ($a === 'logout_all' && $uid) {
        q('DELETE FROM sessions WHERE user_id = ?', [$uid]);
        log_admin('sign out everywhere', $uid);
        flash('از همه‌ی دستگاه‌ها خارج شد.');
        go('p=user&id=' . $uid);
    }
    if ($a === 'flags') {
        foreach (['review_demo', 'signups_open'] as $k) set_flag($k, isset($_POST[$k]) ? '1' : '0');
        set_flag('min_version', mb_substr(trim((string)($_POST['min_version'] ?? '')), 0, 20));
        set_flag('notice', mb_substr(trim((string)($_POST['notice'] ?? '')), 0, 400));
        log_admin('flags saved');
        flash('تنظیمات ذخیره شد.');
        go('p=flags');
    }
    go('p=dash');
}

// ───────────── layout ─────────────
function admin_css(): string
{
    return <<<CSS
.login{max-width:380px;margin:12vh auto;padding:0 16px}
.brand{display:flex;align-items:center;gap:10px;margin-bottom:16px}
.brand img{width:38px;height:38px;border-radius:10px}.brand b{font-size:20px}
.shell{display:flex;min-height:100vh}
nav{width:220px;background:var(--card);border-left:1px solid var(--line);padding:18px 12px;position:sticky;top:0;height:100vh;flex-shrink:0}
nav a{display:flex;gap:10px;align-items:center;padding:10px 12px;border-radius:11px;color:var(--ink);margin-bottom:2px;font-size:14.5px}
nav a.on{background:var(--accent-soft);color:var(--accent);font-weight:700}
nav a:hover{background:var(--bg)}
main{flex:1;padding:24px;max-width:1150px}
h1{font-size:24px;margin:0 0 18px}h2{font-size:17px;margin:0 0 12px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:12px;margin-bottom:18px}
.stat .n{font-size:26px;font-weight:700;margin-top:6px}.stat .l{color:var(--sub);font-size:13px}
table{width:100%;border-collapse:collapse;font-size:14px}
th{color:var(--sub);font-weight:400;text-align:right;padding:9px 10px;border-bottom:1px solid var(--line);white-space:nowrap}
td{padding:10px;border-bottom:1px solid var(--line)}
tr:last-child td{border-bottom:0}
.tbl{overflow-x:auto}
.toolbar{display:flex;gap:10px;margin-bottom:14px;flex-wrap:wrap}
.toolbar input{max-width:280px}
.flash{background:var(--green-bg);color:var(--green);padding:10px 14px;border-radius:12px;margin-bottom:14px}
.two{display:grid;grid-template-columns:1fr 1fr;gap:12px}
.inline{display:flex;gap:8px;align-items:center}.inline input,.inline select{width:auto;flex:1}
.kv{display:flex;justify-content:space-between;padding:9px 0;border-bottom:1px solid var(--line)}.kv:last-child{border:0}
.bar{height:120px;display:flex;align-items:flex-end;gap:4px;margin-top:8px}
.bar div{flex:1;background:var(--accent);border-radius:5px 5px 0 0;min-height:2px;opacity:.85}
.switch{display:flex;align-items:center;gap:10px;margin:10px 0}.switch input{width:auto}
@media (max-width:760px){.shell{display:block}nav{width:auto;height:auto;position:static;display:flex;overflow-x:auto;border:0;border-bottom:1px solid var(--line);padding:8px}nav a{white-space:nowrap}nav .brand{display:none}main{padding:14px}.two{grid-template-columns:1fr}}
CSS;
}

function shell_start(string $p, string $title): void
{
    page_head($title . ' · پنل Inzo', admin_css());
    $items = ['dash' => '📊 داشبورد', 'users' => '👥 کاربران', 'payments' => '💳 پرداخت‌ها', 'codes' => '🔑 کدهای ورود', 'flags' => '⚙️ تنظیمات'];
    echo '<div class="shell"><nav><div class="brand"><img src="assets/icon.png" alt=""><b class="ltr">Inzo</b></div>';
    foreach ($items as $k => $label) echo '<a class="' . ($p === $k || ($p === 'user' && $k === 'users') ? 'on' : '') . '" href="?p=' . $k . '">' . $label . '</a>';
    echo '<a href="?p=logout" class="muted">↩︎ خروج</a></nav><main>';
    if ($m = flash()) echo '<div class="flash">' . h($m) . '</div>';
}

function shell_end(): void
{
    echo '</main></div>';
    page_foot();
}

function sub_pill(array $u): string
{
    if ($u['deleted_at']) return '<span class="pill red">حذف‌شده</span>';
    if (!sub_active($u)) return '<span class="pill red">تمام‌شده</span>';
    if ($u['plan_id'] === 'trial') return '<span class="pill amber">آزمایشی</span>';
    return '<span class="pill green">' . h(plan_title((string)$u['plan_id'])) . '</span>';
}

function when(?string $t): string
{
    if (!$t) return '—';
    $d = time() - strtotime($t);
    if ($d < 60) return 'همین الان';
    if ($d < 3600) return fa_digits((int)($d / 60)) . ' دقیقه پیش';
    if ($d < 86400) return fa_digits((int)($d / 3600)) . ' ساعت پیش';
    if ($d < 30 * 86400) return fa_digits((int)($d / 86400)) . ' روز پیش';
    return fa_digits(date('Y/m/d', strtotime($t)));
}

function phone_cell(string $p): string
{
    return '<span class="ltr">' . h(fa_digits($p)) . '</span>';
}

// ───────────── pages ─────────────
if ($p === 'dash') {
    shell_start($p, 'داشبورد');
    $today = date('Y-m-d 00:00:00');
    $month = date('Y-m-01 00:00:00');
    $stats = [
        ['کل کاربران', fa_digits(number_format((int)val('SELECT COUNT(*) FROM users WHERE deleted_at IS NULL')))],
        ['ثبت‌نام امروز', fa_digits((int)val('SELECT COUNT(*) FROM users WHERE created_at >= ?', [$today]))],
        ['اشتراک پولی فعال', fa_digits((int)val("SELECT COUNT(*) FROM users WHERE plan_id <> 'trial' AND sub_ends > ? AND deleted_at IS NULL", [now()]))],
        ['آزمایشی فعال', fa_digits((int)val("SELECT COUNT(*) FROM users WHERE plan_id = 'trial' AND sub_ends > ? AND deleted_at IS NULL", [now()]))],
        ['فروش امروز', money_fa((int)val("SELECT COALESCE(SUM(amount),0) FROM checkouts WHERE status = 'paid' AND paid_at >= ?", [$today]))],
        ['فروش این ماه', money_fa((int)val("SELECT COALESCE(SUM(amount),0) FROM checkouts WHERE status = 'paid' AND paid_at >= ?", [$month]))],
        ['کل فروش', money_fa((int)val("SELECT COALESCE(SUM(amount),0) FROM checkouts WHERE status = 'paid'"))],
        ['فعال در ۲۴ ساعت', fa_digits((int)val('SELECT COUNT(*) FROM users WHERE last_seen > ?', [date('Y-m-d H:i:s', time() - 86400)]))],
    ];
    echo '<h1>داشبورد</h1><div class="grid">';
    foreach ($stats as [$l, $n]) echo '<div class="card stat"><div class="l">' . h($l) . '</div><div class="n">' . $n . '</div></div>';
    echo '</div>';

    // sales of the last 14 days
    $days = [];
    for ($i = 13; $i >= 0; $i--) $days[date('Y-m-d', strtotime("-$i days"))] = 0;
    foreach (q("SELECT DATE(paid_at) d, SUM(amount) s FROM checkouts WHERE status = 'paid' AND paid_at >= ? GROUP BY DATE(paid_at)", [date('Y-m-d 00:00:00', strtotime('-13 days'))]) as $r) {
        if (isset($days[$r['d']])) $days[$r['d']] = (int)$r['s'];
    }
    $max = max(1, max($days));
    echo '<div class="two"><div class="card"><h2>فروش ۱۴ روز اخیر</h2><div class="bar">';
    foreach ($days as $d => $s) echo '<div title="' . h(fa_digits($d) . ' — ' . money_fa($s)) . '" style="height:' . max(2, (int)round($s / $max * 100)) . '%"></div>';
    echo '</div></div>';

    echo '<div class="card"><h2>فروش به تفکیک پکیج (این ماه)</h2>';
    $rows = q("SELECT item, COUNT(*) n, SUM(amount) s FROM checkouts WHERE status = 'paid' AND paid_at >= ? GROUP BY item ORDER BY s DESC", [$month])->fetchAll();
    if (!$rows) echo '<p class="muted">هنوز فروشی نیست.</p>';
    foreach ($rows as $r) echo '<div class="kv"><span>' . h(item($r['item'])['title'] ?? $r['item']) . ' <span class="muted">× ' . fa_digits($r['n']) . '</span></span><b>' . money_fa((int)$r['s']) . '</b></div>';
    echo '</div></div><br>';

    echo '<div class="card"><h2>آخرین پرداخت‌ها</h2><div class="tbl"><table><tr><th>کاربر</th><th>خرید</th><th>مبلغ</th><th>وضعیت</th><th>زمان</th></tr>';
    foreach (q('SELECT c.*, u.phone FROM checkouts c LEFT JOIN users u ON u.id = c.user_id ORDER BY c.created_at DESC LIMIT 8') as $r) {
        echo '<tr><td><a href="?p=user&id=' . (int)$r['user_id'] . '">' . phone_cell((string)$r['phone']) . '</a></td><td>' . h(item($r['item'])['title'] ?? $r['item']) . '</td><td>' . money_fa((int)$r['amount']) . '</td><td>' . status_pill((string)$r['status']) . '</td><td class="muted">' . when($r['paid_at'] ?? $r['created_at']) . '</td></tr>';
    }
    echo '</table></div></div>';
    shell_end();
    exit;
}

function status_pill(string $s): string
{
    return match ($s) {
        'paid' => '<span class="pill green">پرداخت شد</span>',
        'failed' => '<span class="pill red">ناموفق</span>',
        default => '<span class="pill amber">در انتظار</span>',
    };
}

if ($p === 'users') {
    shell_start($p, 'کاربران');
    $s = normalize_phone((string)($_GET['q'] ?? '')) ?? preg_replace('/\D/', '', (string)($_GET['q'] ?? ''));
    $filter = (string)($_GET['f'] ?? '');
    $page = max(1, (int)($_GET['page'] ?? 1));
    $where = ['deleted_at IS NULL'];
    $args = [];
    if ($s !== '') {
        $where[] = 'phone LIKE ?';
        $args[] = '%' . $s . '%';
    }
    if ($filter === 'paid') {
        $where[] = "plan_id <> 'trial' AND sub_ends > ?";
        $args[] = now();
    } elseif ($filter === 'trial') {
        $where[] = "plan_id = 'trial' AND sub_ends > ?";
        $args[] = now();
    } elseif ($filter === 'ended') {
        $where[] = 'sub_ends <= ?';
        $args[] = now();
    }
    $w = implode(' AND ', $where);
    $total = (int)val("SELECT COUNT(*) FROM users WHERE $w", $args);
    $rows = q("SELECT * FROM users WHERE $w ORDER BY id DESC LIMIT 50 OFFSET " . (($page - 1) * 50), $args)->fetchAll();
    echo '<h1>کاربران <span class="muted" style="font-size:15px">(' . fa_digits(number_format($total)) . ')</span></h1>';
    echo '<form class="toolbar"><input type="hidden" name="p" value="users"><input name="q" placeholder="جستجوی شماره…" value="' . h((string)($_GET['q'] ?? '')) . '">';
    echo '<select name="f" style="max-width:180px"><option value="">همه</option>';
    foreach (['paid' => 'اشتراک پولی', 'trial' => 'آزمایشی', 'ended' => 'تمام‌شده'] as $k => $l) echo '<option value="' . $k . '"' . ($filter === $k ? ' selected' : '') . '>' . $l . '</option>';
    echo '</select><button class="btn small">جستجو</button></form>';
    echo '<div class="card tbl"><table><tr><th>شماره</th><th>اشتراک</th><th>تا</th><th>هوش مصنوعی</th><th>آخرین فعالیت</th><th>عضویت</th></tr>';
    foreach ($rows as $u) {
        $j = sub_json($u);
        echo '<tr><td><a href="?p=user&id=' . (int)$u['id'] . '">' . phone_cell((string)$u['phone']) . '</a></td><td>' . sub_pill($u) . '</td><td class="muted">' . fa_digits(date('Y/m/d', strtotime((string)$u['sub_ends']))) . '</td><td>' . fa_digits($j['aiLeft']) . ' مانده</td><td class="muted">' . when($u['last_seen']) . '</td><td class="muted">' . when($u['created_at']) . '</td></tr>';
    }
    if (!$rows) echo '<tr><td colspan="6" class="muted">کاربری پیدا نشد.</td></tr>';
    echo '</table></div>';
    if ($total > $page * 50) echo '<br><a class="btn small ghost" href="?' . h(http_build_query(['p' => 'users', 'q' => $_GET['q'] ?? '', 'f' => $filter, 'page' => $page + 1])) . '">صفحه‌ی بعد</a>';
    shell_end();
    exit;
}

if ($p === 'user') {
    $u = user_by_id((int)($_GET['id'] ?? 0));
    if (!$u) go('p=users');
    $j = sub_json($u);
    shell_start($p, 'کاربر');
    echo '<h1>' . phone_cell((string)$u['phone']) . ' ' . sub_pill($u) . '</h1><div class="two"><div class="card"><h2>اشتراک</h2>';
    $kv = [
        'پکیج' => h(plan_title((string)$u['plan_id'])),
        'شروع' => fa_digits(date('Y/m/d', strtotime((string)$u['sub_started']))),
        'پایان' => fa_digits(date('Y/m/d H:i', strtotime((string)$u['sub_ends']))) . ' <span class="muted">(' . fa_digits($j['daysLeft']) . ' روز)</span>',
        'هوش مصنوعی این ماه' => fa_digits($j['aiUsed']) . ' از ' . fa_digits($j['aiPerMonth']),
        'بسته‌ی اضافه' => fa_digits($j['aiExtra']),
        'عضویت' => fa_digits(date('Y/m/d', strtotime((string)$u['created_at']))),
        'آخرین فعالیت' => when($u['last_seen']),
        'دستگاه‌های وارد شده' => fa_digits((int)val('SELECT COUNT(*) FROM sessions WHERE user_id = ?', [$u['id']])),
    ];
    foreach ($kv as $k => $v) echo '<div class="kv"><span class="muted">' . $k . '</span><span>' . $v . '</span></div>';
    echo '</div><div class="card"><h2>تغییرات</h2>';
    $id = (int)$u['id'];
    echo '<form method="post" class="inline">' . csrf() . '<input type="hidden" name="a" value="extend"><input type="hidden" name="id" value="' . $id . '"><input type="number" name="days" placeholder="تعداد روز (منفی = کم کردن)" required><button class="btn small">افزودن روز</button></form><br>';
    echo '<form method="post" class="inline">' . csrf() . '<input type="hidden" name="a" value="plan"><input type="hidden" name="id" value="' . $id . '"><select name="plan"><option value="trial">آزمایشی</option>';
    foreach (INZO_ITEMS as $k => $it) if ($it['months'] > 0) echo '<option value="' . $k . '"' . ($u['plan_id'] === $k ? ' selected' : '') . '>' . h($it['title']) . '</option>';
    echo '</select><button class="btn small">تغییر پکیج</button></form><br>';
    echo '<form method="post" class="inline">' . csrf() . '<input type="hidden" name="a" value="ai"><input type="hidden" name="id" value="' . $id . '"><input type="number" name="n" placeholder="پیام هوش مصنوعی (+/-)" required><button class="btn small">ثبت</button></form><br>';
    echo '<form method="post">' . csrf() . '<input type="hidden" name="a" value="note"><input type="hidden" name="id" value="' . $id . '"><textarea name="note" rows="2" placeholder="یادداشت داخلی…">' . h($u['note'] ?? '') . '</textarea><br><br><button class="btn small ghost">ذخیره‌ی یادداشت</button></form><br>';
    echo '<form method="post" onsubmit="return confirm(\'از همه‌ی دستگاه‌ها خارج بشه؟\')">' . csrf() . '<input type="hidden" name="a" value="logout_all"><input type="hidden" name="id" value="' . $id . '"><button class="btn small danger">خروج از همه‌ی دستگاه‌ها</button></form>';
    echo '</div></div><br><div class="card tbl"><h2>پرداخت‌ها</h2><table><tr><th>خرید</th><th>مبلغ</th><th>وضعیت</th><th>کد پیگیری</th><th>زمان</th></tr>';
    $any = false;
    foreach (q('SELECT * FROM checkouts WHERE user_id = ? ORDER BY created_at DESC LIMIT 50', [$id]) as $r) {
        $any = true;
        echo '<tr><td>' . h(item($r['item'])['title'] ?? $r['item']) . '</td><td>' . money_fa((int)$r['amount']) . '</td><td>' . status_pill((string)$r['status']) . '</td><td><span class="ltr">' . h(fa_digits((string)$r['ref_id'])) . '</span></td><td class="muted">' . when($r['paid_at'] ?? $r['created_at']) . '</td></tr>';
    }
    if (!$any) echo '<tr><td colspan="5" class="muted">پرداختی ندارد.</td></tr>';
    echo '</table></div>';
    shell_end();
    exit;
}

if ($p === 'payments') {
    shell_start($p, 'پرداخت‌ها');
    $st = (string)($_GET['s'] ?? 'paid');
    echo '<h1>پرداخت‌ها</h1><div class="toolbar">';
    foreach (['paid' => 'موفق', 'pending' => 'در انتظار', 'failed' => 'ناموفق', 'all' => 'همه'] as $k => $l) echo '<a class="btn small ' . ($st === $k ? '' : 'ghost') . '" href="?p=payments&s=' . $k . '">' . $l . '</a>';
    echo '</div><div class="card tbl"><table><tr><th>کاربر</th><th>خرید</th><th>مبلغ</th><th>وضعیت</th><th>کد پیگیری</th><th>زمان</th></tr>';
    $sql = 'SELECT c.*, u.phone FROM checkouts c LEFT JOIN users u ON u.id = c.user_id' . ($st === 'all' ? '' : ' WHERE c.status = ?') . ' ORDER BY COALESCE(c.paid_at, c.created_at) DESC LIMIT 200';
    $any = false;
    foreach (q($sql, $st === 'all' ? [] : [$st]) as $r) {
        $any = true;
        echo '<tr><td><a href="?p=user&id=' . (int)$r['user_id'] . '">' . phone_cell((string)$r['phone']) . '</a></td><td>' . h(item($r['item'])['title'] ?? $r['item']) . '</td><td>' . money_fa((int)$r['amount']) . '</td><td>' . status_pill((string)$r['status']) . '</td><td><span class="ltr">' . h(fa_digits((string)$r['ref_id'])) . '</span></td><td class="muted">' . when($r['paid_at'] ?? $r['created_at']) . '</td></tr>';
    }
    if (!$any) echo '<tr><td colspan="6" class="muted">موردی نیست.</td></tr>';
    echo '</table></div>';
    shell_end();
    exit;
}

if ($p === 'codes') {
    shell_start($p, 'کدهای ورود');
    $log = cfg('sms_provider', 'log') === 'log';
    echo '<h1>کدهای ورود</h1>';
    echo $log
        ? '<div class="card" style="margin-bottom:12px"><span class="pill amber">حالت تست</span> پیامکی ارسال نمی‌شود؛ کد ورود هر شماره همین‌جا نمایش داده می‌شود. بعد از وصل کردن پنل پیامک، تو config.php مقدار sms_provider رو عوض کن.</div>'
        : '<div class="card" style="margin-bottom:12px">کدها با پیامک ارسال می‌شوند و این‌جا نمایش داده نمی‌شوند.</div>';
    echo '<div class="card tbl"><table><tr><th>شماره</th><th>کد</th><th>وضعیت</th><th>زمان</th></tr>';
    foreach (q('SELECT * FROM login_codes ORDER BY id DESC LIMIT 50') as $r) {
        $state = $r['used'] ? '<span class="pill green">استفاده شد</span>' : (strtotime((string)$r['expires_at']) < time() ? '<span class="pill red">منقضی</span>' : '<span class="pill amber">معتبر</span>');
        echo '<tr><td>' . phone_cell((string)$r['phone']) . '</td><td class="ltr"><b>' . h($r['code_hint'] ? fa_digits($r['code_hint']) : '•••••') . '</b></td><td>' . $state . '</td><td class="muted">' . when($r['created_at']) . '</td></tr>';
    }
    echo '</table></div>';
    shell_end();
    exit;
}

if ($p === 'flags') {
    shell_start($p, 'تنظیمات');
    echo '<h1>تنظیمات برنامه</h1><div class="card" style="max-width:620px"><form method="post">' . csrf() . '<input type="hidden" name="a" value="flags">';
    echo '<div class="switch"><input type="checkbox" name="review_demo" id="rd"' . (flag('review_demo', '1') === '1' ? ' checked' : '') . '><label for="rd" style="margin:0;color:var(--ink)">فروشگاه نمونه برای اکانت بازبین (<span class="ltr">' . h(fa_digits((string)cfg('review_phone'))) . '</span>)</label></div>';
    echo '<div class="switch"><input type="checkbox" name="signups_open" id="so"' . (flag('signups_open', '1') === '1' ? ' checked' : '') . '><label for="so" style="margin:0;color:var(--ink)">ثبت‌نام کاربر جدید باز باشه</label></div>';
    echo '<label>کمترین نسخه‌ی مجاز برنامه</label><input name="min_version" class="ltr" style="width:100%" value="' . h(flag('min_version', '0.20')) . '">';
    echo '<label>پیام اطلاع‌رسانی داخل برنامه (خالی = بدون پیام)</label><textarea name="notice" rows="3">' . h(flag('notice', '')) . '</textarea><br><br>';
    echo '<button class="btn">ذخیره</button></form></div><br>';
    echo '<div class="card" style="max-width:620px"><h2>وضعیت سرور</h2>';
    $kv = [
        'پیامک' => h((string)cfg('sms_provider')) . (cfg('sms_provider') === 'log' ? ' <span class="pill amber">تست</span>' : ' <span class="pill green">فعال</span>'),
        'زرین‌پال' => strlen((string)cfg('zarinpal_merchant')) === 36 ? (cfg('zarinpal_sandbox', true) ? '<span class="pill amber">آزمایشی (sandbox)</span>' : '<span class="pill green">واقعی</span>') : '<span class="pill red">مرچنت‌کد وارد نشده</span>',
        'PHP' => h(PHP_VERSION),
        'زمان سرور' => fa_digits(date('Y/m/d H:i')),
    ];
    foreach ($kv as $k => $v) echo '<div class="kv"><span class="muted">' . $k . '</span><span>' . $v . '</span></div>';
    echo '</div>';
    shell_end();
    exit;
}

go('p=dash');
