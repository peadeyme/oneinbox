<?php
declare(strict_types=1);

/*
 * <name>.inzoshop.ir — the shops' public pages (one subdomain per shop).
 *   GET  /                       the shop
 *   GET  /i/<id>                 a product picture
 *   GET  /code?c=CODE            is this discount code good? → {ok, percent, amount}
 *   POST /order                  place an order (form, receipt picture optional) → {ok, code}; stock goes down here
 *   GET  /paid?c=CODE            back from the bank (the shop's own gateway, lib/shopgate.php)
 *   GET  /p/<id>                 one product's own page (for links and search engines)
 *   GET  /about /contact /rules  the seller's pages (eNamad asks for them)
 *   GET  /track  POST /track     where's my order (code + phone)
 *   POST /report                 «گزارش تخلف» to Inzo's team
 *   GET  /sitemap.xml /robots.txt
 * inzoshop.ir/<name> (the old form) moves to <name>.inzoshop.ir; a seller's own domain
 * pointed here (CNAME) is the whole site. On 127.0.0.1 the name stays in the path (tests).
 * Prices, stock and codes are checked here against what the seller published — never the browser's numbers.
 */

require __DIR__ . '/../lib/bootstrap.php';
require __DIR__ . '/../lib/shop.php';

$path = trim(parse_url((string)($_SERVER['REQUEST_URI'] ?? '/'), PHP_URL_PATH) ?: '/', '/');
$parts = $path === '' ? [] : explode('/', $path);
$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';

function shop_json(int $code, array $j): void
{
    http_response_code($code);
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    echo json_encode($j, JSON_UNESCAPED_UNICODE);
    exit;
}

function shop_404(): void
{
    http_response_code(404);
    header('Content-Type: text/html; charset=utf-8');
    echo '<!doctype html><html lang="fa" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>پیدا نشد</title>'
        . '<style>@font-face{font-family:V;src:url(/assets/Vazirmatn-Regular.ttf)}body{font-family:V,Tahoma,sans-serif;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0;background:#f4f4f7;color:#17171c;text-align:center}</style>'
        . '<div><h1 style="font-size:22px">این فروشگاه پیدا نشد</h1><p style="color:#6e6e78">آدرس رو دوباره چک کن.</p></div></html>';
    exit;
}

/** «6037 99••••• 5678» style is for screens; the page shows the full number so it can be copied. */
function card_groups(string $n): string
{
    return trim(chunk_split($n, 4, ' '));
}

/** Proof for the tracking page that the person knows the phone the order was placed with (the phone itself isn't kept there). */
function shop_who(string $code, string $phone): string
{
    $p = preg_replace('/^(?:\+98|0098|98)/', '0', preg_replace('/\D/', '', $phone));
    return hash_hmac('sha256', strtoupper($code) . '|' . $p, (string)cfg('app_key', '') . '|inzo-shop-track');
}

/** This shop's address as people see it (for the sitemap and links in search results). */
function shop_abs(string $scheme, string $host, string $prefix): string
{
    return $scheme . '://' . ($host !== '' ? $host : 'localhost') . $prefix;
}

/** About / contact / rules text the seller wrote ('' = no page). */
function shop_page_text(array $d, string $k): string
{
    if ($k === 'contact') return trim(implode("\n", array_filter([(string)($d['pages']['phone'] ?? ''), (string)($d['pages']['email'] ?? ''), (string)($d['pages']['address'] ?? '')])));
    return trim((string)($d['pages'][$k] ?? ''));
}

/** The eNamad badge, rebuilt from its id and code (never the pasted HTML itself). */
function enamad_html(string $raw): string
{
    if (!preg_match('/id=(\d{3,12})/', $raw, $a) || !preg_match('/Code=([A-Za-z0-9]{6,40})/', $raw, $b)) return '';
    $q = 'id=' . $a[1] . '&amp;Code=' . $b[1];
    return '<a referrerpolicy="origin" target="_blank" rel="noopener" href="https://trustseal.enamad.ir/?' . $q . '"><img referrerpolicy="origin" src="https://trustseal.enamad.ir/logo.aspx?' . $q . '" alt="اینماد" style="height:84px;cursor:pointer"></a>';
}

// which shop: <name>.inzoshop.ir, the seller's own domain, or the name in the path (tests)
// Behind the shops' server (Caddy) the visitor's address is in X-Forwarded-Host; only trusted from that server.
$host = strtolower(preg_replace('/:\d+$/', '', (string)(via_shop_proxy() && !empty($_SERVER['HTTP_X_FORWARDED_HOST'])
    ? trim(explode(',', (string)$_SERVER['HTTP_X_FORWARDED_HOST'])[0]) : ($_SERVER['HTTP_HOST'] ?? ''))));
$base = strtolower((string)parse_url((string)cfg('shop_url', 'https://inzoshop.ir'), PHP_URL_HOST));

// The shops' server asks before it gets an HTTPS certificate for an address: yes only for Inzo's
// shop addresses and sellers' own domains that belong to a published shop.  GET /_tls?domain=…
if (($parts[0] ?? '') === '_tls') {
    // Caddy's own «ask» carries no custom header: the shops' server is known here by its IP alone
    // (the answer is only yes/no for an address, nothing else)
    $pip = trim((string)cfg('shop_proxy_ip', ''));
    if (!via_shop_proxy() && ($pip === '' || ($_SERVER['REMOTE_ADDR'] ?? '') !== $pip)) shop_json(403, ['ok' => false]);
    $d = strtolower(trim((string)($_GET['domain'] ?? '')));
    $yes = false;
    if ($d !== '' && $base !== '') {
        if ($d === $base || $d === 'www.' . $base) $yes = true;
        elseif (str_ends_with($d, '.' . $base)) {
            $s = preg_replace('/^www\./', '', substr($d, 0, -strlen('.' . $base)));
            $yes = shop_valid_sub($s) && shop_by_sub($s) !== null;
        } elseif (preg_match('/^(?=.{4,100}$)([a-z0-9-]+\.)+[a-z]{2,}$/', $d)) {
            $yes = shop_by_sub(preg_replace('/^www\./', '', $d), true) !== null;
        }
    }
    shop_json($yes ? 200 : 404, ['ok' => $yes]);
}
$scheme = (string)(parse_url((string)cfg('shop_url', 'https://inzoshop.ir'), PHP_URL_SCHEME) ?: 'https');
$shop = null;
$prefix = '';
$local = in_array($host, ['127.0.0.1', 'localhost', ''], true);
if (!$local && ($host === $base || $host === 'www.' . $base)) {
    // the bare address: inzoshop.ir/<name> → <name>.inzoshop.ir; nothing → Inzo's site
    $sub = strtolower($parts[0] ?? '');
    if ($sub !== '' && shop_valid_sub($sub) && shop_by_sub($sub)) {
        $rest = implode('/', array_slice($parts, 1));
        $q = (string)($_SERVER['QUERY_STRING'] ?? '');
        header('Location: ' . $scheme . '://' . $sub . '.' . $base . '/' . $rest . ($q !== '' ? '?' . $q : ''), true, 301);
        exit;
    }
    if ($sub !== '') shop_404();
    header('Location: https://inzo.chat', true, 302);
    exit;
}
if (!$local && $base !== '' && str_ends_with($host, '.' . $base)) {
    $sub = substr($host, 0, -strlen('.' . $base));
    if (str_starts_with($sub, 'www.')) $sub = substr($sub, 4);
    if (!shop_valid_sub($sub)) shop_404();
    $shop = shop_by_sub($sub);
    if (!$shop) shop_404();
    array_unshift($parts, $shop['sub']);
} elseif (!$local) {
    // the seller's own domain (pointed here): the shop is the whole site
    $shop = shop_by_sub(preg_replace('/^www\./', '', $host), true);
    if (!$shop) shop_404();
    array_unshift($parts, $shop['sub']);
} else {
    if (!$parts) shop_404();
    $sub = strtolower($parts[0]);
    if (!shop_valid_sub($sub)) shop_404();
    $shop = shop_by_sub($sub);
    if (!$shop) shop_404();
    $prefix = '/' . $sub;
}
$sub = $shop['sub'];
$d = $shop['d'];
$owner = (int)$shop['owner_id'];

