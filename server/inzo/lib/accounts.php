<?php
declare(strict_types=1);

/* Accounts, sessions, subscriptions. */

function user_by_phone(string $phone): ?array
{
    return row('SELECT * FROM users WHERE phone = ? AND deleted_at IS NULL', [$phone]);
}

function user_by_id(int $id): ?array
{
    return row('SELECT * FROM users WHERE id = ?', [$id]);
}

/** Finds or creates the account; a new account starts the free trial. */
function user_get_or_create(string $phone): array
{
    $u = user_by_phone($phone);
    if ($u) return $u;
    $now = now();
    $ends = date('Y-m-d H:i:s', strtotime('+' . (int)cfg('trial_days', 15) . ' days'));
    q('INSERT INTO users (phone, created_at, plan_id, sub_started, sub_ends, ai_used, ai_month_start, ai_extra, last_seen)
       VALUES (?, ?, ?, ?, ?, 0, ?, 0, ?)', [$phone, $now, 'trial', $now, $ends, $now, $now]);
    return user_by_phone($phone);
}

function session_create(int $userId): string
{
    $token = random_token(32);
    q('INSERT INTO sessions (token_hash, user_id, created_at, last_seen, ip) VALUES (?, ?, ?, ?, ?)',
        [hash('sha256', $token), $userId, now(), now(), client_ip()]);
    return $token;
}

// ───────────── devices: one phone number on at most N devices ─────────────
// Team members (0.39) will get their own number, set by the shop owner, through the same check.

/** How many devices this account may be signed in on (panel: per account, else the default). */
function device_limit(array $u): int
{
    // a team member: as many as the shop's owner allowed
    $m = isset($u['id']) ? team_membership((int)$u['id']) : null;
    if ($m) return max(1, min(3, (int)$m['max_devices']));
    $n = (int)($u['max_devices'] ?? 0);
    if ($n <= 0) $n = (int)flag('max_devices', '3');
    return max(1, min(20, $n));
}

/** The account's live sessions, one per device (unused for 60 days = gone). */
function device_sessions(int $userId): array
{
    q('DELETE FROM sessions WHERE user_id = ? AND last_seen < ?', [$userId, date('Y-m-d H:i:s', time() - 60 * 86400)]);
    $by = [];
    foreach (q('SELECT * FROM sessions WHERE user_id = ? ORDER BY last_seen DESC', [$userId]) as $s) {
        $k = $s['device_id'] ?: $s['token_hash'];
        if (!isset($by[$k])) $by[$k] = $s;
    }
    return array_values($by);
}

/** What the app shows for a session (no token, only a short id). */
function device_json(array $s, ?string $currentHash = null): array
{
    $plat = (string)($s['platform'] ?? '');
    return [
        'id' => substr((string)$s['token_hash'], 0, 16),
        'name' => device_name($s['platform'] ?? null, $s['device_model'] ?? null) ?? ['ios' => 'آیفون', 'android' => 'اندروید', 'windows' => 'ویندوز'][$plat] ?? 'دستگاه',
        'platform' => $plat,
        'version' => $s['app_version'],
        'lastSeen' => strtotime((string)$s['last_seen']) * 1000,
        'since' => strtotime((string)$s['created_at']) * 1000,
        'current' => $currentHash !== null && hash_equals((string)$s['token_hash'], $currentHash),
    ];
}

/** A new device waits this long before it may sign other devices out (support can any time). */
const DEVICE_SETTLE_DAYS = 14;

/**
 * Signs a session out of this account by its short id (all sessions of that device).
 * From the app ($byHash = the asking session): a device younger than 14 days may sign out
 * only itself or devices newer than it; older devices may sign out newer ones.
 * Returns true, or a string: the date (Y-m-d) from which it will be allowed.
 */
function device_drop(int $userId, string $id, ?string $byHash = null)
{
    $id = preg_replace('/[^0-9a-f]/', '', strtolower($id));
    if (strlen($id) !== 16) return false;
    $s = row('SELECT * FROM sessions WHERE user_id = ? AND token_hash LIKE ?', [$userId, $id . '%']);
    if (!$s) return false;
    if ($byHash !== null && !hash_equals((string)$s['token_hash'], $byHash)) {
        $me = row('SELECT * FROM sessions WHERE token_hash = ?', [$byHash]);
        $meAt = strtotime((string)($me['created_at'] ?? 'now'));
        $themAt = strtotime((string)$s['created_at']);
        $settled = $meAt <= time() - DEVICE_SETTLE_DAYS * 86400;
        if (!$settled && $themAt <= $meAt) return date('Y-m-d', $meAt + DEVICE_SETTLE_DAYS * 86400);
    }
    if ($s['device_id']) q('DELETE FROM sessions WHERE user_id = ? AND device_id = ?', [$userId, $s['device_id']]);
    else q('DELETE FROM sessions WHERE token_hash = ?', [$s['token_hash']]);
    return true;
}

/**
 * Signs in on this device, or — when the account is already on its limit of other devices —
 * returns ['pending' => token, 'devices' => [...], 'limit' => n] so the app can ask which one to let go.
 * The same device signing in again replaces its old session instead of taking a new place.
 */
function session_for_device(array $u, array $dev): array
{
    $uid = (int)$u['id'];
    // the same device signing in again keeps its place and its age (for the 14-day rule)
    $since = null;
    if ($dev['device']) {
        $since = val('SELECT MIN(created_at) FROM sessions WHERE user_id = ? AND device_id = ?', [$uid, $dev['device']]);
        q('DELETE FROM sessions WHERE user_id = ? AND device_id = ?', [$uid, $dev['device']]);
    }
    $live = device_sessions($uid);
    $limit = device_limit($u);
    if (count($live) >= $limit && $u['phone'] !== cfg('review_phone')) {
        $p = random_token(24);
        q('DELETE FROM login_pending WHERE expires_at < ?', [now()]);
        q('INSERT INTO login_pending (token_hash, user_id, created_at, expires_at, platform, app_version, device_id, device_model) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
            [hash('sha256', $p), $uid, now(), date('Y-m-d H:i:s', time() + 600), $dev['platform'], $dev['version'], $dev['device'], $dev['model']]);
        return ['pending' => $p, 'limit' => $limit, 'devices' => array_map(fn($s) => device_json($s), $live)];
    }
    $token = session_create($uid);
    q('UPDATE sessions SET platform = ?, app_version = ?, device_id = ?, device_model = ? WHERE token_hash = ?',
        [$dev['platform'], $dev['version'], $dev['device'], $dev['model'], hash('sha256', $token)]);
    if ($since) q('UPDATE sessions SET created_at = ? WHERE token_hash = ?', [$since, hash('sha256', $token)]);
    // a phone this account hasn't been on: the owner of the number hears about it
    elseif ($live && $u['phone'] !== cfg('review_phone')) {
        owner_alert($uid, 'dev' . substr((string)($dev['device'] ?? $token), 0, 12), '🔐 ورود از یه دستگاه جدید',
            'همین الان با شماره‌ات روی «' . (device_name($dev['platform'], $dev['model']) ?? 'یه دستگاه') . '» وارد اینزو شدن. اگه تو نبودی، از «حساب › دستگاه‌ها» بیرونش کن و به پشتیبانی خبر بده.', 60);
    }
    // sign-ins with their IP, kept 6 months (the law asks for it)
    try {
        q('INSERT INTO login_log (user_id, phone, ip, platform, model, at) VALUES (?, ?, ?, ?, ?, ?)',
            [$uid, (string)$u['phone'], client_ip() ?: null, $dev['platform'] ? substr((string)$dev['platform'], 0, 16) : null, $dev['model'] ? substr((string)$dev['model'], 0, 80) : null, now()]);
    } catch (Throwable $e) {
    }
    return ['token' => $token];
}

/** User for "Authorization: Bearer <token>", or null. */
function session_user(?string $token): ?array
{
    if (!$token) return null;
    $s = row('SELECT * FROM sessions WHERE token_hash = ?', [hash('sha256', $token)]);
    if (!$s) return null;
    $u = user_by_id((int)$s['user_id']);
    if (!$u || $u['deleted_at'] !== null) return null;
    // touch at most once a minute; also remember which app/device this session is
    $dev = device_headers();
    $changed = ($dev['platform'] && $dev['platform'] !== $s['platform']) || ($dev['version'] && $dev['version'] !== $s['app_version'])
        || ($dev['device'] && $dev['device'] !== $s['device_id']);
    if ($changed || strtotime((string)$s['last_seen']) < time() - 60) {
        q('UPDATE sessions SET last_seen = ?, platform = COALESCE(?, platform), app_version = COALESCE(?, app_version), device_id = COALESCE(?, device_id), device_model = COALESCE(?, device_model) WHERE token_hash = ?',
            [now(), $dev['platform'], $dev['version'], $dev['device'], $dev['model'], $s['token_hash']]);
        q('UPDATE users SET last_seen = ? WHERE id = ?', [now(), $u['id']]);
    }
    return $u;
}

/** Starts a new AI month when 30 days have passed. */
function roll_ai_month(array $u): array
{
    if (strtotime((string)$u['ai_month_start']) <= strtotime('-30 days')) {
        q('UPDATE users SET ai_used = 0, reply_used = 0, ai_month_start = ? WHERE id = ?', [now(), $u['id']]);
        $u['ai_used'] = 0;
        $u['reply_used'] = 0;
        $u['ai_month_start'] = now();
    }
    return $u;
}

function sub_active(array $u): bool
{
    return strtotime((string)$u['sub_ends']) > time();
}

/** What the app receives about the subscription (same names as the app's Subscription.toJson). */
function sub_json(array $u): array
{
    $u = roll_ai_month($u);
    $active = sub_active($u);
    $free = personal_free($u);
    $limit = plan_ai_month($free ? 'personal' : (string)$u['plan_id']);
    $left = max(0, $limit - (int)$u['ai_used']) + (int)$u['ai_extra'];
    $replies = $free ? personal_replies() : 0;
    return [
        'planId' => $free ? 'personal' : $u['plan_id'],
        'startedAt' => date('c', strtotime((string)$u['sub_started'])),
        'endsAt' => date('c', strtotime((string)$u['sub_ends'])),
        'active' => $active || $free,
        // the free personal tier never runs out; its monthly allowances do
        'free' => $free,
        'daysLeft' => $active ? (int)ceil((strtotime((string)$u['sub_ends']) - time()) / 86400) : 0,
        'aiUsed' => (int)$u['ai_used'],
        'aiMonthStart' => date('c', strtotime((string)$u['ai_month_start'])),
        'aiExtra' => (int)$u['ai_extra'],
        'aiPerMonth' => $limit,
        'aiLeft' => ($active || $free) ? $left : 0,
        // ready replies: limited only on the free personal tier (0 = no limit)
        'repliesPerMonth' => $replies,
        'repliesUsed' => (int)($u['reply_used'] ?? 0),
        'repliesExtra' => (int)($u['reply_extra'] ?? 0),
    ];
}

/**
 * Counts ready replies (welcome, interim, keyword replies). Only the free personal tier has
 * a limit: its monthly 500 first, then packs. Returns how many are left (-1: none; 999999: no limit).
 */
function use_replies(int $userId, int $n): int
{
    $pdo = db();
    $pdo->beginTransaction();
    try {
        $u = row('SELECT * FROM users WHERE id = ? FOR UPDATE', [$userId]);
        if (!$u) {
            $pdo->rollBack();
            return -1;
        }
        $u = roll_ai_month($u);
        if (!personal_free($u)) {
            q('UPDATE users SET reply_used = reply_used + ? WHERE id = ?', [$n, $userId]);
            $pdo->commit();
            return 999999;
        }
        $monthLeft = max(0, personal_replies() - (int)$u['reply_used']);
        $extra = (int)$u['reply_extra'];
        if ($monthLeft + $extra < $n) {
            $pdo->rollBack();
            return -1;
        }
        $fromMonth = min($n, $monthLeft);
        q('UPDATE users SET reply_used = reply_used + ?, reply_extra = reply_extra - ? WHERE id = ?', [$fromMonth, $n - $fromMonth, $userId]);
        $pdo->commit();
        return $monthLeft - $fromMonth + $extra - ($n - $fromMonth);
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) $pdo->rollBack();
        throw $e;
    }
}

