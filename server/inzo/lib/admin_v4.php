<?php
declare(strict_types=1);

/*
 * Admin panel v0.4 actions (included by admin/api.php after admin_more.php).
 * Group gifts · bulk actions · tags · user timeline · renewal follow-ups · coupon users ·
 * removing team members · team sign-ins · canned replies · SMS credit
 */

if (!isset($me, $r)) exit;

/** Ids sent by the panel (selected rows). */
function in_ids(array $in): array
{
    return array_values(array_unique(array_filter(array_map('intval', (array)($in['ids'] ?? [])))));
}

/** Users a group action applies to. $aud: all | paid | trial | expired | ids; $platform: '' | ios | android | windows. */
function pick_users(string $aud, string $platform, array $ids): array
{
    $now = time();
    $plat = [];
    if ($platform !== '') {
        foreach (q('SELECT user_id, platform FROM sessions ORDER BY last_seen ASC') as $s) $plat[$s['user_id']] = $s['platform'];
    }
    $out = [];
    foreach (q('SELECT * FROM users WHERE deleted_at IS NULL AND suspended = 0') as $u) {
        $active = strtotime((string)$u['sub_ends']) > $now;
        $trial = $u['plan_id'] === 'trial';
        $ok = match ($aud) {
            'all' => true,
            'paid' => $active && !$trial,
            'trial' => $active && $trial,
            'expired' => !$active,
            'ids' => in_array((int)$u['id'], $ids, true),
            default => false,
        };
        if ($ok && $platform !== '' && ($plat[$u['id']] ?? '') !== $platform) $ok = false;
        if ($ok) $out[] = $u;
    }
    return $out;
}

const GIFT_AUDIENCES = ['all' => 'همه‌ی کاربرها', 'paid' => 'اشتراک فعال', 'trial' => 'دوره‌ی رایگان', 'expired' => 'منقضی‌شده‌ها', 'ids' => 'انتخاب‌شده‌ها'];

// ───────────── gift days to a group (or to everyone) ─────────────
if ($r === 'giftBulk') {
    need($me, 'owner', 'finance', 'support');
    $aud = (string)($in['audience'] ?? '');
    if (!isset(GIFT_AUDIENCES[$aud])) err('مخاطب رو انتخاب کن.');
    $platform = in_array($in['platform'] ?? '', ['ios', 'android', 'windows'], true) ? (string)$in['platform'] : '';
    $users = pick_users($aud, $platform, in_ids($in));
    if (!empty($in['dry'])) out(['count' => count($users)]);
    $days = (int)($in['days'] ?? 0);
    if ($days < 1 || $days > 365) err('تعداد روز بین ۱ تا ۳۶۵.');
    $reason = mb_substr(trim((string)($in['reason'] ?? '')), 0, 200);
    if ($reason === '') err('دلیل رو بنویس.');
    if (!$users) err('کسی با این شرایط نیست.');
    $pdo = db();
    $pdo->beginTransaction();
    foreach ($users as $u) {
        $from = max(time(), strtotime((string)$u['sub_ends']));
        q('UPDATE users SET sub_ends = ? WHERE id = ?', [date('Y-m-d H:i:s', $from + $days * 86400), $u['id']]);
    }
    // optional in-app note to exactly these people
    $title = mb_substr(trim((string)($in['msgTitle'] ?? '')), 0, 120);
    $body = mb_substr(trim((string)($in['msgBody'] ?? '')), 0, 1000);
    if ($title !== '' && $body !== '') {
        q('INSERT INTO messages (title, body, audience, user_ids, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)',
            [$title, $body, 'ids', json_encode(array_map(fn($u) => (int)$u['id'], $users)), now(), date('Y-m-d H:i:s', time() + 30 * 86400), $me['name'], now()]);
    }
    $pdo->commit();
    audit($me, 'هدیه‌ی گروهی روز رایگان', count($users) . ' کاربر · ' . GIFT_AUDIENCES[$aud] . ($platform ? " · $platform" : ''), "$days روز — $reason");
    out(['ok' => true, 'count' => count($users)]);
}