// the shop website's plan ran out: a calm "closed for now" page (the shop's data waits 30 days)
if (!site_active(user_by_id($owner) ?? [])) {
    http_response_code(503);
    header('Retry-After: 86400');
    header('Content-Type: text/html; charset=utf-8');
    $nm = htmlspecialchars((string)($d['name'] ?? ''), ENT_QUOTES);
    echo '<!doctype html><html lang="fa" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex"><title>' . ($nm ?: 'فروشگاه') . ' · موقتاً بسته</title>'
        . '<style>@font-face{font-family:V;src:url(/assets/Vazirmatn-Regular.ttf)}body{font-family:V,Tahoma,sans-serif;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0;background:#f4f4f7;color:#17171c;text-align:center;padding:24px}</style>'
        . '<div><h1 style="font-size:22px">' . ($nm ?: 'این فروشگاه') . ' موقتاً بسته است</h1><p style="color:#6e6e78">به‌زودی برمی‌گردیم. برای سفارش از صفحه‌ی فروشگاه در شبکه‌های اجتماعی پیام بدید.</p></div></html>';
    exit;
}

// ── a picture ──
if (($parts[1] ?? '') === 'i' && isset($parts[2])) {
    $id = $parts[2];
    $f = shop_dir($owner, false) . '/' . $id;
    if (!preg_match('/^[0-9a-f]{64}$/', $id) || !is_file($f)) {
        http_response_code(404);
        exit;
    }
    $info = @getimagesize($f);
    header('Content-Type: ' . ($info['mime'] ?? 'image/jpeg'));
    header('Cache-Control: public, max-age=31536000, immutable');
    readfile($f);
    exit;
}

/** The order's lines and money, from the published shop (not from the browser). */
function shop_price(array $d, array $lines, string $shipId, string $code): array
{
    $byId = [];
    foreach ($d['products'] as $p) $byId[$p['id']] = $p;
    $items = [];
    $sum = 0;
    foreach (array_slice($lines, 0, 40) as $l) {
        $p = $byId[(string)($l['id'] ?? '')] ?? null;
        $qty = max(1, min(50, (int)($l['qty'] ?? 1)));
        if (!$p) return ['error' => 'یکی از محصول‌ها دیگه نیست؛ صفحه رو تازه کن'];
        $color = mb_substr((string)($l['color'] ?? ''), 0, 30);
        $size = mb_substr((string)($l['size'] ?? ''), 0, 20);
        if ($p['colors'] && !in_array($color, array_column($p['colors'], 'name'), true)) return ['error' => 'رنگ «' . $p['name'] . '» رو انتخاب کن'];
        if ($p['sizes'] && !in_array($size, $p['sizes'], true)) return ['error' => 'سایز «' . $p['name'] . '» رو انتخاب کن'];
        if ($p['stock']) {
            $left = (int)($p['stock']["$color|$size"] ?? $p['stock'][''] ?? 0);
            if ($left < $qty) return ['error' => '«' . $p['name'] . '» به این تعداد موجود نیست'];
        }
        $items[] = ['pid' => $p['id'], 'name' => $p['name'], 'price' => $p['price'], 'qty' => $qty, 'color' => $color, 'size' => $size];
        $sum += $p['price'] * $qty;
    }
    if (!$items) return ['error' => 'سبد خریدت خالیه'];
    $ship = null;
    foreach ($d['ship'] as $s) if ($s['id'] === $shipId) $ship = $s;
    if (!$ship && $d['ship']) return ['error' => 'روش ارسال رو انتخاب کن'];
    $shipFee = $ship ? (($d['freeOver'] > 0 && $sum >= $d['freeOver']) ? 0 : $ship['price']) : 0;
    $off = 0;
    $code = strtoupper(trim($code));
    if ($code !== '') {
        $hit = null;
        foreach ($d['discounts'] as $x) if ($x['code'] === $code) $hit = $x;
        if (!$hit) return ['error' => 'کد تخفیف درست نیست'];
        $off = $hit['percent'] > 0 ? intdiv($sum * $hit['percent'], 100) : min($sum, $hit['amount']);
    }
    return ['items' => $items, 'sum' => $sum, 'ship' => $ship, 'shipFee' => $shipFee, 'code' => $code, 'off' => $off, 'total' => max(0, $sum + $shipFee - $off)];
}

// ── is this code good? ──
if (($parts[1] ?? '') === 'code') {
    if (!rate_ok('dcode|' . client_ip(), 30, 3600)) shop_json(429, ['ok' => false]);
    $c = strtoupper(trim((string)($_GET['c'] ?? '')));
    foreach ($d['discounts'] as $x) if ($x['code'] === $c && $c !== '') shop_json(200, ['ok' => true, 'percent' => $x['percent'], 'amount' => $x['amount']]);
    shop_json(200, ['ok' => false]);
}

