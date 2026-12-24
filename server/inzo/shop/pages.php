<?php
declare(strict_types=1);

/*
 * A shop's other pages (included by shop/index.php, which has found the shop):
 *   /p/<id>   one product (its own address, for links and search engines; «خرید» opens it in the shop)
 *   /about /contact /rules   what the seller wrote (eNamad asks for these)
 *   /track    where's my order (code + the phone it was placed with)
 * Variables from index.php: $d, $sub, $prefix, $scheme, $host, $sec, $parts.
 */

$name = $d['name'] !== '' ? $d['name'] : $sub;
$acc = $d['accent'];
$root = shop_abs($scheme, $host, $prefix);
$title = '';
$desc = '';
$body = '';
$ld = null;
$img = null;

$para = fn(string $t) => nl2br(h($t));

if ($sec === 'p') {
    $p = null;
    foreach ($d['products'] as $x) if ($x['id'] === rawurldecode((string)$parts[2])) $p = $x;
    if (!$p) shop_404();
    $title = $p['name'] . ' · ' . $name;
    $desc = mb_substr(preg_replace('/\s+/u', ' ', $p['desc'] ?: $p['name']), 0, 160);
    $img = $p['imgs'][0] ?? null;
    $sold = $p['stock'] && array_sum(array_map('intval', $p['stock'])) <= 0;
    $body = ($p['imgs'] ? '<div class="gal">' . implode('', array_map(fn($i) => '<img src="' . h($prefix . '/i/' . $i) . '" alt="' . h($p['name']) . '">', $p['imgs'])) . '</div>' : '')
        . '<h1>' . h($p['name']) . '</h1>'
        . '<div class="pr">' . ($p['price'] ? h(money_fa((int)$p['price'])) : '') . ($p['compare'] > $p['price'] ? ' <s>' . h(fa_digits(number_format((int)$p['compare']))) . '</s>' : '') . '</div>'
        . ($p['colors'] ? '<p class="sub">رنگ‌ها: ' . h(implode('، ', array_column($p['colors'], 'name'))) . '</p>' : '')
        . ($p['sizes'] ? '<p class="sub">سایزها: ' . h(fa_digits(implode('، ', $p['sizes']))) . '</p>' : '')
        . ($p['desc'] ? '<p class="txt">' . $para($p['desc']) . '</p>' : '')
        . '<a class="btn" href="' . h($prefix . '/?p=' . rawurlencode($p['id'])) . '">' . ($sold ? 'ناموجود · دیدن فروشگاه' : 'انتخاب و خرید') . '</a>';
    $ld = ['@context' => 'https://schema.org', '@type' => 'Product', 'name' => $p['name'], 'description' => $desc, 'url' => $root . '/p/' . rawurlencode($p['id'])]
        + ($p['imgs'] ? ['image' => array_map(fn($i) => $root . '/i/' . $i, $p['imgs'])] : [])
        + ($p['price'] ? ['offers' => ['@type' => 'Offer', 'price' => (string)((int)$p['price'] * 10), 'priceCurrency' => 'IRR',
            'availability' => $sold ? 'https://schema.org/OutOfStock' : 'https://schema.org/InStock', 'seller' => ['@type' => 'Organization', 'name' => $name]]] : []);
} elseif ($sec === 'track') {
    $title = 'پیگیری سفارش · ' . $name;
    $body = '<h1>پیگیری سفارش</h1><p class="sub">کد سفارشی که بعد از خرید دیدی و شماره موبایلی که باهاش سفارش دادی رو بنویس.</p>'
        . '<label>کد سفارش</label><input id="c" style="direction:ltr;text-align:center;text-transform:uppercase" autocomplete="off">'
        . '<label>شماره موبایل</label><input id="m" inputmode="tel" style="direction:ltr;text-align:right">'
        . '<button class="btn" id="go">پیگیری</button><div id="out"></div>'
        . '<script>const fa=n=>String(n).replace(/\d/g,d=>"۰۱۲۳۴۵۶۷۸۹"[d]);const esc=s=>String(s).replace(/[&<>"\']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;","\"":"&quot;","\'":"&#39;"}[c]));'
        . 'document.getElementById("go").onclick=async()=>{const f=new FormData();f.append("code",document.getElementById("c").value);f.append("phone",document.getElementById("m").value);'
        . 'const o=document.getElementById("out");o.innerHTML="<p class=sub>یه لحظه…</p>";const j=await(await fetch(' . json_encode($prefix . '/track') . ',{method:"POST",body:f})).json().catch(()=>({}));'
        . 'o.innerHTML=j.ok?`<div class="st"><b>${esc(j.label)}</b>${j.track?`<p>کد رهگیری مرسوله: <b style="direction:ltr;display:inline-block">${esc(j.track)}</b></p>`:""}<p class="sub">آخرین تغییر: ${fa(new Date(j.at).toLocaleDateString("fa-IR"))}</p></div>`:`<p class="er">${esc(j.error||"پیدا نشد")}</p>`;};</script>';
} elseif ($sec === 'paid') {
    // index.php asked the gateway: $payState is 'paid', 'fail' or 'wait'
    $title = 'نتیجه‌ی پرداخت · ' . $name;
    $cb = '<b style="direction:ltr;display:inline-block">' . h($payCode) . '</b>';
    $body = match ($payState) {
        'paid' => '<div class="st" style="text-align:center"><h1>پرداختت انجام شد ✅</h1><p>کد سفارش: ' . $cb . '</p><p class="sub">فروشگاه سفارشت رو دید و آماده‌ش می‌کنه. این کد رو نگه دار؛ باهاش از «پیگیری سفارش» وضعیتش رو می‌بینی.</p></div>'
            . '<a class="btn" href="' . h($prefix . '/track') . '">پیگیری سفارش</a><script>try{localStorage.removeItem(' . json_encode('cart' . $prefix, JSON_HEX_TAG) . ')}catch(e){}</script>',
        'wait' => '<div class="st" style="text-align:center"><h1>در حال بررسی پرداخت</h1><p>کد سفارش: ' . $cb . '</p><p class="sub">بانک هنوز جواب نهایی رو نداده. تا نیم ساعت دیگه مشخص می‌شه؛ دوباره پرداخت نکن. اگه ثبت نشه، پولت خودش به حسابت برمی‌گرده.</p></div>'
            . '<a class="btn" href="">دوباره ببین</a>',
        default => '<div class="st" style="text-align:center"><h1 class="er">پرداخت انجام نشد</h1><p class="sub">سفارشی ثبت نشد. اگه پولی از حسابت کم شده، بانک حداکثر تا ۷۲ ساعت برمی‌گردونه. سبد خریدت هنوز هست.</p></div>'
            . '<a class="btn" href="' . h($prefix . '/') . '">برگشت به فروشگاه</a>',
    };
} else {
    $t = shop_page_text($d, $sec);
    if ($t === '') shop_404();
    $heads = ['about' => 'درباره‌ی ما', 'contact' => 'تماس با ما', 'rules' => 'قوانین فروشگاه'];
    $title = $heads[$sec] . ' · ' . $name;
    $desc = mb_substr(preg_replace('/\s+/u', ' ', $t), 0, 160);
    if ($sec === 'contact') {
        $pg = $d['pages'];
        $body = '<h1>تماس با ما</h1>'
            . (!empty($pg['phone']) ? '<p class="row"><span>تلفن</span><a href="tel:' . h(preg_replace('/[^\d+]/', '', strtr($pg['phone'], ['۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9']))) . '" style="direction:ltr">' . h($pg['phone']) . '</a></p>' : '')
            . (!empty($pg['email']) ? '<p class="row"><span>ایمیل</span><a href="mailto:' . h($pg['email']) . '" style="direction:ltr">' . h($pg['email']) . '</a></p>' : '')
            . (!empty($pg['address']) ? '<p class="row"><span>آدرس</span><span>' . $para($pg['address']) . '</span></p>' : '')
            . ($d['contact']['instagram'] ? '<p class="row"><span>اینستاگرام</span><a href="https://instagram.com/' . h(ltrim($d['contact']['instagram'], '@')) . '" rel="noopener" target="_blank" style="direction:ltr">@' . h(ltrim($d['contact']['instagram'], '@')) . '</a></p>' : '');
    } else {
        $body = '<h1>' . $heads[$sec] . '</h1><p class="txt">' . $para($t) . '</p>';
    }
}

