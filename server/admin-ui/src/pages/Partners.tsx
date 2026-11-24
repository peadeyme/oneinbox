import { useState } from 'react';
import { api } from '../api';
import type { Partner } from '../api/types';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Skel, Icon } from '../components/ui';
import { toman, num, fa, ago, parseMoney, pct } from '../lib/format';
import { exportXlsx } from '../lib/export';

export default function Partners() {
  const { data, error } = useQuery(() => api.partners(), []);
  const [edit, setEdit] = useState<Partner | 'new' | null>(null);
  const [pay, setPay] = useState<Partner | null>(null);
  const totals = (data?.list ?? []).reduce((a, p) => ({ signups: a.signups + p.signups, sales: a.sales + p.sales, balance: a.balance + p.balance }), { signups: 0, sales: 0, balance: 0 });
  return (
    <>
      <div className="top">
        <div><h1>همکاران و پیج‌ها</h1><div className="sub small">هر پیج یک کد اختصاصی می‌گیره؛ ثبت‌نام و خرید با اون کد، سهم همکار رو حساب می‌کنه</div></div>
        <div className="row">
          <button className="btn" disabled={!data?.list.length} onClick={() => data && exportXlsx('Inzo-Partners', [{ name: 'همکاران', rows: data.list.map((p) => ({ نام: p.name, پیج: p.handle ?? '', کد: p.code, 'تخفیف٪': p.discount, 'سهم٪': p.commission, ثبت‌نام: p.signups, خریدار: p.buyers, فروش: p.sales, سهم: p.earned, پرداخت‌شده: p.paidOut, مانده: p.balance })) }])}><Icon.down /> اکسل</button>
          <button className="btn pri" onClick={() => setEdit('new')}><Icon.plus /> همکار جدید</button>
        </div>
      </div>
      {error && <div className="card bad">{error}</div>}
      <div className="grid kpis">
        <div className="card kpi"><div className="lbl">ثبت‌نام از همکاران</div><div className="val">{num(totals.signups)}<span className="unit">نفر</span></div></div>
        <div className="card kpi"><div className="lbl">فروش از همکاران</div><div className="val">{toman(totals.sales)}<span className="unit">تومان</span></div></div>
        {data?.money && <div className="card kpi"><div className="lbl">بدهی به همکاران</div><div className="val">{toman(totals.balance)}<span className="unit">تومان</span></div></div>}
      </div>
      <div className="card flush">
        {!data && !error ? <div style={{ padding: 16 }}><Skel h={240} /></div> : (
          <div className="tw">
            <table className="t" style={{ minWidth: 860 }}>
              <thead><tr><th>همکار</th><th>کد</th><th className="n">تخفیف / سهم</th><th className="n">ثبت‌نام</th><th className="n">خریدار</th><th className="n">فروش</th><th className="n">سهم</th><th className="n">مانده</th><th /></tr></thead>
              <tbody>{data?.list.map((p) => (
                <tr key={p.id}>
                  <td><div className="b">{p.name} {!p.active && <span className="pill p-mute">غیرفعال</span>}</div><div className="tiny sub ltr" style={{ textAlign: 'right' }}>{p.handle}</div></td>
                  <td className="mono b ltr" style={{ textAlign: 'right' }}>{p.code}</td>
                  <td className="n small">{pct(p.discount, 0)} / {pct(p.commission, 0)}</td>
                  <td className="n">{num(p.signups)}</td>
                  <td className="n">{num(p.buyers)}<div className="tiny sub">{p.signups ? pct((p.buyers / p.signups) * 100, 0) : ''}</div></td>
                  <td className="n b">{toman(p.sales)}</td>
                  <td className="n">{toman(p.earned)}</td>
                  <td className={'n b ' + (p.balance > 0 ? 'warn' : '')}>{toman(p.balance)}</td>
                  <td><div className="row" style={{ flexWrap: 'nowrap', gap: 6 }}><button className="btn sm" onClick={() => setEdit(p)}>ویرایش</button>{data.money && p.balance > 0 && <button className="btn sm pri" onClick={() => setPay(p)}>تسویه</button>}</div></td>
                </tr>
              ))}</tbody>
            </table>
            {data && !data.list.length && <div className="empty">هنوز همکاری ثبت نشده. برای هر پیجی که تبلیغ می‌کنه یه کد بساز.</div>}
          </div>
        )}
      </div>
      {data?.money && data.payouts.length > 0 && (
        <div className="card">
          <h2 style={{ marginBottom: 6 }}>پرداخت‌ها به همکاران</h2>
          {data.payouts.slice(0, 20).map((x) => <div key={x.id} className="row small" style={{ padding: '6px 0', borderBottom: '1px solid var(--line)' }}><span className="sp b">{data.list.find((p) => p.id === x.partnerId)?.name}</span><span className="sub">{x.note}</span><span className="b num">{toman(x.amount)}</span><span className="tiny sub" style={{ width: 90 }}>{x.by} · {ago(x.at)}</span></div>)}
        </div>
      )}
      <div className="card small sub">
        <b>چطور کار می‌کنه:</b> کاربر موقع ثبت‌نام در برنامه، یا موقع پرداخت در کادر «کد تخفیف»، کد همکار رو وارد می‌کنه. تخفیفش (اگه گذاشته باشی) اعمال می‌شه و از اون به بعد سهم همکار از هر خرید اون کاربر حساب می‌شه. بازپرداخت‌ها از سهم کم می‌شن. تسویه هم خودکار در هزینه‌های «تبلیغات» ثبت می‌شه.
      </div>
      {edit && <EditPartner p={edit} onClose={() => setEdit(null)} />}
      {pay && <PayModal p={pay} onClose={() => setPay(null)} />}
    </>
  );
}