// ───────────── bulk actions on selected users ─────────────
if ($r === 'aiGiftBulk') {
    need($me, 'owner', 'finance', 'support');
    $ids = in_ids($in);
    $n = max(1, min(100000, (int)($in['n'] ?? 0)));
    if (!$ids) err('کسی انتخاب نشده.');
    q('UPDATE users SET ai_extra = ai_extra + ? WHERE id IN (' . implode(',', $ids) . ')', [$n]);
    audit($me, 'هدیه‌ی گروهی پیام هوش مصنوعی', count($ids) . ' کاربر', "+$n");
    out(['ok' => true]);
}

/** Tags are short labels like VIP; stored comma-separated. */
function clean_tags(array $tags): array
{
    $out = [];
    foreach ($tags as $t) {
        $t = trim(str_replace(',', ' ', mb_substr((string)$t, 0, 24)));
        if ($t !== '' && !in_array($t, $out, true)) $out[] = $t;
    }
    return array_slice($out, 0, 8);
}

if ($r === 'setTags') {
    need($me, 'owner', 'finance', 'support', 'marketing');
    $u = user_by_id((int)($in['id'] ?? 0));
    if (!$u) err('کاربر پیدا نشد.');
    $tags = clean_tags((array)($in['tags'] ?? []));
    q('UPDATE users SET tags = ? WHERE id = ?', [$tags ? implode(',', $tags) : null, $u['id']]);
    audit($me, 'برچسب کاربر', phone_label($u['phone']), implode('، ', $tags) ?: 'بدون برچسب', (int)$u['id']);
    out(['ok' => true]);
}

if ($r === 'tagBulk') {
    need($me, 'owner', 'finance', 'support', 'marketing');
    $ids = in_ids($in);
    $tag = clean_tags([(string)($in['tag'] ?? '')])[0] ?? '';
    if (!$ids || $tag === '') err('برچسب و کاربرها لازمه.');
    $remove = !empty($in['remove']);
    foreach (q('SELECT id, tags FROM users WHERE id IN (' . implode(',', $ids) . ')') as $u) {
        $tags = array_values(array_filter(explode(',', (string)$u['tags'])));
        $tags = $remove ? array_values(array_diff($tags, [$tag])) : clean_tags([...$tags, $tag]);
        q('UPDATE users SET tags = ? WHERE id = ?', [$tags ? implode(',', $tags) : null, $u['id']]);
    }
    audit($me, $remove ? 'برداشتن برچسب گروهی' : 'برچسب گروهی', count($ids) . ' کاربر', $tag);
    out(['ok' => true]);
}

// ───────────── one person's whole story ─────────────
if ($r === 'timeline') {
    $u = user_by_id((int)($in['id'] ?? $_GET['id'] ?? 0));
    if (!$u) err('کاربر پیدا نشد.');
    $id = (int)$u['id'];
    $money = in_array('finance', $pages, true);
    $ev = [];
    $add = function (string $at, string $kind, string $text, string $detail = '', string $by = '') use (&$ev) {
        $ev[] = ['at' => ms($at), 'kind' => $kind, 'text' => $text, 'detail' => $detail, 'by' => $by];
    };
    $add((string)$u['created_at'], 'signup', 'ثبت‌نام', $u['ref_partner'] ? 'با کد همکار' : '');
    foreach (q('SELECT * FROM sessions WHERE user_id = ?', [$id]) as $s) {
        $dev = trim((device_name($s['platform'] ?? null, $s['device_model'] ?? null) ?? '') . ' ' . ($s['app_version'] ? 'نسخه‌ی ' . $s['app_version'] : ''));
        $add((string)$s['created_at'], 'login', 'ورود به برنامه', $dev);
    }
    foreach (q('SELECT * FROM checkouts WHERE user_id = ? ORDER BY created_at', [$id]) as $c) {
        $it = item((string)$c['item']);
        $title = $it['title'] ?? $c['item'];
        $amount = $money ? ' — ' . number_format((int)$c['amount']) . ' تومان' : '';
        if ($c['status'] === 'paid') {
            $add((string)($c['paid_at'] ?: $c['created_at']), 'paid', 'خرید ' . $title, trim(($c['by_admin'] ? 'ثبت دستی' : (($c['via'] ?? '') === 'web' ? 'از سایت' : 'از برنامه')) . $amount . ($c['coupon'] ? ' · کد ' . $c['coupon'] : '')), (string)($c['by_admin'] ?? ''));
        } else {
            $add((string)$c['created_at'], 'checkout', ($c['status'] === 'failed' ? 'پرداخت ناموفق ' : 'خرید نیمه‌کاره ') . $title, ltrim($amount, ' —'));
        }
    }
    if ($money) {
        foreach (q('SELECT r.* FROM refunds r JOIN checkouts c ON c.token = r.checkout_token WHERE c.user_id = ?', [$id]) as $x) {
            $add((string)$x['at'], 'refund', 'بازپرداخت', number_format((int)$x['amount']) . ' تومان' . ($x['note'] ? ' — ' . $x['note'] : ''), (string)$x['by_admin']);
        }
    }
    foreach (q('SELECT * FROM tickets WHERE user_id = ?', [$id]) as $t) {
        $add((string)$t['created_at'], 'ticket', 'تیکت: ' . $t['subject'], $t['rating'] ? 'امتیاز ' . $t['rating'] . ' از ۵' : '');
    }
    foreach (q('SELECT s.at, m.title FROM message_seen s JOIN messages m ON m.id = s.message_id WHERE s.user_id = ?', [$id]) as $m) {
        $add((string)$m['at'], 'seen', 'پیام داخل برنامه رو دید', (string)$m['title']);
    }
    foreach (q('SELECT * FROM reminders WHERE user_id = ?', [$id]) as $x) {
        $add((string)$x['sent_at'], 'sms', $x['kind'] === 'trial' ? 'پیامک یادآور پایان دوره‌ی رایگان' : 'پیامک یادآور تمدید', $x['status'] === 'sent' ? '' : 'ارسال نشد');
    }
    foreach (q('SELECT * FROM admin_log WHERE user_id = ? ORDER BY id', [$id]) as $a) {
        $add((string)$a['at'], 'team', (string)$a['action'], (string)($a['detail'] ?? ''), (string)($a['by_admin'] ?? ''));
    }
    usort($ev, fn($a, $b) => $b['at'] <=> $a['at']);
    out(['list' => array_slice($ev, 0, 300)]);
}

