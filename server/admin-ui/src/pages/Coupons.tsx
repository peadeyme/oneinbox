import { useState } from 'react';
import { api } from '../api';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Icon, Skel } from '../components/ui';
import { num, jdate, parseJ, parseMoney, today, DAY, fa, pct } from '../lib/format';

export default function Coupons() {
  const { data } = useQuery(() => api.coupons(), []);
  const [add, setAdd] = useState(false);
  const act = useAction();
  return (
    <>
      <div className="top"><div><h1>کد تخفیف اشتراک</h1><div className="sub small">برای کمپین‌ها، تبلیغات و همکاری با پیج‌ها</div></div><button className="btn pri" onClick={() => setAdd(true)}><Icon.plus /> کد جدید</button></div>
      <div className="card flush">
        {!data ? <div style={{ padding: 16 }}><Skel h={200} /></div> : (
          <div className="tw">
            <table className="t" style={{ minWidth: 700 }}>
              <thead><tr><th>کد</th><th className="n">تخفیف</th><th>استفاده</th><th>اعتبار تا</th><th>وضعیت</th><th /></tr></thead>
              <tbody>{data.map((c) => {
                const expired = c.until < Date.now() || c.uses >= c.maxUses;
                return (
                  <tr key={c.code}>
                    <td className="mono b ltr" style={{ textAlign: 'right' }}>{c.code}</td>
                    <td className="n b">{pct(c.percent, 0)}</td>
                    <td style={{ minWidth: 180 }}><div className="small num">{num(c.uses)} از {num(c.maxUses)}</div><div className="bar"><i style={{ width: `${(c.uses / c.maxUses) * 100}%` }} /></div></td>
                    <td className="num small">{jdate(c.until)}</td>
                    <td><span className={'pill ' + (expired ? 'p-mute' : c.active ? 'p-good' : 'p-warn')}>{expired ? 'تمام‌شده' : c.active ? 'فعال' : 'غیرفعال'}</span></td>
                    <td>{!expired && <button className={'switch' + (c.active ? ' on' : '')} aria-label="فعال/غیرفعال" onClick={() => act(() => api.toggleCoupon(c.code))} />}</td>
                  </tr>
                );
              })}</tbody>
            </table>
          </div>
        )}
      </div>
      {add && <AddCoupon onClose={() => setAdd(false)} />}
    </>
  );
}

function AddCoupon({ onClose }: { onClose: () => void }) {
  const [code, setCode] = useState('');
  const [percent, setPercent] = useState('20');
  const [max, setMax] = useState('100');
  const [until, setUntil] = useState(jdate(today() + 30 * DAY));
  const act = useAction();
  const u = parseJ(until), p = parseMoney(percent), m = parseMoney(max);
  const ok = /^[A-Z0-9]{3,20}$/.test(code) && p > 0 && p <= 100 && m > 0 && u;
  return (
    <Modal title="کد تخفیف جدید" onClose={onClose}>
      <label className="field">کد (حروف انگلیسی و عدد)<input className="inp ltr mono" value={code} onChange={(e) => setCode(e.target.value.toUpperCase().replace(/[^A-Z0-9]/g, ''))} placeholder="YALDA30" /></label>
      <div className="grid" style={{ gridTemplateColumns: '1fr 1fr 1fr' }}>
        <label className="field">درصد<input className="inp num" value={fa(percent)} onChange={(e) => setPercent(e.target.value)} /></label>
        <label className="field">حداکثر استفاده<input className="inp num" value={fa(max)} onChange={(e) => setMax(e.target.value)} /></label>
        <label className="field">اعتبار تا<input className="inp ltr num" value={until} onChange={(e) => setUntil(e.target.value)} /></label>
      </div>
      <div className="row"><button className="btn pri" disabled={!ok} onClick={async () => { if (await act(() => api.addCoupon({ code, percent: p, maxUses: m, uses: 0, until: u!, active: true }), 'ساخته شد')) onClose(); }}>بساز</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}
