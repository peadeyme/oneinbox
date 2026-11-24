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

/** User for "Authorization: Bearer <token>", or null. */
function session_user(?string $token): ?array
{
    if (!$token) return null;
    $s = row('SELECT * FROM sessions WHERE token_hash = ?', [hash('sha256', $token)]);
    if (!$s) return null;
    $u = user_by_id((int)$s['user_id']);
    if (!$u || $u['deleted_at'] !== null) return null;
    // touch at most once a minute
    if (strtotime((string)$s['last_seen']) < time() - 60) {
        q('UPDATE sessions SET last_seen = ? WHERE token_hash = ?', [now(), $s['token_hash']]);
        q('UPDATE users SET last_seen = ? WHERE id = ?', [now(), $u['id']]);
    }
    return $u;
}

/** Starts a new AI month when 30 days have passed. */
function roll_ai_month(array $u): array
{
    if (strtotime((string)$u['ai_month_start']) <= strtotime('-30 days')) {
        q('UPDATE users SET ai_used = 0, ai_month_start = ? WHERE id = ?', [now(), $u['id']]);
        $u['ai_used'] = 0;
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
    $limit = plan_ai_month((string)$u['plan_id']);
    $left = max(0, $limit - (int)$u['ai_used']) + (int)$u['ai_extra'];
    return [
        'planId' => $u['plan_id'],
        'startedAt' => date('c', strtotime((string)$u['sub_started'])),
        'endsAt' => date('c', strtotime((string)$u['sub_ends'])),
        'active' => $active,
        'daysLeft' => $active ? (int)ceil((strtotime((string)$u['sub_ends']) - time()) / 86400) : 0,
        'aiUsed' => (int)$u['ai_used'],
        'aiMonthStart' => date('c', strtotime((string)$u['ai_month_start'])),
        'aiExtra' => (int)$u['ai_extra'],
        'aiPerMonth' => $limit,
        'aiLeft' => $active ? $left : 0,
    ];
}

function user_json(array $u): array
{
    return [
        'phone' => $u['phone'],
        'since' => date('c', strtotime((string)$u['created_at'])),
        'mode' => $u['mode'] ?? 'business',
        'subscription' => sub_json($u),
    ];
}

/**
 * Adds a purchase to the account (called once per paid checkout).
 * Package: starts now, or after the current paid package if one is still running.
 * AI pack: extra messages, valid while the subscription is active.
 */
function apply_purchase(int $userId, string $itemId): void
{
    $u = user_by_id($userId);
    $it = item($itemId);
    if (!$u || !$it) return;
    if ($it['months'] > 0) {
        $paidRunning = $u['plan_id'] !== 'trial' && sub_active($u);
        $from = $paidRunning ? strtotime((string)$u['sub_ends']) : time();
        $ends = date('Y-m-d H:i:s', strtotime('+' . $it['months'] . ' months', $from));
        $keepExtra = sub_active($u) ? (int)$u['ai_extra'] : 0;
        q('UPDATE users SET plan_id = ?, sub_started = ?, sub_ends = ?, ai_used = 0, ai_month_start = ?, ai_extra = ? WHERE id = ?',
            [$itemId, now(), $ends, now(), $keepExtra, $userId]);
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
        if (!$u || !sub_active($u)) {
            $pdo->rollBack();
            return -1;
        }
        $u = roll_ai_month($u);
        $limit = plan_ai_month((string)$u['plan_id']);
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
        q('UPDATE checkouts SET status = ?, ref_id = ?, paid_at = ? WHERE token = ?', ['paid', $refId, now(), $token]);
        if (!empty($c['coupon'])) q('UPDATE coupons SET uses = uses + 1 WHERE code = ?', [$c['coupon']]);
        apply_purchase((int)$c['user_id'], (string)$c['item']);
        $pdo->commit();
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
