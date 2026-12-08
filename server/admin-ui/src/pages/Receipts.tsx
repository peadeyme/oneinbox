// Card-to-card receipts (0.51): the buyer uploads a receipt on the website; approve = the purchase is applied.
import { useState } from 'react';
import { call } from '../api';
import type { Admin } from '../api/types';
import { useQuery, useAction } from '../lib/hooks';
import { Kpi, Modal, Skel } from '../components/ui';
import { openUser } from '../lib/bus';
import { ago, fa, jdate, toman } from '../lib/format';

type Receipt = {
  id: number; at: number; userId: string; phone: string; item: string; amount: number; last4: string; time: string;
  status: 'open' | 'approved' | 'rejected'; reason: string; decidedBy: string | null; decidedAt: number | null;
};
const ST: Record<string, [string, string]> = { open: ['منتظر بررسی', 'p-warn'], approved: ['تأیید شد', 'p-good'], rejected: ['رد شد', 'p-bad'] };

export default function Receipts({ me }: { me: Admin }) {
  const { data: d, error } = useQuery(() => call<any>('receipts'), []);
  const [open, setOpen] = useState<Receipt | null>(null);
  const [edit, setEdit] = useState(false);
  if (error) return <div className="card bad">{error}</div>;
  if (!d) return <Skel h={300} />;
  const list: Receipt[] = d.list;
  const approved = list.filter((x) => x.status === 'approved');
  return (
    <>
      <div className="top">
        <div><h1>رسیدهای کارت‌به‌کارت</h1><div className="sub small">خریدار روی سایت رسید رو آپلود می‌کنه؛ با «تأیید»، خریدش همون لحظه فعال می‌شه و خبرش توی اپ و ربات تلگرام بهش می‌رسه</div></div>
        {me.role === 'owner' && <button className="btn" onClick={() => setEdit(true)}>تنظیم کارت</button>}
      </div>
      {!d.ready && <div className="card small" style={{ borderColor: 'var(--warn, #b26b00)' }}>کارت‌به‌کارت روی سایت خاموشه. {me.role === 'owner' ? 'از «تنظیم کارت» شماره کارت و نام صاحبش رو بذار و روشنش کن.' : 'مدیر کل باید روشنش کنه.'}</div>}
      <div className="grid kpis">
        <Kpi label="منتظر بررسی" value={fa(d.open)} unit="رسید" money={false} />
        <Kpi label="تأییدشده (اخیر)" value={toman(approved.reduce((a, x) => a + x.amount, 0))} unit={`تومان · ${fa(approved.length)} رسید`} money={false} />
        <Kpi label="۴ رقم آخر کارت اینزو" value={d.settings.card ? fa(d.settings.card.slice(-4)) : '—'} unit={d.settings.holder ? `به نام ${d.settings.holder}` : 'تنظیم نشده'} money={false} />
      </div>
      <div className="card flush">
        {list.length === 0 ? <div className="empty small sub" style={{ padding: 16 }}>هنوز رسیدی نیومده.</div> : (
          <div className="tw"><table className="t">
            <thead><tr><th>کی</th><th>حساب</th><th>خرید</th><th>مبلغ</th><th>کارت خریدار</th><th>وضعیت</th><th /></tr></thead>
            <tbody>{list.map((r) => (
              <tr key={r.id} className="click" onClick={() => setOpen(r)}>
                <td className="tiny">{ago(r.at)}</td>
                <td className="ltr small" onClick={(e) => { e.stopPropagation(); openUser(r.userId); }}>{fa(r.phone)}</td>
                <td className="small">{r.item}</td>
                <td className="num">{toman(r.amount)}</td>
                <td className="ltr small">****{fa(r.last4)}{r.time && <span className="sub"> · {fa(r.time)}</span>}</td>
                <td><span className={'pill ' + ST[r.status][1]}>{ST[r.status][0]}</span></td>
                <td>{r.status === 'open' && <button className="btn sm pri">بررسی</button>}</td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
      </div>
      {open && <ReceiptModal r={open} onClose={() => setOpen(null)} />}
      {edit && <CardModal s={d.settings} onClose={() => setEdit(false)} />}
    </>
  );
}

function ReceiptModal({ r, onClose }: { r: Receipt; onClose: () => void }) {
  const { data: img } = useQuery(() => call<{ data: string }>('receiptImg', { id: r.id }), [r.id]);
  const [reason, setReason] = useState('');
  const act = useAction();
  const decide = async (ok: boolean) => {
    if (ok && !confirm(`واریز ${toman(r.amount)} تومان رو توی حساب بانکی دیدی؟ با تأیید، خرید فعال می‌شه.`)) return;
    if (await act(() => call('receiptDecide', { id: r.id, ok, reason }), ok ? 'تأیید شد و خرید فعال شد' : 'رد شد')) onClose();
  };
  return (
    <Modal title={`رسید — ${r.item}`} onClose={onClose}>
      <div className="row small" style={{ gap: 14, flexWrap: 'wrap', marginBottom: 10 }}>
        <span>مبلغ دقیق: <b className="num">{toman(r.amount)}</b> تومان</span>
        <span>کارت خریدار: <b className="ltr">****{fa(r.last4)}</b></span>
        {r.time && <span>ساعت: {fa(r.time)}</span>}
        <span className="ltr">{fa(r.phone)}</span>
        <span className="sub">{jdate(r.at)}</span>
      </div>
      {img ? <a href={img.data} target="_blank" rel="noreferrer"><img src={img.data} alt="رسید" style={{ maxWidth: '100%', maxHeight: 460, borderRadius: 12, border: '1px solid var(--line)' }} /></a> : <Skel h={260} />}
      {r.status === 'open' ? <>
        <div className="small sub" style={{ margin: '10px 0' }}>اول توی اپ بانکت چک کن همین مبلغ دقیق واریز شده باشه؛ رسید جعلی زیاده.</div>
        <label className="field">دلیل (فقط برای رد؛ برای خریدار فرستاده می‌شه)<input className="inp" value={reason} maxLength={300} onChange={(e) => setReason(e.target.value)} placeholder="مثلاً: مبلغی با این مشخصات به حساب نرسیده" /></label>
        <div className="row" style={{ gap: 8 }}>
          <button className="btn pri" onClick={() => decide(true)}>تأیید و فعال‌سازی</button>
          <button className="btn danger" onClick={() => decide(false)}>رد</button>
        </div>
      </> : <div className="small sub" style={{ marginTop: 10 }}>{ST[r.status][0]} {r.decidedBy && `— ${r.decidedBy}`} {r.decidedAt && `(${jdate(r.decidedAt)})`} {r.reason && `· ${r.reason}`}</div>}
    </Modal>
  );
}

function CardModal({ s, onClose }: { s: { on: boolean; card: string; holder: string; bank: string }; onClose: () => void }) {
  const [v, setV] = useState(s);
  const act = useAction();
  return (
    <Modal title="کارت‌به‌کارت روی سایت" onClose={onClose}>
      <div className="small sub" style={{ marginBottom: 10 }}>این کارت روی صفحه‌ی خرید سایت به خریدار نشون داده می‌شه (ربات تلگرام هیچ‌وقت کارت رو نشون نمی‌ده). بهتره حسابی باشه که به کسب‌وکارت وصله.</div>
      <label className="field">شماره کارت (۱۶ رقم)<input className="inp ltr num" inputMode="numeric" maxLength={19} value={v.card} onChange={(e) => setV({ ...v, card: e.target.value.replace(/[^\d۰-۹]/g, '') })} /></label>
      <label className="field">نام صاحب کارت<input className="inp" value={v.holder} maxLength={80} onChange={(e) => setV({ ...v, holder: e.target.value })} /></label>
      <label className="field">بانک (اختیاری)<input className="inp" value={v.bank} maxLength={40} onChange={(e) => setV({ ...v, bank: e.target.value })} /></label>
      <label className="row small" style={{ gap: 8, margin: '8px 0 14px' }}><input type="checkbox" checked={v.on} onChange={(e) => setV({ ...v, on: e.target.checked })} /> نمایش کارت‌به‌کارت روی صفحه‌ی خرید سایت</label>
      <button className="btn pri" onClick={async () => { if (await act(() => call('c2cSave', v), 'ذخیره شد')) onClose(); }}>ذخیره</button>
    </Modal>
  );
}
