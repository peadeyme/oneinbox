import { useState } from 'react';
import { api } from '../api';
import type { PlanRow } from '../api/types';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Skel } from '../components/ui';
import { toman, num, fa, jdate, parseJ, parseMoney, pct } from '../lib/format';

export default function Plans() {
  const { data, error } = useQuery(() => api.plans(), []);
  const [edit, setEdit] = useState<PlanRow | null>(null);
  return (
    <>
      <div className="top"><div><h1>پکیج‌ها و قیمت‌ها</h1><div className="sub small">تغییر قیمت همین لحظه روی صفحه‌ی پرداخت و (در نسخه‌ی بعدی برنامه) داخل اپ اعمال می‌شه — بدون آپدیت</div></div></div>
      {error && <div className="card bad">{error}</div>}
      {!data ? <Skel h={300} /> : (
        <div className="grid" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(260px, 1fr))' }}>
          {data.list.map((p) => {
            const sale = p.now < p.price;
            return (
              <div key={p.id} className="card col" style={{ gap: 8, opacity: p.active ? 1 : 0.55 }}>
                <div className="row"><h3 className="sp">{p.title}</h3>{!p.active && <span className="pill p-mute">غیرفعال</span>}{sale && <span className="pill p-bad">فروش ویژه</span>}</div>
                <div className="xb num" style={{ fontSize: 22 }}>{toman(p.now)} <span className="small sub">تومان</span></div>
                {sale && <div className="small"><s className="mute num">{toman(p.price)}</s> <span className="bad">{pct(100 - (p.now * 100) / p.price, 0)} تخفیف</span>{p.saleUntil && <span className="sub"> · تا {jdate(p.saleUntil)}</span>}</div>}
                {p.months > 0 ? <div className="small sub">{fa(p.months)} ماه · {num(p.aiMonth)} پیام هوش مصنوعی در ماه · ماهی {toman(Math.round(p.now / p.months))}</div> : <div className="small sub">بسته‌ی اضافه · فقط با اشتراک فعال</div>}
                {p.price !== p.basePrice && <div className="tiny mute">قیمت پیش‌فرض: {toman(p.basePrice)}</div>}
                <button className="btn sm" style={{ alignSelf: 'flex-start' }} onClick={() => setEdit(p)}>ویرایش</button>
              </div>
            );
          })}
        </div>
      )}
      {data && <div className="card small sub">دوره‌ی رایگان: {fa(data.trialDays)} روز با {fa(data.trialAi)} پیام هوش مصنوعی (از config.php).</div>}
      {edit && <EditPlan p={edit} onClose={() => setEdit(null)} />}
    </>
  );
}

function EditPlan({ p, onClose }: { p: PlanRow; onClose: () => void }) {
  const [price, setPrice] = useState(String(p.price));
  const [ai, setAi] = useState(String(p.aiMonth));
  const [active, setActive] = useState(p.active);
  const [sale, setSale] = useState(p.sale ? String(p.sale) : '');
  const [until, setUntil] = useState(p.saleUntil ? jdate(p.saleUntil) : '');
  const act = useAction();
  const u = until ? parseJ(until) : null;
  const pr = parseMoney(price), sl = parseMoney(sale);
  const ok = pr >= 10000 && (!sl || sl < pr) && (!until || u);
  return (
    <Modal title={p.title} onClose={onClose}>
      <label className="field">قیمت (تومان)<input className="inp num" value={toman(pr)} onChange={(e) => setPrice(e.target.value)} /></label>
      {p.months > 0 && <label className="field">پیام هوش مصنوعی در ماه<input className="inp num" value={fa(ai)} onChange={(e) => setAi(String(parseMoney(e.target.value)))} /></label>}
      <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
        <label className="field">قیمت فروش ویژه (خالی = ندارد)<input className="inp num" value={sl ? toman(sl) : ''} onChange={(e) => setSale(e.target.value)} /></label>
        <label className="field">فروش ویژه تا (اختیاری)<input className="inp ltr num" value={until} onChange={(e) => setUntil(e.target.value)} placeholder="۱۴۰۵/۱۰/۰۱" /></label>
      </div>
      <label className="row small"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> قابل خرید باشه</label>
      <div className="tiny sub">کاربرهایی که الان اشتراک دارن تغییری نمی‌بینن؛ فقط خریدهای بعدی با قیمت جدید حساب می‌شن.</div>
      <div className="row"><button className="btn pri" disabled={!ok} onClick={async () => { if (await act(() => api.savePlan({ id: p.id, price: pr, aiMonth: +ai, active, sale: sl, saleUntil: u ? u + 86399000 : null }), 'ذخیره شد')) onClose(); }}>ذخیره</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}
