import { aiTokens } from '../api/config';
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
            const pack = !!p.of;
            const list = pack ? p.of!.reduce((a, id) => a + (data.list.find((x) => x.id === id)?.price ?? 0), 0) : p.price;
            const sale = p.now < list;
            return (
              <div key={p.id} className="card col" style={{ gap: 8, opacity: p.active ? 1 : 0.55 }}>
                <div className="row"><h3 className="sp">{p.title}</h3>{!p.active && <span className="pill p-mute">غیرفعال</span>}{sale && <span className={'pill ' + (pack ? 'p-good' : 'p-bad')}>{pack ? 'دوتایی' : 'فروش ویژه'}</span>}</div>
                <div className="xb num" style={{ fontSize: 22 }}>{toman(p.now)} <span className="small sub">تومان</span></div>
                {sale && <div className="small"><s className="mute num">{toman(list)}</s> <span className="bad">{pct(100 - (p.now * 100) / list, 0)} تخفیف</span>{p.saleUntil && <span className="sub"> · تا {jdate(p.saleUntil)}</span>}</div>}
                {pack ? <div className="small sub">اشتراک و سایت با هم، {fa(p.months)} ماه. قیمتش همیشه از روی همین دو پلن حساب می‌شه ({pct(data.packPercent, 0)} کمتر).</div>
                  : (p.siteMonths ?? 0) > 0 ? <div className="small sub">سایت فروشگاه، {fa(p.siteMonths!)} ماه · فقط با اشتراک فعال</div>
                  : p.months > 0 ? <div className="small sub">{fa(p.months)} ماه · {aiTokens(p.aiMonth)} هوش مصنوعی در ماه (حدود {num(p.aiMonth)} پیام) · ماهی {toman(Math.round(p.now / p.months))}</div>
                  : (p.replies ?? 0) > 0 ? <div className="small sub">بسته‌ی پاسخ آماده · فقط برای حالت شخصی{p.price <= 0 ? ' · برای فروش، قیمت بذار' : ''}</div>
                  : <div className="small sub">بسته‌ی اضافه · فقط با اشتراک فعال</div>}
                {!pack && p.price !== p.basePrice && <div className="tiny mute">قیمت پیش‌فرض: {toman(p.basePrice)}</div>}
                <button className="btn sm" style={{ alignSelf: 'flex-start' }} onClick={() => setEdit(p)}>ویرایش</button>
              </div>
            );
          })}
        </div>
      )}
      {data && <div className="card small sub">دوره‌ی رایگان: {fa(data.trialDays)} روز با {aiTokens(data.trialAi)} هوش مصنوعی، حدود {fa(data.trialAi)} پیام (از config.php).</div>}
      {data && <PersonalTier ai={data.personalAi} replies={data.personalReplies} />}
      {edit && (edit.of ? <EditPack p={edit} percent={data!.packPercent} onClose={() => setEdit(null)} /> : <EditPlan p={edit} onClose={() => setEdit(null)} />)}
    </>
  );
}

/** The free personal tier: what a personal account gets every month after its trial. */
function PersonalTier({ ai, replies }: { ai: number; replies: number }) {
  const [a, setA] = useState(String(ai));
  const [r, setR] = useState(String(replies));
  const act = useAction();
  return (
    <div className="card col" style={{ gap: 10 }}>
      <h3>حالت شخصی رایگان</h3>
      <div className="small sub">بعد از دوره‌ی آزمایشی، حساب‌های شخصی رایگان می‌مونن و هر ماه این سهم رو دارن. ابزارهای فروش توی حالت شخصی پنهانن.</div>
      <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
        <label className="field">هوش مصنوعی در ماه (واحد؛ هر واحد ۲٬۵۰۰ توکن)<input className="inp num" value={fa(a)} onChange={(e) => setA(String(parseMoney(e.target.value)))} /></label>
        <label className="field">پاسخ آماده در ماه<input className="inp num" value={fa(r)} onChange={(e) => setR(String(parseMoney(e.target.value)))} /></label>
      </div>
      <button className="btn sm pri" style={{ alignSelf: 'flex-start' }} onClick={() => act(() => api.savePersonal(+a, +r), 'ذخیره شد')}>ذخیره</button>
    </div>
  );
}

/** «اشتراک + سایت» has no price of its own: on or off, and how much cheaper than the two apart. */
function EditPack({ p, percent, onClose }: { p: PlanRow; percent: number; onClose: () => void }) {
  const [pc, setPc] = useState(String(percent));
  const [active, setActive] = useState(p.active);
  const act = useAction();
  const n = parseMoney(pc);
  return (
    <Modal title={p.title} onClose={onClose}>
      <label className="field">تخفیف نسبت به خرید جدا (درصد؛ برای هر سه مدت یکیه)<input className="inp num" value={fa(pc)} onChange={(e) => setPc(String(parseMoney(e.target.value)))} /></label>
      <label className="row small"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> قابل خرید باشه</label>
      <div className="tiny sub">اگه قیمت اشتراک یا سایت عوض بشه، قیمت این هم خودش عوض می‌شه. اگه یکی از اون دو غیرفعال باشه، این هم فروخته نمی‌شه.</div>
      <div className="row"><button className="btn pri" disabled={n < 1 || n > 60} onClick={async () => { if (await act(() => api.savePack({ id: p.id, active, percent: n }), 'ذخیره شد')) onClose(); }}>ذخیره</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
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
      {p.months > 0 && <label className="field">هوش مصنوعی در ماه (واحد؛ هر واحد ۲٬۵۰۰ توکن)<input className="inp num" value={fa(ai)} onChange={(e) => setAi(String(parseMoney(e.target.value)))} /></label>}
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