function user_json(array $u): array
{
    return [
        'phone' => $u['phone'],
        'since' => date('c', strtotime((string)$u['created_at'])),
        'mode' => $u['mode'] ?? 'business',
        'subscription' => sub_json($u),
        // the shop website's own time (the app's «اشتراک‌های من»)
        'site' => (function () use ($u) {
            $s = site_state($u);
            return ['state' => $s['state'], 'until' => $s['until'] ? $s['until'] * 1000 : null, 'erase' => $s['erase'] ? $s['erase'] * 1000 : null, 'built' => $s['built']];
        })(),
        // apps the admin turned off for this account (the app hides their connect buttons)
        'apps_off' => array_values(array_filter(explode(',', (string)($u['apps_off'] ?? '')))),
    ] + (function_exists('mode_json') ? mode_json($u) : []);
}

/** Whether the admin turned this app off for the account ('tg', 'ig', 'wa', …). */
function app_off(array $u, string $ch): bool
{
    return in_array($ch, array_filter(explode(',', (string)($u['apps_off'] ?? ''))), true);
}

/**
 * Adds a purchase to the account (called once per paid checkout).
 * Package: starts now, or after the current paid package if one is still running.
 * AI pack: extra messages, valid while the subscription is active.
 */
function apply_purchase(int $userId, string $itemId, ?string $token = null): void
{
    $u = user_by_id($userId);
    $it = item($itemId);
    if (!$u || !$it) return;
    if ($it['months'] > 0 || ($it['site_months'] ?? 0) > 0) {
        // what was there before (plan, and the days left — trial or gift; the site's own): a refund restores it
        if ($token) {
            q('UPDATE checkouts SET prev_plan = ?, prev_ends = ?, prev_site = ? WHERE token = ?',
                [$it['months'] > 0 ? $u['plan_id'] : null, $it['months'] > 0 ? $u['sub_ends'] : $u['site_ends'], $u['site_ends'], $token]);
        }
        $site = !empty($u['site_ends']) ? (int)strtotime((string)$u['site_ends']) : 0;
        if (($it['site_months'] ?? 0) > 0) {
            // the shop website: from now, or after the time it still has
            $site = pack_dates($u, $it)[1];
        }
        // 26-12: the free trial includes the website. Whoever buys only the subscription keeps the
        // website's free days (it used to close that minute, and the next cron erased it)
        if ($it['months'] > 0 && $u['plan_id'] === 'trial') $site = max($site, (int)strtotime((string)$u['sub_ends']));
        q('UPDATE users SET site_ends = ? WHERE id = ?', [$site > 0 ? date('Y-m-d H:i:s', $site) : null, $userId]);
    }
    if ($it['months'] > 0) {
        $ends = date('Y-m-d H:i:s', pack_dates($u, $it)[0]);
        $keepExtra = can_use($u) ? (int)$u['ai_extra'] : 0;
        // a pack is its subscription plan from here on (m3 / m6 / m12)
        q('UPDATE users SET plan_id = ?, sub_started = ?, sub_ends = ?, ai_used = 0, ai_month_start = ?, ai_extra = ? WHERE id = ?',
            [$it['of'][0] ?? $itemId, now(), $ends, now(), $keepExtra, $userId]);
    } elseif (($it['site_months'] ?? 0) > 0) {
        // done above
    } elseif (($it['replies'] ?? 0) > 0) {
        q('UPDATE users SET reply_extra = reply_extra + ? WHERE id = ?', [$it['replies'], $userId]);
    } else {
        q('UPDATE users SET ai_extra = ai_extra + ? WHERE id = ?', [$it['ai'], $userId]);
    }
}

