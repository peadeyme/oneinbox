<?php
declare(strict_types=1);

/*
 * Admin panel v0.3 actions (included by admin/api.php; uses its $r, $in, $me, $pages, out(), err(), need(), audit()).
 * Follow-ups · in-app messages · reminders · partners · plans · features · report · backups · tickets · AI · crashes
 */

if (!isset($me, $r)) exit;

$can = fn(string $page) => in_array($page, $pages, true);

// ───────────── unfinished payments ─────────────
if ($r === 'followups') {
    if (!$can('followups')) err('دسترسی این کار رو نداری.', 403);
    // started in the last 30 days, never paid, and the same person hasn't bought the same thing since
    $rows = q("SELECT c.token, c.user_id, c.item, c.amount, c.status, c.coupon, c.created_at, c.followup_at, c.followup_note, c.followup_by, u.phone, u.plan_id, u.sub_ends
               FROM checkouts c JOIN users u ON u.id = c.user_id
               WHERE c.status IN ('pending','failed') AND c.created_at >= ? AND u.deleted_at IS NULL
                 AND NOT EXISTS (SELECT 1 FROM checkouts p WHERE p.user_id = c.user_id AND p.status = 'paid' AND p.paid_at >= c.created_at)
               ORDER BY c.created_at DESC LIMIT 500", [date('Y-m-d H:i:s', time() - 30 * 86400)])->fetchAll();
    // one row per person + item (the latest attempt)
    $seen = [];
    $list = [];
    foreach ($rows as $c) {
        $k = $c['user_id'] . '|' . $c['item'];
        if (isset($seen[$k])) {
            $list[$seen[$k]]['tries']++;
            continue;
        }
        $seen[$k] = count($list);
        $list[] = ['token' => $c['token'], 'userId' => (string)$c['user_id'], 'phone' => $c['phone'], 'item' => $c['item'], 'amount' => (int)$c['amount'], 'status' => $c['status'],
            'coupon' => $c['coupon'], 'at' => ms($c['created_at']), 'tries' => 1, 'contactedAt' => ms($c['followup_at']), 'note' => $c['followup_note'], 'by' => $c['followup_by'],
            'plan' => $c['plan_id'], 'subEnd' => ms($c['sub_ends'])];
    }
    out(['list' => $list]);
}

if ($r === 'followup') {
    if (!$can('followups')) err('دسترسی این کار رو نداری.', 403);
    $token = (string)($in['token'] ?? '');
    $c = row('SELECT c.*, u.phone FROM checkouts c JOIN users u ON u.id = c.user_id WHERE c.token = ?', [$token]);
    if (!$c) err('پیدا نشد.');
    $note = mb_substr(trim((string)($in['note'] ?? '')), 0, 300);
    $done = !empty($in['done']);
    q('UPDATE checkouts SET followup_at = ?, followup_note = ?, followup_by = ? WHERE token = ?', [$done ? now() : null, $note ?: null, $done ? $me['name'] : null, $token]);
    audit($me, $done ? 'پیگیری خرید نیمه‌کاره' : 'برداشتن علامت پیگیری', phone_label($c['phone']), $note, (int)$c['user_id']);
    out(['ok' => true]);
}

// ───────────── in-app messages ─────────────
const AUDIENCES = ['all', 'trial', 'trial_ending', 'paid', 'expiring', 'expired', 'business', 'personal', 'user', 'ids'];

if ($r === 'messages') {
    if (!$can('messages')) err('دسترسی این کار رو نداری.', 403);
    $users = q('SELECT id, plan_id, sub_ends, mode FROM users WHERE deleted_at IS NULL')->fetchAll();
    $list = [];
    foreach (q('SELECT m.*, (SELECT COUNT(*) FROM message_seen s WHERE s.message_id = m.id) AS seen FROM messages m ORDER BY m.id DESC LIMIT 200') as $m) {
        $reach = 0;
        foreach ($users as $u) if (audience_has($m, $u)) $reach++;
        $list[] = ['id' => (string)$m['id'], 'title' => $m['title'], 'body' => $m['body'], 'link' => $m['link'], 'audience' => $m['audience'], 'userId' => $m['user_id'] ? (string)$m['user_id'] : null,
            'startsAt' => ms($m['starts_at']), 'endsAt' => ms($m['ends_at']), 'active' => (bool)$m['active'], 'by' => $m['created_by'], 'seen' => (int)$m['seen'], 'reach' => $reach,
            'image' => inzo_media_ok($m['image'] ?? null) ? inzo_media_url($m['image']) : null, 'button' => $m['button'] ?? null, 'minVersion' => $m['min_version'] ?? null];
    }
    $counts = [];
    foreach (AUDIENCES as $a) {
        if ($a === 'user' || $a === 'ids') continue;
        $counts[$a] = 0;
        foreach ($users as $u) if (audience_has(['audience' => $a, 'user_id' => null], $u)) $counts[$a]++;
    }
    out(['list' => $list, 'counts' => $counts]);
}

if ($r === 'saveMessage') {
    if (!$can('messages')) err('دسترسی این کار رو نداری.', 403);
    $title = mb_substr(trim((string)($in['title'] ?? '')), 0, 120);
    $body = mb_substr(trim((string)($in['body'] ?? '')), 0, 1000);
    $aud = (string)($in['audience'] ?? 'all');
    if ($title === '' || $body === '' || !in_array($aud, AUDIENCES, true)) err('عنوان، متن و مخاطب لازمه.');
    $uid = null;
    if ($aud === 'user') {
        $ph = normalize_phone((string)($in['phone'] ?? ''));
        $uid = $ph ? val('SELECT id FROM users WHERE phone = ? AND deleted_at IS NULL', [$ph]) : (int)($in['userId'] ?? 0);
        if (!$uid) err('کاربری با این شماره پیدا نشد.');
    }
    $userIds = null;
    if ($aud === 'ids') {
        $ids = array_values(array_unique(array_filter(array_map('intval', (array)($in['ids'] ?? [])))));
        if (!$ids) err('کسی انتخاب نشده.');
        $userIds = json_encode($ids);
    }
    $link = trim((string)($in['link'] ?? ''));
    $link = inzo_link($link);
    $starts = !empty($in['startsAt']) ? from_ms($in['startsAt']) : now();
    $ends = !empty($in['endsAt']) ? from_ms($in['endsAt']) : null;
    $image = null;
    if (!empty($in['image'])) {
        try {
            $image = inzo_media_save((string)$in['image']);
        } catch (Throwable $e) {
            err($e->getMessage());
        }
        if (preg_match('/\.(mp4|mov)$/', $image)) err('برای پیام فقط عکس؛ ویدیو رو استوری کن.');
    }
    $button = mb_substr(trim((string)($in['button'] ?? '')), 0, 40) ?: null;
    if ($button && $link === '') err('دکمه بدون لینک معنی نداره.');
    $minV = trim((string)($in['minVersion'] ?? ''));
    if ($minV !== '' && !preg_match('/^\d+(\.\d+){0,2}$/', $minV)) err('نسخه مثل 0.36 باشه.');
    q('INSERT INTO messages (title, body, link, image, button, min_version, audience, user_id, user_ids, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)',
        [$title, $body, $link ?: null, $image, $button, $minV ?: null, $aud, $uid, $userIds, $starts, $ends, $me['name'], now()]);
    audit($me, 'ارسال پیام داخل برنامه', $title, $aud === 'ids' ? count(json_decode($userIds, true)) . ' کاربر انتخاب‌شده' : $aud, $uid ? (int)$uid : null);
    out(['ok' => true]);
}

if ($r === 'toggleMessage') {
    if (!$can('messages')) err('دسترسی این کار رو نداری.', 403);
    $m = row('SELECT * FROM messages WHERE id = ?', [(int)($in['id'] ?? 0)]);
    if (!$m) err('پیدا نشد.');
    q('UPDATE messages SET active = ? WHERE id = ?', [$m['active'] ? 0 : 1, $m['id']]);
    audit($me, $m['active'] ? 'متوقف کردن پیام' : 'فعال کردن پیام', $m['title']);
    out(['ok' => true]);
}

// ───────────── INZO stories ─────────────
if ($r === 'stories') {
    if (!$can('messages')) err('دسترسی این کار رو نداری.', 403);
    $users = q('SELECT id, plan_id, sub_ends, mode FROM users WHERE deleted_at IS NULL')->fetchAll();
    $list = [];
    foreach (q('SELECT st.*, (SELECT COUNT(*) FROM story_seen s WHERE s.story_id = st.id) AS seen, (SELECT COUNT(*) FROM story_seen s WHERE s.story_id = st.id AND s.clicked = 1) AS clicks
                FROM stories st ORDER BY st.id DESC LIMIT 100') as $st) {
        $reach = 0;
        foreach ($users as $u) if (audience_has($st, $u)) $reach++;
        $list[] = ['id' => (string)$st['id'], 'media' => inzo_media_url($st['media']), 'video' => (bool)preg_match('/\.(mp4|mov)$/', $st['media']),
            'caption' => $st['caption'], 'link' => $st['link'], 'button' => $st['button'], 'audience' => $st['audience'], 'minVersion' => $st['min_version'],
            'startsAt' => ms($st['starts_at']), 'endsAt' => ms($st['ends_at']), 'active' => (bool)$st['active'], 'by' => $st['created_by'],
            'seen' => (int)$st['seen'], 'clicks' => (int)$st['clicks'], 'reach' => $reach];
    }
    out(['list' => $list]);
}

if ($r === 'saveStory') {
    if (!$can('messages')) err('دسترسی این کار رو نداری.', 403);
    if (empty($in['media'])) err('عکس یا ویدیوی استوری لازمه.');
    try {
        $media = inzo_media_save((string)$in['media']);
    } catch (Throwable $e) {
        err($e->getMessage());
    }
    $aud = (string)($in['audience'] ?? 'all');
    if (!in_array($aud, AUDIENCES, true) || in_array($aud, ['user', 'ids'], true)) err('مخاطب نامعتبره.');
    $link = inzo_link(trim((string)($in['link'] ?? '')));
    $button = mb_substr(trim((string)($in['button'] ?? '')), 0, 40) ?: null;
    if ($link !== '' && !$button) $button = 'ببین';
    $minV = trim((string)($in['minVersion'] ?? ''));
    if ($minV !== '' && !preg_match('/^\d+(\.\d+){0,2}$/', $minV)) err('نسخه مثل 0.36 باشه.');
    $days = max(1, min(30, (int)($in['days'] ?? 7)));
    q('INSERT INTO stories (media, caption, link, button, audience, min_version, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)', [
        $media, mb_substr(trim((string)($in['caption'] ?? '')), 0, 300) ?: null, $link ?: null, $link ? $button : null, $aud, $minV ?: null,
        now(), date('Y-m-d H:i:s', time() + $days * 86400), $me['name'], now(),
    ]);
    audit($me, 'استوری اینزو', mb_substr((string)($in['caption'] ?? ''), 0, 60) ?: $media, $aud);
    out(['ok' => true]);
}

if ($r === 'toggleStory') {
    if (!$can('messages')) err('دسترسی این کار رو نداری.', 403);
    $st = row('SELECT * FROM stories WHERE id = ?', [(int)($in['id'] ?? 0)]);
    if (!$st) err('پیدا نشد.');
    q('UPDATE stories SET active = ? WHERE id = ?', [$st['active'] ? 0 : 1, $st['id']]);
    audit($me, $st['active'] ? 'متوقف کردن استوری' : 'فعال کردن استوری', (string)($st['caption'] ?? $st['media']));
    out(['ok' => true]);
}

// ───────────── edit / delete messages and stories (0.48: the panel's owner only) ─────────────
if ($r === 'editMessage') {
    need($me, 'owner');
    $m = row('SELECT * FROM messages WHERE id = ?', [(int)($in['id'] ?? 0)]);
    if (!$m) err('پیدا نشد.');
    $title = mb_substr(trim((string)($in['title'] ?? '')), 0, 120);
    $body = mb_substr(trim((string)($in['body'] ?? '')), 0, 1000);
    if ($title === '' || $body === '') err('عنوان و متن لازمه.');
    $link = inzo_link(trim((string)($in['link'] ?? '')));
    $button = mb_substr(trim((string)($in['button'] ?? '')), 0, 40) ?: null;
    if ($button && $link === '') err('دکمه بدون لینک معنی نداره.');
    $ends = !empty($in['endsAt']) ? from_ms($in['endsAt']) : null;
    q('UPDATE messages SET title = ?, body = ?, link = ?, button = ?, ends_at = ? WHERE id = ?', [$title, $body, $link ?: null, $button, $ends, $m['id']]);
    audit($me, 'ویرایش پیام', $title);
    out(['ok' => true]);
}
if ($r === 'deleteMessage') {
    need($me, 'owner');
    $m = row('SELECT * FROM messages WHERE id = ?', [(int)($in['id'] ?? 0)]);
    if (!$m) err('پیدا نشد.');
    q('DELETE FROM message_seen WHERE message_id = ?', [$m['id']]);
    q('DELETE FROM messages WHERE id = ?', [$m['id']]);
    audit($me, 'حذف پیام', $m['title'], mb_substr((string)$m['body'], 0, 120));
    out(['ok' => true]);
}
if ($r === 'editStory') {
    need($me, 'owner');
    $st = row('SELECT * FROM stories WHERE id = ?', [(int)($in['id'] ?? 0)]);
    if (!$st) err('پیدا نشد.');
    $media = $st['media'];
    if (!empty($in['media'])) {
        try {
            $media = inzo_media_save((string)$in['media']);
        } catch (Throwable $e) {
            err($e->getMessage());
        }
    }
    $link = inzo_link(trim((string)($in['link'] ?? '')));
    $button = mb_substr(trim((string)($in['button'] ?? '')), 0, 40) ?: null;
    if ($link !== '' && !$button) $button = 'ببین';
    $ends = !empty($in['endsAt']) ? from_ms($in['endsAt']) : $st['ends_at'];
    q('UPDATE stories SET media = ?, caption = ?, link = ?, button = ?, ends_at = ? WHERE id = ?',
        [$media, mb_substr(trim((string)($in['caption'] ?? '')), 0, 300) ?: null, $link ?: null, $link ? $button : null, $ends, $st['id']]);
    audit($me, 'ویرایش استوری', (string)($in['caption'] ?? $st['caption'] ?? $media));
    out(['ok' => true]);
}
if ($r === 'deleteStory') {
    need($me, 'owner');
    $st = row('SELECT * FROM stories WHERE id = ?', [(int)($in['id'] ?? 0)]);
    if (!$st) err('پیدا نشد.');
    q('DELETE FROM story_seen WHERE story_id = ?', [$st['id']]);
    q('DELETE FROM stories WHERE id = ?', [$st['id']]);
    audit($me, 'حذف استوری', (string)($st['caption'] ?? $st['media']));
    out(['ok' => true]);
}

// ───────────── SMS reminders ─────────────
if ($r === 'reminders') {
    if (!$can('messages') && !$can('settings')) err('دسترسی این کار رو نداری.', 403);
    $list = q('SELECT r.*, u.phone FROM reminders r JOIN users u ON u.id = r.user_id ORDER BY r.id DESC LIMIT 100')->fetchAll();
    out([
        'settings' => ['sub' => flag('remind_sub', '1') === '1', 'subDays' => (int)flag('remind_sub_days', '3'), 'trial' => flag('remind_trial', '1') === '1', 'trialDays' => (int)flag('remind_trial_days', '2')],
        'templates' => ['sub' => cfg('sms_template_sub', '') !== '', 'trial' => cfg('sms_template_trial', '') !== ''],
        'smsLog' => cfg('sms_provider', 'log') === 'log',
        'list' => array_map(fn($x) => ['phone' => $x['phone'], 'kind' => $x['kind'], 'at' => ms($x['sent_at']), 'status' => $x['status'], 'userId' => (string)$x['user_id']], $list),
    ]);
}

if ($r === 'saveReminders') {
    need($me, 'owner', 'support', 'marketing');
    set_flag('remind_sub', !empty($in['sub']) ? '1' : '0');
    set_flag('remind_trial', !empty($in['trial']) ? '1' : '0');
    set_flag('remind_sub_days', (string)max(1, min(14, (int)($in['subDays'] ?? 3))));
    set_flag('remind_trial_days', (string)max(1, min(14, (int)($in['trialDays'] ?? 2))));
    audit($me, 'تنظیم یادآوری‌های پیامکی', 'یادآوری');
    out(['ok' => true]);
}

// ───────────── partners (pages that advertise Inzo) ─────────────
if ($r === 'partners') {
    if (!$can('partners')) err('دسترسی این کار رو نداری.', 403);
    $money = $can('finance');
    $list = [];
    foreach (q('SELECT * FROM partners ORDER BY id DESC') as $p) {
        $signups = (int)val('SELECT COUNT(*) FROM users WHERE ref_partner = ?', [$p['id']]);
        $sales = q("SELECT COUNT(*) n, COALESCE(SUM(c.amount),0) s, COUNT(DISTINCT c.user_id) buyers FROM checkouts c LEFT JOIN refunds r ON r.checkout_token = c.token
                    WHERE c.partner_id = ? AND c.status = 'paid' AND r.id IS NULL", [$p['id']])->fetch();
        $earned = (int)round((int)$sales['s'] * (int)$p['commission'] / 100);
        $paid = (int)val('SELECT COALESCE(SUM(amount),0) FROM partner_payouts WHERE partner_id = ?', [$p['id']]);
        $list[] = ['id' => (string)$p['id'], 'name' => $p['name'], 'handle' => $p['handle'], 'code' => $p['code'], 'discount' => (int)$p['discount'], 'commission' => (int)$p['commission'],
            'active' => (bool)$p['active'], 'note' => $p['note'], 'createdAt' => ms($p['created_at']), 'signups' => $signups, 'buyers' => (int)$sales['buyers'], 'orders' => (int)$sales['n'],
            'sales' => (int)$sales['s'], 'earned' => $earned, 'paidOut' => $paid, 'balance' => $earned - $paid];
    }
    $payouts = $money ? array_map(fn($x) => ['id' => (string)$x['id'], 'partnerId' => (string)$x['partner_id'], 'amount' => (int)$x['amount'], 'at' => ms($x['at']), 'note' => $x['note'], 'by' => $x['by_admin']],
        q('SELECT * FROM partner_payouts ORDER BY id DESC LIMIT 200')->fetchAll()) : [];
    out(['list' => $list, 'payouts' => $payouts, 'money' => $money]);
}

if ($r === 'savePartner') {
    need($me, 'owner', 'finance', 'marketing');
    $name = mb_substr(trim((string)($in['name'] ?? '')), 0, 80);
    $code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string)($in['code'] ?? '')));
    $disc = max(0, min(90, (int)($in['discount'] ?? 0)));
    $comm = max(0, min(90, (int)($in['commission'] ?? 0)));
    if ($name === '' || !preg_match('/^[A-Z0-9]{3,20}$/', $code)) err('نام و کد (۳ تا ۲۰ حرف انگلیسی/عدد) لازمه.');
    $id = (int)($in['id'] ?? 0);
    if (val('SELECT code FROM partners WHERE code = ? AND id <> ?', [$code, $id]) || val('SELECT code FROM coupons WHERE code = ?', [$code])) err('این کد قبلاً استفاده شده.');
    $handle = mb_substr(trim((string)($in['handle'] ?? '')), 0, 80) ?: null;
    $note = mb_substr(trim((string)($in['note'] ?? '')), 0, 300) ?: null;
    if ($id) {
        q('UPDATE partners SET name = ?, handle = ?, code = ?, discount = ?, commission = ?, active = ?, note = ? WHERE id = ?', [$name, $handle, $code, $disc, $comm, !empty($in['active']) ? 1 : 0, $note, $id]);
        audit($me, 'ویرایش همکار', $name, "$code — تخفیف $disc٪ — سهم $comm٪");
    } else {
        q('INSERT INTO partners (name, handle, code, discount, commission, active, note, created_at) VALUES (?, ?, ?, ?, ?, 1, ?, ?)', [$name, $handle, $code, $disc, $comm, $note, now()]);
        audit($me, 'افزودن همکار', $name, "$code — تخفیف $disc٪ — سهم $comm٪");
    }
    out(['ok' => true]);
}

