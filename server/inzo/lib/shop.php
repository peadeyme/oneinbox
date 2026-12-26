<?php
declare(strict_types=1);

/*
 * The shop's own little website (<name>.inzoshop.ir): what the seller publishes from
 * the app (products, prices, shipping, card number for card-to-card) is public on purpose
 * and kept here in plain form so the page can show it. Orders placed on the page wait here
 * until the shop's app takes them; the customer's details are erased 7 days after that.
 *
 *   App (signed in, «settings» permission):
 *     GET    /shop                 → {sub, published, url, orders_waiting}
 *     GET    /shop/check?sub=x     → {free}
 *     POST   /shop/image {d}       → {id}         (base64 JPEG, ≤ 1.5 MB)
 *     PUT    /shop {sub, data}     → {url}        publish / update
 *     DELETE /shop                                take it off the internet
 *     GET    /shop/orders          → {list}       new orders (with the receipt, base64)
 *     POST   /shop/orders/ack {ids}               taken into the app
 *
 *     PUT    /shop/gate {gate, merchant, on}      the shop's own online gateway (owner only; shopgate.php)
 *     DELETE /shop/gate
 *
 *   Public (shop/ docroot): see shop/index.php
 */

require_once __DIR__ . '/shopgate.php';

const SHOP_RESERVED = ['admin', 'api', 'pay', 'shop', 'store', 'www', 'inzo', 'help', 'support', 'app', 'static', 'assets', 'login', 'test', 'mail', 'webmail', 'cpanel', 'whm', 'ftp', 'smtp', 'imap', 'pop', 'ns1', 'ns2', 'cdn', 'blog', 'autodiscover', 'autoconfig', 'cpcalendars', 'cpcontacts', 'webdisk'];

function shop_url(string $sub): string
{
    // <name>.inzoshop.ir
    $u = parse_url((string)cfg('shop_url', 'https://inzoshop.ir'));
    return ($u['scheme'] ?? 'https') . '://' . $sub . '.' . ($u['host'] ?? 'inzoshop.ir');
}

function shop_dir(int $owner, bool $make = true): string
{
    $d = (string)cfg('storage_dir', __DIR__ . '/../storage') . '/shop/' . $owner;
    if ($make && !is_dir($d)) @mkdir($d, 0775, true);
    return $d;
}

function shop_valid_sub(string $s): bool
{
    return (bool)preg_match('/^[a-z][a-z0-9-]{2,29}$/', $s) && !str_ends_with($s, '-') && !in_array($s, SHOP_RESERVED, true);
}

function shop_by_sub(string $sub, bool $domain = false): ?array
{
    $r = row('SELECT s.*, u.deleted_at, u.suspended FROM shops s JOIN users u ON u.id = s.owner_id WHERE s.' . ($domain ? 'domain' : 'sub') . " = ? AND s.published = 1 AND s.taken_down = 0 AND COALESCE(u.mode, 'business') = 'business'", [$sub]);
    if (!$r || $r['deleted_at'] !== null || !empty($r['suspended'])) return null;
    $r['d'] = json_decode((string)$r['data'], true) ?: [];
    return $r;
}

