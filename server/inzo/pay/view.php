<?php
declare(strict_types=1);

/* The three screens of the payment page: summary, done, message. */

function pay_css(): string
{
    return <<<CSS
body{min-height:100vh;display:flex;align-items:center;justify-content:center;padding:24px 16px}
.wrap{width:100%;max-width:420px}
.brand{display:flex;align-items:center;gap:10px;justify-content:center;margin-bottom:18px}
.brand img{width:44px;height:44px;border-radius:12px}
.brand b{font-size:22px}
.row{display:flex;justify-content:space-between;align-items:center;padding:12px 0;border-bottom:1px solid var(--line)}
.row:last-child{border-bottom:0}
.total{font-size:22px;font-weight:700}
.icon{width:72px;height:72px;border-radius:50%;display:flex;align-items:center;justify-content:center;margin:4px auto 14px;font-size:36px}
.icon.green{background:var(--green-bg);color:var(--green)}.icon.red{background:var(--red-bg);color:var(--red)}.icon.amber{background:var(--amber-bg);color:var(--amber)}
.secure{display:flex;gap:6px;align-items:center;justify-content:center;font-size:12.5px;margin-top:12px}
.err{background:var(--red-bg);color:var(--red);border-radius:12px;padding:10px 12px;font-size:14px;margin-bottom:12px}
h1{font-size:20px;margin:0 0 6px;text-align:center}
.ok{background:var(--green-bg);color:var(--green);border-radius:12px;padding:10px 12px;font-size:14px;margin-bottom:12px}
.coupon{display:flex;gap:8px;margin-top:14px}.coupon input{flex:1;direction:ltr;text-align:center;text-transform:uppercase}.coupon .btn{width:auto;padding:0 18px}
.pill-ok{background:var(--green-bg);color:var(--green);padding:3px 10px;border-radius:20px;font-weight:700;font-size:13px}
p.center{text-align:center;margin:0 0 18px;line-height:1.9}
CSS;
}

function pay_brand(): void
{
    echo '<div class="brand"><img src="assets/icon.png" alt=""><b class="ltr">Inzo</b></div>';
}

function mask_phone(string $p): string
{
    return strlen($p) === 11 ? substr($p, 0, 4) . '***' . substr($p, 8) : $p;
}

/** inzo://paid?item=m6&ref=...&status=ok — what the app listens for. */
function back_link(array $c, string $status): string
{
    return cfg('app_scheme', 'inzo') . '://paid?' . http_build_query(['item' => $c['item'], 'ref' => (string)($c['ref_id'] ?? ''), 'status' => $status, 't' => $c['token']]);
}

function pay_summary(array $c, array $it, array $u, ?string $error, ?string $notice = null): void
{
    page_head('پرداخت · Inzo', pay_css());
    echo '<div class="wrap">';
    pay_brand();
    echo '<div class="card">';
    if ($error) echo '<div class="err">' . h($error) . '</div>';
    if ($notice) echo '<div class="ok">' . h($notice) . '</div>';
    echo '<div class="row"><span class="muted">خرید</span><b>' . h($it['title']) . '</b></div>';
    if ($it['months'] > 0) {
        echo '<div class="row"><span class="muted">پیام هوش مصنوعی</span><span>' . fa_digits(number_format($it['ai_month'])) . ' در ماه</span></div>';
    }
    echo '<div class="row"><span class="muted">حساب</span><span class="ltr">' . h(fa_digits(mask_phone((string)$u['phone']))) . '</span></div>';
    if (empty($c['coupon']) && ($it['list'] ?? $it['price']) > $c['amount']) {
        echo '<div class="row"><span class="muted">قیمت</span><s class="muted">' . money_fa((int)$it['list']) . '</s></div>';
        echo '<div class="row"><span class="muted">تخفیف ویژه</span><span class="pill-ok">' . fa_digits((string)round(100 - $c['amount'] * 100 / $it['list'])) . '٪</span></div>';
    }
    if (!empty($c['coupon'])) {
        echo '<div class="row"><span class="muted">قیمت</span><s class="muted">' . money_fa((int)($c['list_price'] ?: $it['price'])) . '</s></div>';
        echo '<div class="row"><span class="muted">کد تخفیف</span><span class="pill-ok ltr">' . h((string)$c['coupon']) . '</span></div>';
    }
    echo '<div class="row"><span class="muted">مبلغ</span><span class="total">' . money_fa((int)$c['amount']) . '</span></div>';
    echo '<form method="post" class="coupon"><input type="hidden" name="t" value="' . h($c['token']) . '">';
    echo '<input name="coupon" placeholder="کد تخفیف داری؟" value="' . h((string)($c['coupon'] ?? '')) . '" class="ltr-input" autocomplete="off"><button type="submit" class="btn ghost">اعمال</button></form>';
    echo '<form method="post" style="margin-top:16px"><input type="hidden" name="t" value="' . h($c['token']) . '">';
    echo '<button class="btn" type="submit">پرداخت با زرین‌پال</button></form>';
    if (cfg('zarinpal_sandbox', true)) echo '<p class="secure" style="color:var(--amber)">حالت آزمایشی — پولی کم نمی‌شود</p>';
    echo '<div class="secure muted">🔒 پرداخت امن از طریق درگاه شاپرکی زرین‌پال</div>';
    echo '</div></div>';
    page_foot();
}

function pay_done(array $c, array $it): void
{
    $link = back_link($c, 'ok');
    page_head('پرداخت موفق · Inzo', pay_css());
    echo '<div class="wrap">';
    pay_brand();
    echo '<div class="card"><div class="icon green">✓</div><h1>پرداخت انجام شد</h1>';
    echo '<p class="center muted">' . h($it['title']) . ' روی حسابت فعال شد.';
    if (!empty($c['ref_id'])) echo '<br>کد پیگیری: <span class="ltr">' . h(fa_digits((string)$c['ref_id'])) . '</span>';
    echo '</p><a class="btn" href="' . h($link) . '">برگشت به Inzo</a></div></div>';
    // back to the app by itself
    echo '<script>setTimeout(function(){location.href=' . json_encode($link) . '},1200)</script>';
    page_foot();
}

function pay_message(string $title, string $text, string $tone, ?string $link = null): void
{
    page_head($title . ' · Inzo', pay_css());
    echo '<div class="wrap">';
    pay_brand();
    $icon = $tone === 'green' ? '✓' : ($tone === 'amber' ? '!' : '✕');
    echo '<div class="card"><div class="icon ' . h($tone) . '">' . $icon . '</div><h1>' . h($title) . '</h1>';
    echo '<p class="center muted">' . h($text) . '</p>';
    if ($link) echo '<a class="btn" href="' . h($link) . '">برگشت به Inzo</a>';
    echo '</div></div>';
    page_foot();
}
