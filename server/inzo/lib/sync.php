<?php
declare(strict_types=1);

/*
 * Sync between a shop's devices (phone, Windows, and later the team).
 *
 * The app encrypts every item on the device before it comes here; the server keeps
 * only sealed blobs it can't read, with a revision number per account.
 *
 * Two modes (panel → Settings, «sync_e2e»):
 *   escrow (default) — the account's key is also kept here, sealed with the server key,
 *                      so a new device signing in gets it by itself.
 *   e2e              — the key never comes here: a new device is approved from an old one
 *                      (8-digit code) or with the recovery key. Turning it on deletes kept keys.
 *
 * Chat text is never synced: it comes from Telegram / Instagram / … on each device.
 */

const SYNC_KINDS = ['settings', 'site', 'product', 'order', 'customer', 'wait', 'reply', 'folders', 'stock', 'prints', 'meta', 'conv', 'note'];

/** Sealed product photos: at most this many MB per account (panel flag «sync_blob_mb»). */
function sync_blob_cap(): int
{
    return max(50, (int)flag('sync_blob_mb', '500')) * 1048576;
}

/** This account's sealed photos (Inzo's private storage; the server can't open them). */
function sync_blob_dir(int $uid, bool $make = true): string
{
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/sync/' . $uid;
    if ($make && !is_dir($d)) @mkdir($d, 0700, true);
    return $d;
}

function sync_blob_used(int $uid): int
{
    $n = 0;
    foreach (glob(sync_blob_dir($uid, false) . '/*') ?: [] as $f) $n += (int)@filesize($f);
    return $n;
}

/** Everything synced for an account: items, key, photos. */
function sync_wipe(int $uid): void
{
    q('DELETE FROM sync_items WHERE user_id = ?', [$uid]);
    q('DELETE FROM sync_state WHERE user_id = ?', [$uid]);
    q('DELETE FROM sync_pair WHERE user_id = ?', [$uid]);
    $d = sync_blob_dir($uid, false);
    foreach (glob($d . '/*') ?: [] as $f) @unlink($f);
    @rmdir($d);
}

function sync_e2e(): bool
{
    return flag('sync_e2e', '0') === '1';
}

function sync_rev(int $uid): int
{
    return (int)(val('SELECT rev FROM sync_state WHERE user_id = ?', [$uid]) ?? 0);
}