/** Keeps only what the page needs, with sane limits (the app sends the rest of the shop elsewhere). */
function shop_clean(array $d): array
{
    $s = fn($v, int $n) => mb_substr(trim((string)$v), 0, $n);
    $i = fn($v) => max(0, min(2000000000, (int)$v));
    $img = fn($v) => preg_match('/^[0-9a-f]{64}$/', (string)$v) ? (string)$v : null;
    $products = [];
    foreach (array_slice((array)($d['products'] ?? []), 0, 500) as $p) {
        if (!is_array($p) || $s($p['name'] ?? '', 120) === '') continue;
        $stock = [];
        foreach ((array)($p['stock'] ?? []) as $k => $v) $stock[$s($k, 80)] = (int)$v;
        $products[] = [
            'id' => $s($p['id'] ?? '', 40), 'name' => $s($p['name'], 120), 'price' => $i($p['price'] ?? 0), 'compare' => $i($p['compare'] ?? 0),
            'desc' => $s($p['desc'] ?? '', 2000), 'cat' => $s($p['cat'] ?? '', 60),
            'imgs' => array_values(array_filter(array_map($img, array_slice((array)($p['imgs'] ?? []), 0, 8)))),
            'colors' => array_map(fn($c) => ['name' => $s($c['name'] ?? '', 30), 'hex' => preg_match('/^#[0-9a-fA-F]{6}$/', (string)($c['hex'] ?? '')) ? $c['hex'] : '#888888'], array_slice((array)($p['colors'] ?? []), 0, 20)),
            'sizes' => array_map(fn($x) => $s($x, 20), array_slice((array)($p['sizes'] ?? []), 0, 30)),
            'stock' => $stock,
        ];
    }
    return [
        'name' => $s($d['name'] ?? '', 60), 'tagline' => $s($d['tagline'] ?? '', 160), 'accent' => preg_match('/^#[0-9a-fA-F]{6}$/', (string)($d['accent'] ?? '')) ? $d['accent'] : '#6C5CE7',
        'logo' => $img($d['logo'] ?? ''),
        'card' => !empty($d['card']['number']) ? ['number' => preg_replace('/\D/', '', (string)$d['card']['number']), 'holder' => $s($d['card']['holder'] ?? '', 60)] : null,
        'cod' => !empty($d['cod']),
        'ship' => array_map(fn($x) => ['id' => $s($x['id'] ?? '', 20), 'name' => $s($x['name'] ?? '', 60), 'price' => $i($x['price'] ?? 0), 'days' => $s($x['days'] ?? '', 40)], array_slice((array)($d['ship'] ?? []), 0, 8)),
        'freeOver' => $i($d['freeOver'] ?? 0),
        'discounts' => array_map(fn($x) => ['code' => strtoupper($s($x['code'] ?? '', 30)), 'percent' => max(0, min(100, (int)($x['percent'] ?? 0))), 'amount' => $i($x['amount'] ?? 0)], array_slice((array)($d['discounts'] ?? []), 0, 50)),
        'enamad' => $s($d['enamad'] ?? '', 2000),
        'domain' => preg_match('/^(?=.{4,100}$)([a-z0-9-]+\.)+[a-z]{2,}$/', strtolower(trim((string)($d['domain'] ?? '')))) ? strtolower(trim((string)$d['domain'])) : '',
        'contact' => ['instagram' => $s($d['contact']['instagram'] ?? '', 40), 'telegram' => $s($d['contact']['telegram'] ?? '', 40)],
        // 15: the seller's own pages (about / contact / rules — eNamad asks for them)
        'pages' => ['about' => $s($d['pages']['about'] ?? '', 4000), 'rules' => $s($d['pages']['rules'] ?? '', 8000),
            'phone' => $s($d['pages']['phone'] ?? '', 40), 'email' => filter_var(trim((string)($d['pages']['email'] ?? '')), FILTER_VALIDATE_EMAIL) ?: '',
            'address' => $s($d['pages']['address'] ?? '', 300)],
        // 18: the customer gets the order code by SMS
        'smsOrder' => !empty($d['smsOrder']),
        'products' => $products,
    ];
}

