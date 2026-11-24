import { useState } from 'react';
import { api } from '../api';
import { planOf } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Skel, Icon } from '../components/ui';
import { toman, num, fa, ago } from '../lib/format';
import { exportXlsx } from '../lib/export';
import type { Followup } from '../api/types';

const phone = (p: string) => fa(p.length === 11 ? `${p.slice(0, 4)} ${p.slice(4, 7)} ${p.slice(7)}` : p);

export default function Followups() {
  const [tab, setTab] = useState<'todo' | 'done'>('todo');
  const [sel, setSel] = useState<Followup | null>(null);
  const { data, error } = useQuery(() => api.followups(), []);
  const list = (data ?? []).filter((x) => (tab === 'todo' ? !x.contactedAt : !!x.contactedAt));
  const todo = (data ?? []).filter((x) => !x.contactedAt);
  const lost = todo.reduce((a, x) => a + x.amount, 0);
  return (
    <>
      <div className="top">
        <div><h1>خریدهای نیمه‌کاره</h1><div className="sub small">کسایی که تا صفحه‌ی پرداخت اومدن ولی خرید رو تموم نکردن (۳۰ روز اخیر)</div></div>
        <button className="btn" disabled={!data?.length} onClick={() => data && exportXlsx('Inzo-Followups', [{ name: 'نیمه‌کاره', rows: data.map((x) => ({ موبایل: x.phone, خرید: planOf(x.item).name, مبلغ: x.amount, دفعات: x.tries, زمان: ago(x.at), پیگیری: x.contactedAt ? 'بله' : 'نه', یادداشت: x.note ?? '' })) }])}><Icon.down /> اکسل</button>
      </div>
      {error && <div className="card bad">{error}</div>}
      <div className="grid kpis">
        <div className="card kpi"><div className="lbl">منتظر تماس</div><div className="val">{num(todo.length)}<span className="unit">نفر</span></div></div>
        <div className="card kpi"><div className="lbl">ارزش خریدهای ناتمام</div><div className="val">{toman(lost)}<span className="unit">تومان</span></div></div>
        <div className="card kpi"><div className="lbl">پیگیری‌شده</div><div className="val">{num((data ?? []).length - todo.length)}<span className="unit">نفر</span></div></div>
      </div>
      <div className="chips">
        <button className={'chip' + (tab === 'todo' ? ' on' : '')} onClick={() => setTab('todo')}>منتظر تماس <span className="n">{num(todo.length)}</span></button>
        <button className={'chip' + (tab === 'done' ? ' on' : '')} onClick={() => setTab('done')}>پیگیری‌شده</button>
      </div>
      <div className="card flush">
        {!data && !error ? <div style={{ padding: 16 }}><Skel h={240} /></div> : (
          <div className="tw">
            <table className="t" style={{ minWidth: 720 }}>
              <thead><tr><th>موبایل</th><th>خرید</th><th className="n">مبلغ</th><th>دفعات تلاش</th><th>زمان</th><th>وضعیت فعلی</th><th /></tr></thead>
              <tbody>{list.map((x) => (
                <tr key={x.token}>
                  <td><a className="b ltr num" href={`tel:${x.phone}`} style={{ color: 'var(--ink)' }}>{phone(x.phone)}</a>{x.note && <div className="tiny sub">{x.note}</div>}</td>
                  <td className="small">{planOf(x.item).name}{x.coupon && <span className="pill p-brand" style={{ marginInlineStart: 6 }}>{x.coupon}</span>}</td>
                  <td className="n b">{toman(x.amount)}</td>
                  <td className="num small">{fa(x.tries)}</td>
                  <td className="small sub">{ago(x.at)}</td>
                  <td className="small">{x.plan === 'trial' ? 'دوره‌ی رایگان' : planOf(x.plan).name}{x.subEnd < Date.now() && <span className="mute"> · منقضی</span>}</td>
                  <td>{tab === 'todo' ? <button className="btn sm pri" onClick={() => setSel(x)}>پیگیری شد</button> : <span className="tiny sub">{x.by} · {x.contactedAt && ago(x.contactedAt)}</span>}</td>
                </tr>
              ))}</tbody>
            </table>
            {!list.length && <div className="empty">{tab === 'todo' ? 'خرید نیمه‌کاره‌ای نیست 🎉' : 'هنوز کسی پیگیری نشده.'}</div>}
          </div>
        )}
      </div>
      {sel && <Done f={sel} onClose={() => setSel(null)} />}
    </>
  );
}

function Done({ f, onClose }: { f: Followup; onClose: () => void }) {
  const [note, setNote] = useState('');
  const act = useAction();
  return (
    <Modal title={`پیگیری ${phone(f.phone)}`} onClose={onClose}>
      <div className="chips">{['تماس گرفتم، بعداً می‌خره', 'جواب نداد', 'مشکل درگاه داشت', 'منصرف شد'].map((t) => <button key={t} className={'chip' + (note === t ? ' on' : '')} onClick={() => setNote(t)}>{t}</button>)}</div>
      <label className="field">نتیجه<input className="inp" value={note} onChange={(e) => setNote(e.target.value)} /></label>
      <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => api.followup(f.token, true, note), 'ثبت شد')) onClose(); }}>ثبت</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}