// ── an order ──
if (($parts[1] ?? '') === 'order' && $method === 'POST') {
    $ip = client_ip();
    if ((int)val('SELECT COUNT(*) FROM shop_orders WHERE owner_id = ? AND ip = ? AND created_at > ?', [$owner, $ip, date('Y-m-d H:i:s', time() - 3600)]) >= 6) {
        shop_json(429, ['error' => 'سفارش‌های زیادی از این‌جا ثبت شده؛ کمی بعد دوباره امتحان کن']);
    }
    $name = mb_substr(trim((string)($_POST['name'] ?? '')), 0, 60);
    $phone = strtr(preg_replace('/\s+/', '', (string)($_POST['phone'] ?? '')), ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']);
    $address = mb_substr(trim((string)($_POST['address'] ?? '')), 0, 400);
    $postal = preg_replace('/\D/', '', strtr((string)($_POST['postal'] ?? ''), ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']));
    $note = mb_substr(trim((string)($_POST['note'] ?? '')), 0, 300);
    $pay = in_array($_POST['pay'] ?? '', ['cod', 'online'], true) ? (string)$_POST['pay'] : 'card';
    $gate = $pay === 'online' ? shop_gate($owner) : null;
    if (mb_strlen($name) < 2) shop_json(422, ['error' => 'اسمت رو بنویس']);
    if (!preg_match('/^(?:\+98|0)9\d{9}$/', $phone)) shop_json(422, ['error' => 'شماره‌ی موبایل درست نیست']);
    if (mb_strlen($address) < 10) shop_json(422, ['error' => 'آدرس کامل رو بنویس']);
    if ($pay === 'cod' && !$d['cod']) shop_json(422, ['error' => 'پرداخت در محل برای این فروشگاه فعال نیست']);
    if ($pay === 'card' && !$d['card']) shop_json(422, ['error' => 'روش پرداخت رو انتخاب کن']);
    if ($pay === 'online' && !$gate) shop_json(422, ['error' => 'پرداخت آنلاین الان فعال نیست؛ روش دیگه‌ای انتخاب کن']);
    $lines = json_decode((string)($_POST['items'] ?? '[]'), true);
    $lines = is_array($lines) ? $lines : [];
    // a quick check before the receipt is saved (the real one is below, under the lock)
    $r = shop_price($d, $lines, (string)($_POST['ship'] ?? ''), (string)($_POST['code'] ?? ''));
    if (isset($r['error'])) shop_json(422, ['error' => $r['error']]);
    // fake orders empty a shop's shelves: a daily limit per phone and per address
    // (a mobile operator puts many people behind one address, so that one is wide)
    if (!rate_ok('order|' . $owner . '|' . $ip, 40, 86400)) shop_json(429, ['error' => 'امروز سفارش‌های زیادی از این‌جا ثبت شده؛ فردا دوباره امتحان کن یا به خود فروشگاه پیام بده']);
    if (!rate_ok('orderph|' . $owner . '|' . substr($phone, -10), 5, 86400)) shop_json(429, ['error' => 'با این شماره امروز چند سفارش ثبت شده؛ برای بیشترش به خود فروشگاه پیام بده']);
    // card-to-card: the receipt picture comes with the order
    $receipt = null;
    if ($pay === 'card') {
        $f = $_FILES['receipt'] ?? null;
        if (!$f || ($f['error'] ?? 1) !== UPLOAD_ERR_OK) shop_json(422, ['error' => 'عکس رسید واریز رو بفرست']);
        if ($f['size'] > 6 * 1048576) shop_json(413, ['error' => 'عکس رسید خیلی بزرگه (حداکثر ۶ مگ)']);
        $info = @getimagesize($f['tmp_name']);
        if (!$info || !in_array($info[2] ?? 0, [IMAGETYPE_JPEG, IMAGETYPE_PNG, IMAGETYPE_WEBP], true)) shop_json(415, ['error' => 'رسید باید عکس باشه']);
        $receipt = hash_file('sha256', $f['tmp_name']);
        move_uploaded_file($f['tmp_name'], shop_dir($owner) . '/r_' . $receipt);
    }
    // came back from the bank without paying and tries again: what the first try held is free first
    if ($gate) {
        foreach (q("SELECT id, data FROM shop_orders WHERE owner_id = ? AND ip = ? AND pay_state = 'wait' LIMIT 5", [$owner, $ip])->fetchAll() as $o) {
            if ((json_decode((string)$o['data'], true)['phone'] ?? '') === $phone) shop_pay_settle((int)$o['id']);
        }
    }
    $code = strtoupper(substr(bin2hex(random_bytes(4)), 0, 6));
    // 14 (17-12): the stock goes down here, the moment of the order — two buyers of the last
    // one can't both get it. The shop's row is locked while it is checked and taken.
    $pdo = db();
    $pdo->beginTransaction();
    try {
        $live = json_decode((string)val('SELECT data FROM shops WHERE owner_id = ? FOR UPDATE', [$owner]), true);
        if (!is_array($live)) throw new RuntimeException('این فروشگاه الان در دسترس نیست');
        $r = shop_price($live, $lines, (string)($_POST['ship'] ?? ''), (string)($_POST['code'] ?? ''));
        if (isset($r['error'])) throw new RuntimeException($r['error']);
        $changed = false;
        foreach ($live['products'] as &$lp) {
            if (!$lp['stock']) continue;
            foreach ($r['items'] as $it) {
                if ($it['pid'] !== $lp['id']) continue;
                $k = array_key_exists($it['color'] . '|' . $it['size'], $lp['stock']) ? $it['color'] . '|' . $it['size'] : (array_key_exists('', $lp['stock']) ? '' : null);
                if ($k === null) continue;
                $lp['stock'][$k] = max(0, (int)$lp['stock'][$k] - $it['qty']);
                $changed = true;
            }
        }
        unset($lp);
        if ($changed) q('UPDATE shops SET data = ? WHERE owner_id = ?', [json_encode($live, JSON_UNESCAPED_UNICODE), $owner]);
        $data = ['name' => $name, 'phone' => $phone, 'address' => $address, 'postal' => $postal, 'note' => $note, 'pay' => $pay,
            'items' => $r['items'], 'ship' => $r['ship'], 'shipFee' => $r['shipFee'], 'code' => $r['code'], 'off' => $r['off'], 'total' => $r['total']];
        if ($pay === 'online' && $r['total'] < 1000) throw new RuntimeException('برای پرداخت آنلاین، جمع سفارش باید دست‌کم ۱٬۰۰۰ تومان باشه');
        q('INSERT INTO shop_orders (owner_id, code, data, receipt, ip, created_at, status, who, pay_state, pay_gate) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [$owner, $code, json_encode($data, JSON_UNESCAPED_UNICODE), $receipt, $ip, now(), 'new', shop_who($code, $phone), $gate ? 'wait' : null, $gate['gate'] ?? null]);
        $oid = (int)$pdo->lastInsertId();
        $pdo->commit();
    } catch (Throwable $e) {
        $pdo->rollBack();
        if ($receipt && !(int)val('SELECT COUNT(*) FROM shop_orders WHERE receipt = ?', [$receipt])) @unlink(shop_dir($owner, false) . '/r_' . $receipt);
        shop_json(422, ['error' => $e instanceof RuntimeException ? $e->getMessage() : 'ثبت نشد؛ دوباره امتحان کن']);
    }
    // online: the shelf holds it while the buyer is at the bank; the seller hears of it once it's paid
    if ($gate) {
        $here = shop_abs($scheme, $host, $prefix);
        $homes = array_unique(array_filter([$here, !empty($shop['domain']) ? 'https://' . $shop['domain'] : null]));
        $start = null;
        foreach ($homes as $home) { // a gateway may accept only the address it was registered with
            try {
                $start = shop_gate_start($gate, (int)$r['total'], $home . '/paid?c=' . $code, 'سفارش ' . $code . ' · ' . ($d['name'] ?: $sub), $phone, $code);
                break;
            } catch (Throwable $e) {
                server_error_note('shop gate', $gate['gate'] . ' #' . $owner . ': ' . $e->getMessage());
            }
        }
        if (!$start) {
            shop_pay_failed($oid);
            shop_json(502, ['error' => 'درگاه پرداخت الان جواب نمی‌ده؛ کمی بعد دوباره امتحان کن یا روش دیگه‌ای انتخاب کن']);
        }
        q('UPDATE shop_orders SET pay_track = ? WHERE id = ?', [$start[0], $oid]);
        shop_json(200, ['ok' => true, 'code' => $code, 'total' => $r['total'], 'pay' => $start[1]]);
    }
    // 18: the seller (and the members who take orders) hear about it even with Inzo closed
    shop_order_news($owner, $code, $data);
    shop_order_sms($owner, $code, $phone);
    shop_json(200, ['ok' => true, 'code' => $code, 'total' => $r['total']]);
}

// ── back from the bank: this server asks the gateway itself; the address proves nothing ──
if (($parts[1] ?? '') === 'paid') {
    $c = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string)($_GET['c'] ?? '')));
    $t = (string)($_GET['trackId'] ?? $_GET['Authority'] ?? '');
    $o = $c !== '' && $t !== '' && rate_ok('paid|' . client_ip(), 60, 3600)
        ? row('SELECT id, pay_track, pay_state FROM shop_orders WHERE owner_id = ? AND code = ? AND pay_state IS NOT NULL', [$owner, $c]) : null;
    if (!$o || !hash_equals((string)$o['pay_track'], $t)) shop_404();
    $payState = shop_pay_settle((int)$o['id']);
    $payCode = $c;
    $sec = 'paid';
    require __DIR__ . '/pages.php';
    exit;
}

// ── 18: where's my order? (code + the phone it was placed with) ──
if (($parts[1] ?? '') === 'track' && $method === 'POST') {
    $ip = client_ip();
    $hits = (int)val('SELECT COUNT(*) FROM shop_reports WHERE owner_id = 0 AND ip = ? AND at > ?', [$ip, date('Y-m-d H:i:s', time() - 600)]);
    if ($hits >= 15) shop_json(429, ['error' => 'چند دقیقه بعد دوباره امتحان کن']);
    q('INSERT INTO shop_reports (owner_id, kind, ip, at) VALUES (0, ?, ?, ?)', ['track', $ip, now()]);
    $c = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string)($_POST['code'] ?? '')));
    $ph = strtr(preg_replace('/\s+/', '', (string)($_POST['phone'] ?? '')), ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']);
    $o = $c !== '' ? row('SELECT status, track, status_at, created_at, who, pay_state FROM shop_orders WHERE owner_id = ? AND code = ?', [$owner, $c]) : null;
    if (!$o || !hash_equals((string)$o['who'], shop_who($c, $ph))) shop_json(200, ['ok' => false, 'error' => 'سفارشی با این کد و شماره پیدا نشد']);
    $names = ['new' => 'ثبت شد · منتظر بررسی فروشگاه', 'seen' => 'فروشگاه سفارشت رو دید', 'paid' => 'پرداخت تأیید شد · در حال آماده‌سازی',
        'shipped' => 'ارسال شد', 'delivered' => 'تحویل داده شد', 'canceled' => 'لغو شد'];
    shop_json(200, ['ok' => true, 'status' => $o['status'] ?: 'new', 'label' => $o['pay_state'] === 'wait' ? 'منتظر نتیجه‌ی پرداخت آنلاین' : ($names[$o['status'] ?: 'new'] ?? 'ثبت شد'),
        'track' => (string)($o['track'] ?? ''), 'at' => date('c', strtotime((string)($o['status_at'] ?: $o['created_at'])))]);
}