if ($r === 'payout') {
    need($me, 'owner', 'finance');
    $p = row('SELECT * FROM partners WHERE id = ?', [(int)($in['partnerId'] ?? 0)]);
    $amount = (int)($in['amount'] ?? 0);
    if (!$p || $amount <= 0) err('همکار و مبلغ لازمه.');
    $note = mb_substr(trim((string)($in['note'] ?? '')), 0, 300) ?: null;
    q('INSERT INTO partner_payouts (partner_id, amount, at, note, by_admin) VALUES (?, ?, ?, ?, ?)', [$p['id'], $amount, now(), $note, $me['name']]);
    // a payout is also a business expense
    q('INSERT INTO expenses (at, amount, category, note, ref, by_admin, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)', [now(), $amount, 'تبلیغات', 'سهم همکار: ' . $p['name'], $note, $me['name'], now()]);
    audit($me, 'پرداخت به همکار', $p['name'], number_format($amount) . ' تومان');
    out(['ok' => true]);
}

// ───────────── packages and prices ─────────────
if ($r === 'plans') {
    if (!$can('plans')) err('دسترسی این کار رو نداری.', 403);
    $o = price_overrides();
    $list = [];
    foreach (INZO_ITEMS as $id => $base) {
        $it = item($id);
        $list[] = ['id' => $id, 'of' => $base['of'] ?? null, 'siteMonths' => $base['site_months'] ?? 0, 'title' => $base['title'], 'months' => $base['months'], 'ai' => $base['ai'], 'replies' => $base['replies'] ?? 0, 'basePrice' => $base['price'], 'baseAi' => $base['ai_month'],
            'price' => $it['list'], 'aiMonth' => $it['ai_month'], 'active' => $it['active'], 'sale' => (int)($o[$id]['sale'] ?? 0), 'saleUntil' => !empty($o[$id]['sale_until']) ? ms($o[$id]['sale_until']) : null,
            'now' => $it['price']];
    }
    out(['list' => $list, 'packPercent' => pack_percent(), 'trialDays' => (int)cfg('trial_days', 15), 'trialAi' => (int)cfg('trial_ai', 50),
        'personalAi' => (int)flag('personal_ai', '80'), 'personalReplies' => personal_replies()]);
}

