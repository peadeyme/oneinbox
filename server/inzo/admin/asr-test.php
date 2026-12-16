<?php
declare(strict_types=1);

/* admin.inzochat.ir/asr-test.php — V9 test: AvalAI's audio model on Shenava's held-out clips.
   Owner only (api.php checks the session). Clips: storage/asrtest/ (uploaded by hand). */

$nonce = base64_encode(random_bytes(12));
header('Content-Type: text/html; charset=utf-8');
header('X-Content-Type-Options: nosniff');
header('X-Frame-Options: DENY');
header('Referrer-Policy: no-referrer');
header('Cache-Control: no-store');
header("Content-Security-Policy: default-src 'self'; script-src 'nonce-$nonce'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'");
?><!doctype html>
<html lang="fa" dir="rtl">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>تست گوش دوم</title>
<style>
body{font-family:Vazirmatn,Tahoma,sans-serif;margin:24px;color:#17151C;background:#F6F5F8}
.card{background:#fff;border:1px solid #E7E4EC;border-radius:14px;padding:16px;margin-bottom:14px}
button,input{font:inherit}button{height:38px;padding:0 16px;border-radius:10px;border:0;background:#5B45D6;color:#fff;cursor:pointer}
table{width:100%;border-collapse:collapse;font-size:13.5px}td,th{padding:6px 8px;border-bottom:1px solid #EEE;text-align:right;vertical-align:top}
.bad{color:#C2342E}.ok{color:#1E8E5A}.big{font-size:28px;font-weight:700}.sub{color:#6B6775;font-size:13px}
</style></head>
<body>
<div class="card">
  <b>تست گوش دوم (V9)</b>
  <div class="sub">صداهای کنار گذاشته‌شده‌ی «زن۲» (۹۷ جمله) به مدل صوتی AvalAI داده می‌شه و خطاش با شنوا مقایسه می‌شه. شنوای جدید روی همین صداها: <b>۵٫۰۳٪</b> خطا.</div>
  <div style="margin-top:10px;display:flex;gap:8px;align-items:center">
    مدل: <input id="model" value="gpt-4o-mini-transcribe" list="models" style="height:34px;width:220px;direction:ltr;padding:0 8px;border:1px solid #DDD;border-radius:8px">
    <datalist id="models"><option value="gpt-4o-mini-transcribe"><option value="gpt-transcribe"><option value="gpt-audio-mini-2025-10-06"><option value="gpt-audio-1.5"></datalist>
    <button id="go">شروع</button>
  </div>
</div>
<div class="card" style="display:flex;gap:32px;flex-wrap:wrap">
  <div><div class="sub">خطای کلمه (WER)</div><div class="big" id="wer">—</div></div>
  <div><div class="sub">جمله‌ی کاملاً درست</div><div class="big" id="exact">—</div></div>
  <div><div class="sub">زمان میانگین هر جمله</div><div class="big" id="ms">—</div></div>
  <div><div class="sub">پیشرفت</div><div class="big" id="prog">—</div></div>
  <div><div class="sub">توکن (صدا / کل ورودی / خروجی)</div><div class="big" id="tok" style="font-size:18px">—</div></div>
</div>
<div class="card"><table><thead><tr><th>#</th><th>درست</th><th>شنیده</th><th>خطا</th><th>ms</th></tr></thead><tbody id="rows"></tbody></table></div>
<script nonce="<?= htmlspecialchars($nonce) ?>">
const fa = n => String(n).replace(/\d/g, d => '۰۱۲۳۴۵۶۷۸۹'[d]);
// the same normalisation as the training scripts (common.py norm)
function norm(s) {
  s = (s || '').replace(/ي/g, 'ی').replace(/ك/g, 'ک').replace(/‌/g, ' ');
  s = s.replace(/[.،,!?؟«»:;"'()\-]/g, ' ').replace(/[0-9]/g, d => '۰۱۲۳۴۵۶۷۸۹'[d]);
  return s.replace(/\s+/g, ' ').trim();
}
function edits(a, b) {
  const d = Array.from({length: a.length + 1}, (_, i) => [i]);
  for (let j = 1; j <= b.length; j++) d[0][j] = j;
  for (let i = 1; i <= a.length; i++) for (let j = 1; j <= b.length; j++)
    d[i][j] = Math.min(d[i-1][j] + 1, d[i][j-1] + 1, d[i-1][j-1] + (a[i-1] === b[j-1] ? 0 : 1));
  return d[a.length][b.length];
}
function cell(tr, text, cls) { const td = document.createElement('td'); td.textContent = text; if (cls) td.className = cls; tr.appendChild(td); }
let running = false;
document.getElementById('go').onclick = async () => {
  if (running) return;
  running = true;
  const model = document.getElementById('model').value.trim();
  const rows = document.getElementById('rows'); rows.textContent = '';
  let words = 0, errs = 0, exact = 0, done = 0, msSum = 0, aTok = 0, iTok = 0, oTok = 0, failRun = 0;
  for (let i = 0; ; i++) {
    let j;
    try {
      const r = await fetch('api.php?r=asrTest', {method: 'POST', credentials: 'same-origin', headers: {'Content-Type': 'application/json', 'X-Inzo': '1'}, body: JSON.stringify({i, model})});
      j = await r.json();
      if (!r.ok) { alert(j.error || ('خطا ' + r.status)); break; }
    } catch (e) { alert('اتصال قطع شد'); break; }
    if (j.done) break;
    const ref = norm(j.ref).split(' ').filter(Boolean), hyp = norm(j.hyp || '').split(' ').filter(Boolean);
    const e = j.err ? ref.length : edits(ref, hyp);
    words += ref.length; errs += e; done++; msSum += j.ms || 0;
    aTok += j.audioIn || 0; iTok += j.in || 0; oTok += j.out || 0;
    if (!j.err && e === 0) exact++;
    failRun = j.err ? failRun + 1 : 0;
    const tr = document.createElement('tr');
    cell(tr, fa(i + 1)); cell(tr, j.ref); cell(tr, j.err ? j.err : j.hyp, e ? 'bad' : 'ok'); cell(tr, fa(e)); cell(tr, fa(j.ms || 0));
    rows.appendChild(tr);
    document.getElementById('wer').textContent = fa((100 * errs / Math.max(1, words)).toFixed(2)) + '٪';
    document.getElementById('exact').textContent = fa(exact) + ' از ' + fa(done);
    document.getElementById('ms').textContent = fa(Math.round(msSum / done)) + ' ms';
    document.getElementById('prog').textContent = fa(done) + ' / ' + fa(j.n);
    document.getElementById('tok').textContent = fa(aTok) + ' / ' + fa(iTok) + ' / ' + fa(oTok);
    if (failRun >= 3) { alert('سه خطای پشت سر هم: تست متوقف شد'); break; }
  }
  running = false;
};
</script>
</body></html>