// ───────────── renewals: subscriptions that ended and weren't renewed ─────────────
if ($r === 'renewals') {
    if (!in_array('followups', $pages, true)) err('دسترسی این کار رو نداری.', 403);
    $rows = q("SELECT u.*, (SELECT COUNT(*) FROM checkouts c WHERE c.user_id = u.id AND c.status = 'paid') AS paid,
                      (SELECT MAX(c.paid_at) FROM checkouts c WHERE c.user_id = u.id AND c.status = 'paid') AS last_paid
               FROM users u WHERE u.deleted_at IS NULL AND u.sub_ends < ? AND u.sub_ends > ? ORDER BY u.sub_ends DESC LIMIT 500",
        [now(), date('Y-m-d H:i:s', time() - 45 * 86400)])->fetchAll();
    out(['list' => array_map(fn($u) => [
        'userId' => (string)$u['id'], 'phone' => $u['phone'], 'plan' => $u['plan_id'], 'endedAt' => ms($u['sub_ends']),
        'kind' => $u['plan_id'] === 'trial' ? 'trial' : 'paid', 'paidCount' => (int)$u['paid'], 'lastPaid' => ms($u['last_paid']),
        'contactedAt' => ms($u['renew_followup_at']), 'note' => $u['renew_followup_note'], 'by' => $u['renew_followup_by'], 'lastSeen' => ms($u['last_seen']),
    ], $rows)]);
}

if ($r === 'renewFollowup') {
    if (!in_array('followups', $pages, true)) err('دسترسی این کار رو نداری.', 403);
    $u = user_by_id((int)($in['id'] ?? 0));
    if (!$u) err('کاربر پیدا نشد.');
    $note = mb_substr(trim((string)($in['note'] ?? '')), 0, 300);
    $done = !empty($in['done']);
    q('UPDATE users SET renew_followup_at = ?, renew_followup_note = ?, renew_followup_by = ? WHERE id = ?', [$done ? now() : null, $note ?: null, $done ? $me['name'] : null, $u['id']]);
    audit($me, $done ? 'پیگیری تمدید' : 'برداشتن علامت پیگیری تمدید', phone_label($u['phone']), $note, (int)$u['id']);
    out(['ok' => true]);
}