// the free personal tier: AI messages and ready replies a month
if ($r === 'savePersonal') {
    need($me, 'owner', 'finance');
    $ai = max(0, min(10000, (int)($in['ai'] ?? 80)));
    $rp = max(0, min(100000, (int)($in['replies'] ?? 500)));
    set_flag('personal_ai', (string)$ai);
    set_flag('personal_replies', (string)$rp);
    audit($me, 'تغییر سهم حالت شخصی رایگان', '', "$ai پیام هوش مصنوعی، $rp پاسخ آماده در ماه");
    out(['ok' => true]);
}

if ($r === 'savePlan') {
    need($me, 'owner', 'finance');
    $id = (string)($in['id'] ?? '');
    if (!isset(INZO_ITEMS[$id])) err('پکیج پیدا نشد.');
    $o = price_overrides();
    // a pack has no price of its own: only on / off, and the percent off for all three
    if (isset(INZO_ITEMS[$id]['of'])) {
        $pc = (int)($in['percent'] ?? pack_percent());
        if ($pc < 1 || $pc > 60) err('تخفیف باید بین ۱ تا ۶۰ درصد باشه.');
        $o[$id] = ['active' => !empty($in['active'])];
        set_flag('prices', json_encode($o, JSON_UNESCAPED_UNICODE));
        set_flag('pack_percent', (string)$pc);
        audit($me, 'تغییر «اشتراک + سایت»', INZO_ITEMS[$id]['title'], $pc . '٪ تخفیف' . (empty($in['active']) ? ' — غیرفعال' : ''));
        out(['ok' => true]);
    }
    $price = (int)($in['price'] ?? 0);
    $sale = (int)($in['sale'] ?? 0);
    if ($price < 10000) err('قیمت درست نیست.');
    if ($sale && $sale >= $price) err('قیمت تخفیفی باید کمتر از قیمت اصلی باشه.');
    $o[$id] = ['price' => $price, 'active' => !empty($in['active']), 'sale' => $sale ?: 0, 'sale_until' => !empty($in['saleUntil']) ? from_ms($in['saleUntil']) : null];
    if (INZO_ITEMS[$id]['months'] > 0) $o[$id]['ai_month'] = max(0, (int)($in['aiMonth'] ?? INZO_ITEMS[$id]['ai_month']));
    set_flag('prices', json_encode($o, JSON_UNESCAPED_UNICODE));
    audit($me, 'تغییر قیمت پکیج', INZO_ITEMS[$id]['title'], number_format($price) . ' تومان' . ($sale ? ' — فروش ویژه ' . number_format($sale) : '') . (empty($in['active']) ? ' — غیرفعال' : ''));
    out(['ok' => true]);
}