/**
 * Uses AI messages. Monthly allowance first, then extra packs.
 * Returns how many are left, or -1 when there aren't enough.
 */
function use_ai(int $userId, int $n): int
{
    $pdo = db();
    $pdo->beginTransaction();
    try {
        $u = row('SELECT * FROM users WHERE id = ? FOR UPDATE', [$userId]);
        if (!$u || !can_use($u)) {
            $pdo->rollBack();
            return -1;
        }
        $u = roll_ai_month($u);
        $limit = plan_ai_month(personal_free($u) ? 'personal' : (string)$u['plan_id']);
        $monthLeft = max(0, $limit - (int)$u['ai_used']);
        $extra = (int)$u['ai_extra'];
        if ($monthLeft + $extra < $n) {
            $pdo->rollBack();
            return -1;
        }
        $fromMonth = min($n, $monthLeft);
        $fromExtra = $n - $fromMonth;
        q('UPDATE users SET ai_used = ai_used + ?, ai_extra = ai_extra - ? WHERE id = ?', [$fromMonth, $fromExtra, $userId]);
        $pdo->commit();
        return $monthLeft - $fromMonth + $extra - $fromExtra;
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) $pdo->rollBack();
        throw $e;
    }
}

/** Tokens in one AI «message» unit (packs and plans are sold in these). */
const AI_TOKENS_PER_UNIT = 2500;