// ── 20: «گزارش تخلف» — anyone can report a shop; Inzo's team looks in the panel ──
if (($parts[1] ?? '') === 'report' && $method === 'POST') {
    $ip = client_ip();
    if ((int)val("SELECT COUNT(*) FROM shop_reports WHERE ip = ? AND kind <> 'track' AND at > ?", [$ip, date('Y-m-d H:i:s', time() - 86400)]) >= 3) {
        shop_json(429, ['error' => 'گزارشت قبلاً رسیده؛ ممنون']);
    }
    $why = (string)($_POST['why'] ?? '');
    if (!in_array($why, ['fake', 'banned', 'scam', 'other'], true)) shop_json(422, ['error' => 'دلیل رو انتخاب کن']);
    $text = mb_substr(trim((string)($_POST['text'] ?? '')), 0, 600);
    $contact = mb_substr(trim((string)($_POST['contact'] ?? '')), 0, 80);
    q('INSERT INTO shop_reports (owner_id, kind, text, contact, ip, at) VALUES (?, ?, ?, ?, ?, ?)', [$owner, $why, $text, $contact, $ip, now()]);
    shop_json(200, ['ok' => true]);
}

// ── 19: search engines ──
if (($parts[1] ?? '') === 'robots.txt') {
    header('Content-Type: text/plain; charset=utf-8');
    echo "User-agent: *\nAllow: /\nDisallow: " . $prefix . "/order\nDisallow: " . $prefix . "/track\nSitemap: " . shop_abs($scheme, $host, $prefix) . "/sitemap.xml\n";
    exit;
}
if (($parts[1] ?? '') === 'sitemap.xml') {
    header('Content-Type: application/xml; charset=utf-8');
    $root = shop_abs($scheme, $host, $prefix);
    $u = fn($loc) => '<url><loc>' . htmlspecialchars($loc, ENT_XML1) . '</loc></url>';
    echo '<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' . $u($root . '/');
    foreach ($d['products'] as $p) echo $u($root . '/p/' . rawurlencode($p['id']));
    foreach (['about', 'contact', 'rules'] as $k) if (shop_page_text($d, $k) !== '') echo $u($root . '/' . $k);
    echo '</urlset>';
    exit;
}

