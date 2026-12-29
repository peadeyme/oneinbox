<?php
declare(strict_types=1);

/*
 * Sync between a shop's devices (phone, Windows, and later the team).
 *
 * The app encrypts every item on the device before it comes here; the server keeps
 * only sealed blobs it can't read, with a revision number per account.
 *
 * Since 0.47 (server backup): the account's key is also kept here, locked with the server's
 * own master key (config «sync_master_key», or a file outside the database), so a new phone
 * only needs the number and the SMS code. The database or a backup on its own still can't
 * open anything; every time the key is handed out it is logged (panel › پایداری).
 * The panel flag «sync_e2e» = 1 brings back the old end-to-end mode (key never kept here).
 *
 * Kept (sealed, unreadable) for the law: a deleted item 15 days, who-changed-what without
 * content 6 months; an account's whole copy 15 days after it's deleted. «Legal hold» in the
 * panel keeps everything until it's lifted.
 *
 * Chat text is never synced: it comes from Telegram / Instagram / … on each device.
 */

const SYNC_KINDS = ['settings', 'site', 'product', 'order', 'customer', 'wait', 'reply', 'folders', 'stock', 'prints', 'meta', 'conv', 'note', 'book'];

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

/**
 * The server's master key that locks every account's sync key. Kept apart from the database:
 * config «sync_master_key» (64 hex), else a file in storage/keys made once (0600).
 */
function sync_master(): string
{
    static $k = null;
    if ($k !== null) return $k;
    $c = (string)cfg('sync_master_key', '');
    if (preg_match('/^[0-9a-f]{64}$/i', $c)) return $k = hex2bin($c);
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/keys';
    $f = $d . '/sync_master.key';
    if (!is_file($f)) {
        if (!is_dir($d)) @mkdir($d, 0700, true);
        @file_put_contents($d . '/.htaccess', "Require all denied\nDeny from all\n");
        file_put_contents($f, bin2hex(random_bytes(32)), LOCK_EX);
        @chmod($f, 0600);
    }
    $h = trim((string)file_get_contents($f));
    if (!preg_match('/^[0-9a-f]{64}$/i', $h)) throw new RuntimeException('sync master key unreadable');
    return $k = hex2bin($h);
}

/** Where the master key lives (for the panel): config | file. */
function sync_master_where(): string
{
    return preg_match('/^[0-9a-f]{64}$/i', (string)cfg('sync_master_key', '')) ? 'config' : 'file';
}

function sync_wrap(string $key): string
{
    $iv = random_bytes(12);
    $tag = '';
    $c = openssl_encrypt($key, 'aes-256-gcm', sync_master(), OPENSSL_RAW_DATA, $iv, $tag, 'inzo-sync-escrow');
    return 'v1:' . base64_encode($iv . $tag . $c);
}

function sync_unwrap(?string $w): ?string
{
    if (!$w || !str_starts_with($w, 'v1:')) return null;
    $raw = base64_decode(substr($w, 3), true);
    if ($raw === false || strlen($raw) < 29) return null;
    $p = openssl_decrypt(substr($raw, 28), 'aes-256-gcm', sync_master(), OPENSSL_RAW_DATA, substr($raw, 0, 12), substr($raw, 12, 16), 'inzo-sync-escrow');
    return $p === false ? null : $p;
}

/** The same check the app makes: sha256(key ‖ "inzo-sync-check"). */
function sync_check_of(string $key): string
{
    return hash('sha256', $key . 'inzo-sync-check');
}