function sync_routes(string $method, string $path): void
{
    if (!str_starts_with($path, '/sync')) return;

    // a team member syncs the shop of its owner
    $u = need_shop();
    $uid = (int)$u['id'];

    // privacy centre: whether this account syncs at all
    if ($method === 'GET' && $path === '/sync/status') {
        out(200, ['off' => !empty($u['sync_off']), 'e2e' => sync_e2e(), 'photos' => sync_blob_used($uid), 'photosCap' => sync_blob_cap(),
            'items' => (int)val('SELECT COUNT(*) FROM sync_items WHERE user_id = ? AND deleted = 0', [$uid])]);
    }
    // delete every synced copy on the server and stop syncing (devices keep what they have)
    if ($method === 'POST' && $path === '/sync/wipe') {
        team_need($u, 'owner');
        sync_wipe($uid);
        q('UPDATE users SET sync_off = 1 WHERE id = ?', [$uid]);
        out(200, ['ok' => true]);
    }
    if ($method === 'POST' && $path === '/sync/on') {
        team_need($u, 'owner');
        q('UPDATE users SET sync_off = 0 WHERE id = ?', [$uid]);
        out(200, ['ok' => true]);
    }
    if (!empty($u['sync_off'])) fail(403, 'sync_off', 'همگام‌سازی این حساب خاموشه');

    // ── product photos, sealed on the device ──
    // which of these the server doesn't have yet
    if ($method === 'POST' && $path === '/sync/blobs/missing') {
        $ids = array_slice(array_filter(array_map(fn($x) => strtolower((string)$x), (array)(body()['ids'] ?? [])), fn($x) => preg_match('/^[0-9a-f]{64}$/', $x)), 0, 300);
        $d = sync_blob_dir($uid, false);
        out(200, ['missing' => array_values(array_filter($ids, fn($x) => !is_file("$d/$x")))]);
    }
    if ($method === 'PUT' && $path === '/sync/blob') {
        $id = strtolower((string)($_GET['id'] ?? ''));
        if (!preg_match('/^[0-9a-f]{64}$/', $id)) fail(400, 'bad_request', 'درخواست ناقصه');
        $d = (string)(body()['d'] ?? '');
        if ($d === '' || strlen($d) > 9000000 || !preg_match('#^[A-Za-z0-9+/=]+$#', $d)) fail(413, 'too_large', 'عکس خیلی بزرگه');
        $f = sync_blob_dir($uid) . "/$id";
        if (!is_file($f)) {
            if (sync_blob_used($uid) + strlen($d) > sync_blob_cap()) fail(507, 'full', 'جای عکس‌های همگام‌سازی پر شده');
            file_put_contents($f, $d, LOCK_EX);
        }
        out(200, ['ok' => true]);
    }
    if ($method === 'GET' && $path === '/sync/blob') {
        $id = strtolower((string)($_GET['id'] ?? ''));
        $f = sync_blob_dir($uid, false) . "/$id";
        if (!preg_match('/^[0-9a-f]{64}$/', $id) || !is_file($f)) fail(404, 'not_found', 'پیدا نشد');
        out(200, ['d' => (string)file_get_contents($f)]);
    }

    // changes since a revision
    if ($method === 'GET' && $path === '/sync') {
        $since = max(0, (int)($_GET['since'] ?? 0));
        $items = [];
        $last = $since;
        foreach (q('SELECT kind, item_id, rev, deleted, data FROM sync_items WHERE user_id = ? AND rev > ? ORDER BY rev LIMIT 400', [$uid, $since]) as $r) {
            $items[] = ['k' => $r['kind'], 'id' => $r['item_id'], 'rev' => (int)$r['rev'], 'del' => (bool)$r['deleted'], 'd' => $r['deleted'] ? null : $r['data']];
            $last = (int)$r['rev'];
        }
        $st = row('SELECT * FROM sync_state WHERE user_id = ?', [$uid]);
        out(200, [
            'rev' => $last,
            'head' => (int)($st['rev'] ?? 0),
            'more' => count($items) === 400,
            'e2e' => sync_e2e(),
            'check' => $st['key_check'] ?? null,
            'items' => $items,
        ]);
    }

    // sealed items from this device; each gets the next revision
    if ($method === 'POST' && $path === '/sync') {
        $b = body();
        $list = is_array($b['items'] ?? null) ? array_slice($b['items'], 0, 300) : [];
        $dev = substr(preg_replace('/[^0-9a-f]/', '', (string)($_SERVER['HTTP_X_INZO_DEVICE'] ?? '')), 0, 16);
        $check = isset($b['check']) ? substr(preg_replace('/[^0-9a-f]/', '', (string)$b['check']), 0, 64) : null;
        $pdo = db();
        $pdo->beginTransaction();
        try {
            $st = row('SELECT * FROM sync_state WHERE user_id = ? FOR UPDATE', [$uid]);
            if (!$st) {
                q('INSERT INTO sync_state (user_id, rev, updated_at) VALUES (?, 0, ?)', [$uid, now()]);
                $st = ['rev' => 0, 'key_check' => null];
            }
            // a device with another key would make data nobody else can open
            if ($check && $st['key_check'] && $check !== $st['key_check']) {
                $pdo->rollBack();
                fail(409, 'wrong_key', 'کلید همگام‌سازی این دستگاه با بقیه فرق داره');
            }
            if ($check && !$st['key_check']) q('UPDATE sync_state SET key_check = ? WHERE user_id = ?', [$check, $uid]);
            $rev = (int)$st['rev'];
            $revs = [];
            $ok = [];
            $total = 0;
            foreach ($list as $it) {
                $k = (string)($it['k'] ?? '');
                $id = substr((string)($it['id'] ?? ''), 0, 80);
                if (!in_array($k, SYNC_KINDS, true) || $id === '') continue;
                $del = !empty($it['del']);
                $data = $del ? null : (string)($it['d'] ?? '');
                if (!$del && ($data === '' || strlen($data) > 400000)) continue;
                $total += strlen((string)$data);
                if ($total > 4000000) break;
                $rev++;
                $ok[] = "$k|$id";
                q('INSERT INTO sync_items (user_id, kind, item_id, rev, deleted, data, device, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                   ON DUPLICATE KEY UPDATE rev = VALUES(rev), deleted = VALUES(deleted), data = VALUES(data), device = VALUES(device), updated_at = VALUES(updated_at)',
                    [$uid, $k, $id, $rev, $del ? 1 : 0, $data, $dev ?: null, now()]);
                $revs[] = $rev;
            }
            q('UPDATE sync_state SET rev = ?, updated_at = ? WHERE user_id = ?', [$rev, now(), $uid]);
            $pdo->commit();
        } catch (Throwable $e) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $e;
        }
        // which items were kept (the device sends the rest again next time)
        out(200, ['rev' => $rev, 'revs' => $revs, 'ok' => $ok]);
    }

    // the account's key (escrow mode) — and whether one exists at all
    if ($method === 'GET' && $path === '/sync/key') {
        $st = row('SELECT key_escrow, key_check FROM sync_state WHERE user_id = ?', [$uid]);
        $key = (!sync_e2e() && !empty($st['key_escrow'])) ? decrypt_secret($st['key_escrow']) : null;
        out(200, ['e2e' => sync_e2e(), 'check' => $st['key_check'] ?? null, 'key' => $key]);
    }
    if ($method === 'PUT' && $path === '/sync/key') {
        $b = body();
        $key = (string)($b['key'] ?? '');
        $check = substr(preg_replace('/[^0-9a-f]/', '', (string)($b['check'] ?? '')), 0, 64);
        if (strlen($check) !== 64) fail(400, 'bad_request', 'درخواست ناقصه');
        $st = row('SELECT key_check FROM sync_state WHERE user_id = ?', [$uid]);
        if ($st && $st['key_check'] && $st['key_check'] !== $check) fail(409, 'wrong_key', 'کلید همگام‌سازی این دستگاه با بقیه فرق داره');
        $esc = (!sync_e2e() && preg_match('#^[A-Za-z0-9+/=]{40,64}$#', $key)) ? encrypt_secret($key) : null;
        if ($st) q('UPDATE sync_state SET key_check = ?, key_escrow = ? WHERE user_id = ?', [$check, $esc, $uid]);
        else q('INSERT INTO sync_state (user_id, rev, key_check, key_escrow, updated_at) VALUES (?, 0, ?, ?, ?)', [$uid, $check, $esc, now()]);
        out(200, ['ok' => true, 'kept' => $esc !== null]);
    }

    // ── approving a new device without the server seeing the key (e2e) ──
    // new device: «here's my public key» → 8-digit code shown on its screen
    if ($method === 'POST' && $path === '/sync/pair') {
        $b = body();
        $pub = (string)($b['pub'] ?? '');
        if (!preg_match('#^[A-Za-z0-9+/=]{40,48}$#', $pub)) fail(400, 'bad_request', 'درخواست ناقصه');
        q('DELETE FROM sync_pair WHERE expires_at < ?', [now()]);
        $code = str_pad((string)random_int(0, 99999999), 8, '0', STR_PAD_LEFT);
        $dev = device_headers();
        q('INSERT INTO sync_pair (code_hash, user_id, pub, name, sealed, expires_at) VALUES (?, ?, ?, ?, NULL, ?)',
            [hash('sha256', $uid . ':' . $code), $uid, $pub, device_name($dev['platform'], $dev['model']) ?? 'دستگاه جدید', date('Y-m-d H:i:s', time() + 600)]);
        out(200, ['code' => $code, 'expires' => 600]);
    }
    // old device: «what asked with this code?»
    if ($method === 'GET' && $path === '/sync/pair') {
        $code = preg_replace('/\D/', '', (string)($_GET['code'] ?? ''));
        $p = row('SELECT * FROM sync_pair WHERE code_hash = ? AND expires_at > ?', [hash('sha256', $uid . ':' . $code), now()]);
        if (!$p) fail(404, 'not_found', 'این کد پیدا نشد یا زمانش گذشته');
        out(200, ['pub' => $p['pub'], 'name' => $p['name']]);
    }
    // old device: the key, sealed for the new device's public key
    if ($method === 'POST' && $path === '/sync/pair/seal') {
        $b = body();
        $code = preg_replace('/\D/', '', (string)($b['code'] ?? ''));
        $sealed = (string)($b['sealed'] ?? '');
        if (!preg_match('#^[A-Za-z0-9+/=]{60,400}$#', $sealed)) fail(400, 'bad_request', 'درخواست ناقصه');
        $h = hash('sha256', $uid . ':' . $code);
        if (!row('SELECT 1 FROM sync_pair WHERE code_hash = ? AND expires_at > ?', [$h, now()])) fail(404, 'not_found', 'این کد پیدا نشد یا زمانش گذشته');
        q('UPDATE sync_pair SET sealed = ? WHERE code_hash = ?', [$sealed, $h]);
        out(200, ['ok' => true]);
    }
    // new device: waiting for its sealed key
    if ($method === 'GET' && $path === '/sync/pair/wait') {
        $code = preg_replace('/\D/', '', (string)($_GET['code'] ?? ''));
        $h = hash('sha256', $uid . ':' . $code);
        $p = row('SELECT sealed FROM sync_pair WHERE code_hash = ? AND expires_at > ?', [$h, now()]);
        if (!$p) fail(404, 'not_found', 'زمانش گذشت؛ دوباره امتحان کن');
        if ($p['sealed']) q('DELETE FROM sync_pair WHERE code_hash = ?', [$h]);
        out(200, ['sealed' => $p['sealed']]);
    }

    fail(404, 'not_found', 'پیدا نشد');
}

