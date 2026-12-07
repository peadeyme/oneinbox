<?php
declare(strict_types=1);

/* Shared look for pay.inzochat.ir and admin.inzochat.ir (RTL, Vazirmatn, Inzo purple). */

function page_head(string $title, string $extraCss = ''): void
{
    header('Content-Type: text/html; charset=utf-8');
    header('X-Content-Type-Options: nosniff');
    header('Referrer-Policy: no-referrer');
    echo '<!doctype html><html lang="fa" dir="rtl"><head><meta charset="utf-8">';
    echo '<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">';
    echo '<meta name="robots" content="noindex">';
    echo '<title>' . h($title) . '</title>';
    echo '<link rel="icon" href="assets/icon.png">';
    echo '<style>' . base_css() . $extraCss . '</style></head><body>';
}

function page_foot(): void
{
    // eNamad trust seal (registered for inzochat.ir); the payment gateway requires it on our pages.
    echo '<div style="text-align:center;margin:28px 0 20px"><a referrerpolicy="origin" target="_blank" href="https://trustseal.enamad.ir/?id=9138892&amp;Code=K6UyHuyn07lg3h3mQqln69ZP7XX1uAwF"><img referrerpolicy="origin" src="https://trustseal.enamad.ir/logo.aspx?id=9138892&amp;Code=K6UyHuyn07lg3h3mQqln69ZP7XX1uAwF" alt="" style="cursor:pointer;width:80px;height:auto" code="K6UyHuyn07lg3h3mQqln69ZP7XX1uAwF"></a></div>';
    echo '</body></html>';
}

function base_css(): string
{
    return <<<CSS
@font-face{font-family:Vazirmatn;src:url(assets/Vazirmatn-Regular.ttf);font-weight:400}
@font-face{font-family:Vazirmatn;src:url(assets/Vazirmatn-Bold.ttf);font-weight:700}
:root{--accent:#4F3BD8;--accent-soft:#EEEBFF;--ink:#17171C;--sub:#6E6E78;--line:#E6E6EC;--bg:#F4F4F7;--card:#fff;--green:#1E9E55;--green-bg:#E7F7EE;--red:#E5484D;--red-bg:#FDECEC;--amber:#B26B00;--amber-bg:#FFF4E0}
@media (prefers-color-scheme:dark){:root{--accent:#8B7CFF;--accent-soft:#25223A;--ink:#F2F2F5;--sub:#9A9AA5;--line:#2A2A31;--bg:#0E0E11;--card:#1A1A1F;--green-bg:#10291C;--red-bg:#2E1517;--amber-bg:#2E2412}}
*{box-sizing:border-box}
html,body{margin:0;background:var(--bg);color:var(--ink);font-family:Vazirmatn,Tahoma,sans-serif;-webkit-font-smoothing:antialiased}
a{color:var(--accent);text-decoration:none}
.ltr{direction:ltr;unicode-bidi:isolate;display:inline-block}
.card{background:var(--card);border-radius:20px;padding:20px;box-shadow:0 1px 0 rgba(0,0,0,.03)}
.btn{display:block;width:100%;border:0;border-radius:15px;padding:15px 18px;font:700 16px Vazirmatn,sans-serif;background:var(--accent);color:#fff;cursor:pointer;text-align:center}
.btn.ghost{background:var(--accent-soft);color:var(--accent)}
.btn.small{display:inline-block;width:auto;padding:8px 14px;font-size:13.5px;border-radius:11px}
.btn.danger{background:var(--red-bg);color:var(--red)}
.muted{color:var(--sub)}
.pill{display:inline-block;padding:3px 10px;border-radius:20px;font-size:12.5px;font-weight:700}
.pill.green{background:var(--green-bg);color:var(--green)}.pill.red{background:var(--red-bg);color:var(--red)}
.pill.amber{background:var(--amber-bg);color:var(--amber)}.pill.purple{background:var(--accent-soft);color:var(--accent)}
input,select,textarea{font:15px Vazirmatn,sans-serif;color:var(--ink);background:var(--bg);border:1px solid var(--line);border-radius:12px;padding:11px 13px;width:100%}
input:focus,select:focus,textarea:focus{outline:2px solid var(--accent);border-color:transparent}
label{display:block;font-size:13px;color:var(--sub);margin:12px 2px 6px}
CSS;
}