/**
 * Token metering: the app pays one unit (2,500 tokens) before each AI call; after the
 * call the real token count settles it. A long answer takes more units, short ones
 * leave tokens that the next calls use. Never fails the call already made.
 */
function ai_settle_tokens(int $userId, int $tokens): void
{
    if ($userId <= 0 || $tokens <= 0) return;
    try {
        $carry = (int)val('SELECT ai_tok_carry FROM users WHERE id = ?', [$userId]) + $tokens - AI_TOKENS_PER_UNIT;
        $more = 0;
        while ($carry >= AI_TOKENS_PER_UNIT && $more < 40) {
            $carry -= AI_TOKENS_PER_UNIT;
            $more++;
        }
        $back = 0;
        while ($carry <= -AI_TOKENS_PER_UNIT) {
            $carry += AI_TOKENS_PER_UNIT;
            $back++;
        }
        q('UPDATE users SET ai_tok_carry = ? WHERE id = ?', [$carry, $userId]);
        if ($more > 0) {
            // as much as is left; a balance never goes below zero
            $u = row('SELECT * FROM users WHERE id = ?', [$userId]);
            if ($u) {
                $u = roll_ai_month($u);
                $limit = plan_ai_month(personal_free($u) ? 'personal' : (string)$u['plan_id']);
                $have = max(0, $limit - (int)$u['ai_used']) + (int)$u['ai_extra'];
                $n = min($more, $have);
                if ($n > 0) use_ai($userId, $n);
            }
        }
        if ($back > 0) {
            // back to this month's allowance if it was used, otherwise to the packs
            q('UPDATE users SET ai_extra = ai_extra + IF(ai_used >= ?, 0, ?), ai_used = IF(ai_used >= ?, ai_used - ?, ai_used) WHERE id = ?',
                [$back, $back, $back, $back, $userId]);
        }
    } catch (Throwable $e) {
    }
}