/** Panel: turning e2e on deletes every kept key (devices keep theirs). */
function sync_set_e2e(bool $on): void
{
    set_flag('sync_e2e', $on ? '1' : '0');
    if ($on) q('UPDATE sync_state SET key_escrow = NULL');
}

/** '2026-12-14' → '۲۳ آذر' (Persian calendar, day and month). */
function jdate_short(string $ymd): string
{
    [$gy, $gm, $gd] = array_map('intval', explode('-', $ymd));
    $g_d_m = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
    $gy2 = ($gm > 2) ? ($gy + 1) : $gy;
    $days = 355666 + (365 * $gy) + intdiv($gy2 + 3, 4) - intdiv($gy2 + 99, 100) + intdiv($gy2 + 399, 400) + $gd + $g_d_m[$gm - 1];
    $jy = -1595 + (33 * intdiv($days, 12053));
    $days %= 12053;
    $jy += 4 * intdiv($days, 1461);
    $days %= 1461;
    if ($days > 365) {
        $jy += intdiv($days - 1, 365);
        $days = ($days - 1) % 365;
    }
    $jm = ($days < 186) ? 1 + intdiv($days, 31) : 7 + intdiv($days - 186, 30);
    $jd = 1 + (($days < 186) ? ($days % 31) : (($days - 186) % 30));
    $names = ['', 'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', 'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'];
    return $jd . ' ' . $names[$jm];
}