header('Content-Type: text/html; charset=utf-8');
header('X-Content-Type-Options: nosniff');
header("Content-Security-Policy: default-src 'self'; img-src 'self' https://trustseal.enamad.ir data:; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'; connect-src 'self'; font-src 'self'; frame-ancestors 'none'");
if ($sec === 'track' || $sec === 'paid') header('X-Robots-Tag: noindex');
if ($sec === 'paid') header('Cache-Control: no-store');
if ($sec === 'paid') header('Referrer-Policy: no-referrer');
?><!doctype html>
<html lang="fa" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title><?= h($title) ?></title>
<?php if ($desc !== ''): ?><meta name="description" content="<?= h($desc) ?>"><meta property="og:description" content="<?= h($desc) ?>"><?php endif; ?>
<meta property="og:title" content="<?= h($title) ?>">
<link rel="canonical" href="<?= h($root . '/' . implode('/', array_map('rawurlencode', array_slice($parts, 1)))) ?>">
<?php if ($img || $d['logo']): ?><meta property="og:image" content="<?= h($root . '/i/' . ($img ?: $d['logo'])) ?>"><?php endif; ?>
<?php if ($d['logo']): ?><link rel="icon" href="<?= h($prefix . '/i/' . $d['logo']) ?>"><?php endif; ?>
<?php if ($ld): ?><script type="application/ld+json"><?= json_encode($ld, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_HEX_TAG) ?></script><?php endif; ?>
<meta name="theme-color" content="<?= h($acc) ?>">
<style>
@font-face{font-family:V;src:url(/assets/Vazirmatn-Regular.ttf);font-weight:400;font-display:swap}
@font-face{font-family:V;src:url(/assets/Vazirmatn-Bold.ttf);font-weight:700;font-display:swap}
:root{--a:<?= h($acc) ?>;--ink:#16161b;--sub:#6e6e78;--line:#e8e8ee;--bg:#f6f6f9;--card:#fff;--soft:color-mix(in srgb,var(--a) 12%,#fff)}
@media (prefers-color-scheme:dark){:root{--ink:#f2f2f5;--sub:#9a9aa5;--line:#2a2a31;--bg:#0e0e11;--card:#18181d;--soft:color-mix(in srgb,var(--a) 22%,#18181d)}}
*{box-sizing:border-box}html,body{margin:0;background:var(--bg);color:var(--ink);font-family:V,Tahoma,sans-serif}
.wrap{max-width:720px;margin:0 auto;padding:0 16px 60px}
.top{display:flex;align-items:center;gap:10px;padding:18px 0;color:inherit;text-decoration:none;font-weight:700}
.top img,.top i{width:38px;height:38px;border-radius:12px;object-fit:cover;background:var(--a);color:#fff;display:flex;align-items:center;justify-content:center;font-style:normal}
.card{background:var(--card);border-radius:22px;padding:18px}
h1{font-size:21px;margin:6px 0 10px}.sub{color:var(--sub);font-size:14px;line-height:1.9}.txt{line-height:2.05;font-size:15px}
.pr{font-weight:700;color:var(--a);font-size:17px}.pr s{color:var(--sub);font-weight:400;font-size:13px}
.gal{display:flex;overflow-x:auto;scroll-snap-type:x mandatory;gap:8px;margin-bottom:12px}.gal img{width:100%;flex:0 0 100%;aspect-ratio:1;object-fit:cover;border-radius:16px;scroll-snap-align:center}
.btn{display:block;text-align:center;border:0;border-radius:15px;padding:14px;font:inherit;font-weight:700;font-size:16px;background:var(--a);color:#fff;cursor:pointer;margin-top:16px;text-decoration:none;width:100%}
label{display:block;font-size:13px;color:var(--sub);margin:14px 2px 6px}
input{width:100%;background:var(--bg);border:1px solid var(--line);border-radius:12px;padding:11px 13px;font:inherit;font-size:15px;color:inherit}
.row{display:flex;justify-content:space-between;gap:12px;border-bottom:1px solid var(--line);padding:11px 0;margin:0}.row span:first-child{color:var(--sub)}.row a{color:var(--a)}
.st{background:var(--soft);border-radius:14px;padding:14px;margin-top:14px}.st p{margin:6px 0 0}.er{color:#c0392b}
footer{text-align:center;color:var(--sub);font-size:12.5px;padding:18px 0;line-height:2}footer a{color:var(--sub)}
</style>
</head>
<body>
<div class="wrap">
<a class="top" href="<?= h($prefix . '/') ?>"><?php if ($d['logo']): ?><img src="<?= h($prefix . '/i/' . $d['logo']) ?>" alt=""><?php else: ?><i><?= h(mb_substr($name, 0, 1)) ?></i><?php endif; ?><?= h($name) ?></a>
<div class="card"><?= $body ?></div>
<footer>
<?php if ($d['enamad']): ?><div><?= enamad_html($d['enamad']) ?></div><?php endif; ?>
<a href="<?= h($prefix . '/') ?>">فروشگاه</a> · <a href="<?= h($prefix . '/track') ?>">پیگیری سفارش</a><?php foreach (['about' => 'درباره‌ی ما', 'contact' => 'تماس با ما', 'rules' => 'قوانین فروشگاه'] as $k => $t) if (shop_page_text($d, $k) !== '') echo ' · <a href="' . h($prefix . '/' . $k) . '">' . $t . '</a>'; ?>
<br>ساخته‌شده با <a href="https://inzo.chat" target="_blank" rel="noopener">اینزو</a>
</footer>
</div>
</body>
</html>