// ── 15, 18, 19: the shop's other pages ──
$sec = $parts[1] ?? '';
if (in_array($sec, ['about', 'contact', 'rules', 'track'], true) || ($sec === 'p' && isset($parts[2]))) {
    require __DIR__ . '/pages.php';
    exit;
}

if (isset($parts[1])) shop_404();

// ── the page ──
header('Content-Type: text/html; charset=utf-8');
header('X-Content-Type-Options: nosniff');
header("Content-Security-Policy: default-src 'self'; img-src 'self' https://trustseal.enamad.ir data: blob:; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'; connect-src 'self'; font-src 'self'; frame-ancestors 'none'");
$name = $d['name'] !== '' ? $d['name'] : $sub;
$acc = $d['accent'];
$base = $prefix;
$pub = [
    'base' => $base,
    'products' => array_map(fn($p) => array_diff_key($p, ['stock' => 1]) + ['soldOut' => $p['stock'] && array_sum(array_map('intval', $p['stock'])) <= 0, 'left' => $p['stock']], $d['products']),
    'ship' => $d['ship'], 'freeOver' => $d['freeOver'], 'card' => $d['card'], 'cod' => $d['cod'], 'online' => shop_gate($owner) !== null,
];
$cats = array_values(array_unique(array_filter(array_column($d['products'], 'cat'))));
?><!doctype html>
<html lang="fa" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title><?= h($name) ?></title>
<meta name="description" content="<?= h($d['tagline'] ?: $name) ?>">
<meta property="og:title" content="<?= h($name) ?>">
<?php if ($d['logo']): ?><link rel="icon" href="<?= h($base . '/i/' . $d['logo']) ?>"><meta property="og:image" content="<?= h($base . '/i/' . $d['logo']) ?>"><?php endif; ?>
<meta name="theme-color" content="<?= h($acc) ?>">
<link rel="canonical" href="<?= h(shop_abs($scheme, $host, $prefix) . '/') ?>">
<script type="application/ld+json"><?= json_encode(['@context' => 'https://schema.org', '@type' => 'Store', 'name' => $name, 'description' => $d['tagline'] ?: $name, 'url' => shop_abs($scheme, $host, $prefix) . '/'] + ($d['logo'] ? ['image' => shop_abs($scheme, $host, $prefix) . '/i/' . $d['logo']] : []), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_HEX_TAG) ?></script>
<style>
@font-face{font-family:V;src:url(/assets/Vazirmatn-Regular.ttf);font-weight:400;font-display:swap}
@font-face{font-family:V;src:url(/assets/Vazirmatn-Bold.ttf);font-weight:700;font-display:swap}
:root{--a:<?= h($acc) ?>;--ink:#16161b;--sub:#6e6e78;--line:#e8e8ee;--bg:#f6f6f9;--card:#fff;--soft:color-mix(in srgb,var(--a) 12%,#fff)}
@media (prefers-color-scheme:dark){:root{--ink:#f2f2f5;--sub:#9a9aa5;--line:#2a2a31;--bg:#0e0e11;--card:#18181d;--soft:color-mix(in srgb,var(--a) 22%,#18181d)}}
*{box-sizing:border-box}html,body{margin:0;background:var(--bg);color:var(--ink);font-family:V,Tahoma,sans-serif;-webkit-font-smoothing:antialiased}
button,input,select,textarea{font:inherit;color:inherit}
.wrap{max-width:1080px;margin:0 auto;padding:0 16px}
header{padding:26px 0 8px;display:flex;gap:14px;align-items:center}
header img{width:62px;height:62px;border-radius:18px;object-fit:cover;background:var(--card)}
header .ph{width:62px;height:62px;border-radius:18px;background:var(--a);color:#fff;display:flex;align-items:center;justify-content:center;font-size:28px;font-weight:700}
header h1{font-size:23px;margin:0}header p{margin:4px 0 0;color:var(--sub);font-size:14px}
.cats{display:flex;gap:8px;overflow-x:auto;padding:12px 0 6px;scrollbar-width:none}.cats::-webkit-scrollbar{display:none}
.cats button{border:0;background:var(--card);padding:8px 15px;border-radius:20px;font-size:14px;white-space:nowrap;cursor:pointer}
.cats button.on{background:var(--a);color:#fff}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(160px,1fr));gap:12px;padding:10px 0 120px}
@media (min-width:700px){.grid{grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:16px}}
.p{background:var(--card);border-radius:18px;overflow:hidden;cursor:pointer;transition:transform .15s}.p:active{transform:scale(.98)}
.p .im{aspect-ratio:1;background:var(--line) center/cover no-repeat;position:relative}
.p .so{position:absolute;inset:auto 8px 8px auto;background:rgba(0,0,0,.65);color:#fff;font-size:12px;padding:3px 9px;border-radius:10px}
.p .t{padding:10px 12px 13px}.p b{display:block;font-size:14.5px;line-height:1.5;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.pr{font-weight:700;color:var(--a);font-size:15px}.pr s{color:var(--sub);font-weight:400;font-size:12.5px;margin-inline-start:6px}
.cartbtn{position:fixed;inset:auto 16px calc(16px + env(safe-area-inset-bottom)) 16px;max-width:520px;margin:0 auto;background:var(--a);color:#fff;border:0;border-radius:18px;padding:15px 18px;font-size:16px;font-weight:700;display:none;justify-content:space-between;cursor:pointer;box-shadow:0 10px 30px rgba(0,0,0,.18)}
.sheet{position:fixed;inset:0;background:rgba(0,0,0,.45);display:none;align-items:flex-end;justify-content:center;z-index:9}
.sheet.on{display:flex}.box{background:var(--card);width:100%;max-width:560px;max-height:92vh;overflow:auto;border-radius:24px 24px 0 0;padding:18px 18px calc(22px + env(safe-area-inset-bottom))}
@media (min-width:700px){.sheet{align-items:center}.box{border-radius:24px}}
.x{float:left;border:0;background:var(--bg);width:34px;height:34px;border-radius:50%;cursor:pointer;font-size:18px}
.gal{display:flex;overflow-x:auto;scroll-snap-type:x mandatory;gap:8px;margin:6px 0 12px;border-radius:16px}.gal img{width:100%;flex:0 0 100%;aspect-ratio:1;object-fit:cover;scroll-snap-align:center;border-radius:16px}
h2{font-size:19px;margin:4px 0 6px}.desc{color:var(--sub);font-size:14px;line-height:1.9;white-space:pre-line}
.opts{display:flex;flex-wrap:wrap;gap:8px;margin:8px 0 4px}.opts button{border:1.5px solid var(--line);background:none;border-radius:12px;padding:7px 13px;cursor:pointer;display:flex;gap:6px;align-items:center}
.opts button.on{border-color:var(--a);background:var(--soft)}.opts button:disabled{opacity:.35;text-decoration:line-through}
.dot{width:14px;height:14px;border-radius:50%;display:inline-block;border:1px solid rgba(0,0,0,.15)}
.lbl{font-size:13px;color:var(--sub);margin:14px 2px 6px;display:block}
.btn{display:block;width:100%;border:0;border-radius:15px;padding:14px;font-weight:700;font-size:16px;background:var(--a);color:#fff;cursor:pointer;margin-top:16px}.btn:disabled{opacity:.5}
.btn.g{background:var(--soft);color:var(--a)}
input,select,textarea{width:100%;background:var(--bg);border:1px solid var(--line);border-radius:12px;padding:11px 13px;font-size:15px}
.row{display:flex;justify-content:space-between;align-items:center;padding:9px 0;border-bottom:1px solid var(--line);font-size:14.5px;gap:10px}
.qty{display:flex;align-items:center;gap:8px}.qty button{width:30px;height:30px;border-radius:10px;border:0;background:var(--bg);cursor:pointer;font-size:16px}
.cardno{direction:ltr;font-size:21px;font-weight:700;letter-spacing:1px;text-align:center;background:var(--soft);border-radius:14px;padding:12px;margin:8px 0;cursor:pointer}
.err{background:#fdecec;color:#c0392b;border-radius:12px;padding:10px 12px;font-size:14px;margin-top:12px;display:none}
.ok{text-align:center;padding:22px 6px}.ok .ic{width:76px;height:76px;border-radius:50%;background:#e7f7ee;color:#1e9e55;font-size:40px;display:flex;align-items:center;justify-content:center;margin:0 auto 14px}
footer{text-align:center;color:var(--sub);font-size:12.5px;padding:10px 0 110px;line-height:2}footer a{color:var(--sub)}
.seg{display:flex;gap:8px}.seg label{flex:1;margin:0;border:1.5px solid var(--line);border-radius:12px;padding:10px;text-align:center;cursor:pointer;color:var(--ink);font-size:14px}
.seg input{display:none}.seg label:has(input:checked){border-color:var(--a);background:var(--soft)}
.empty{text-align:center;color:var(--sub);padding:60px 0}
</style>
</head>
<body>
<div class="wrap">
<header>
<?php if ($d['logo']): ?><img src="<?= h($base . '/i/' . $d['logo']) ?>" alt=""><?php else: ?><div class="ph"><?= h(mb_substr($name, 0, 1)) ?></div><?php endif; ?>
<div><h1><?= h($name) ?></h1><?php if ($d['tagline']): ?><p><?= h($d['tagline']) ?></p><?php endif; ?></div>
</header>
<?php if (count($cats) > 1): ?><div class="cats" id="cats"><button class="on" data-c="">همه</button><?php foreach ($cats as $c): ?><button data-c="<?= h($c) ?>"><?= h($c) ?></button><?php endforeach; ?></div><?php endif; ?>
<div class="grid" id="grid"></div>
<footer>
<?php if ($d['enamad']): ?><div><?= enamad_html($d['enamad']) ?></div><?php endif; ?>
<?php if ($d['contact']['instagram']): ?><a href="https://instagram.com/<?= h(ltrim($d['contact']['instagram'], '@')) ?>" target="_blank" rel="noopener">اینستاگرام</a> · <?php endif; ?>
<?php if ($d['contact']['telegram']): ?><a href="https://t.me/<?= h(ltrim($d['contact']['telegram'], '@')) ?>" target="_blank" rel="noopener">تلگرام</a> · <?php endif; ?>
<div><a href="<?= h($base) ?>/track">پیگیری سفارش</a><?php foreach (['about' => 'درباره‌ی ما', 'contact' => 'تماس با ما', 'rules' => 'قوانین فروشگاه'] as $k => $t) if (shop_page_text($d, $k) !== '') echo ' · <a href="' . h($base . '/' . $k) . '">' . $t . '</a>'; ?></div>
ساخته‌شده با <a href="https://inzo.chat" target="_blank" rel="noopener">اینزو</a> · <a href="#" id="rep">گزارش تخلف</a>
</footer>
</div>
<button class="cartbtn" id="cartbtn"><span id="cartn"></span><span id="cartt"></span></button>
<div class="sheet" id="sheet"><div class="box" id="box"></div></div>
<script>
const S = <?= json_encode($pub, JSON_UNESCAPED_UNICODE | JSON_HEX_TAG | JSON_HEX_AMP) ?>;
const fa = n => String(n).replace(/\d/g, d => '۰۱۲۳۴۵۶۷۸۹'[d]);
const money = n => fa(Number(n).toLocaleString('en-US')) + ' تومان';
const esc = s => String(s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const img = id => S.base + '/i/' + id;
const KEY = 'cart' + S.base;
let cart = []; try { cart = JSON.parse(localStorage.getItem(KEY) || '[]'); } catch (e) {}
const save = () => { try { localStorage.setItem(KEY, JSON.stringify(cart)); } catch (e) {} paintCart(); };
const byId = id => S.products.find(p => p.id === id);
let cat = '';
function paint() {
  const g = document.getElementById('grid');
  const list = S.products.filter(p => !cat || p.cat === cat);
  if (!list.length) { g.innerHTML = '<div class="empty">هنوز محصولی اینجا نیست.</div>'; return; }
  g.innerHTML = list.map(p => `<a class="p" href="${S.base}/p/${encodeURIComponent(p.id)}" data-id="${esc(p.id)}" style="color:inherit;text-decoration:none"><div class="im" style="background-image:url('${p.imgs[0] ? img(p.imgs[0]) : ''}')">${p.soldOut ? '<span class="so">ناموجود</span>' : ''}</div><div class="t"><b>${esc(p.name)}</b><span class="pr">${p.price ? money(p.price) : 'تماس بگیرید'}${p.compare > p.price ? `<s>${fa(Number(p.compare).toLocaleString('en-US'))}</s>` : ''}</span></div></a>`).join('');
}
document.getElementById('grid').onclick = e => { const el = e.target.closest('.p'); if (el) { e.preventDefault(); openP(el.dataset.id); } };
const cats = document.getElementById('cats');
if (cats) cats.onclick = e => { const b = e.target.closest('button'); if (!b) return; cat = b.dataset.c; [...cats.children].forEach(x => x.classList.toggle('on', x === b)); paint(); };
const sheet = document.getElementById('sheet'), box = document.getElementById('box');
const open = html => { box.innerHTML = '<button class="x" onclick="closeS()">✕</button>' + html; sheet.classList.add('on'); box.scrollTop = 0; };
window.closeS = () => sheet.classList.remove('on');
sheet.onclick = e => { if (e.target === sheet) closeS(); };
function left(p, c, s) { if (!p.left || !Object.keys(p.left).length) return 99; return Number(p.left[c + '|' + s] ?? p.left[''] ?? 0); }
function openP(id) {
  const p = byId(id); if (!p) return;
  let c = p.colors.length === 1 ? p.colors[0].name : '', s = p.sizes.length === 1 ? p.sizes[0] : '', q = 1;
  const draw = () => {
    const can = (!p.colors.length || c) && (!p.sizes.length || s) && left(p, c, s) > 0 && p.price > 0;
    open(`${p.imgs.length ? `<div class="gal">${p.imgs.map(i => `<img src="${img(i)}" alt="">`).join('')}</div>` : ''}<h2>${esc(p.name)}</h2><div class="pr">${p.price ? money(p.price) : ''}${p.compare > p.price ? `<s>${fa(Number(p.compare).toLocaleString('en-US'))}</s>` : ''}</div>
      ${p.desc ? `<p class="desc">${esc(p.desc)}</p>` : ''}
      ${p.colors.length ? `<span class="lbl">رنگ</span><div class="opts" id="oc">${p.colors.map(x => `<button data-v="${esc(x.name)}" class="${x.name === c ? 'on' : ''}"><i class="dot" style="background:${x.hex}"></i>${esc(x.name)}</button>`).join('')}</div>` : ''}
      ${p.sizes.length ? `<span class="lbl">سایز</span><div class="opts" id="os">${p.sizes.map(x => `<button data-v="${esc(x)}" class="${x === s ? 'on' : ''}" ${left(p, c, x) <= 0 && (c || !p.colors.length) ? 'disabled' : ''}>${esc(fa(x))}</button>`).join('')}</div>` : ''}
      <span class="lbl">تعداد</span><div class="qty"><button id="qm">−</button><b>${fa(q)}</b><button id="qp">+</button></div>
      <button class="btn" id="add" ${can ? '' : 'disabled'}>${left(p, c, s) <= 0 && (c || !p.colors.length) && (s || !p.sizes.length) ? 'ناموجود' : 'افزودن به سبد'}</button>`);
    const oc = document.getElementById('oc'); if (oc) oc.onclick = e => { const b = e.target.closest('button'); if (b) { c = b.dataset.v; draw(); } };
    const os = document.getElementById('os'); if (os) os.onclick = e => { const b = e.target.closest('button'); if (b && !b.disabled) { s = b.dataset.v; draw(); } };
    document.getElementById('qm').onclick = () => { q = Math.max(1, q - 1); draw(); };
    document.getElementById('qp').onclick = () => { q = Math.min(Math.max(1, Math.min(50, left(p, c, s))), q + 1); draw(); };
    document.getElementById('add').onclick = () => { const k = cart.find(x => x.id === p.id && x.color === c && x.size === s); if (k) k.qty += q; else cart.push({ id: p.id, color: c, size: s, qty: q }); save(); closeS(); };
  };
  draw();
}
function sum() { return cart.reduce((t, x) => t + (byId(x.id)?.price || 0) * x.qty, 0); }
function paintCart() {
  cart = cart.filter(x => byId(x.id));
  const b = document.getElementById('cartbtn'), n = cart.reduce((t, x) => t + x.qty, 0);
  b.style.display = n ? 'flex' : 'none';
  document.getElementById('cartn').textContent = 'سبد خرید · ' + fa(n);
  document.getElementById('cartt').textContent = money(sum());
}
document.getElementById('cartbtn').onclick = () => checkout();
let disc = null;
function totals(shipId) {
  const s = sum(), sh = S.ship.find(x => x.id === shipId);
  const fee = sh ? (S.freeOver > 0 && s >= S.freeOver ? 0 : sh.price) : 0;
  const off = disc ? (disc.percent > 0 ? Math.floor(s * disc.percent / 100) : Math.min(s, disc.amount)) : 0;
  return { s, fee, off, total: Math.max(0, s + fee - off) };
}
function checkout() {
  const ship0 = S.ship[0]?.id || '';
  const pay0 = S.online ? 'online' : S.card ? 'card' : 'cod';
  open(`<h2>سبد خرید</h2><div id="lines"></div>
    ${S.ship.length ? `<span class="lbl">روش ارسال</span><select id="ship">${S.ship.map(x => `<option value="${esc(x.id)}">${esc(x.name)} · ${x.price ? money(x.price) : 'رایگان'}${x.days ? ' · ' + esc(x.days) : ''}</option>`).join('')}</select>` : ''}
    <span class="lbl">کد تخفیف</span><div style="display:flex;gap:8px"><input id="code" style="direction:ltr;text-align:center;text-transform:uppercase"><button class="btn g" id="codeb" style="width:auto;margin:0;padding:0 18px">ثبت</button></div>
    <div id="sum" style="margin-top:10px"></div>
    <span class="lbl">اسم و فامیل</span><input id="name" autocomplete="name">
    <span class="lbl">شماره موبایل</span><input id="phone" inputmode="tel" autocomplete="tel" style="direction:ltr;text-align:right">
    <span class="lbl">آدرس کامل</span><textarea id="address" rows="3" autocomplete="street-address"></textarea>
    <span class="lbl">کد پستی (اختیاری)</span><input id="postal" inputmode="numeric" style="direction:ltr;text-align:right">
    <span class="lbl">توضیح (اختیاری)</span><input id="note">
    <span class="lbl">پرداخت</span><div class="seg">${S.online ? `<label><input type="radio" name="pay" value="online" ${pay0 === 'online' ? 'checked' : ''}>آنلاین</label>` : ''}${S.card ? `<label><input type="radio" name="pay" value="card" ${pay0 === 'card' ? 'checked' : ''}>کارت به کارت</label>` : ''}${S.cod ? `<label><input type="radio" name="pay" value="cod" ${pay0 === 'cod' ? 'checked' : ''}>پرداخت در محل</label>` : ''}</div>
    <div id="cardbox"></div>
    <div class="err" id="err"></div>
    <button class="btn" id="go">ثبت سفارش</button>`);
  const shipEl = document.getElementById('ship');
  const goText = () => payNow() === 'online' ? 'پرداخت و ثبت سفارش' : 'ثبت سفارش';
  const payNow = () => (document.querySelector('input[name=pay]:checked') || {}).value || pay0;
  const draw = () => {
    document.getElementById('lines').innerHTML = cart.map((x, i) => { const p = byId(x.id); return `<div class="row"><span>${esc(p.name)}${x.color ? ' · ' + esc(x.color) : ''}${x.size ? ' · ' + esc(fa(x.size)) : ''}</span><span class="qty"><button data-i="${i}" data-d="-1">−</button>${fa(x.qty)}<button data-i="${i}" data-d="1">+</button></span></div>`; }).join('');
    const t = totals(shipEl ? shipEl.value : '');
    document.getElementById('sum').innerHTML = `<div class="row"><span>جمع</span><span>${money(t.s)}</span></div>${S.ship.length ? `<div class="row"><span>ارسال</span><span>${t.fee ? money(t.fee) : 'رایگان'}</span></div>` : ''}${t.off ? `<div class="row"><span>تخفیف</span><span>−${money(t.off)}</span></div>` : ''}<div class="row" style="border:0;font-weight:700;font-size:16px"><span>قابل پرداخت</span><span>${money(t.total)}</span></div>`;
    document.getElementById('cardbox').innerHTML = payNow() === 'card' && S.card ? `<p class="desc" style="margin:10px 0 0">${money(t.total)} رو به این کارت${S.card.holder ? ' به نام <b>' + esc(S.card.holder) + '</b>' : ''} واریز کن و عکس رسید رو بفرست:</p><div class="cardno" id="cno" title="کپی">${fa(S.card.number.replace(/(\d{4})(?=\d)/g, '$1 '))}</div><span class="lbl">عکس رسید واریز</span><input type="file" id="receipt" accept="image/*">` : '';
    const gb = document.getElementById('go'); if (!gb.disabled) gb.textContent = goText();
    const cno = document.getElementById('cno'); if (cno) cno.onclick = () => { navigator.clipboard?.writeText(S.card.number); cno.style.opacity = .6; setTimeout(() => cno.style.opacity = 1, 300); };
    if (!cart.length) closeS();
  };
  document.getElementById('lines').onclick = e => { const b = e.target.closest('button'); if (!b) return; const x = cart[+b.dataset.i]; x.qty += +b.dataset.d; if (x.qty <= 0) cart.splice(+b.dataset.i, 1); save(); draw(); };
  if (shipEl) shipEl.onchange = draw;
  document.querySelectorAll('input[name=pay]').forEach(r => r.onchange = draw);
  document.getElementById('codeb').onclick = async () => {
    const c = document.getElementById('code').value.trim(); if (!c) { disc = null; draw(); return; }
    const j = await (await fetch(S.base + '/code?c=' + encodeURIComponent(c))).json();
    disc = j.ok ? { code: c, percent: j.percent, amount: j.amount } : null;
    const er = document.getElementById('err'); er.style.display = j.ok ? 'none' : 'block'; er.textContent = j.ok ? '' : 'کد تخفیف درست نیست';
    draw();
  };
  document.getElementById('go').onclick = async () => {
    const er = document.getElementById('err'), go = document.getElementById('go');
    const f = new FormData();
    ['name', 'phone', 'address', 'postal', 'note'].forEach(k => f.append(k, document.getElementById(k).value));
    f.append('items', JSON.stringify(cart)); f.append('ship', shipEl ? shipEl.value : ''); f.append('code', disc ? disc.code : ''); f.append('pay', payNow());
    const r = document.getElementById('receipt'); if (r && r.files[0]) f.append('receipt', r.files[0]);
    go.disabled = true; go.textContent = 'یه لحظه…'; er.style.display = 'none';
    try {
      const res = await fetch(S.base + '/order', { method: 'POST', body: f }); const j = await res.json();
      if (!j.ok) throw new Error(j.error || 'ثبت نشد؛ دوباره امتحان کن');
      if (j.pay && /^https:\/\//.test(j.pay)) { try { sessionStorage.setItem('paying' + S.base, j.code); } catch (e) {} go.textContent = 'رفتن به صفحه‌ی بانک…'; location.href = j.pay; return; }
      cart = []; save(); disc = null;
      open(`<div class="ok"><div class="ic">✓</div><h2>سفارشت ثبت شد</h2><p class="desc">کد سفارش: <b style="direction:ltr;display:inline-block">${esc(j.code)}</b><br>${payNow() === 'card' ? 'فروشگاه رسیدت رو بررسی می‌کنه و برات می‌فرسته.' : 'فروشگاه برای هماهنگی باهات تماس می‌گیره.'}</p><button class="btn" onclick="closeS()">باشه</button></div>`);
    } catch (e) { er.textContent = e.message; er.style.display = 'block'; go.disabled = false; go.textContent = goText(); }
  };
  draw();
}
document.getElementById('rep').onclick = e => {
  e.preventDefault();
  open(`<h2>گزارش تخلف</h2><p class="desc">اگه این فروشگاه کالای غیرمجاز می‌فروشه، کلاهبرداری کرده یا خودش رو جای کس دیگه‌ای جا زده، به تیم اینزو بگو. گزارشت رو بررسی می‌کنیم.</p>
    <span class="lbl">دلیل</span><select id="rw"><option value="">انتخاب کن</option><option value="scam">کلاهبرداری / پول گرفته و نفرستاده</option><option value="banned">کالای ممنوع یا غیرمجاز</option><option value="fake">جعل نام یا نشان یه برند/شخص دیگه</option><option value="other">یه چیز دیگه</option></select>
    <span class="lbl">توضیح</span><textarea id="rt" rows="4"></textarea>
    <span class="lbl">راه تماس با تو (اختیاری)</span><input id="rc">
    <div class="err" id="re"></div><button class="btn" id="rgo">فرستادن گزارش</button>`);
  document.getElementById('rgo').onclick = async () => {
    const f = new FormData(); f.append('why', document.getElementById('rw').value); f.append('text', document.getElementById('rt').value); f.append('contact', document.getElementById('rc').value);
    const j = await (await fetch(S.base + '/report', { method: 'POST', body: f })).json().catch(() => ({}));
    if (j.ok) open('<div class="ok"><div class="ic">✓</div><h2>گزارشت رسید</h2><p class="desc">ممنون؛ تیم اینزو بررسیش می‌کنه.</p><button class="btn" onclick="closeS()">باشه</button></div>');
    else { const er = document.getElementById('re'); er.textContent = j.error || 'نرسید؛ دوباره امتحان کن'; er.style.display = 'block'; }
  };
};
paint(); paintCart();
// back from the bank's page with the browser's own button: a fresh page, not a stuck one
window.addEventListener('pageshow', e => { if (e.persisted) location.reload(); });
const want = new URLSearchParams(location.search).get('p'); if (want && byId(want)) openP(want);
</script>
</body>
</html>