/** Marks a checkout paid and applies it exactly once. Returns true if this call applied it. */
function checkout_mark_paid(string $token, string $refId): bool
{
    $pdo = db();
    $pdo->beginTransaction();
    try {
        $c = row('SELECT * FROM checkouts WHERE token = ? FOR UPDATE', [$token]);
        if (!$c || $c['status'] === 'paid') {
            $pdo->commit();
            return false;
        }
        // «paid» through a gateway that's still on test: nothing was paid
        if (!str_starts_with($refId, 'C2C-') && !pay_test_ok((string)($c['gateway'] ?: 'zarinpal'), (string)val('SELECT phone FROM users WHERE id = ?', [$c['user_id']]))) {
            q("UPDATE checkouts SET status = 'failed', ref_id = 'TEST' WHERE token = ?", [$token]);
            $pdo->commit();
            error_log('inzo pay: a test payment was refused (' . $token . ')');
            return false;
        }
        q('UPDATE checkouts SET status = ?, ref_id = ?, paid_at = ? WHERE token = ?', ['paid', $refId, now(), $token]);
        if (!empty($c['coupon'])) q('UPDATE coupons SET uses = uses + 1 WHERE code = ?', [$c['coupon']]);
        // the partner who brought this user (by their code at sign-up) earns on their purchases
        if (empty($c['partner_id'])) {
            $ref = val('SELECT ref_partner FROM users WHERE id = ?', [$c['user_id']]);
            if ($ref) q('UPDATE checkouts SET partner_id = ? WHERE token = ?', [$ref, $token]);
        }
        apply_purchase((int)$c['user_id'], (string)$c['item'], $token);
        $pdo->commit();
        sale_alert($c);
        // card-to-card approvals already tell the buyer (lib/c2c.php)
        if (!str_starts_with($refId, 'C2C-')) purchase_receipt((string)$c['token']);
        return true;
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) $pdo->rollBack();
        throw $e;
    }
}

/** A coupon that can be used right now, or null. */
function coupon_valid(string $code): ?array
{
    $code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', $code));
    if ($code === '') return null;
    $c = row('SELECT * FROM coupons WHERE code = ? AND active = 1 AND until > ? AND uses < max_uses', [$code, now()]);
    return $c ?: null;
}

/** What the app says about itself in headers (X-Inzo-Platform / -Version / -Device / -Model). */
function device_headers(): array
{
    $h = fn(string $k) => trim((string)($_SERVER['HTTP_' . $k] ?? ''));
    $platform = strtolower($h('X_INZO_PLATFORM'));
    $device = $h('X_INZO_DEVICE');
    return [
        'platform' => in_array($platform, ['ios', 'android', 'windows', 'web'], true) ? $platform : null,
        'version' => preg_match('/^[0-9][0-9.]{0,14}$/', $h('X_INZO_VERSION')) ? $h('X_INZO_VERSION') : null,
        // only a hash of the device id is kept
        'device' => $device !== '' ? hash('sha256', 'inzo|' . $device) : null,
        'model' => $h('X_INZO_MODEL') !== '' ? mb_substr($h('X_INZO_MODEL'), 0, 60) : null,
    ];
}

/** "1.2.10" >= "1.2.9" */
function version_ok(?string $have, ?string $need): bool
{
    if (!$need) return true;
    if (!$have) return false;
    return version_compare($have, $need, '>=');
}