// ───────────── feature switches ─────────────
if ($r === 'features') {
    if (!$can('features')) err('دسترسی این کار رو نداری.', 403);
    $list = array_map(fn($f) => ['key' => $f['k'], 'name' => $f['name'], 'description' => $f['description'], 'enabled' => (bool)$f['enabled'],
        'platforms' => array_values(array_filter(explode(',', (string)$f['platforms']))), 'minVersion' => $f['min_version'], 'updatedAt' => ms($f['updated_at'])],
        q('SELECT * FROM features ORDER BY name')->fetchAll());
    out(['list' => $list]);
}

if ($r === 'saveFeature') {
    need($me, 'owner');
    $k = (string)($in['key'] ?? '');
    $f = row('SELECT * FROM features WHERE k = ?', [$k]);
    if (!$f) err('پیدا نشد.');
    $plats = array_values(array_intersect(['ios', 'android', 'windows', 'web'], (array)($in['platforms'] ?? [])));
    $minv = trim((string)($in['minVersion'] ?? ''));
    if ($minv !== '' && !preg_match('/^[0-9][0-9.]{0,14}$/', $minv)) err('نسخه درست نیست (مثل 0.21).');
    q('UPDATE features SET enabled = ?, platforms = ?, min_version = ?, updated_at = ? WHERE k = ?', [!empty($in['enabled']) ? 1 : 0, implode(',', $plats), $minv ?: null, now(), $k]);
    audit($me, !empty($in['enabled']) ? 'روشن کردن قابلیت' : 'خاموش کردن قابلیت', $f['name'], implode('، ', $plats) . ($minv ? " — از نسخه $minv" : ''));
    out(['ok' => true]);
}

