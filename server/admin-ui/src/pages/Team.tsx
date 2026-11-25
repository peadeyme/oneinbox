import { useState } from 'react';
import { api } from '../api';
import type { Admin, Role } from '../api/types';
import { ROLES } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Icon, Skel } from '../components/ui';
import { ago, jdate, jtime, fa } from '../lib/format';
import { ctx, MoreButton, type MenuItem } from '../components/menu';
import type { AdminLogin } from '../api/types';

const PAGE_NAMES: Record<string, string> = { dashboard: 'داشبورد', finance: 'حسابداری', followups: 'پیگیری', coupons: 'تخفیف', partners: 'همکاران', plans: 'قیمت‌ها', users: 'کاربران', messages: 'پیام‌ها', support: 'پشتیبانی', features: 'قابلیت‌ها', ai: 'هوش مصنوعی', crashes: 'خطاها', team: 'تیم', audit: 'تغییرات', settings: 'تنظیمات' };

export default function Team({ me }: { me: Admin }) {
  const { data } = useQuery(() => api.team(), []);
  const [edit, setEdit] = useState<Admin | 'new' | null>(null);
  const [logins, setLogins] = useState<Admin | null>(null);
  const act = useAction();
  const menu = (a: Admin): MenuItem[] => a.id === me.id ? [
    { header: a.name + ' (خودت)' },
    { label: 'سابقه‌ی ورود', icon: <Icon.eye />, onClick: () => setLogins(a) },
    { label: 'خروج از بقیه‌ی دستگاه‌ها', icon: <Icon.out />, onClick: () => act(() => api.signoutAdmin(a.id), 'از بقیه‌ی دستگاه‌ها خارج شدی') },
  ] : [
    { header: a.name },
    { label: 'ویرایش', icon: <Icon.edit />, onClick: () => setEdit(a) },
    { label: 'سابقه‌ی ورود', icon: <Icon.eye />, onClick: () => setLogins(a) },
    { label: 'خروج از همه‌ی دستگاه‌ها', icon: <Icon.out />, onClick: () => act(() => api.signoutAdmin(a.id), `${a.name} از همه‌ی دستگاه‌ها خارج شد`) },
    '-',
    { label: 'حذف از تیم…', icon: <Icon.trash />, danger: true, onClick: () => confirm(`${a.name} از تیم حذف بشه؟\n\nدیگه نمی‌تونه وارد پنل بشه، ولی همه‌ی کارهایی که کرده با اسمش توی گزارش تغییرات می‌مونه. این کار برگشت نداره.`) && act(() => api.deleteAdmin(a.id), 'حذف شد') },
  ];
  return (
    <>
      <div className="top"><div><h1>تیم و دسترسی‌ها</h1><div className="sub small">هر نفر فقط بخش‌هایی رو می‌بینه که نقشش اجازه می‌ده — سرور هم همین رو چک می‌کنه</div></div><button className="btn pri" onClick={() => setEdit('new')}><Icon.plus /> عضو جدید</button></div>
      <div className="card flush">
        {!data ? <div style={{ padding: 16 }}><Skel h={200} /></div> : data.map((a) => (
          <div key={a.id} className="list-item" style={{ padding: '12px 16px' }} {...ctx(() => menu(a))}>
            <div className="avatar">{a.name[0]}</div>
            <div className="sp"><div className="b">{a.name}{a.id === me.id && <span className="sub small"> (خودت)</span>}</div><div className="small sub ltr" style={{ textAlign: 'right' }}>{a.username}</div></div>
            <span className="pill p-brand">{ROLES[a.role].name}</span>
            <span className={'pill ' + (a.twofa ? 'p-good' : 'p-warn')} title="ورود دومرحله‌ای">{a.twofa ? '🔐 دومرحله‌ای' : 'بدون کد دومرحله‌ای'}</span>
            <span className={'pill ' + (a.active ? 'p-good' : 'p-mute')}>{a.active ? 'فعال' : 'غیرفعال'}</span>
            <span className="small sub" style={{ width: 110 }}>{a.lastSeen ? ago(a.lastSeen) : 'هنوز وارد نشده'}</span>
            {a.id !== me.id && <button className="btn sm" onClick={() => setEdit(a)}>ویرایش</button>}
            <MoreButton items={() => menu(a)} />
          </div>
        ))}
      </div>
      <div className="card">
        <h2 style={{ marginBottom: 10 }}>نقش‌ها</h2>
        <div className="tw">
          <table className="t" style={{ minWidth: 760 }}>
            <thead><tr><th>نقش</th>{Object.values(PAGE_NAMES).map((p) => <th key={p} style={{ textAlign: 'center' }}>{p}</th>)}</tr></thead>
            <tbody>{(Object.keys(ROLES) as Role[]).map((r) => <tr key={r}><td><div className="b">{ROLES[r].name}</div><div className="tiny sub">{ROLES[r].desc}</div></td>{Object.keys(PAGE_NAMES).map((p) => <td key={p} style={{ textAlign: 'center' }}>{ROLES[r].pages.includes(p) ? <span className="good b">✓</span> : <span className="mute">—</span>}</td>)}</tr>)}</tbody>
          </table>
        </div>
        <div className="tiny sub" style={{ marginTop: 8 }}>در بخش کاربران فقط مدیر کل و مالی می‌تونن پرداخت ثبت کنن؛ پشتیبانی هدیه‌ی روز، پیام هوش مصنوعی، یادداشت و تعلیق داره.</div>
      </div>
      {edit && <EditAdmin a={edit} onClose={() => setEdit(null)} />}
      {logins && <Logins a={logins} onClose={() => setLogins(null)} />}
    </>
  );
}