function shop_routes(string $method, string $path): void
{
    if ($path !== '/shop' && !str_starts_with($path, '/shop/')) return;
    $u = need_shop();
    $owner = (int)$u['id'];

    if ($method === 'GET' && $path === '/shop/check') {
        $sub = strtolower(trim((string)($_GET['sub'] ?? '')));
        if (!shop_valid_sub($sub)) out(200, ['free' => false, 'why' => 'invalid']);
        $taken = val('SELECT owner_id FROM shops WHERE sub = ?', [$sub]);
        out(200, ['free' => !$taken || (int)$taken === $owner, 'url' => shop_url($sub)]);
    }
    if ($method === 'GET' && $path === '/shop') {
        $r = row('SELECT sub, published, updated_at FROM shops WHERE owner_id = ?', [$owner]);
        $until = site_until($u);
        out(200, ['sub' => $r['sub'] ?? null, 'published' => !empty($r['published']), 'url' => $r ? shop_url((string)$r['sub']) : null,
            'siteActive' => site_active($u), 'siteUntil' => $until ? $until * 1000 : null, 'sitePlans' => site_catalog(), 'packs' => pack_catalog(), 'siteErase' => ($e = site_state($u)['erase']) ? $e * 1000 : null,
            'updated' => $r ? date('c', strtotime((string)$r['updated_at'])) : null,
            'gate' => shop_gate_state($owner), 'gates' => SHOP_GATES,
            'orders_waiting' => (int)val("SELECT COUNT(*) FROM shop_orders WHERE owner_id = ? AND fetched_at IS NULL AND COALESCE(pay_state, 'paid') = 'paid'", [$owner])]);
    }

    // orders: whoever may take orders on the team
    if ($method === 'GET' && $path === '/shop/orders') {
        team_need($u, 'orders');
        shop_pay_cron($owner);
        $list = [];
        // a member who may not see customers' numbers gets the order without them; they're put back
        // when the order comes to the shop's shared data (lib/shield.php)
        $hide = isset($u['_member']) && !in_array('customerPhone', team_perms($u['_member']), true);
        foreach (q("SELECT * FROM shop_orders WHERE owner_id = ? AND fetched_at IS NULL AND COALESCE(pay_state, 'paid') = 'paid' ORDER BY id LIMIT 30", [$owner])->fetchAll() as $o) {
            if ($hide) {
                $d = json_decode((string)$o['data'], true) ?: [];
                $d = ['phone' => phone_mask((string)($d['phone'] ?? '')), 'address' => '', 'postal' => ''] + $d;
                $o['data'] = json_encode($d, JSON_UNESCAPED_UNICODE);
            }
            $f = $o['receipt'] ? shop_dir($owner, false) . '/r_' . $o['receipt'] : '';
            $list[] = ['id' => (int)$o['id'], 'code' => $o['code'], 'at' => date('c', strtotime((string)$o['created_at'])),
                'data' => json_decode((string)$o['data'], true), 'receipt' => $f && is_file($f) ? base64_encode((string)file_get_contents($f)) : null];
        }
        out(200, ['list' => $list]);
    }
    if ($method === 'POST' && $path === '/shop/orders/ack') {
        team_need($u, 'orders');
        $ids = array_slice(array_map('intval', (array)(body()['ids'] ?? [])), 0, 100);
        if ($ids) q('UPDATE shop_orders SET fetched_at = ? WHERE owner_id = ? AND id IN (' . implode(',', array_fill(0, count($ids), '?')) . ')', array_merge([now(), $owner], $ids));
        out(200, ['ok' => true]);
    }

    // 18: the order's state for the customer's tracking page (from the app, when the seller changes it)
    if ($method === 'POST' && $path === '/shop/orders/status') {
        team_need($u, 'orders');
        $b = body();
        $st = (string)($b['status'] ?? '');
        if (!in_array($st, ['seen', 'paid', 'shipped', 'delivered', 'canceled'], true)) fail(422, 'bad_status', 'وضعیت درست نیست');
        $code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string)($b['code'] ?? '')));
        $track = mb_substr(trim((string)($b['track'] ?? '')), 0, 40);
        q('UPDATE shop_orders SET status = ?, track = ?, status_at = ? WHERE owner_id = ? AND code = ?', [$st, $track !== '' ? $track : null, now(), $owner, $code]);
        out(200, ['ok' => true]);
    }

    // the shop's own online gateway: where the money goes is the owner's alone
    if ($path === '/shop/gate' && ($method === 'PUT' || $method === 'DELETE')) {
        team_need($u, 'owner');
        // buyers who are at the bank right now come back to this same gateway
        $busy = (int)val("SELECT COUNT(*) FROM shop_orders WHERE owner_id = ? AND pay_state = 'wait' AND created_at > ?", [$owner, date('Y-m-d H:i:s', time() - SHOP_PAY_WAIT)]);
        if ($method === 'DELETE') {
            if ($busy) fail(409, 'busy', 'یه مشتری همین الان تو صفحه‌ی بانکه؛ نیم ساعت دیگه برش دار (فعلاً می‌تونی خاموشش کنی)');
            q('DELETE FROM shop_gates WHERE owner_id = ?', [$owner]);
            out(200, ['ok' => true, 'gate' => null]);
        }
        $b = body();
        $on = !isset($b['on']) || !empty($b['on']);
        $merchant = trim((string)($b['merchant'] ?? ''));
        if ($merchant === '') { // only on / off
            if (!row('SELECT owner_id FROM shop_gates WHERE owner_id = ?', [$owner])) fail(422, 'no_gate', 'اول کد پذیرنده‌ی درگاهت رو وارد کن');
            q('UPDATE shop_gates SET is_on = ?, updated_at = ? WHERE owner_id = ?', [$on ? 1 : 0, now(), $owner]);
            out(200, ['ok' => true, 'gate' => shop_gate_state($owner)]);
        }
        $gate = (string)($b['gate'] ?? '');
        if (!isset(SHOP_GATES[$gate])) fail(422, 'bad_gate', 'درگاه رو انتخاب کن');
        if ($gate === 'zarinpal' && !preg_match('/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i', $merchant)) fail(422, 'bad_merchant', 'مرچنت‌کد زرین‌پال ۳۶ حرفه و خط تیره داره؛ از پنل زرین‌پال کپی کن');
        if ($gate === 'zibal' && (strtolower($merchant) === 'zibal' || !preg_match('/^[0-9a-zA-Z]{8,64}$/', $merchant))) fail(422, 'bad_merchant', 'مرچنت زیبال درست نیست؛ از پنل زیبال، بخش درگاه، کپی کن');
        if ($busy) fail(409, 'busy', 'یه مشتری همین الان تو صفحه‌ی بانکه؛ نیم ساعت دیگه عوضش کن');
        if (!rate_ok('gate|' . $owner, 10, 3600)) fail(429, 'slow_down', 'چند بار پشت هم امتحان کردی؛ یه ساعت دیگه دوباره');
        // is it a working code? a payment is only asked for (nobody pays it)
        $s = row('SELECT sub, domain FROM shops WHERE owner_id = ?', [$owner]);
        $homes = array_values(array_filter([$s ? shop_url((string)$s['sub']) : 'https://' . parse_url((string)cfg('shop_url', 'https://inzoshop.ir'), PHP_URL_HOST), $s && $s['domain'] ? 'https://' . $s['domain'] : null]));
        $why = '';
        foreach ($homes as $h) {
            try {
                shop_gate_start(['gate' => $gate, 'merchant' => $merchant], 1000, $h . '/paid?c=TEST', 'آزمایش اتصال درگاه', '', 'TEST');
                $why = '';
                break;
            } catch (Throwable $e) {
                $why = str_starts_with($e->getMessage(), 'http: ') ? 'درگاه الان جواب نمی‌ده؛ چند دقیقه دیگه دوباره امتحان کن' : $e->getMessage();
            }
        }
        if ($why !== '') fail(422, 'gate_no', $why);
        q('INSERT INTO shop_gates (owner_id, gate, merchant, tail, is_on, updated_at) VALUES (?, ?, ?, ?, ?, ?)
           ON DUPLICATE KEY UPDATE gate = VALUES(gate), merchant = VALUES(merchant), tail = VALUES(tail), is_on = VALUES(is_on), updated_at = VALUES(updated_at)',
            [$owner, $gate, encrypt_secret($merchant), substr($merchant, -4), $on ? 1 : 0, now()]);
        owner_alert($owner, 'gate', 'درگاه پرداخت سایتت ثبت شد', 'از این به بعد پول خریدهای آنلاین سایتت می‌ره به درگاه ' . SHOP_GATES[$gate] . ' که آخرش ' . substr($merchant, -4) . ' ـه. اگه کار تو نبوده، همین الان رمزت رو عوض کن.', 60);
        out(200, ['ok' => true, 'gate' => shop_gate_state($owner)]);
    }

    team_need($u, 'settings');
    if ($method === 'POST' && $path === '/shop/image') {
        $d = (string)(body()['d'] ?? '');
        $bin = base64_decode($d, true);
        if ($bin === false || strlen($bin) < 100 || strlen($bin) > 1600000) fail(413, 'too_large', 'عکس خیلی بزرگه');
        $info = @getimagesizefromstring($bin);
        if (!$info || !in_array($info[2] ?? 0, [IMAGETYPE_JPEG, IMAGETYPE_PNG, IMAGETYPE_WEBP], true)) fail(415, 'bad_image', 'عکس قابل خوندن نیست');
        $id = hash('sha256', $bin);
        $dir = shop_dir($owner);
        $used = 0;
        foreach (glob($dir . '/*') ?: [] as $f) $used += (int)@filesize($f);
        if (!is_file("$dir/$id")) {
            if ($used + strlen($bin) > (int)cfg('shop_mb', 300) * 1048576) fail(507, 'full', 'جای عکس‌های سایت پر شده');
            file_put_contents("$dir/$id", $bin, LOCK_EX);
        }
        out(200, ['id' => $id]);
    }
    if ($method === 'PUT' && $path === '/shop') {
        $b = body();
        $sub = strtolower(trim((string)($b['sub'] ?? '')));
        if (!shop_valid_sub($sub)) fail(422, 'bad_sub', 'آدرس سایت فقط حروف انگلیسی کوچیک، عدد و خط تیره (۳ تا ۳۰ حرف)');
        $taken = val('SELECT owner_id FROM shops WHERE sub = ?', [$sub]);
        if ($taken && (int)$taken !== $owner) fail(409, 'taken', 'این آدرس مال یه فروشگاه دیگه‌ست');
        if (!is_array($b['data'] ?? null)) fail(400, 'bad_request', 'درخواست ناقصه');
        // taken down from the panel (a rule was broken): only Inzo's support can bring it back
        if ((int)(val('SELECT taken_down FROM shops WHERE owner_id = ?', [$owner]) ?? 0) === 1) fail(403, 'taken_down', 'سایتت به‌خاطر نقض قوانین غیرفعال شده؛ با پشتیبانی اینزو تماس بگیر');
        // the shop website needs its plan (the free trial includes it)
        if (!site_active($u)) fail(402, 'site_plan', 'زمان سایتت تموم شده؛ برای انتشار، پلن سایت رو تمدید کن');
        $clean = shop_clean($b['data']);
        // where the shop's money goes is the owner's alone: from a member the card stays as it was
        if (isset($u['_member'])) {
            $was = json_decode((string)(val('SELECT data FROM shops WHERE owner_id = ?', [$owner]) ?? ''), true) ?: null;
            if (!$was) team_need($u, 'owner'); // the first time a site goes up, the owner does it
            $own = shop_pay_numbers($owner) ?? [];
            $n = (string)($clean['card']['number'] ?? '');
            if ($n !== '' && $n !== (string)($was['card']['number'] ?? '') && !in_array($n, $own, true)) foreign_card_caught($owner, $u['_member'], $n, 'site');
            $clean['card'] = $was['card'] ?? null;
            $rest = $clean;
            unset($rest['card']);
            card_lock($u, $rest);
            foreach (['sub' => $sub, 'domain' => $clean['domain']] as $k => $v) {
                $now = (string)(val("SELECT $k FROM shops WHERE owner_id = ?", [$owner]) ?? '');
                if ($now !== '' && $v !== $now) fail(403, 'no_permission', 'آدرس سایت رو فقط صاحب فروشگاه عوض می‌کنه');
            }
        }
        // 14: orders placed on the site that the app hasn't picked up yet already took their stock
        // here; the app's numbers don't know about them yet, so they're taken again from what it sent
        foreach (q('SELECT data FROM shop_orders WHERE owner_id = ? AND fetched_at IS NULL AND data IS NOT NULL', [$owner]) as $o) {
            foreach ((array)(json_decode((string)$o['data'], true)['items'] ?? []) as $it) {
                foreach ($clean['products'] as &$cp) {
                    if ($cp['id'] !== ($it['pid'] ?? null) || !$cp['stock']) continue;
                    $k = ($it['color'] ?? '') . '|' . ($it['size'] ?? '');
                    $k = array_key_exists($k, $cp['stock']) ? $k : (array_key_exists('', $cp['stock']) ? '' : null);
                    if ($k !== null) $cp['stock'][$k] = max(0, $cp['stock'][$k] - (int)($it['qty'] ?? 0));
                }
                unset($cp);
            }
        }
        $data = json_encode($clean, JSON_UNESCAPED_UNICODE);
        if (strlen($data) > 900000) fail(413, 'too_large', 'اطلاعات سایت خیلی زیاده');
        // the seller's own domain (works once it points here and is added on the server)
        $dom = $clean['domain'] !== '' ? $clean['domain'] : null;
        if ($dom && ($o = val('SELECT owner_id FROM shops WHERE domain = ?', [$dom])) && (int)$o !== $owner) fail(409, 'domain_taken', 'این دامنه مال یه فروشگاه دیگه‌ست');
        q('INSERT INTO shops (owner_id, sub, data, published, updated_at, domain) VALUES (?, ?, ?, 1, ?, ?)
           ON DUPLICATE KEY UPDATE sub = VALUES(sub), data = VALUES(data), published = 1, updated_at = VALUES(updated_at), domain = VALUES(domain)', [$owner, $sub, $data, now(), $dom]);
        out(200, ['ok' => true, 'url' => shop_url($sub)]);
    }
    if ($method === 'DELETE' && $path === '/shop') {
        team_need($u, 'owner');
        q('UPDATE shops SET published = 0 WHERE owner_id = ?', [$owner]);
        out(200, ['ok' => true]);
    }
    fail(404, 'not_found', 'پیدا نشد');
}