// ───────────── daily report and backups ─────────────
if ($r === 'reportTest') {
    need($me, 'owner');
    if (!cfg('report_bot') || !cfg('report_token') || !cfg('report_chat')) err('اول ربات گزارش رو در config.php تنظیم کن.');
    if (!send_report(daily_report_text())) err('ارسال نشد؛ توکن، chat id یا شروع گفتگو با ربات رو چک کن.');
    out(['ok' => true]);
}

if ($r === 'reportFlag') {
    need($me, 'owner');
    set_flag('report_daily', !empty($in['on']) ? '1' : '0');
    out(['ok' => true]);
}

if ($r === 'backups') {
    need($me, 'owner');
    out(['list' => list_backups(), 'last' => ms(flag('last_backup', '') ?: null), 'cron' => ms(flag('cron_last_run', '') ?: null),
        'report' => ['configured' => (bool)(cfg('report_bot') && cfg('report_token') && cfg('report_chat')), 'bot' => (string)cfg('report_bot', ''), 'on' => flag('report_daily', '1') === '1']]);
}

if ($r === 'backupNow') {
    need($me, 'owner');
    $name = make_backup();
    audit($me, 'پشتیبان‌گیری', $name);
    out(['ok' => true, 'name' => $name]);
}

if ($r === 'backupFile') {
    need($me, 'owner');
    $name = basename((string)($_GET['name'] ?? ''));
    $path = backup_dir() . '/' . $name;
    if (!preg_match('/^inzo-\d{8}-\d{6}\.sql\.gz$/', $name) || !is_file($path)) err('پیدا نشد.', 404);
    audit($me, 'دانلود پشتیبان', $name);
    header_remove('Content-Type');
    header('Content-Type: application/gzip');
    header('Content-Disposition: attachment; filename="' . $name . '"');
    header('Content-Length: ' . filesize($path));
    readfile($path);
    exit;
}