/** Feature switches for this app (platform + version), as {key: true|false}. */
function features_for(?string $platform, ?string $version, ?string $device = null): array
{
    $out = [];
    try {
        foreach (q('SELECT * FROM features') as $f) {
            $on = (bool)$f['enabled'];
            if ($on && $platform) $on = in_array($platform, explode(',', (string)$f['platforms']), true);
            if ($on) $on = version_ok($version, $f['min_version']);
            // gradual release: the same device always lands in the same slot (0–99)
            $pc = isset($f['percent']) ? (int)$f['percent'] : 100;
            if ($on && $pc < 100) $on = $device !== null && hexdec(substr(hash('sha256', $f['k'] . '|' . $device), 0, 6)) % 100 < $pc;
            $out[$f['k']] = $on;
        }
    } catch (Throwable $e) {
    }
    return $out;
}

/** Does an in-app message's audience include this user? */
function audience_has(array $m, array $u): bool
{
    $now = time();
    $ends = strtotime((string)$u['sub_ends']);
    $active = $ends > $now;
    $trial = $u['plan_id'] === 'trial';
    return match ((string)$m['audience']) {
        'all' => true,
        'user' => (int)$m['user_id'] === (int)$u['id'],
        'trial' => $trial && $active,
        'trial_ending' => $trial && $active && $ends < $now + 3 * 86400,
        'paid' => !$trial && $active,
        'ids' => in_array((int)$u['id'], array_map('intval', json_decode((string)($m['user_ids'] ?? '[]'), true) ?: []), true),
        'expiring' => !$trial && $active && $ends < $now + 7 * 86400,
        'expired' => !$active,
        'business' => ($u['mode'] ?? 'business') === 'business',
        'personal' => ($u['mode'] ?? '') === 'personal',
        default => false,
    };
}

/**
 * A discount code: a coupon, or a partner's code. Returns ['code','percent','partner_id'] or null.
 * With a user and an item, the coupon's own rules are checked too (which packages, first purchase only, once per person).
 */
function discount_code(string $code, ?array $u = null, ?string $itemId = null): ?array
{
    $code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', $code));
    if ($code === '') return null;
    if ($c = coupon_valid($code)) {
        if ($itemId !== null && !empty($c['plans']) && !in_array($itemId, explode(',', (string)$c['plans']), true)) return null;
        if ($u !== null && !empty($c['first_only']) && val("SELECT 1 FROM checkouts WHERE user_id = ? AND status = 'paid' LIMIT 1", [$u['id']])) return null;
        if ($u !== null && !empty($c['once_per_user']) && val("SELECT 1 FROM checkouts WHERE user_id = ? AND status = 'paid' AND coupon = ? LIMIT 1", [$u['id'], $c['code']])) return null;
        return ['code' => $c['code'], 'percent' => (int)$c['percent'], 'partner_id' => null];
    }
    $p = row('SELECT * FROM partners WHERE code = ? AND active = 1', [$code]);
    if ($p) return ['code' => $p['code'], 'percent' => (int)$p['discount'], 'partner_id' => (int)$p['id']];
    return null;
}


// ───────────── login codes (shared by the app API and the website purchase page) ─────────────

/**
 * Sends a login code; returns null or a Persian error message.
 * $tryBot: the website first sends it to the account's Telegram bot chat (no SMS cost); $via says where it went.
 */
