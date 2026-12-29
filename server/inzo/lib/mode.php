<?php
declare(strict_types=1);

/**
 * Personal ⇄ business (0.50).
 *
 * Business → personal: the shop's tools are hidden at once (site offline, team paused,
 * Inzo to Inzo off) and the paid days left are frozen. Seven days later everything of the
 * business is erased for good (cron). Back to business within the seven days: all of it
 * returns, and so do the frozen days.
 * Personal → business: the app asks for the shop's details first, then calls this.
 * Messages from every app (Instagram and WhatsApp too) work in both modes.
 */

const BIZ_KEEP_DAYS = 7;
/** What the shop's devices sync that belongs to the business (erased after seven days). */
const BIZ_SYNC_KINDS = ['site', 'product', 'order', 'customer', 'stock', 'prints', 'wait', 'note', 'book'];

function mode_is_personal(array $u): bool
{
    return ($u['mode'] ?? 'business') === 'personal';
}

/** Switches the account's mode; answers the fresh account row. */
function mode_switch(array $u, string $mode): array
{
    $uid = (int)$u['id'];
    $was = (string)($u['mode'] ?? 'business');
    if ($was === $mode) return $u;
    if ($mode === 'personal') {
        // the paid (or trial) days left wait for the shop to come back
        $left = strtotime((string)$u['sub_ends']) - time();
        if ($left > 0) {
            q('UPDATE users SET frozen_secs = ?, frozen_plan = ?, sub_ends = ? WHERE id = ?', [$left, $u['plan_id'], now(), $uid]);
        }
        q('UPDATE users SET mode = ?, biz_off_at = ? WHERE id = ?', ['personal', now(), $uid]);
    } else {
        $frozen = (int)($u['frozen_secs'] ?? 0);
        if ($frozen > 0) {
            q('UPDATE users SET sub_ends = ?, plan_id = COALESCE(frozen_plan, plan_id), frozen_secs = NULL, frozen_plan = NULL WHERE id = ?',
                [date('Y-m-d H:i:s', time() + $frozen), $uid]);
        }
        q('UPDATE users SET mode = ?, biz_off_at = NULL WHERE id = ?', ['business', $uid]);
    }
    // v75: its smart DMs and starter questions run at Instagram's side: paused / back now, or by the cron
    q('UPDATE users SET biz_sync = 1 WHERE id = ?', [$uid]);
    try {
        if (function_exists('social_mode_sync')) social_mode_sync(user_by_id($uid));
    } catch (Throwable $e) {
        error_log('inzo mode sync ' . $uid . ': ' . $e->getMessage());
    }
    return user_by_id($uid);
}

/** What the app shows about a pending erase: when the business data goes (null = nothing pending). */
function mode_json(array $u): array
{
    $off = !empty($u['biz_off_at']) ? strtotime((string)$u['biz_off_at']) : 0;
    return [
        'bizOffAt' => $off ? date('c', $off) : null,
        'bizEraseAt' => $off ? date('c', $off + BIZ_KEEP_DAYS * 86400) : null,
        'frozenDays' => (int)ceil(((int)($u['frozen_secs'] ?? 0)) / 86400),
        // the business was erased (devices drop what they still have of it)
        'bizErasedAt' => !empty($u['biz_erased_at']) ? date('c', strtotime((string)$u['biz_erased_at'])) : null,
    ];
}

/** Erases the business of accounts that stayed personal for seven days. */
function mode_cron(): array
{
    $n = 0;
    $rows = q("SELECT * FROM users WHERE mode = 'personal' AND biz_off_at IS NOT NULL AND biz_off_at < ? AND deleted_at IS NULL LIMIT 200",
        [date('Y-m-d H:i:s', time() - BIZ_KEEP_DAYS * 86400)])->fetchAll();
    foreach ($rows as $u) {
        $uid = (int)$u['id'];
        // the law's hold wins: nothing is erased while it lasts
        if (!empty($u['legal_hold'])) continue;
        try {
            // synced business items: marked gone with a new revision, so every device drops them too
            $rev = sync_rev($uid) + 1;
            $in = implode(',', array_fill(0, count(BIZ_SYNC_KINDS), '?'));
            $c = q("UPDATE sync_items SET deleted = 1, data = NULL, rev = ?, updated_at = ? WHERE user_id = ? AND deleted = 0 AND kind IN ($in)",
                array_merge([$rev, now(), $uid], BIZ_SYNC_KINDS))->rowCount();
            if ($c > 0) q('UPDATE sync_state SET rev = ?, updated_at = ? WHERE user_id = ?', [$rev, now(), $uid]);
            // the shop's site and its files
            q('DELETE FROM shops WHERE owner_id = ?', [$uid]);
            q('DELETE FROM shop_gates WHERE owner_id = ?', [$uid]);
            try {
                q('DELETE FROM shop_orders WHERE owner_id = ?', [$uid]);
            } catch (Throwable $e) {
            }
            if (function_exists('shop_dir')) {
                $d = shop_dir($uid, false);
                foreach (glob($d . '/*') ?: [] as $f) @unlink($f);
                @rmdir($d);
            }
            // the team leaves, Inzo to Inzo goes
            q("UPDATE team_members SET status = 'left' WHERE owner_id = ? AND status IN ('invited', 'active')", [$uid]);
            q('DELETE FROM net_profiles WHERE user_id = ?', [$uid]);
            q("UPDATE net_links SET status = 'blocked', blocked_by = ? WHERE (a_id = ? OR b_id = ?) AND status <> 'blocked'", [$uid, $uid, $uid]);
            q('DELETE FROM net_adopt WHERE adopter_id = ?', [$uid]);
            // (the frozen paid days stay: they come back whenever the account turns business again)
            q('UPDATE users SET biz_off_at = NULL, biz_erased_at = ? WHERE id = ?', [now(), $uid]);
            $n++;
        } catch (Throwable $e) {
            error_log('mode_cron ' . $uid . ': ' . $e->getMessage());
        }
    }
    return ['erased' => $n];
}