// ───────────── support tickets ─────────────
if (in_array($r, ['tickets', 'ticket', 'reply', 'assign', 'ticketStatus'], true)) {
    if (!$can('support')) err('دسترسی این کار رو نداری.', 403);
    if ($r === 'tickets') {
        $list = q('SELECT t.*, u.phone, (SELECT COUNT(*) FROM ticket_msgs m WHERE m.ticket_id = t.id) AS n FROM tickets t JOIN users u ON u.id = t.user_id ORDER BY t.updated_at DESC LIMIT 300')->fetchAll();
        out(['list' => array_map(fn($t) => ['id' => (string)$t['id'], 'userId' => (string)$t['user_id'], 'phone' => $t['phone'], 'subject' => $t['subject'], 'status' => $t['status'], 'priority' => $t['priority'],
            'assignee' => $t['assignee'], 'createdAt' => ms($t['created_at']), 'updatedAt' => ms($t['updated_at']), 'count' => (int)$t['n'],
            'rating' => $t['rating'] !== null ? (int)$t['rating'] : null], $list),
            'team' => array_map(fn($a) => $a['name'], q("SELECT name FROM admins WHERE active = 1 AND deleted_at IS NULL AND role IN ('owner','support')")->fetchAll())]);
    }
    $t = row('SELECT t.*, u.phone FROM tickets t JOIN users u ON u.id = t.user_id WHERE t.id = ?', [(int)($in['id'] ?? $_GET['id'] ?? 0)]);
    if (!$t) err('پیدا نشد.');
    if ($r === 'ticket') {
        $msgs = q('SELECT * FROM ticket_msgs WHERE ticket_id = ? ORDER BY id', [$t['id']])->fetchAll();
        out(['msgs' => array_map(fn($m) => ['from' => $m['from_admin'] ? 'admin' : 'user', 'by' => $m['by_admin'], 'text' => $m['text'], 'at' => ms($m['at'])], $msgs),
            'rating' => $t['rating'] !== null ? (int)$t['rating'] : null]);
    }
    if ($r === 'reply') {
        $text = mb_substr(trim((string)($in['text'] ?? '')), 0, 4000);
        if ($text === '') err('متن لازمه.');
        q('INSERT INTO ticket_msgs (ticket_id, from_admin, by_admin, text, at) VALUES (?, 1, ?, ?, ?)', [$t['id'], $me['name'], $text, now()]);
        // the answer reaches Telegram too when the person has Inzo's bot (they may have written from there)
        try { tg_send_user((int)$t['user_id'], "💬 پاسخ پشتیبانی اینزو:\n" . $text); } catch (Throwable $e) {}
        q('UPDATE tickets SET status = ?, updated_at = ?, assignee = COALESCE(assignee, ?) WHERE id = ?', [!empty($in['close']) ? 'closed' : 'waiting', now(), $me['name'], $t['id']]);
        audit($me, 'پاسخ تیکت', phone_label($t['phone']), $t['subject'], (int)$t['user_id']);
        out(['ok' => true]);
    }
    if ($r === 'assign') {
        q('UPDATE tickets SET assignee = ? WHERE id = ?', [mb_substr((string)($in['who'] ?? ''), 0, 80) ?: null, $t['id']]);
        out(['ok' => true]);
    }
    if ($r === 'ticketStatus') {
        $st = in_array($in['status'] ?? '', ['open', 'waiting', 'closed'], true) ? $in['status'] : 'open';
        $pr = in_array($in['priority'] ?? '', ['normal', 'high'], true) ? $in['priority'] : $t['priority'];
        q('UPDATE tickets SET status = ?, priority = ?, updated_at = ? WHERE id = ?', [$st, $pr, now(), $t['id']]);
        out(['ok' => true]);
    }
}