function EditAdmin({ a, onClose }: { a: Admin | 'new'; onClose: () => void }) {
  const isNew = a === 'new';
  const [v, setV] = useState(isNew ? { name: '', username: '', role: 'support' as Role, active: true } : { id: a.id, name: a.name, username: a.username, role: a.role, active: a.active });
  const [pw, setPw] = useState('');
  const [reset2fa, setReset2fa] = useState(false);
  const act = useAction();
  const ok = v.name.trim() && /^[a-z0-9._-]{3,40}$/.test(v.username) && (isNew ? pw.length >= 10 : !pw || pw.length >= 10);
  const gen = () => { const c = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'; const r = crypto.getRandomValues(new Uint32Array(14)); setPw(Array.from(r, (x) => c[x % c.length]).join('')); };
  return (
    <Modal title={isNew ? 'عضو جدید' : 'ویرایش عضو'} onClose={onClose}>
      <label className="field">نام<input className="inp" value={v.name} onChange={(e) => setV({ ...v, name: e.target.value })} /></label>
      <label className="field">نام کاربری (انگلیسی)<input className="inp ltr" value={v.username} onChange={(e) => setV({ ...v, username: e.target.value.toLowerCase().replace(/[^a-z0-9._-]/g, '') })} /></label>
      <label className="field">نقش<select className="inp" value={v.role} onChange={(e) => setV({ ...v, role: e.target.value as Role })}>{(Object.keys(ROLES) as Role[]).map((r) => <option key={r} value={r}>{ROLES[r].name} — {ROLES[r].desc}</option>)}</select></label>
      <label className="field">{isNew ? 'رمز اولیه (دست‌کم ۱۰ حرف)' : 'رمز جدید (خالی = بدون تغییر)'}
        <div className="row" style={{ flexWrap: 'nowrap' }}><input className="inp ltr mono sp" value={pw} onChange={(e) => setPw(e.target.value)} /><button type="button" className="btn sm" onClick={gen}>ساختن</button></div>
      </label>
      {pw && <div className="tiny sub">این رمز رو امن به خودش بده؛ بار اول که وارد بشه باید عوضش کنه.</div>}
      {!isNew && <label className="row small"><input type="checkbox" checked={v.active} onChange={(e) => setV({ ...v, active: e.target.checked })} /> فعال</label>}
      {!isNew && a.twofa && <label className="row small"><input type="checkbox" checked={reset2fa} onChange={(e) => setReset2fa(e.target.checked)} /> حذف کد دومرحله‌ای (اگه گوشیش رو گم کرده)</label>}
      <div className="row"><button className="btn pri" disabled={!ok} onClick={async () => { if (await act(() => api.saveAdmin({ ...v, password: pw || undefined, resetTwofa: reset2fa }), 'ذخیره شد')) onClose(); }}>ذخیره</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

/** Browser names from a user agent, roughly. */
export function uaName(ua: string | null): string {
  if (!ua) return 'نامشخص';
  const os = /iPhone|iPad/.test(ua) ? 'آیفون' : /Android/.test(ua) ? 'اندروید' : /Windows/.test(ua) ? 'ویندوز' : /Mac OS/.test(ua) ? 'مک' : /Linux/.test(ua) ? 'لینوکس' : '';
  const br = /Edg\//.test(ua) ? 'Edge' : /OPR\//.test(ua) ? 'Opera' : /Firefox\//.test(ua) ? 'Firefox' : /Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : '';
  return [br, os].filter(Boolean).join(' · ') || ua.slice(0, 40);
}

export function Logins({ a, onClose }: { a: Admin; onClose: () => void }) {
  const { data: list } = useQuery(() => api.adminLogins(a.id).catch(() => [] as AdminLogin[]), [a.id]);
  return (
    <Modal title={`سابقه‌ی ورود ${a.name}`} onClose={onClose}>
      {!list ? <Skel h={120} /> : !list.length ? <div className="small mute">ورودی ثبت نشده.</div> : (
        <div className="col" style={{ gap: 0, maxHeight: '55vh', overflowY: 'auto' }}>
          {list.map((x, i) => (
            <div key={i} className="list-item small">
              <span className="sp"><b>{uaName(x.ua)}</b><div className="tiny sub ltr" style={{ textAlign: 'right' }}>{x.ip}</div></span>
              <span className="tiny sub num" style={{ textAlign: 'left' }}>{jdate(x.at)} · {jtime(x.at)}<br />{ago(x.at)}</span>
            </div>
          ))}
        </div>
      )}
      <div className="tiny sub">{fa(50)} ورود آخر نشون داده می‌شه. اگه ورودی رو نمی‌شناسی، «خروج از همه‌ی دستگاه‌ها» رو بزن و رمز رو عوض کن.</div>
    </Modal>
  );
}