function login_code_send(string $phone, bool $tryBot = false, ?string &$via = null): ?string
{
    $via = 'sms';
    if ($phone === cfg('review_phone')) return null;
    if (flag('signups_open', '1') !== '1' && !user_by_phone($phone)) return 'ثبت‌نام فعلاً بسته است';
    // limits: one code per 60 s, 5 an hour and 10 a day per phone; 30 an hour and 300 a day per IP.
    // One request at a time per phone, so a burst can't send a pile of messages.
    $lock = 'inzo_code_' . $phone;
    if ((int)val('SELECT GET_LOCK(?, 3)', [$lock]) !== 1) return 'یک دقیقه صبر کن و دوباره امتحان کن';
    try {
        $last = val('SELECT created_at FROM login_codes WHERE phone = ? ORDER BY id DESC LIMIT 1', [$phone]);
        if ($last && strtotime((string)$last) > time() - 60) return 'یک دقیقه صبر کن و دوباره امتحان کن';
        if (!rate_ok('code|' . $phone, 5, 3600) || !rate_ok('code|' . $phone, 10, 86400) || !rate_ok('codeip|' . client_ip(), 30, 3600) || !rate_ok('codeip|' . client_ip(), 300, 86400)
            || !rate_ok('codeall', max(200, (int)flag('sms_day_max', '3000')), 86400)) {
            return 'تعداد درخواست زیاد بود؛ کمی بعد دوباره امتحان کن';
        }
        // six digits; an app from before 0.83 has room for five
        $dev = device_headers();
        $old = $dev['platform'] !== null && $dev['platform'] !== 'web' && !version_ok($dev['version'], '0.83');
        $code = $old ? (string)random_int(10000, 99999) : (string)random_int(100000, 999999);
        $logMode = cfg('sms_provider', 'log') === 'log';
        q('INSERT INTO login_codes (phone, code_hash, code_hint, created_at, expires_at, ip) VALUES (?, ?, ?, ?, ?, ?)', [
            $phone, hash('sha256', $phone . '|' . $code), $logMode ? $code : null, now(), date('Y-m-d H:i:s', time() + 300), client_ip(),
        ]);
    } finally {
        q('SELECT RELEASE_LOCK(?)', [$lock]);
    }
    if ($tryBot && ($acc = user_by_phone($phone)) && tg_linked((int)$acc['id'])
        && tg_send_user((int)$acc['id'], "🔐 کد ورود سایت اینزو: " . $code . "\nاین کد رو به هیچ‌کس نده. ۵ دقیقه معتبره.") === 'sent') {
        $via = 'bot';
        return null;
    }
    return send_login_code($phone, $code) ? null : 'ارسال پیامک انجام نشد؛ کمی بعد دوباره امتحان کن';
}