/** Cron: customers' details of orders the app has had for 7 days; pictures of unpublished shops after 30. */
function shop_cron(): array
{
    $n = ['orders' => 0, 'pay' => shop_pay_cron()];
    $old = date('Y-m-d H:i:s', time() - 7 * 86400);
    foreach (q('SELECT id, owner_id, receipt FROM shop_orders WHERE fetched_at IS NOT NULL AND fetched_at < ? AND data IS NOT NULL', [$old])->fetchAll() as $o) {
        if ($o['receipt']) @unlink(shop_dir((int)$o['owner_id'], false) . '/r_' . $o['receipt']);
        q('UPDATE shop_orders SET data = NULL, receipt = NULL WHERE id = ?', [$o['id']]);
        $n['orders']++;
    }
    // never taken (app not opened for 60 days): gone too; tracking works for 60 days
    q('DELETE FROM shop_orders WHERE created_at < ?', [date('Y-m-d H:i:s', time() - 60 * 86400)]);
    // tracking-page counters after a day; handled reports after 180 days
    q("DELETE FROM shop_reports WHERE (kind = 'track' AND at < ?) OR (done = 1 AND at < ?)", [date('Y-m-d H:i:s', time() - 86400), date('Y-m-d H:i:s', time() - 180 * 86400)]);
    $n['site'] = site_plan_cron();
    return $n;
}