// ───────────── AI ─────────────
if (in_array($r, ['ai', 'saveProvider', 'toggleProvider', 'removeProvider', 'saveModel', 'removeModel', 'setRoute', 'saveAiSettings', 'testModel'], true)) {
    need($me, 'owner');
    if ($r === 'ai') {
        $models = q('SELECT * FROM ai_models ORDER BY provider, label')->fetchAll();
        $price = [];
        foreach ($models as $m) $price[$m['id']] = $m;
        $cost = fn(?string $model, int $in, int $outT) => isset($price[$model]) ? ($in * (int)$price[$model]['in_price'] + $outT * (int)$price[$model]['out_price']) / 1e6 : 0;
        $ms0 = date('Y-m-01 00:00:00');
        $byFeature = [];
        $days = [];
        $spent = 0;
        $msgs = 0;
        foreach (q('SELECT feature, model, DATE(at) d, SUM(tokens_in) ti, SUM(tokens_out) tout, SUM(n) n FROM ai_log WHERE at >= ? GROUP BY feature, model, DATE(at)', [date('Y-m-d', time() - 40 * 86400)]) as $x) {
            $c = $cost($x['model'], (int)$x['ti'], (int)$x['tout']);
            $days[$x['d']] = ($days[$x['d']] ?? 0) + $c;
            if ($x['d'] >= substr($ms0, 0, 10)) {
                $byFeature[$x['feature']]['messages'] = ($byFeature[$x['feature']]['messages'] ?? 0) + (int)$x['n'];
                $byFeature[$x['feature']]['cost'] = ($byFeature[$x['feature']]['cost'] ?? 0) + $c;
                $spent += $c;
                $msgs += (int)$x['n'];
            }
        }
        $top = q('SELECT l.user_id, u.phone, SUM(l.n) n, SUM(l.tokens_in * COALESCE(m.in_price, 0) + l.tokens_out * COALESCE(m.out_price, 0)) / 1000000 c
                  FROM ai_log l JOIN users u ON u.id = l.user_id LEFT JOIN ai_models m ON m.id = l.model
                  WHERE l.at >= ? GROUP BY l.user_id, u.phone ORDER BY c DESC, n DESC LIMIT 15', [$ms0])->fetchAll();
        $capOf = [];
        foreach ($top as $x) {
            $uu = row('SELECT * FROM users WHERE id = ?', [$x['user_id']]);
            $capOf[$x['user_id']] = $uu ? ai_user_cap($uu) : 0;
        }
        out([
            'providers' => array_map(fn($p) => ['id' => $p['id'], 'name' => $p['name'], 'keyMasked' => $p['key_hint'] ? '••••' . $p['key_hint'] : '—', 'enabled' => (bool)$p['enabled'], 'note' => $p['note'], 'addedAt' => ms($p['added_at'])],
                q('SELECT * FROM ai_providers ORDER BY added_at')->fetchAll()),
            'known' => AI_PROVIDERS,
            'models' => array_map(fn($m) => ['id' => $m['id'], 'provider' => $m['provider'], 'label' => $m['label'], 'inPrice' => (int)$m['in_price'], 'outPrice' => (int)$m['out_price']], $models),
            'routes' => array_map(fn($x) => ['id' => $x['feature'], 'main' => $x['main'] ?? '', 'backup' => $x['backup'] ?? ''], q('SELECT * FROM ai_routes')->fetchAll()),
            'settings' => ['monthlyCap' => (int)flag('ai_monthly_cap', '0'), 'alertAt' => (float)flag('ai_alert_at', '0.8'), 'planCaps' => (object)ai_plan_caps()],
            'byFeature' => $byFeature, 'days' => $days, 'spent' => $spent, 'msgs' => $msgs,
            'forecast' => (int)date('j') ? $spent / (int)date('j') * (int)date('t') : 0,
            'top' => array_map(fn($x) => ['userId' => (string)$x['user_id'], 'phone' => $x['phone'], 'n' => (int)$x['n'], 'cost' => round((float)$x['c']), 'cap' => $capOf[$x['user_id']] ?? 0], $top),
            'turns' => (function () {
                try {
                    return array_map(fn($t) => ['at' => ms($t['created_at']), 'platform' => $t['platform'], 'hear' => $t['hear'], 'answer' => $t['answer'],
                        'hearMs' => (int)$t['hear_ms'], 'thinkMs' => (int)$t['think_ms'], 'voiceMs' => (int)$t['voice_ms'], 'totalMs' => (int)$t['total_ms']],
                        q('SELECT * FROM assistant_turns ORDER BY id DESC LIMIT 20')->fetchAll());
                } catch (Throwable $e) {
                    return [];
                }
            })(),
        ]);
    }
    if ($r === 'saveProvider') {
        $id = (string)($in['id'] ?? '');
        if (!isset(AI_PROVIDERS[$id])) err('سرویس‌دهنده‌ی ناشناخته.');
        $key = trim((string)($in['key'] ?? ''));
        $note = mb_substr(trim((string)($in['note'] ?? '')), 0, 300) ?: null;
        $ex = row('SELECT * FROM ai_providers WHERE id = ?', [$id]);
        if (!$ex && $key === '') err('کلید لازمه.');
        if ($ex) {
            if ($key !== '') q('UPDATE ai_providers SET key_enc = ?, key_hint = ? WHERE id = ?', [encrypt_secret($key), substr($key, -4), $id]);
            q('UPDATE ai_providers SET note = ? WHERE id = ?', [$note, $id]);
        } else {
            q('INSERT INTO ai_providers (id, name, key_enc, key_hint, enabled, note, added_at) VALUES (?, ?, ?, ?, 1, ?, ?)', [$id, AI_PROVIDERS[$id], encrypt_secret($key), substr($key, -4), $note, now()]);
        }
        audit($me, $ex ? ($key !== '' ? 'تعویض کلید' : 'ویرایش سرویس‌دهنده') : 'افزودن سرویس‌دهنده', AI_PROVIDERS[$id]);
        out(['ok' => true]);
    }
    if ($r === 'toggleProvider' || $r === 'removeProvider') {
        $p = row('SELECT * FROM ai_providers WHERE id = ?', [(string)($in['id'] ?? '')]);
        if (!$p) err('پیدا نشد.');
        if ($r === 'toggleProvider') q('UPDATE ai_providers SET enabled = ? WHERE id = ?', [$p['enabled'] ? 0 : 1, $p['id']]);
        else q('DELETE FROM ai_providers WHERE id = ?', [$p['id']]);
        audit($me, $r === 'removeProvider' ? 'حذف سرویس‌دهنده' : ($p['enabled'] ? 'خاموش کردن سرویس‌دهنده' : 'روشن کردن سرویس‌دهنده'), $p['name']);
        out(['ok' => true]);
    }
    if ($r === 'saveModel') {
        $id = trim((string)($in['id'] ?? ''));
        $prov = (string)($in['provider'] ?? '');
        if (!preg_match('#^[A-Za-z0-9._:/-]{2,80}$#', $id) || !isset(AI_PROVIDERS[$prov])) err('شناسه‌ی مدل و سرویس‌دهنده لازمه.');
        q('INSERT INTO ai_models (id, provider, label, in_price, out_price) VALUES (?, ?, ?, ?, ?) ON DUPLICATE KEY UPDATE provider = VALUES(provider), label = VALUES(label), in_price = VALUES(in_price), out_price = VALUES(out_price)',
            [$id, $prov, mb_substr(trim((string)($in['label'] ?? $id)), 0, 80) ?: $id, max(0, (int)($in['inPrice'] ?? 0)), max(0, (int)($in['outPrice'] ?? 0))]);
        audit($me, 'ذخیره‌ی مدل', $id, 'ورودی ' . (int)($in['inPrice'] ?? 0) . ' / خروجی ' . (int)($in['outPrice'] ?? 0));
        out(['ok' => true]);
    }
    if ($r === 'removeModel') {
        q('DELETE FROM ai_models WHERE id = ?', [(string)($in['id'] ?? '')]);
        audit($me, 'حذف مدل', (string)($in['id'] ?? ''));
        out(['ok' => true]);
    }
    if ($r === 'setRoute') {
        $f = (string)($in['feature'] ?? '');
        $field = ($in['field'] ?? '') === 'backup' ? 'backup' : 'main';
        $model = (string)($in['model'] ?? '');
        if (!val('SELECT feature FROM ai_routes WHERE feature = ?', [$f])) err('پیدا نشد.');
        if ($model !== '' && !val('SELECT id FROM ai_models WHERE id = ?', [$model])) err('مدل پیدا نشد.');
        q("UPDATE ai_routes SET $field = ? WHERE feature = ?", [$model ?: null, $f]);
        audit($me, $field === 'main' ? 'تغییر مدل اصلی' : 'تغییر مدل پشتیبان', $f, $model);
        out(['ok' => true]);
    }
    if ($r === 'saveAiSettings') {
        set_flag('ai_monthly_cap', (string)max(0, (int)($in['monthlyCap'] ?? 0)));
        set_flag('ai_alert_at', (string)max(0.1, min(1, (float)($in['alertAt'] ?? 0.8))));
        if (is_array($in['planCaps'] ?? null)) {
            $caps = [];
            foreach (['default', 'trial', 'm3', 'm6', 'm12'] as $k) {
                if (isset($in['planCaps'][$k]) && (int)$in['planCaps'][$k] > 0) $caps[$k] = min(1000000000, (int)$in['planCaps'][$k]);
            }
            set_flag('ai_plan_caps', json_encode($caps));
        }
        audit($me, 'تغییر سقف هزینه‌ی هوش مصنوعی', 'هوش مصنوعی', number_format((int)($in['monthlyCap'] ?? 0)));
        out(['ok' => true]);
    }
    if ($r === 'testModel') {
        $m = row('SELECT * FROM ai_models WHERE id = ?', [(string)($in['model'] ?? '')]);
        if (!$m) err('مدل پیدا نشد.');
        $p = row('SELECT * FROM ai_providers WHERE id = ? AND enabled = 1', [$m['provider']]);
        $key = $p ? decrypt_secret($p['key_enc']) : null;
        if (!$key) err('سرویس‌دهنده‌ی این مدل خاموشه یا کلید نداره.');
        $prompt = mb_substr(trim((string)($in['prompt'] ?? '')), 0, 1000) ?: 'سلام';
        try {
            $res = ai_chat($m['provider'], $key, $m['id'], 'تو دستیار فروش یک فروشگاه اینترنتی ایرانی هستی. کوتاه، مؤدب و فارسی جواب بده.', $prompt);
        } catch (Throwable $e) {
            err($e->getMessage());
        }
        $res['cost'] = ($res['in'] * (int)$m['in_price'] + $res['out'] * (int)$m['out_price']) / 1e6;
        out($res);
    }
}

// ───────────── app crash reports ─────────────
if ($r === 'crashes' || $r === 'resolveCrash' || $r === 'resolveCrashes') {
    if (!$can('crashes')) err('دسترسی این کار رو نداری.', 403);
    if ($r === 'resolveCrashes') {
        // several at once (e.g. every network error of old versions)
        $ids = array_slice(array_values(array_filter(array_map('intval', (array)($in['ids'] ?? [])))), 0, 300);
        if (!$ids) err('چیزی انتخاب نشده.');
        q('UPDATE crashes SET resolved = 1 WHERE id IN (' . implode(',', array_fill(0, count($ids), '?')) . ')', $ids);
        audit($me, 'رفع‌شده: خطاهای برنامه', '', count($ids) . ' مورد');
        out(['ok' => true]);
    }
    if ($r === 'resolveCrash') {
        $c = row('SELECT * FROM crashes WHERE id = ?', [(int)($in['id'] ?? 0)]);
        if (!$c) err('پیدا نشد.');
        q('UPDATE crashes SET resolved = ? WHERE id = ?', [!empty($in['resolved']) ? 1 : 0, $c['id']]);
        audit($me, !empty($in['resolved']) ? 'رفع‌شده: خطای برنامه' : 'بازگشایی خطای برنامه', mb_substr($c['message'], 0, 100));
        out(['ok' => true]);
    }
    $list = q('SELECT * FROM crashes ORDER BY resolved ASC, last_at DESC LIMIT 300')->fetchAll();
    out(['list' => array_map(fn($c) => ['id' => (string)$c['id'], 'message' => $c['message'], 'stack' => $c['stack'], 'platform' => $c['platform'], 'versions' => array_values(array_filter(explode(',', (string)$c['versions']))),
        'devices' => array_values(array_filter(explode(',', (string)$c['devices']))), 'count' => (int)$c['count'], 'firstAt' => ms($c['first_at']), 'lastAt' => ms($c['last_at']), 'resolved' => (bool)$c['resolved']], $list),
        'minVersion' => (string)flag('min_version', '')]);
}