/** Every time an account's key is unlocked: who, which device, from where. */
function sync_key_log(int $uid, array $u, string $what): void
{
    try {
        $by = isset($u['_member']) ? (int)$u['_member']['user_id'] : $uid;
        $dev = device_headers();
        q('INSERT INTO sync_key_log (user_id, by_user, what, device, ip, at) VALUES (?, ?, ?, ?, ?, ?)', [
            $uid, $by, $what, mb_substr((string)(device_name($dev['platform'], $dev['model']) ?? $dev['platform'] ?? ''), 0, 60),
            substr((string)($_SERVER['REMOTE_ADDR'] ?? ''), 0, 45), now(),
        ]);
    } catch (Throwable $e) {
    }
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
        // nobody can fetch it from now; the sealed copy is erased after 15 days (the law's minimum)
        q('UPDATE users SET sync_off = 1, sync_wipe_at = ? WHERE id = ?', [now(), $uid]);
        q('DELETE FROM sync_pair WHERE user_id = ?', [$uid]);
        out(200, ['ok' => true, 'gone_in_days' => 15]);
    }
    if ($method === 'POST' && $path === '/sync/on') {
        team_need($u, 'owner');
        // switched back on: the old copy doesn't come back (nothing revives what was erased)
        if (!empty($u['sync_wipe_at']) && empty($u['legal_hold'])) sync_wipe($uid);
        q('UPDATE users SET sync_off = 0, sync_wipe_at = NULL WHERE id = ?', [$uid]);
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
        if (isset($u['_member']) && !array_intersect(['stock', 'settings', 'orders', 'receipts', 'reply'], team_perms($u['_member']))) team_need($u, 'stock');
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
        // a team member's device gets only what this member may see (lib/shield.php)
        $mem = $u['_member'] ?? null;
        $perms = $mem ? team_perms($mem) : [];
        $sk = $mem ? shield_key($uid) : null;
        if ($mem) shield_first_time($uid);
        $got = 0;
        foreach (q('SELECT kind, item_id, rev, deleted, data FROM sync_items WHERE user_id = ? AND rev > ? ORDER BY rev LIMIT 400', [$uid, $since])->fetchAll() as $r) {
            $last = (int)$r['rev'];
            $got++;
            // the cash book is for who sees the reports (it says so by its kind, sealed or not)
            if ($mem && $r['kind'] === 'book' && !$r['deleted'] && !in_array('reports', $perms, true)) {
                $items[] = ['k' => $r['kind'], 'id' => $r['item_id'], 'rev' => $last, 'del' => true, 'd' => null];
                continue;
            }
            if ($sk && !$r['deleted'] && in_array($r['kind'], SHIELD_OUT_KINDS, true)) {
                $j = shield_open($sk, $r['data']);
                if (!$j) continue;
                if (!shield_out($r['kind'], $j, $mem, $perms)) {
                    $items[] = ['k' => $r['kind'], 'id' => $r['item_id'], 'rev' => $last, 'del' => true, 'd' => null];
                    continue;
                }
                $r['data'] = shield_seal($sk, $j);
            }
            $items[] = ['k' => $r['kind'], 'id' => $r['item_id'], 'rev' => (int)$r['rev'], 'del' => (bool)$r['deleted'], 'd' => $r['deleted'] ? null : $r['data']];
        }
        $st = row('SELECT * FROM sync_state WHERE user_id = ?', [$uid]);
        out(200, [
            'rev' => $last,
            'head' => (int)($st['rev'] ?? 0),
            'more' => $last < (int)($st['rev'] ?? 0) && $got === 400,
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
        $mem = $u['_member'] ?? null;
        $perms = $mem ? team_perms($mem) : [];
        $sk = $mem ? shield_key($uid) : null;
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
            $kinds = [];
            $dels = 0;
            foreach ($list as $it) {
                $k = (string)($it['k'] ?? '');
                $id = substr((string)($it['id'] ?? ''), 0, 80);
                if (!in_array($k, SYNC_KINDS, true) || $id === '') continue;
                $del = !empty($it['del']);
                $data = $del ? null : (string)($it['d'] ?? '');
                if (!$del && ($data === '' || strlen($data) > 400000)) continue;
                $total += strlen((string)$data);
                if ($total > 4000000) break;
                if ($mem) {
                    // what this member may change (lib/shield.php); the rest stays as the shop has it.
                    // It's answered «kept» and given a new revision, so their phone takes the real one.
                    $have = row('SELECT deleted, data FROM sync_items WHERE user_id = ? AND kind = ? AND item_id = ?', [$uid, $k, $id]);
                    $live = $have && !$have['deleted'];
                    if ($sk) {
                        $old = $live ? shield_open($sk, $have['data']) : null;
                        $new = $del ? null : shield_open($sk, $data);
                        // unreadable with the shop's key: not from an honest app
                        $r = (!$del && !$new) || ($live && !$old) ? ['keep'] : (($del && !$live) ? ['skip'] : shield_in($k, $id, $new, $old, $mem, $perms));
                    } else {
                        // end-to-end mode, or the key isn't here yet: by kind only
                        $r = shield_blind($k, $del, $perms) ? ['take', null] : ['keep'];
                    }
                    if ($r[0] === 'skip') {
                        $ok[] = "$k|$id";
                        continue;
                    }
                    if ($r[0] === 'keep') {
                        $ok[] = "$k|$id";
                        if ($have) q('UPDATE sync_items SET rev = ? WHERE user_id = ? AND kind = ? AND item_id = ?', [++$rev, $uid, $k, $id]);
                        else q('INSERT INTO sync_items (user_id, kind, item_id, rev, deleted, data, device, updated_at, del_at) VALUES (?, ?, ?, ?, 1, NULL, ?, ?, ?)', [$uid, $k, $id, ++$rev, $dev ?: null, now(), now()]);
                        continue;
                    }
                    if ($sk && !$del && $r[1]) $data = shield_seal($sk, $r[1]);
                } elseif ($k === 'settings' && !$del) {
                    shield_card_changed($uid, $id, $data);
                }
                $rev++;
                $ok[] = "$k|$id";
                // a deleted item keeps its sealed copy 15 days (del_at), then the cron erases it
                q('INSERT INTO sync_items (user_id, kind, item_id, rev, deleted, data, device, updated_at, del_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                   ON DUPLICATE KEY UPDATE rev = VALUES(rev), deleted = VALUES(deleted), data = IF(VALUES(deleted) = 1, data, VALUES(data)),
                   device = VALUES(device), updated_at = VALUES(updated_at), del_at = IF(VALUES(deleted) = 1, IFNULL(del_at, VALUES(del_at)), NULL)',
                    [$uid, $k, $id, $rev, $del ? 1 : 0, $data, $dev ?: null, now(), $del ? now() : null]);
                $revs[] = $rev;
                $kinds[$k] = true;
                if ($del) $dels++;
            }
            q('UPDATE sync_state SET rev = ?, updated_at = ? WHERE user_id = ?', [$rev, now(), $uid]);
            // who changed what kind of thing, when (never the content)
            if ($revs) {
                $by = isset($u['_member']) ? (int)$u['_member']['user_id'] : $uid;
                q('INSERT INTO sync_log (user_id, by_user, device, kinds, n, dels, at) VALUES (?, ?, ?, ?, ?, ?, ?)',
                    [$uid, $by, $dev ?: null, implode(',', array_keys($kinds)), count($revs), $dels, now()]);
            }
            $pdo->commit();
        } catch (Throwable $e) {
            if ($pdo->inTransaction()) $pdo->rollBack();
            throw $e;
        }
        owner_alerts_send();
        // which items were kept (the device sends the rest again next time)
        out(200, ['rev' => $rev, 'revs' => $revs, 'ok' => $ok]);
    }

    // the account's key (escrow mode) — and whether one exists at all
    if ($method === 'GET' && $path === '/sync/key') {
        $st = row('SELECT key_escrow, key_check FROM sync_state WHERE user_id = ?', [$uid]);
        $e2e = sync_e2e();
        $key = null;
        if (!$e2e && !empty($st['key_escrow'])) {
            $raw = sync_unwrap((string)$st['key_escrow']);
            // a key that doesn't match the account's check is never handed out
            if ($raw !== null && sync_check_of($raw) === ($st['key_check'] ?? '')) {
                $key = base64_encode($raw);
                // only the devices that don't have it yet ask for it: worth a line each time
                if (($_GET['have'] ?? '') !== '1') sync_key_log($uid, $u, 'key');
            }
        }
        out(200, ['e2e' => $e2e, 'check' => $st['key_check'] ?? null, 'key' => $key, 'kept' => $key !== null]);
    }
    if ($method === 'PUT' && $path === '/sync/key') {
        $b = body();
        $check = substr(preg_replace('/[^0-9a-f]/', '', (string)($b['check'] ?? '')), 0, 64);
        if (strlen($check) !== 64) fail(400, 'bad_request', 'درخواست ناقصه');
        $st = row('SELECT key_check, key_escrow FROM sync_state WHERE user_id = ?', [$uid]);
        // the shop's key is made on the owner's device, never on a member's
        if (empty($st['key_check'])) team_need($u, 'owner');
        if ($st && $st['key_check'] && $st['key_check'] !== $check) fail(409, 'wrong_key', 'کلید همگام‌سازی این دستگاه با بقیه فرق داره');
        $esc = null;
        if (!sync_e2e()) {
            $raw = base64_decode((string)($b['key'] ?? ''), true);
            // kept only when it really is this account's key (the check proves it)
            if ($raw !== false && strlen($raw) === 32 && sync_check_of($raw) === $check) $esc = sync_wrap($raw);
        }
        if ($esc === null && $st && !empty($st['key_escrow']) && !sync_e2e()) $esc = $st['key_escrow'];
        if ($st) q('UPDATE sync_state SET key_check = ?, key_escrow = ? WHERE user_id = ?', [$check, $esc, $uid]);
        else q('INSERT INTO sync_state (user_id, rev, key_check, key_escrow, updated_at) VALUES (?, 0, ?, ?, ?)', [$uid, $check, $esc, now()]);
        if ($esc !== null && empty($st['key_escrow'])) sync_key_log($uid, $u, 'kept');
        out(200, ['ok' => true, 'kept' => $esc !== null]);
    }

    // ── approving a new device without the server seeing the key (e2e) ──
    // new device: «here's my public key» → 6-digit code shown on its screen
    if ($method === 'POST' && $path === '/sync/pair') {
        $b = body();
        $pub = (string)($b['pub'] ?? '');
        if (!preg_match('#^[A-Za-z0-9+/=]{40,48}$#', $pub)) fail(400, 'bad_request', 'درخواست ناقصه');
        q('DELETE FROM sync_pair WHERE expires_at < ?', [now()]);
        $code = str_pad((string)random_int(0, 999999), 6, '0', STR_PAD_LEFT);
        $dev = device_headers();
        $by = isset($u['_member']) ? (int)$u['_member']['user_id'] : $uid;
        // one waiting request per person: asking again replaces the old one
        q('DELETE FROM sync_pair WHERE user_id = ? AND by_user = ? AND sealed IS NULL', [$uid, $by]);
        q('INSERT INTO sync_pair (code_hash, user_id, pub, name, sealed, expires_at, by_user, created_at, code) VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?)',
            [hash('sha256', $uid . ':' . $code), $uid, $pub, device_name($dev['platform'], $dev['model']) ?? 'دستگاه جدید', date('Y-m-d H:i:s', time() + 1800), $by, now(), $code]);
        out(200, ['code' => $code, 'expires' => 1800]);
    }
    // a device that has the key: who's waiting to be let in (no code to pass around)
    if ($method === 'GET' && $path === '/sync/pair/pending') {
        $rows = q('SELECT p.code_hash, p.name, p.by_user, p.created_at, p.code, u.phone FROM sync_pair p LEFT JOIN users u ON u.id = p.by_user
                   WHERE p.user_id = ? AND p.sealed IS NULL AND p.expires_at > ? ORDER BY p.created_at DESC LIMIT 10', [$uid, now()])->fetchAll();
        $me = isset($u['_member']) ? (int)$u['_member']['user_id'] : $uid;
        $list = [];
        foreach ($rows as $r) {
            // a team member never lets anyone else in
            if ($me !== $uid) continue;
            $m = (int)$r['by_user'] === $uid ? null : row("SELECT name FROM team_members WHERE owner_id = ? AND user_id = ? AND status = 'active'", [$uid, $r['by_user']]);
            $list[] = ['id' => substr($r['code_hash'], 0, 24), 'device' => $r['name'], 'who' => $m ? $m['name'] : null,
                'owner' => (int)$r['by_user'] === $uid, 'at' => date('c', strtotime((string)$r['created_at'])),
                // C28: shown on the approving device too, to compare with the new device's screen
                'code' => $r['code'] ?? null];
        }
        out(200, ['list' => $list]);
    }
    if ($method === 'GET' && $path === '/sync/pair/by-id') {
        team_need($u, 'owner');
        $id = preg_replace('/[^0-9a-f]/', '', (string)($_GET['id'] ?? ''));
        $p = strlen($id) === 24 ? row('SELECT * FROM sync_pair WHERE user_id = ? AND code_hash LIKE ? AND expires_at > ?', [$uid, $id . '%', now()]) : null;
        if (!$p) fail(404, 'not_found', 'این درخواست دیگه نیست');
        out(200, ['pub' => $p['pub'], 'name' => $p['name']]);
    }
    if ($method === 'POST' && $path === '/sync/pair/decline') {
        team_need($u, 'owner');
        $id = preg_replace('/[^0-9a-f]/', '', (string)(body()['id'] ?? ''));
        if (strlen($id) === 24) q('DELETE FROM sync_pair WHERE user_id = ? AND code_hash LIKE ? AND sealed IS NULL', [$uid, $id . '%']);
        out(200, ['ok' => true]);
    }
    // old device: «what asked with this code?»
    if ($method === 'GET' && $path === '/sync/pair') {
        team_need($u, 'owner');
        if (!rate_ok('pair|' . $uid, 20, 600)) fail(429, 'too_many', 'تلاش زیاد بود؛ چند دقیقه دیگه دوباره امتحان کن');
        $code = preg_replace('/\D/', '', (string)($_GET['code'] ?? ''));
        $p = row('SELECT * FROM sync_pair WHERE code_hash = ? AND expires_at > ?', [hash('sha256', $uid . ':' . $code), now()]);
        if (!$p) fail(404, 'not_found', 'این کد پیدا نشد یا زمانش گذشته');
        out(200, ['pub' => $p['pub'], 'name' => $p['name']]);
    }
    // old device: the key, sealed for the new device's public key
    if ($method === 'POST' && $path === '/sync/pair/seal') {
        team_need($u, 'owner');
        if (!rate_ok('pair|' . $uid, 20, 600)) fail(429, 'too_many', 'تلاش زیاد بود؛ چند دقیقه دیگه دوباره امتحان کن');
        $b = body();
        $code = preg_replace('/\D/', '', (string)($b['code'] ?? ''));
        $sealed = (string)($b['sealed'] ?? '');
        if (!preg_match('#^[A-Za-z0-9+/=]{60,400}$#', $sealed)) fail(400, 'bad_request', 'درخواست ناقصه');
        $h = hash('sha256', $uid . ':' . $code);
        // approved from the list (by id, no code)
        $id = preg_replace('/[^0-9a-f]/', '', (string)($b['id'] ?? ''));
        if (strlen($id) === 24) $h = (string)(val('SELECT code_hash FROM sync_pair WHERE user_id = ? AND code_hash LIKE ?', [$uid, $id . '%']) ?? '');
        if (!row('SELECT 1 FROM sync_pair WHERE code_hash = ? AND expires_at > ?', [$h, now()])) fail(404, 'not_found', 'این کد پیدا نشد یا زمانش گذشته');
        q('UPDATE sync_pair SET sealed = ? WHERE code_hash = ?', [$sealed, $h]);
        out(200, ['ok' => true]);
    }
    // new device: waiting for its sealed key
    if ($method === 'GET' && $path === '/sync/pair/wait') {
        $code = preg_replace('/\D/', '', (string)($_GET['code'] ?? ''));
        $h = hash('sha256', $uid . ':' . $code);
        $p = row('SELECT sealed FROM sync_pair WHERE code_hash = ? AND by_user = ? AND expires_at > ?', [$h, isset($u['_member']) ? (int)$u['_member']['user_id'] : $uid, now()]);
        if (!$p) fail(404, 'not_found', 'زمانش گذشت؛ دوباره امتحان کن');
        if ($p['sealed']) q('DELETE FROM sync_pair WHERE code_hash = ?', [$h]);
        out(200, ['sealed' => $p['sealed']]);
    }

    fail(404, 'not_found', 'پیدا نشد');
}

/** Panel: back to end-to-end (forgets every kept key) or the server backup. */
function sync_set_e2e(bool $on): void
{
    set_flag('sync_e2e', $on ? '1' : '0');
    if ($on) q('UPDATE sync_state SET key_escrow = NULL');
}

/**
 * Cron: erases what has been kept long enough. Nothing of an account on legal hold is erased.
 *   deleted items' sealed copies 15 days · a switched-off or deleted account's whole copy 15 days
 *   change log, sign-ins, team log 6 months · a deleted account's phone number 6 months
 */
function retention_cron(): array
{
    $d15 = date('Y-m-d H:i:s', time() - 15 * 86400);
    $d180 = date('Y-m-d H:i:s', time() - 180 * 86400);
    $held = 'SELECT id FROM users WHERE legal_hold = 1';
    $n = [];
    $n['items'] = q("UPDATE sync_items SET data = NULL WHERE deleted = 1 AND data IS NOT NULL AND del_at < ? AND user_id NOT IN ($held)", [$d15])->rowCount();
    $n['wiped'] = 0;
    foreach (q("SELECT id FROM users WHERE legal_hold = 0 AND ((sync_wipe_at IS NOT NULL AND sync_wipe_at < ?) OR (deleted_at IS NOT NULL AND deleted_at < ?))", [$d15, $d15])->fetchAll() as $r) {
        if ((int)val('SELECT COUNT(*) FROM sync_state WHERE user_id = ?', [$r['id']]) === 0 && !is_dir(sync_blob_dir((int)$r['id'], false))) continue;
        sync_wipe((int)$r['id']);
        q('UPDATE users SET sync_wipe_at = NULL WHERE id = ?', [$r['id']]);
        $n['wiped']++;
    }
    // 24-12: what else belonged to an account that was deleted 15 days ago
    if (!function_exists('voice_samples_forget')) require_once __DIR__ . '/ops.php';
    foreach (q('SELECT id FROM users WHERE legal_hold = 0 AND deleted_at IS NOT NULL AND deleted_at < ? AND deleted_at > ?', [$d15, date('Y-m-d H:i:s', time() - 60 * 86400)])->fetchAll() as $r) {
        voice_samples_forget((int)$r['id']);
        q('DELETE FROM shop_gates WHERE owner_id = ?', [$r['id']]);
        q('DELETE FROM seller_packs WHERE user_id = ?', [$r['id']]);
        q('DELETE FROM seller_chats WHERE user_id = ?', [$r['id']]);
        q('UPDATE asst_misses SET user_id = NULL WHERE user_id = ?', [$r['id']]);
    }
    $n['log'] = q("DELETE FROM sync_log WHERE at < ? AND user_id NOT IN ($held)", [$d180])->rowCount();
    $n['logins'] = q("DELETE FROM login_log WHERE at < ? AND user_id NOT IN ($held)", [$d180])->rowCount();
    $n['keylog'] = q("DELETE FROM sync_key_log WHERE at < ? AND user_id NOT IN ($held)", [$d180])->rowCount();
    $n['team'] = q("DELETE FROM team_audit WHERE at < ? AND owner_id NOT IN ($held)", [$d180])->rowCount();
    $n['phones'] = q('UPDATE users SET del_phone = NULL WHERE del_phone IS NOT NULL AND deleted_at < ? AND legal_hold = 0', [$d180])->rowCount();
    return $n;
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
