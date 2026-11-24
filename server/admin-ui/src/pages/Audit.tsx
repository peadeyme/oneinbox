import { useState } from 'react';
import { api } from '../api';
import { useQuery } from '../lib/hooks';
import { exportXlsx } from '../lib/export';
import { Skel, Icon } from '../components/ui';
import { jdate, jtime, fa } from '../lib/format';

export default function Audit() {
  const [q, setQ] = useState('');
  const { data } = useQuery(() => api.audit(q), [q]);
  return (
    <>
      <div className="top">
        <div><h1>گزارش تغییرات</h1><div className="sub small">هر کاری که اعضای تیم انجام می‌دن اینجا ثبت می‌شه و قابل پاک کردن نیست</div></div>
        <div className="row">
          <input className="inp" style={{ width: 260 }} placeholder="جستجو: نام، کار، شماره…" value={q} onChange={(e) => setQ(e.target.value)} />
          <button className="btn" disabled={!data} onClick={() => data && exportXlsx('Inzo-Audit', [{ name: 'تغییرات', rows: data.map((a) => ({ تاریخ: jdate(a.at), ساعت: jtime(a.at), 'انجام‌دهنده': a.by, کار: a.action, مورد: a.target, جزئیات: a.detail ?? '' })) }])}><Icon.down /> اکسل</button>
        </div>
      </div>
      <div className="card flush">
        {!data ? <div style={{ padding: 16 }}><Skel h={300} /></div> : (
          <div className="tw">
            <table className="t" style={{ minWidth: 760 }}>
              <thead><tr><th>زمان</th><th>انجام‌دهنده</th><th>کار</th><th>مورد</th><th>جزئیات</th></tr></thead>
              <tbody>{data.map((a) => <tr key={a.id}><td className="num small" style={{ whiteSpace: 'nowrap' }}>{jdate(a.at)} <span className="mute">{jtime(a.at)}</span></td><td className="b">{a.by}</td><td><span className="pill p-brand">{a.action}</span></td><td className="ltr-num">{fa(a.target)}</td><td className="small sub">{fa(a.detail ?? '')}</td></tr>)}</tbody>
            </table>
            {!data.length && <div className="empty">چیزی ثبت نشده.</div>}
          </div>
        )}
      </div>
    </>
  );
}
