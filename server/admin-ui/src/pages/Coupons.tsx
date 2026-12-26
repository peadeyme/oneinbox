import { useState } from 'react';
import { api } from '../api';
import type { Coupon, Admin } from '../api/types';
import { PLANS, PACKS, SITE_PLANS, planOf } from '../api/config';
import { useQuery, useAction, toast } from '../lib/hooks';
import { Modal, Icon, Skel } from '../components/ui';
import { ctx, MoreButton, type MenuItem } from '../components/menu';
import { openUser, copy } from '../lib/bus';
import { exportXlsx } from '../lib/export';
import { num, jdate, parseJ, parseMoney, today, DAY, fa, pct, ago, toman } from '../lib/format';

const ITEMS = [...PLANS.filter((p) => p.months), ...SITE_PLANS.map((p) => ({ id: p.id, name: p.name })), ...PACKS.map((p) => ({ id: p.id, name: p.name }))];
const itemName = (id: string) => ITEMS.find((x) => x.id === id)?.name ?? planOf(id).name;

export default function Coupons({ me }: { me: Admin }) {
  const owner = me.role === 'owner';
  const { data } = useQuery(() => api.coupons(), []);
  const [edit, setEdit] = useState<{ mode: 'new' | 'edit' | 'copy'; c?: Coupon } | null>(null);
  const [users, setUsers] = useState<Coupon | null>(null);
  const [made, setMade] = useState<{ codes: string[]; batch: string } | null>(null);
  const [batch, setBatch] = useState<string | null>(null);
  const [showDone, setShowDone] = useState(false);
  const act = useAction();

  const isOver = (c: Coupon) => c.until < Date.now() || c.uses >= c.maxUses;
  // a batch shows as one row; open it to see its codes
  const batches = new Map<string, Coupon[]>();
  for (const c of data ?? []) if (c.batch) batches.set(c.batch, [...(batches.get(c.batch) ?? []), c]);
  const single = (data ?? []).filter((c) => !c.batch && (showDone || !isOver(c)));
  const doneCount = (data ?? []).filter((c) => !c.batch && isOver(c)).length;

  const menu = (c: Coupon): MenuItem[] => [
    { header: c.code },
    { label: 'کپی کد', icon: <Icon.copy />, onClick: async () => { await copy(c.code); toast('کپی شد'); } },
    { label: 'ویرایش', icon: <Icon.edit />, onClick: () => setEdit({ mode: 'edit', c }) },
    { label: 'ساخت کد مشابه', icon: <Icon.plus />, onClick: () => setEdit({ mode: 'copy', c }) },
    { label: `کسایی که استفاده کردن (${fa(c.uses)})`, icon: <Icon.team />, disabled: !c.uses, onClick: () => setUsers(c) },
    '-',
    c.active
      ? { label: 'غیرفعال کن', icon: <Icon.lock />, danger: true, onClick: () => act(() => api.toggleCoupon(c.code), 'غیرفعال شد', () => api.toggleCoupon(c.code)) }
      : { label: 'فعال کن', icon: <Icon.check />, onClick: () => act(() => api.toggleCoupon(c.code), 'فعال شد', () => api.toggleCoupon(c.code)) },
    ...(owner ? ['-' as const, { label: 'حذف کد', icon: <Icon.trash />, danger: true, onClick: () => { if (confirm(`کد ${c.code} حذف بشه؟ خریدهایی که باهاش شده سر جاشون می‌مونن.`)) act(() => api.deleteCoupon({ code: c.code }), 'حذف شد'); } }] : []),
  ];

  return (
    <>
      <div className="top">
        <div><h1>کد تخفیف اشتراک</h1><div className="sub small">برای کمپین‌ها، تبلیغات و همکاری با پیج‌ها · کلیک راست یا نگه داشتن روی هر کد برای همه‌ی کارها</div></div>
        <button className="btn pri" onClick={() => setEdit({ mode: 'new' })}><Icon.plus /> کد جدید</button>
      </div>
      <div className="card flush">
        {!data ? <div style={{ padding: 16 }}><Skel h={200} /></div> : (
          <div className="tw">
            <table className="t" style={{ minWidth: 760 }}>
              <thead><tr><th>کد</th><th className="n">تخفیف</th><th>شرط‌ها</th><th>استفاده</th><th>اعتبار تا</th><th>وضعیت</th><th /><th /></tr></thead>
              <tbody>
                {[...batches.entries()].map(([b, list]) => {
                  const used = list.reduce((a, c) => a + c.uses, 0), cap = list.reduce((a, c) => a + c.maxUses, 0);
                  return (
                    <tr key={b} className="click" onClick={() => setBatch(b)} {...ctx(() => [
                      { header: 'دسته‌ی ' + fa(list.length) + ' کدی' },
                      { label: 'دیدن کدها', icon: <Icon.eye />, onClick: () => setBatch(b) },
                      { label: 'کپی همه‌ی کدها', icon: <Icon.copy />, onClick: async () => { await copy(list.map((c) => c.code).join('\n')); toast('کپی شد'); } },
                      { label: 'خروجی اکسل', icon: <Icon.down />, onClick: () => exportXlsx('Inzo-Codes-' + b, [{ name: 'کدها', rows: list.map((c) => ({ کد: c.code, 'درصد': c.percent, استفاده: c.uses })) }]) },
                      ...(owner ? ['-' as const, { label: 'حذف کل دسته', icon: <Icon.trash />, danger: true, onClick: () => { if (confirm(`هر ${fa(list.length)} کد این دسته حذف بشن؟ خریدهای قبلی سر جاشون می‌مونن.`)) act(() => api.deleteCoupon({ batch: b }), 'حذف شد'); } }] : []),
                    ])}>
                      <td><div className="b">دسته‌ی {fa(list.length)} کدی</div><div className="tiny sub mono ltr" style={{ textAlign: 'right' }}>{b}</div></td>
                      <td className="n b">{pct(list[0].percent, 0)}</td>
                      <td><Rules c={list[0]} /></td>
                      <td style={{ minWidth: 160 }}><div className="small num">{num(used)} از {num(cap)}</div><div className="bar"><i style={{ width: `${(used / Math.max(1, cap)) * 100}%` }} /></div></td>
                      <td className="num small">{jdate(list[0].until)}</td>
                      <td><span className="pill p-brand">دسته‌ای</span></td>
                      <td />
                      <td onClick={(e) => e.stopPropagation()}><button className="btn sm" onClick={() => exportXlsx('Inzo-Codes-' + b, [{ name: 'کدها', rows: list.map((c) => ({ کد: c.code, 'درصد': c.percent, استفاده: c.uses })) }])}><Icon.down /></button></td>
                    </tr>
                  );
                })}
                {single.map((c) => {
                  const over = isOver(c);
                  return (
                    <tr key={c.code} {...ctx(() => menu(c))}>
                      <td><div className="mono b ltr" style={{ textAlign: 'right' }}>{c.code}</div>{c.note && <div className="tiny sub">{c.note}</div>}</td>
                      <td className="n b">{pct(c.percent, 0)}</td>
                      <td><Rules c={c} /></td>
                      <td style={{ minWidth: 160 }}><div className="small num">{num(c.uses)} از {num(c.maxUses)}</div><div className="bar"><i style={{ width: `${(c.uses / c.maxUses) * 100}%` }} /></div></td>
                      <td className="num small">{jdate(c.until)}</td>
                      <td><span className={'pill ' + (over ? 'p-mute' : c.active ? 'p-good' : 'p-warn')}>{over ? 'تمام‌شده' : c.active ? 'فعال' : 'غیرفعال'}</span></td>
                      <td>{!over && <button className={'switch' + (c.active ? ' on' : '')} aria-label="فعال/غیرفعال" onClick={() => act(() => api.toggleCoupon(c.code), c.active ? 'غیرفعال شد' : 'فعال شد', () => api.toggleCoupon(c.code))} />}</td>
                      <td><MoreButton items={() => menu(c)} /></td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
            {data && !data.length && <div className="empty">هنوز کدی نساختی.</div>}
          </div>
        )}
      </div>
      {doneCount > 0 && <button className="btn ghost sm" style={{ alignSelf: 'flex-start' }} onClick={() => setShowDone(!showDone)}>{showDone ? 'پنهان کردن' : 'نمایش'} {fa(doneCount)} کد تمام‌شده</button>}
      {edit && <EditCoupon mode={edit.mode} c={edit.c} onClose={() => setEdit(null)} onMade={setMade} />}
      {users && <UsedBy c={users} onClose={() => setUsers(null)} />}
      {made && <Made m={made} onClose={() => setMade(null)} />}
      {batch && <BatchView list={batches.get(batch) ?? []} name={batch} menu={menu} onClose={() => setBatch(null)} />}
    </>
  );
}

function Rules({ c }: { c: Coupon }) {
  const r = [
    ...(c.plans?.length ? [c.plans.map(itemName).join('، ')] : ['همه‌ی پکیج‌ها']),
    ...(c.firstOnly ? ['فقط خرید اول'] : []),
    ...(c.oncePerUser ? ['هر نفر یک بار'] : []),
  ];
  return <div className="chips tight">{r.map((x) => <span key={x} className="pill p-mute">{x}</span>)}</div>;
}

function EditCoupon({ mode, c, onClose, onMade }: { mode: 'new' | 'edit' | 'copy'; c?: Coupon; onClose: () => void; onMade: (m: { codes: string[]; batch: string }) => void }) {
  const [code, setCode] = useState(mode === 'edit' ? c!.code : '');
  const [percent, setPercent] = useState(String(c?.percent ?? 20));
  const [max, setMax] = useState(String(c?.maxUses ?? 100));
  const [until, setUntil] = useState(jdate(c && mode === 'edit' ? c.until : today() + 30 * DAY));
  const [plans, setPlans] = useState<string[]>(c?.plans ?? []);
  const [firstOnly, setFirstOnly] = useState(!!c?.firstOnly);
  const [once, setOnce] = useState(c ? !!c.oncePerUser : true);
  const [note, setNote] = useState(c?.note ?? '');
  const [many, setMany] = useState(false);
  const [count, setCount] = useState('50');
  const act = useAction();
  const u = parseJ(until), p = parseMoney(percent), m = parseMoney(max), n = parseMoney(count);
  const codeOk = mode === 'edit' || (many ? /^[A-Z0-9]{2,10}$/.test(code) && n >= 2 && n <= 1000 : /^[A-Z0-9]{3,20}$/.test(code));
  const ok = codeOk && p > 0 && p <= 100 && m > 0 && u;
  const body: Coupon = { code, percent: p, maxUses: m, uses: 0, until: u ?? 0, active: true, plans, firstOnly, oncePerUser: once, note, ...(many ? { count: n } : {}) };
  return (
    <Modal title={mode === 'edit' ? `ویرایش ${c!.code}` : mode === 'copy' ? `کد مشابه ${c!.code}` : 'کد تخفیف جدید'} onClose={onClose}>
      {mode !== 'edit' && (
        <div className="seg"><button className={!many ? 'on' : ''} onClick={() => setMany(false)}>یک کد</button><button className={many ? 'on' : ''} onClick={() => { setMany(true); setMax('1'); }}>چند کد یکتا</button></div>
      )}
      {mode !== 'edit' && (
        <div className="grid" style={{ gridTemplateColumns: many ? '1fr 1fr' : '1fr' }}>
          <label className="field">{many ? 'پیشوند (۲ تا ۱۰ حرف)' : 'کد (حروف انگلیسی و عدد)'}<input className="inp ltr mono" value={code} onChange={(e) => setCode(e.target.value.toUpperCase().replace(/[^A-Z0-9]/g, ''))} placeholder={many ? 'YALDA' : 'YALDA30'} autoFocus /></label>
          {many && <label className="field">تعداد کد<input className="inp num" value={fa(count)} onChange={(e) => setCount(String(parseMoney(e.target.value)))} /></label>}
        </div>
      )}
      {many && <div className="tiny sub">مثلاً پیشوند YALDA و ۵۰ کد → YALDA7K2QXM و… هر کد رو به یه نفر بده (مثلاً برای قرعه‌کشی یا هدیه).</div>}
      <div className="grid" style={{ gridTemplateColumns: '1fr 1fr 1fr' }}>
        <label className="field">درصد<input className="inp num" value={fa(percent)} onChange={(e) => setPercent(String(parseMoney(e.target.value)))} /></label>
        <label className="field">{many ? 'استفاده از هر کد' : 'حداکثر استفاده'}<input className="inp num" value={fa(max)} onChange={(e) => setMax(String(parseMoney(e.target.value)))} /></label>
        <label className="field">اعتبار تا<input className="inp ltr num" value={until} onChange={(e) => setUntil(e.target.value)} /></label>
      </div>
      <div className="small sub">فقط برای این پکیج‌ها (هیچ‌کدوم = همه):</div>
      <div className="chips">{ITEMS.map((it) => <button key={it.id} className={'chip' + (plans.includes(it.id) ? ' on' : '')} onClick={() => setPlans(plans.includes(it.id) ? plans.filter((x) => x !== it.id) : [...plans, it.id])}>{it.name}</button>)}</div>
      <label className="row small"><input type="checkbox" checked={firstOnly} onChange={(e) => setFirstOnly(e.target.checked)} /> فقط برای خرید اول (کسی که تا حالا نخریده)</label>
      <label className="row small"><input type="checkbox" checked={once} onChange={(e) => setOnce(e.target.checked)} /> هر نفر فقط یک بار بتونه استفاده کنه</label>
      <label className="field">یادداشت (اختیاری)<input className="inp" value={note} onChange={(e) => setNote(e.target.value)} placeholder="مثلاً: کمپین یلدا، پیج فلانی" /></label>
      <div className="row"><button className="btn pri" disabled={!ok} onClick={async () => {
        if (mode === 'edit') { if (await act(() => api.editCoupon(body), 'ذخیره شد')) onClose(); return; }
        let res: { codes?: string[]; batch?: string } = {};
        if (await act(async () => { res = await api.addCoupon(body); }, many ? `${fa(n)} کد ساخته شد` : 'ساخته شد')) {
          onClose();
          if (res.codes && res.batch) onMade({ codes: res.codes, batch: res.batch });
        }
      }}>{mode === 'edit' ? 'ذخیره' : 'بساز'}</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

function Made({ m, onClose }: { m: { codes: string[]; batch: string }; onClose: () => void }) {
  return (
    <Modal title={`${fa(m.codes.length)} کد ساخته شد`} onClose={onClose}>
      <textarea className="inp mono ltr" rows={8} readOnly value={m.codes.join('\n')} />
      <div className="row">
        <button className="btn pri" onClick={async () => { await copy(m.codes.join('\n')); toast('همه کپی شد'); }}><Icon.copy /> کپی همه</button>
        <button className="btn" onClick={() => exportXlsx('Inzo-Codes-' + m.batch, [{ name: 'کدها', rows: m.codes.map((c) => ({ کد: c })) }])}><Icon.down /> اکسل</button>
        <button className="btn ghost" onClick={onClose}>بستن</button>
      </div>
    </Modal>
  );
}

function BatchView({ list, name, menu, onClose }: { list: Coupon[]; name: string; menu: (c: Coupon) => MenuItem[]; onClose: () => void }) {
  return (
    <Modal title={`دسته‌ی ${name}`} onClose={onClose}>
      <div className="small sub">{fa(list.filter((c) => c.uses > 0).length)} کد از {fa(list.length)} استفاده شده</div>
      <div className="col" style={{ maxHeight: '50vh', overflowY: 'auto', gap: 0 }}>
        {list.map((c) => (
          <div key={c.code} className="list-item small" {...ctx(() => menu(c))}>
            <span className="mono b ltr sp" style={{ textAlign: 'right' }}>{c.code}</span>
            <span className={'pill ' + (c.uses >= c.maxUses ? 'p-mute' : c.active ? 'p-good' : 'p-warn')}>{c.uses >= c.maxUses ? 'استفاده شد' : c.active ? 'آزاد' : 'غیرفعال'}</span>
            <MoreButton items={() => menu(c)} />
          </div>
        ))}
      </div>
      <button className="btn" onClick={async () => { await copy(list.filter((c) => c.uses < c.maxUses && c.active).map((c) => c.code).join('\n')); toast('کدهای آزاد کپی شد'); }}><Icon.copy /> کپی کدهای آزاد</button>
    </Modal>
  );
}

function UsedBy({ c, onClose }: { c: Coupon; onClose: () => void }) {
  const { data } = useQuery(() => api.couponUsers(c.code), [c.code]);
  return (
    <Modal title={`کسایی که ${c.code} رو استفاده کردن`} onClose={onClose}>
      {!data ? <Skel h={120} /> : !data.length ? <div className="small mute">هنوز کسی استفاده نکرده.</div> : data.map((x, i) => (
        <button key={i} className="list-item small rowbtn" onClick={() => { onClose(); openUser(x.userId); }}>
          <span className="b ltr num sp" style={{ textAlign: 'right' }}>{fa(x.phone)}</span>
          <span>{itemName(x.item)}</span>
          <span className="num">{toman(x.amount)}</span>
          <span className="tiny sub">{ago(x.at)}</span>
        </button>
      ))}
    </Modal>
  );
}
