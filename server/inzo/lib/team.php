<?php
declare(strict_types=1);

/*
 * A shop's team: the owner invites people by phone number (operator, accountant,
 * stock keeper, manager). Each member signs in with their own number on their own
 * phone and then works on the owner's shop: its synced data, its Instagram and
 * WhatsApp, its subscription and AI messages. The owner's passwords never move:
 * Telegram is opened on a member's phone with a QR the owner scans.
 *
 * Permissions are checked here for everything that goes through the server, the synced
 * data included (lib/shield.php): an app someone has changed gets no more than this one.
 */

const TEAM_ROLES = ['admin', 'operator', 'accountant', 'stock', 'content'];
const TEAM_PERMS = ['reply', 'allChats', 'orders', 'receipts', 'reports', 'customerPhone', 'stock', 'settings', 'publish', 'automation', 'delete'];

/** What each role starts with (the owner can change it per member). */
function team_role_perms(string $role): array
{
    return match ($role) {
        // deleting messages, chats and receipts is off for everyone until the owner turns it on
        'admin' => array_values(array_diff(TEAM_PERMS, ['delete'])),
        'content' => ['publish'],
        'operator' => ['reply', 'orders'],
        'accountant' => ['allChats', 'orders', 'receipts', 'reports', 'customerPhone'],
        'stock' => ['stock'],
        default => [],
    };
}

function team_max(): int
{
    return max(1, min(50, (int)flag('team_max', '5')));
}

/** This user's live membership in someone's shop, if any. */
function team_membership(int $uid): ?array
{
    try {
        return row("SELECT * FROM team_members WHERE user_id = ? AND status = 'active' ORDER BY id DESC LIMIT 1", [$uid]);
    } catch (Throwable $e) {
        return null; // before the table exists
    }
}

function team_perms(array $m): array
{
    $own = array_filter(explode(',', (string)$m['perms']));
    if (($m['role'] ?? '') === 'admin') $own = array_merge(team_role_perms('admin'), in_array('delete', $own, true) ? ['delete'] : []);
    return array_values(array_intersect(TEAM_PERMS, $own));
}

/** The shop a member works on (its owner's row), with the membership under '_member'. */
function team_shop_of(array $u): array
{
    $m = team_membership((int)$u['id']);
    if (!$m) return $u;
    $o = user_by_id((int)$m['owner_id']);
    if (!$o || !empty($o['deleted_at'])) {
        q("UPDATE team_members SET status = 'left' WHERE id = ?", [$m['id']]);
        return $u;
    }
    if (!empty($o['suspended'])) fail(403, 'suspended', 'حساب این فروشگاه معلق شده');
    // the shop went personal: its team is paused (each member is on their own account meanwhile)
    if (($o['mode'] ?? 'business') === 'personal') return $u;
    if (!$m['last_seen'] || strtotime((string)$m['last_seen']) < time() - 120) q('UPDATE team_members SET last_seen = ? WHERE id = ?', [now(), $m['id']]);
    $o['_member'] = $m;
    $o['_me'] = $u;
    return $o;
}

/** Stops a member who doesn't have this permission ('owner' = the owner only). */
function team_need(array $shop, string $perm): void
{
    $m = $shop['_member'] ?? null;
    if (!$m) return;
    if ($perm !== 'owner' && in_array($perm, team_perms($m), true)) return;
    fail(403, 'no_permission', $perm === 'owner' ? 'این کار فقط از دست صاحب فروشگاه برمیاد' : 'دسترسی این کار رو نداری؛ از صاحب فروشگاه بخواه');
}

function team_member_json(array $m, bool $withPhone, bool $withDevices = false): array
{
    $devs = $m['user_id'] && $m['status'] === 'active'
        ? q('SELECT platform, device_model, last_seen FROM sessions WHERE user_id = ? ORDER BY last_seen DESC LIMIT 5', [$m['user_id']])->fetchAll() : [];
    return [
        'id' => 'm' . $m['id'],
        'name' => $m['name'],
        'phone' => $withPhone ? $m['phone'] : null,
        'role' => $m['role'],
        'perms' => team_perms($m),
        'maxDevices' => (int)$m['max_devices'],
        'status' => $m['status'],
        'joinedAt' => $m['joined_at'] ? date('c', strtotime((string)$m['joined_at'])) : null,
        'lastSeen' => $m['last_seen'] ? date('c', strtotime((string)$m['last_seen'])) : null,
        'devices' => $m['user_id'] && $m['status'] === 'active' ? (int)val('SELECT COUNT(*) FROM sessions WHERE user_id = ?', [$m['user_id']]) : 0,
        'leaveReq' => !empty($m['leave_req']),
        // only the owner: which phones (to find them in Telegram's own device list)
        'phones' => $withDevices ? array_map(fn($d) => ['name' => device_name($d['platform'], $d['device_model']), 'model' => (string)$d['device_model'], 'platform' => (string)$d['platform'],
            'lastSeen' => date('c', strtotime((string)$d['last_seen']))], $devs) : [],
    ];
}