// ───────────── who used a coupon ─────────────
if ($r === 'couponUsers') {
    if (!in_array('coupons', $pages, true)) err('دسترسی این کار رو نداری.', 403);
    $code = (string)($in['code'] ?? '');
    $rows = q("SELECT c.*, u.phone FROM checkouts c JOIN users u ON u.id = c.user_id WHERE c.coupon = ? AND c.status = 'paid' ORDER BY c.paid_at DESC LIMIT 500", [$code])->fetchAll();
    out(['list' => array_map(fn($c) => ['userId' => (string)$c['user_id'], 'phone' => $c['phone'], 'item' => $c['item'], 'amount' => (int)$c['amount'], 'at' => ms($c['paid_at'])], $rows)]);
}

// ───────────── team: remove (history stays), sign-ins, sign out everywhere ─────────────
if ($r === 'deleteAdmin') {
    need($me, 'owner');
    $a = row('SELECT * FROM admins WHERE id = ? AND deleted_at IS NULL', [(int)($in['id'] ?? 0)]);
    if (!$a) err('پیدا نشد.');
    if ((int)$a['id'] === (int)$me['id']) err('خودت رو نمی‌تونی حذف کنی.');
    if ($a['role'] === 'owner' && (int)val("SELECT COUNT(*) FROM admins WHERE role = 'owner' AND active = 1 AND deleted_at IS NULL") <= 1) err('آخرین مدیر کل رو نمی‌شه حذف کرد.');
    // the username is freed for reuse; name and history stay as they were
    q('UPDATE admins SET deleted_at = ?, active = 0, totp_secret = NULL, session_gen = session_gen + 1, username = ? WHERE id = ?',
        [now(), mb_substr($a['username'] . '~' . $a['id'], 0, 60), $a['id']]);
    audit($me, 'حذف عضو تیم', $a['name'], ROLE_NAMES[$a['role']] ?? $a['role']);
    out(['ok' => true]);
}

if ($r === 'adminLogins') {
    $id = (int)($in['id'] ?? $_GET['id'] ?? $me['id']);
    if ($id !== (int)$me['id']) need($me, 'owner');
    $rows = q('SELECT * FROM admin_logins WHERE admin_id = ? ORDER BY id DESC LIMIT 50', [$id])->fetchAll();
    out(['list' => array_map(fn($x) => ['at' => ms($x['at']), 'ip' => $x['ip'], 'ua' => $x['ua']], $rows)]);
}

if ($r === 'signoutAdmin') {
    $id = (int)($in['id'] ?? $me['id']);
    if ($id !== (int)$me['id']) need($me, 'owner');
    $a = row('SELECT * FROM admins WHERE id = ?', [$id]);
    if (!$a) err('پیدا نشد.');
    q('UPDATE admins SET session_gen = session_gen + 1 WHERE id = ?', [$id]);
    // keep this browser signed in when signing yourself out of the others
    if ($id === (int)$me['id']) $_SESSION['gen'] = (int)$a['session_gen'] + 1;
    audit($me, 'خروج از همه‌ی دستگاه‌ها (تیم)', $a['name']);
    out(['ok' => true]);
}

// ───────────── canned replies for support ─────────────
if ($r === 'canned') {
    if (!in_array('support', $pages, true)) err('دسترسی این کار رو نداری.', 403);
    out(['list' => array_map(fn($c) => ['id' => (string)$c['id'], 'title' => $c['title'], 'text' => $c['text']], q('SELECT * FROM canned_replies ORDER BY sort, id')->fetchAll())]);
}

if ($r === 'saveCanned') {
    if (!in_array('support', $pages, true)) err('دسترسی این کار رو نداری.', 403);
    $title = mb_substr(trim((string)($in['title'] ?? '')), 0, 80);
    $text = mb_substr(trim((string)($in['text'] ?? '')), 0, 2000);
    if ($title === '' || $text === '') err('عنوان و متن لازمه.');
    $id = (int)($in['id'] ?? 0);
    if ($id) q('UPDATE canned_replies SET title = ?, text = ? WHERE id = ?', [$title, $text, $id]);
    else q('INSERT INTO canned_replies (title, text, sort, created_by, created_at) VALUES (?, ?, ?, ?, ?)', [$title, $text, (int)val('SELECT COALESCE(MAX(sort),0)+1 FROM canned_replies'), $me['name'], now()]);
    out(['ok' => true]);
}