/**
 * 26-12: the website's time. The day it runs out is written down (shops.closed_at) and the site is
 * erased exactly SITE_KEEP_DAYS after that day, never sooner. The owner hears about it inside Inzo
 * and in the Telegram bot: 7, 3 and 1 day before, on the day, and 7 and 1 day before it's erased.
 */
function site_plan_cron(): array
{
    $n = ['closed' => 0, 'expired' => 0, 'told' => 0];
    foreach (q('SELECT s.owner_id, s.closed_at, s.published is_out, u.* FROM shops s JOIN users u ON u.id = s.owner_id WHERE u.deleted_at IS NULL')->fetchAll() as $u) {
        $owner = (int)$u['owner_id'];
        // said in the daytime only, about sites that are really out there
        $h = (int)date('G');
        $say = $h >= 9 && $h < 22 && !empty($u['is_out']) && ($u['mode'] ?? 'business') === 'business';
        if (site_active($u)) {
            if ($u['closed_at'] !== null) q('UPDATE shops SET closed_at = NULL WHERE owner_id = ?', [$owner]);
            $left = (int)ceil((site_until($u) - time()) / 86400);
            // (the end of the free trial is told by the trial's own reminders; here it's about the website)
            foreach ([1, 3, 7] as $step) {
                if (!$say || $left > $step) continue;
                $d = fa_digits((string)max(1, $left));
                $n['told'] += site_plan_tell($owner, 'site' . $step, (string)date('Y-m-d H:i:s', site_until($u)), "🛍 زمان سایتت {$d} روز دیگه تموم می‌شه",
                    'بعدش سایت فروشگاهت برای مشتری‌ها بسته می‌شه؛ اطلاعاتش ' . fa_digits((string)SITE_KEEP_DAYS) . ' روز می‌مونه.', 'تمدید از سایت inzo.chat با همین شماره.');
                break;
            }
            continue;
        }
        if ($u['closed_at'] === null) {
            $u['closed_at'] = now();
            q('UPDATE shops SET closed_at = ? WHERE owner_id = ?', [$u['closed_at'], $owner]);
            $n['closed']++;
        }
        if ($say && strtotime((string)$u['closed_at']) > time() - 2 * 86400) {
            $n['told'] += site_plan_tell($owner, 'site0', (string)$u['closed_at'], '🔒 سایت فروشگاهت بسته شد',
                'زمانش تموم شده و مشتری‌ها صفحه‌ی «موقتاً بسته» رو می‌بینن. اطلاعات سایت ' . fa_digits((string)SITE_KEEP_DAYS) . ' روز می‌مونه و با تمدید همون موقع برمی‌گرده.', 'تمدید از سایت inzo.chat با همین شماره.');
            continue;
        }
        if (!empty($u['legal_hold'])) continue;
        $closed = (int)strtotime((string)$u['closed_at']);
        $left = (int)ceil(($closed + SITE_KEEP_DAYS * 86400 - time()) / 86400);
        if ($left > 0) {
            foreach ([1, 7] as $step) {
                if (!$say || $left > $step) continue;
                $n['told'] += site_plan_tell($owner, 'siteer' . $step, (string)$u['closed_at'], '⚠️ سایتت ' . fa_digits((string)$left) . ' روز دیگه پاک می‌شه',
                    'سایت فروشگاهت بسته‌ست. اگه تا اون روز تمدید نشه، سایت و عکس‌هاش از سرور پاک می‌شن. محصول‌ها و سفارش‌های داخل اینزو سر جاشون می‌مونن.', 'تمدید از سایت inzo.chat با همین شماره.');
                break;
            }
            continue;
        }
        $dir = shop_dir($owner, false);
        foreach (glob($dir . '/*') ?: [] as $f) if (!str_contains(basename($f), 'r_')) @unlink($f);
        q('DELETE FROM shops WHERE owner_id = ?', [$owner]);
        $n['expired']++;
    }
    return $n;
}

/**
 * Once for each step and end date: a message inside Inzo, and the Telegram bot. [$where] (where to
 * renew) is only for Telegram: the App Store and Google Play don't allow it inside the app.
 */
function site_plan_tell(int $owner, string $kind, string $end, string $title, string $body, string $where = ''): int
{
    if (val('SELECT id FROM reminders WHERE user_id = ? AND kind = ? AND for_end = ?', [$owner, $kind, $end])) return 0;
    q('INSERT IGNORE INTO reminders (user_id, kind, for_end, sent_at, status) VALUES (?, ?, ?, ?, ?)', [$owner, $kind, $end, now(), 'sent']);
    q('INSERT INTO messages (title, body, link, audience, user_id, starts_at, ends_at, active, created_by, created_at) VALUES (?, ?, NULL, ?, ?, ?, ?, 1, ?, ?)',
        [$title, $body . ' وضعیتش رو توی «اشتراک‌های من» ببین.', 'user', $owner, now(), date('Y-m-d H:i:s', time() + 14 * 86400), 'سایت‌ساز', now()]);
    if (function_exists('tg_send_user')) {
        try {
            tg_send_user($owner, trim($title . "\n" . $body . "\n" . $where));
        } catch (Throwable $e) {
        }
    }
    return 1;
}