/** The team as the app shows it (the owner sees phones; members see names and roles). */
function team_json(array $shop): array
{
    $m = $shop['_member'] ?? null;
    $owner = (int)$shop['id'];
    $list = q("SELECT * FROM team_members WHERE owner_id = ? AND status IN ('invited', 'active') ORDER BY id", [$owner])->fetchAll();
    return [
        'me' => $m ? 'm' . $m['id'] : 'o' . $owner,
        'role' => $m ? $m['role'] : 'owner',
        'perms' => $m ? team_perms($m) : TEAM_PERMS,
        'owner' => ['id' => 'o' . $owner, 'phone' => $m ? null : $shop['phone']],
        'max' => team_max(),
        'leaveReq' => $m && !empty($m['leave_req']),
        'members' => array_map(fn($x) => team_member_json($x, !$m || in_array('customerPhone', team_perms($m), true), !$m), $list),
    ];
}

/** Invitations waiting for this phone number. */
function team_invites(array $u): array
{
    try {
        $rows = q("SELECT t.*, o.phone owner_phone FROM team_members t JOIN users o ON o.id = t.owner_id
                   WHERE t.phone = ? AND t.status = 'invited' AND t.owner_id <> ? AND o.deleted_at IS NULL ORDER BY t.id DESC LIMIT 5", [$u['phone'], $u['id']])->fetchAll();
    } catch (Throwable $e) {
        return [];
    }
    return array_map(fn($r) => ['id' => 'm' . $r['id'], 'role' => $r['role'], 'name' => $r['name'],
        // the shop's number, half hidden
        'shop' => substr((string)$r['owner_phone'], 0, 4) . '•••' . substr((string)$r['owner_phone'], -4)], $rows);
}

/** One line in the shop's team log (kept 6 months; the owner reads it). Never message text. */
function team_log(int $owner, int $by, string $who, string $action, string $detail = ''): void
{
    try {
        q('INSERT INTO team_audit (owner_id, by_user, who, action, detail, at) VALUES (?, ?, ?, ?, ?, ?)',
            [$owner, $by, mb_substr($who, 0, 60), substr($action, 0, 24), mb_substr($detail, 0, 200), now()]);
    } catch (Throwable $e) {
    }
}

/** What the app may report: looking at or taking out customers' details. */
const TEAM_AUDIT_ACTIONS = ['phone', 'export', 'receipt', 'order', 'customer', 'print', 'perm', 'msg_delete', 'chat_delete', 'foreign_card'];

/** The permissions the owner's app sent (one from before 0.83 has no «publish» and «automation»: both came with «settings»). */
function team_perms_in(array $p): array
{
    $p = array_values(array_intersect(TEAM_PERMS, array_filter($p, 'is_string')));
    if (in_array('settings', $p, true) && !version_ok(device_headers()['version'], '0.83')) $p = array_values(array_intersect(TEAM_PERMS, array_merge($p, ['publish', 'automation'])));
    return $p;
}

function team_id_of(string $id): int
{
    return preg_match('/^m(\d+)$/', $id, $m) ? (int)$m[1] : 0;
}

function team_routes(string $method, string $path): void
{
    if (!str_starts_with($path, '/team')) return;
    $me = need_user();
    $shop = team_shop_of($me);
    $b = $method === 'POST' ? body() : [];

    if ($method === 'GET' && $path === '/team') out(200, team_json($shop));

    // one device of the shop wins each hand-off step; the others leave it alone
    if ($method === 'POST' && $path === '/team/claim') {
        $k = mb_substr(trim((string)($b['k'] ?? '')), 0, 160);
        if ($k === '') fail(422, 'bad_input', 'bad key');
        if (random_int(1, 50) === 1) q('DELETE FROM handoff_claims WHERE at < ?', [date('Y-m-d H:i:s', time() - 7 * 86400)]);
        $won = q('INSERT IGNORE INTO handoff_claims (owner_id, k, by_user, at) VALUES (?, ?, ?, ?)', [$shop['id'], $k, $me['id'], now()])->rowCount() > 0;
        out(200, ['won' => $won]);
    }

    // ── a member: accept / decline an invitation, leave ──
    if ($method === 'POST' && ($path === '/team/accept' || $path === '/team/decline')) {
        $id = team_id_of((string)($b['id'] ?? ''));
        $t = row("SELECT * FROM team_members WHERE id = ? AND phone = ? AND status = 'invited'", [$id, $me['phone']]);
        if (!$t) fail(404, 'not_found', 'این دعوت دیگه معتبر نیست');
        if ($path === '/team/decline') {
            q("UPDATE team_members SET status = 'declined' WHERE id = ?", [$id]);
            out(200, ['ok' => true]);
        }
        if (team_membership((int)$me['id'])) fail(409, 'in_team', 'اول از تیم فعلی‌ات خارج شو');
        if ((int)val("SELECT COUNT(*) FROM team_members WHERE owner_id = ? AND status = 'active'", [$t['owner_id']]) >= team_max()) fail(409, 'team_full', 'تیم این فروشگاه پره');
        q("UPDATE team_members SET status = 'active', user_id = ?, joined_at = ?, last_seen = ? WHERE id = ?", [$me['id'], now(), now(), $id]);
        team_log((int)$t['owner_id'], (int)$me['id'], (string)$t['name'], 'joined');
        owner_alert((int)$t['owner_id'], 'join' . $id, '👤 عضو جدید تیم', $t['name'] . ' دعوتت رو قبول کرد و وارد تیم شد.', 60);
        // a member has only as many devices as the owner allowed: this one stays, the rest sign out
        $keep = hash('sha256', (string)bearer());
        $n = (int)val('SELECT COUNT(*) FROM sessions WHERE user_id = ?', [$me['id']]);
        if ($n > (int)$t['max_devices']) q('DELETE FROM sessions WHERE user_id = ? AND token_hash <> ?', [$me['id'], $keep]);
        out(200, ['ok' => true, 'team' => team_json(team_shop_of($me))]);
    }
    // what a member did with customers' details (the app reports it; the owner sees it)
    if ($method === 'POST' && $path === '/team/audit') {
        $m = $shop['_member'] ?? null;
        $a = (string)($b['action'] ?? '');
        if ($m && in_array($a, TEAM_AUDIT_ACTIONS, true)) {
            if ($a === 'msg_delete') shield_deleted((int)$shop['id'], $m, 1);
            else team_log((int)$shop['id'], (int)$me['id'], (string)$m['name'], $a, (string)($b['detail'] ?? ''));
            if ($a === 'foreign_card') owner_alert((int)$shop['id'], 'card' . $m['id'], '⛔️ شماره کارت غریبه', $m['name'] . ' خواست شماره کارتی رو بفرسته که مال فروشگاه نیست. اینزو جلوش رو گرفت.', 300);
        }
        out(200, ['ok' => true]);
    }
    if ($method === 'GET' && $path === '/team/audit') {
        team_need($shop, 'owner');
        $rows = q('SELECT who, action, detail, at FROM team_audit WHERE owner_id = ? ORDER BY id DESC LIMIT 300', [$shop['id']])->fetchAll();
        out(200, ['list' => array_map(fn($r) => ['who' => $r['who'], 'action' => $r['action'], 'detail' => $r['detail'], 'at' => date('c', strtotime((string)$r['at']))], $rows)]);
    }

    // photos, voices and numbers in pieces (lib/holds.php)
    require_once __DIR__ . '/holds.php';
    holds_routes($method, $path, $me, $shop, $b);

    // a member can't walk off on their own: they ask, and the shop's owner lets them go
    if ($method === 'POST' && ($path === '/team/leave' || $path === '/team/leave-request')) {
        $m = team_membership((int)$me['id']);
        if (!$m) out(200, ['ok' => true]);
        $cancel = !empty($b['cancel']);
        q('UPDATE team_members SET leave_req = ? WHERE id = ?', [$cancel ? null : now(), $m['id']]);
        team_log((int)$m['owner_id'], (int)$me['id'], (string)$m['name'], $cancel ? 'leave_cancel' : 'leave_req');
        out(200, ['ok' => true, 'requested' => !$cancel]);
    }

    // ── the owner manages the team ──
    team_need($shop, 'owner');
    $owner = (int)$shop['id'];

    if ($method === 'POST' && $path === '/team/invite') {
        $phone = normalize_phone((string)($b['phone'] ?? ''));
        $name = mb_substr(trim((string)($b['name'] ?? '')), 0, 40);
        $role = in_array($b['role'] ?? '', TEAM_ROLES, true) ? (string)$b['role'] : 'operator';
        if (!$phone || $name === '') fail(422, 'bad_input', 'اسم و شماره‌ی موبایل درست لازمه');
        if ($phone === $shop['phone']) fail(422, 'self', 'این شماره‌ی خودته');
        if ((int)val("SELECT COUNT(*) FROM team_members WHERE owner_id = ? AND status IN ('invited', 'active')", [$owner]) >= team_max()) {
            fail(409, 'team_full', 'تیم پره (حداکثر ' . fa_digits(team_max()) . ' نفر)');
        }
        if (row("SELECT id FROM team_members WHERE owner_id = ? AND phone = ? AND status IN ('invited', 'active')", [$owner, $phone])) fail(409, 'exists', 'این شماره قبلاً دعوت شده');
        $perms = is_array($b['perms'] ?? null) ? team_perms_in($b['perms']) : team_role_perms($role);
        q('INSERT INTO team_members (owner_id, phone, name, role, perms, max_devices, status, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
            [$owner, $phone, $name, $role, implode(',', $perms), max(1, min(3, (int)($b['maxDevices'] ?? 1))), 'invited', now()]);
        team_log($owner, (int)$me['id'], $name, 'invited', $role);
        out(200, ['ok' => true, 'team' => team_json($shop)]);
    }

    $id = team_id_of((string)($b['id'] ?? ''));
    $t = $id ? row("SELECT * FROM team_members WHERE id = ? AND owner_id = ? AND status IN ('invited', 'active')", [$id, $owner]) : null;
    if (!$t) fail(404, 'not_found', 'این عضو پیدا نشد');

    if ($method === 'POST' && $path === '/team/update') {
        $role = in_array($b['role'] ?? '', TEAM_ROLES, true) ? (string)$b['role'] : $t['role'];
        $perms = is_array($b['perms'] ?? null) ? team_perms_in($b['perms']) : ($role !== $t['role'] ? team_role_perms($role) : team_perms($t));
        $name = mb_substr(trim((string)($b['name'] ?? $t['name'])), 0, 40) ?: $t['name'];
        $max = isset($b['maxDevices']) ? max(1, min(3, (int)$b['maxDevices'])) : (int)$t['max_devices'];
        q('UPDATE team_members SET name = ?, role = ?, perms = ?, max_devices = ? WHERE id = ?', [$name, $role, implode(',', $perms), $max, $id]);
        if ($role !== $t['role'] || implode(',', $perms) !== implode(',', team_perms($t))) {
            team_log($owner, (int)$me['id'], $name, 'access', $role . ':' . implode(',', $perms));
            // what they may see has changed: their phone gets those items again
            if ($t['status'] === 'active') shield_refresh($owner);
        }
        // fewer devices than they're on now: the newest go
        if ($t['user_id'] && $t['status'] === 'active') {
            $s = q('SELECT token_hash FROM sessions WHERE user_id = ? ORDER BY created_at ASC', [$t['user_id']])->fetchAll();
            foreach (array_slice($s, $max) as $x) q('DELETE FROM sessions WHERE token_hash = ?', [$x['token_hash']]);
        }
        out(200, ['ok' => true, 'team' => team_json($shop)]);
    }
    if ($method === 'POST' && $path === '/team/revoke') {
        q("UPDATE team_members SET status = 'revoked', leave_req = NULL WHERE id = ?", [$id]);
        team_log($owner, (int)$me['id'], (string)$t['name'], 'revoked');
        out(200, ['ok' => true, 'team' => team_json($shop)]);
    }
    fail(404, 'not_found', 'پیدا نشد');
}