if ($r === 'removeCanned') {
    if (!in_array('support', $pages, true)) err('دسترسی این کار رو نداری.', 403);
    q('DELETE FROM canned_replies WHERE id = ?', [(int)($in['id'] ?? 0)]);
    out(['ok' => true]);
}

// ───────────── SMS account credit ─────────────
if ($r === 'smsCredit') {
    need($me, 'owner');
    out(['credit' => sms_credit(true)]);
}

// ───────────── Instagram & WhatsApp (Zernio) — app 0.23 ─────────────
// Bale Pay: tell Bale where to send the bot's updates (payments)
if ($r === 'baleWebhook') {
    need($me, 'owner');
    if (!bale_ready()) out(['ok' => false, 'error' => 'توکن ربات بله یا نام کاربریش در config.php خالیه']);
    try {
        $me_ = bale_api('getMe');
        bale_api('setWebhook', ['url' => bale_hook_url()]);
        set_flag('bale_hook', bale_hook_url());
        audit($me, 'bale_webhook', '', (string)cfg('bale_bot_username', ''));
        $info = [];
        try { $info = (array)bale_api('getWebhookInfo'); } catch (Throwable $e) {}
        $last = (int)flag('bale_last_update', '0');
        $uname = is_array($me_) ? (string)($me_['username'] ?? '') : '';
        $note = 'ربات: @' . ($uname ?: cfg('bale_bot_username'));
        if ($uname && strcasecmp($uname, (string)cfg('bale_bot_username')) !== 0) $note .= ' — ⚠ با bale_bot_username توی config فرق داره';
        if (!empty($info['last_error_message'])) $note .= ' — آخرین خطای بله: ' . $info['last_error_message'];
        $note .= ' — آخرین پیام رسیده: ' . ($last ? date('Y-m-d H:i', $last) : 'هنوز هیچی');
        if ($e2 = flag('bale_last_error', '')) $note .= ' — آخرین خطای سرور: ' . $e2;
        out(['ok' => true, 'note' => $note]);
    } catch (Throwable $e) {
        out(['ok' => false, 'error' => $e->getMessage()]);
    }
}
if (in_array($r, ['zernio', 'zernioWebhook', 'zernioCap', 'zernioLog'], true)) {
    need($me, 'owner');
    require_once __DIR__ . '/social.php';
    if ($r === 'zernioWebhook') out(zernio_ready() ? zernio_register_webhook() : ['ok' => false, 'error' => 'zernio_key در config.php خالیه']);
    if ($r === 'zernioCap') {
        $cap = max(0, min(100000, (int)($in['cap'] ?? 1000)));
        set_flag('wa_free_cap', (string)$cap);
        audit($me, 'wa_cap', '', (string)$cap);
        out(['ok' => true]);
    }
    if ($r === 'zernioLog') {
        out(['list' => array_map(fn($l) => ['id' => (int)$l['id'], 'at' => ms($l['at']), 'method' => $l['method'], 'path' => $l['path'], 'status' => (int)$l['status'], 'body' => (string)$l['body']],
            q('SELECT * FROM zernio_log ORDER BY id DESC LIMIT 60')->fetchAll())]);
    }
    $count = fn(string $p) => (int)val("SELECT COUNT(*) FROM social_accounts WHERE platform = ? AND status = 'active'", [$p]);
    out([
        'ready' => zernio_ready(),
        'webhook' => flag('zernio_webhook_id', '') !== '',
        'webhookUrl' => rtrim((string)cfg('api_url', ''), '/') . '/hooks/zernio',
        'instagram' => $count('instagram'),
        'whatsapp' => $count('whatsapp'),
        'events24h' => (int)val('SELECT COUNT(*) FROM social_events WHERE created_at >= ?', [date('Y-m-d H:i:s', time() - 86400)]),
        'lastEvent' => ms(val('SELECT MAX(created_at) FROM social_events')),
        'waCap' => wa_cap(),
        'waUsed' => (int)(val('SELECT SUM(sent) FROM wa_usage WHERE month = ?', [wa_month()]) ?? 0),
        // Zernio: first 2 accounts free, then about $1 per connected account a month
        'paidAccounts' => max(0, $count('instagram') + $count('whatsapp') - 2),
        'errors24h' => (int)val('SELECT COUNT(*) FROM zernio_log WHERE status >= 400 AND at >= ?', [date('Y-m-d H:i:s', time() - 86400)]),
    ]);
}