function EditPartner({ p, onClose }: { p: Partner | 'new'; onClose: () => void }) {
  const isNew = p === 'new';
  const [v, setV] = useState(isNew ? { name: '', handle: '', code: '', discount: '10', commission: '20', note: '', active: true } : { id: p.id, name: p.name, handle: p.handle ?? '', code: p.code, discount: String(p.discount), commission: String(p.commission), note: p.note ?? '', active: p.active });
  const act = useAction();
  const ok = v.name.trim() && /^[A-Z0-9]{3,20}$/.test(v.code);
  return (
    <Modal title={isNew ? 'همکار جدید' : 'ویرایش همکار'} onClose={onClose}>
      <label className="field">نام<input className="inp" value={v.name} onChange={(e) => setV({ ...v, name: e.target.value })} /></label>
      <label className="field">آیدی پیج (اختیاری)<input className="inp ltr" value={v.handle} onChange={(e) => setV({ ...v, handle: e.target.value })} placeholder="@page" /></label>
      <label className="field">کد اختصاصی<input className="inp ltr mono" value={v.code} onChange={(e) => setV({ ...v, code: e.target.value.toUpperCase().replace(/[^A-Z0-9]/g, '') })} placeholder="SARA" /></label>
      <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
        <label className="field">تخفیف برای خریدار ٪<input className="inp num" value={fa(v.discount)} onChange={(e) => setV({ ...v, discount: String(parseMoney(e.target.value)) })} /></label>
        <label className="field">سهم همکار از فروش ٪<input className="inp num" value={fa(v.commission)} onChange={(e) => setV({ ...v, commission: String(parseMoney(e.target.value)) })} /></label>
      </div>
      <label className="field">یادداشت<input className="inp" value={v.note} onChange={(e) => setV({ ...v, note: e.target.value })} placeholder="مثلاً شماره کارت یا قرارداد" /></label>
      {!isNew && <label className="row small"><input type="checkbox" checked={v.active} onChange={(e) => setV({ ...v, active: e.target.checked })} /> فعال</label>}
      <div className="row"><button className="btn pri" disabled={!ok} onClick={async () => { if (await act(() => api.savePartner({ ...v, discount: +v.discount, commission: +v.commission } as any), 'ذخیره شد')) onClose(); }}>ذخیره</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

function PayModal({ p, onClose }: { p: Partner; onClose: () => void }) {
  const [amount, setAmount] = useState(String(p.balance));
  const [note, setNote] = useState('');
  const act = useAction();
  return (
    <Modal title={`تسویه با ${p.name}`} onClose={onClose}>
      <div className="small sub">مانده: {toman(p.balance)} تومان</div>
      <label className="field">مبلغ پرداختی (تومان)<input className="inp num" value={toman(parseMoney(amount))} onChange={(e) => setAmount(e.target.value)} /></label>
      <label className="field">شماره پیگیری / توضیح<input className="inp" value={note} onChange={(e) => setNote(e.target.value)} /></label>
      <div className="row"><button className="btn pri" disabled={parseMoney(amount) <= 0} onClick={async () => { if (await act(() => api.payout(p.id, parseMoney(amount), note), 'ثبت شد')) onClose(); }}>ثبت پرداخت</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}