/** Checks a login code; returns null when right, else [error code, Persian message]. */
function login_code_check(string $phone, string $code): ?array
{
    $code = preg_replace('/\D/', '', strtr($code, ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']));
    if ($code === '') return ['bad_input', 'کد رو وارد کن'];
    // guessing: per address and per phone, whichever code it is about
    // (only wrong ones count: a mobile operator puts thousands of people behind one address)
    if (rate_over('tryip|' . client_ip(), 60, 3600)) return ['too_many', 'تلاش زیاد بود؛ یک ساعت دیگه دوباره امتحان کن'];
    if ($phone === cfg('review_phone')) {
        // the stores' reviewers: the code in config.php; never the sample one, and only while it's switched on
        $rc = (string)cfg('review_code');
        if (flag('review_login', '1') !== '1' || strlen($rc) < 5 || $rc === '12345') return ['wrong_code', 'کد اشتباه است'];
        if (!rate_ok('review', 60, 86400)) return ['too_many', 'تلاش زیاد بود؛ بعداً دوباره امتحان کن'];
        return hash_equals($rc, $code) ? null : ['wrong_code', 'کد اشتباه است'];
    }
    $c = row('SELECT * FROM login_codes WHERE phone = ? AND used = 0 AND expires_at > ? ORDER BY id DESC LIMIT 1', [$phone, now()]);
    if (!$c) return ['expired', 'کد منقضی شده؛ دوباره کد بگیر'];
    // the try is counted first, in one step: many requests at once still get five in all
    if (q('UPDATE login_codes SET attempts = attempts + 1 WHERE id = ? AND used = 0 AND attempts < 5', [$c['id']])->rowCount() !== 1) return ['too_many', 'تلاش زیاد بود؛ دوباره کد بگیر'];
    if (!hash_equals((string)$c['code_hash'], hash('sha256', $phone . '|' . $code))) {
        rate_ok('tryip|' . client_ip(), 60, 3600);
        // someone trying code after code: this number rests a few hours
        if (!rate_ok('wrong|' . $phone, 12, 6 * 3600)) {
            q('UPDATE login_codes SET used = 1, code_hint = NULL WHERE phone = ? AND used = 0', [$phone]);
            return ['too_many', 'تلاش اشتباه زیاد بود؛ چند ساعت دیگه دوباره امتحان کن'];
        }
        return ['wrong_code', 'کد اشتباه است'];
    }
    // one code opens one door, even when two requests bring it together
    if (q('UPDATE login_codes SET used = 1, code_hint = NULL WHERE id = ? AND used = 0', [$c['id']])->rowCount() !== 1) return ['expired', 'کد منقضی شده؛ دوباره کد بگیر'];
    return null;
}

/** Signs in (creating the account the first time); a partner code at sign-up is remembered. */
function user_sign_in(string $phone, string $ref = ''): array
{
    $isNew = !user_by_phone($phone);
    $u = user_get_or_create($phone);
    if ($isNew && $ref !== '') {
        $p = row('SELECT id FROM partners WHERE code = ? AND active = 1', [strtoupper(preg_replace('/[^A-Za-z0-9]/', '', $ref))]);
        if ($p) {
            q('UPDATE users SET ref_partner = ? WHERE id = ?', [$p['id'], $u['id']]);
            $u = user_by_id((int)$u['id']);
        }
    }
    return $u;
}

/** Opens a checkout; applies the typed code, or the referring partner's code on a first purchase. */
function checkout_create(array $u, array $it, string $code = '', string $via = 'app'): string
{
    $token = random_token(18);
    q('INSERT INTO checkouts (token, user_id, item, amount, status, created_at, via) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [$token, $u['id'], $it['id'], $it['price'], 'pending', now(), $via]);
    if ($code === '' && !empty($u['ref_partner']) && !val("SELECT 1 FROM checkouts WHERE user_id = ? AND status = 'paid' LIMIT 1", [$u['id']])) {
        $code = (string)val('SELECT code FROM partners WHERE id = ? AND active = 1', [$u['ref_partner']]);
    }
    if ($code !== '' && ($cp = discount_code($code, $u, (string)$it['id']))) {
        $price = (int)round($it['price'] * (100 - $cp['percent']) / 100 / 1000) * 1000;
        q('UPDATE checkouts SET coupon = ?, amount = ?, list_price = ?, partner_id = ? WHERE token = ?', [$cp['code'], max(1000, $price), $it['price'], $cp['partner_id'], $token]);
    }
    return $token;
}


/** A message to the report bot (Telegram/Bale) for every sale, when switched on. Never blocks the sale. */
/** The buyer's receipt in Inzo's Telegram bot (only if they linked it): what they bought, until when, amount, tracking code. */
function purchase_receipt(string $token): void
{
    try {
        if (!function_exists('tg_ready') || !tg_ready()) return;
        $c = row('SELECT * FROM checkouts WHERE token = ?', [$token]);
        if (!$c || $c['status'] !== 'paid') return;
        $it = item((string)$c['item']);
        $u = row('SELECT sub_ends, site_ends FROM users WHERE id = ?', [$c['user_id']]) ?? [];
        $until = null;
        if (($it['months'] ?? 0) > 0) $until = $u['sub_ends'] ?? null;
        elseif (($it['site_months'] ?? 0) > 0) $until = $u['site_ends'] ?? null;
        $both = isset($it['of']) ? ($u['site_ends'] ?? null) : null;
        $lines = ['🧾 رسید خرید اینزو', ($it['title'] ?? (string)$c['item'])];
        if ($until) {
            require_once __DIR__ . '/sync.php';
            $lines[] = 'فعال تا: ' . fa_digits(jdate_short(substr((string)$until, 0, 10))) . ' (' . fa_digits((string)tg_days_left((string)$until)) . ' روز)';
            if ($both) $lines[] = 'سایت فروشگاه تا: ' . fa_digits(jdate_short(substr((string)$both, 0, 10)));
        }
        $lines[] = 'مبلغ: ' . money_fa((int)$c['amount']);
        $lines[] = 'کد پیگیری: ' . fa_digits((string)$c['ref_id']);
        $lines[] = 'ممنون که اینزو رو انتخاب کردی 🌱';
        tg_send_user((int)$c['user_id'], implode("\n", $lines));
    } catch (Throwable $e) {
        error_log('inzo purchase receipt: ' . $e->getMessage());
    }
}

function sale_alert(array $c): void
{
    try {
        if (flag('sale_alert', '1') !== '1' || !cfg('report_token')) return;
        require_once __DIR__ . '/jobs.php';
        $it = item((string)$c['item']);
        $phone = (string)val('SELECT phone FROM users WHERE id = ?', [$c['user_id']]);
        $masked = strlen($phone) === 11 ? substr($phone, 0, 4) . '***' . substr($phone, 7) : $phone;
        $c = row('SELECT * FROM checkouts WHERE token = ?', [$c['token']]) ?? $c;
        $text = "💰 فروش جدید Inzo\n" . ($it['title'] ?? $c['item']) . ' — ' . number_format((int)$c['amount']) . " تومان\n" . $masked
            . (!empty($c['coupon']) ? "\nکد: " . $c['coupon'] : '') . (($c['via'] ?? '') === 'web' ? "\nاز سایت" : '');
        send_report($text);
    } catch (Throwable $e) {
        error_log('inzo sale alert: ' . $e->getMessage());
    }
}
