import { useState } from 'react';
import { api } from '../api';
import { planOf } from '../api/config';
import { useQuery, useAction, toast } from '../lib/hooks';
import { Modal, Skel, Icon } from '../components/ui';
import { ctx, MoreButton, type MenuItem } from '../components/menu';
import { openUser, copy } from '../lib/bus';
import { toman, num, fa, ago, jdate } from '../lib/format';
import { exportXlsx } from '../lib/export';
import type { Followup, Renewal } from '../api/types';

const phone = (p: string) => fa(p.length === 11 ? `${p.slice(0, 4)} ${p.slice(4, 7)} ${p.slice(7)}` : p);

type Kind = 'checkout' | 'renewal' | 'trial';
type Target = { kind: 'checkout'; f: Followup } | { kind: 'renewal'; r: Renewal };

export default function Followups() {
  const [kind, setKind] = useState<Kind>('checkout');
  const [tab, setTab] = useState<'todo' | 'done'>('todo');
  const [sel, setSel] = useState<Target | null>(null);
  const { data, error } = useQuery(() => api.followups(), []);
  const { data: ren } = useQuery(() => api.renewals(), []);
  const act = useAction();

  const todo = (data ?? []).filter((x) => !x.contactedAt);
  const lost = todo.reduce((a, x) => a + x.amount, 0);
  const renPaid = (ren ?? []).filter((r) => r.kind === 'paid');
  const renTrial = (ren ?? []).filter((r) => r.kind === 'trial');
  const renList = kind === 'renewal' ? renPaid : renTrial;
  const renTodo = renList.filter((r) => !r.contactedAt);

  const baseMenu = (userId: string, ph: string): MenuItem[] => [
    { header: fa(ph) },
    { label: 'پرونده‌ی کاربر', icon: <Icon.user />, onClick: () => openUser(userId) },
    { label: 'تماس', icon: <Icon.phone />, onClick: () => { location.href = 'tel:' + ph; } },
    { label: 'کپی شماره', icon: <Icon.copy />, onClick: async () => { await copy(ph); toast('کپی شد'); } },
  ];
  const checkoutMenu = (x: Followup): MenuItem[] => [
    ...baseMenu(x.userId, x.phone), '-',
    x.contactedAt
      ? { label: 'برگردون به «منتظر تماس»', icon: <Icon.undo />, onClick: () => act(() => api.followup(x.token, false, ''), 'برگشت') }
      : { label: 'پیگیری شد…', icon: <Icon.check />, onClick: () => setSel({ kind: 'checkout', f: x }) },
  ];
  const renewMenu = (r: Renewal): MenuItem[] => [
    ...baseMenu(r.userId, r.phone), '-',
    r.contactedAt
      ? { label: 'برگردون به «منتظر تماس»', icon: <Icon.undo />, onClick: () => act(() => api.renewFollowup(r.userId, false, ''), 'برگشت') }
      : { label: 'پیگیری شد…', icon: <Icon.check />, onClick: () => setSel({ kind: 'renewal', r }) },
  ];

  return (
    <>
      <div className="top">
        <div><h1>پیگیری فروش</h1><div className="sub small">کسایی که به خرید نزدیک بودن یا اشتراکشون تموم شده — یه تماس کوتاه معمولاً فروش رو برمی‌گردونه</div></div>
        <button className="btn" disabled={!data} onClick={() => exportXlsx('Inzo-Followups', [
          { name: 'نیمه‌کاره', rows: (data ?? []).map((x) => ({ موبایل: x.phone, خرید: planOf(x.item).name, مبلغ: x.amount, دفعات: x.tries, زمان: jdate(x.at), پیگیری: x.contactedAt ? 'بله' : 'نه', یادداشت: x.note ?? '' })) },
          { name: 'تمدیدنشده', rows: renPaid.map((r) => ({ موبایل: r.phone, پکیج: planOf(r.plan).name, 'پایان': jdate(r.endedAt), 'تعداد خرید': r.paidCount, پیگیری: r.contactedAt ? 'بله' : 'نه', یادداشت: r.note ?? '' })) },
          { name: 'پایان رایگان', rows: renTrial.map((r) => ({ موبایل: r.phone, 'پایان': jdate(r.endedAt), پیگیری: r.contactedAt ? 'بله' : 'نه', یادداشت: r.note ?? '' })) },
        ])}><Icon.down /> اکسل</button>
      </div>
      {error && <div className="card bad">{error}</div>}

      <div className="seg big">
        <button className={kind === 'checkout' ? 'on' : ''} onClick={() => { setKind('checkout'); setTab('todo'); }}>خرید نیمه‌کاره {todo.length > 0 && <span className="n">{fa(todo.length)}</span>}</button>
        <button className={kind === 'renewal' ? 'on' : ''} onClick={() => { setKind('renewal'); setTab('todo'); }}>تمدید نکردن {renPaid.filter((r) => !r.contactedAt).length > 0 && <span className="n">{fa(renPaid.filter((r) => !r.contactedAt).length)}</span>}</button>
        <button className={kind === 'trial' ? 'on' : ''} onClick={() => { setKind('trial'); setTab('todo'); }}>رایگان تموم شد، نخرید {renTrial.filter((r) => !r.contactedAt).length > 0 && <span className="n">{fa(renTrial.filter((r) => !r.contactedAt).length)}</span>}</button>
      </div>

      {kind === 'checkout' ? (
        <>
          <div className="grid kpis">
            <div className="card kpi"><div className="lbl">منتظر تماس</div><div className="val">{num(todo.length)}<span className="unit">نفر</span></div></div>
            <div className="card kpi"><div className="lbl">ارزش خریدهای ناتمام</div><div className="val">{toman(lost)}<span className="unit">تومان</span></div></div>
            <div className="card kpi"><div className="lbl">پیگیری‌شده</div><div className="val">{num((data ?? []).length - todo.length)}<span className="unit">نفر</span></div></div>
          </div>
          <Tabs tab={tab} setTab={setTab} todo={todo.length} />
          <div className="card flush">
            {!data && !error ? <div style={{ padding: 16 }}><Skel h={240} /></div> : (() => {
              const list = (data ?? []).filter((x) => (tab === 'todo' ? !x.contactedAt : !!x.contactedAt));
              return (
                <div className="tw">
                  <table className="t" style={{ minWidth: 760 }}>
                    <thead><tr><th>موبایل</th><th>خرید</th><th className="n">مبلغ</th><th>دفعات تلاش</th><th>زمان</th><th>وضعیت فعلی</th><th /><th /></tr></thead>
                    <tbody>{list.map((x) => (
                      <tr key={x.token} className="click" onClick={() => openUser(x.userId)} {...ctx(() => checkoutMenu(x))}>
                        <td><a className="b ltr num" href={`tel:${x.phone}`} onClick={(e) => e.stopPropagation()} style={{ color: 'var(--ink)' }}>{phone(x.phone)}</a>{x.note && <div className="tiny sub">{x.note}</div>}</td>
                        <td className="small">{planOf(x.item).name}{x.coupon && <span className="pill p-brand" style={{ marginInlineStart: 6 }}>{x.coupon}</span>}</td>
                        <td className="n b">{toman(x.amount)}</td>
                        <td className="num small">{fa(x.tries)}</td>
                        <td className="small sub">{ago(x.at)}</td>
                        <td className="small">{x.plan === 'trial' ? 'دوره‌ی رایگان' : planOf(x.plan).name}{x.subEnd < Date.now() && <span className="mute"> · منقضی</span>}</td>
                        <td onClick={(e) => e.stopPropagation()}>{tab === 'todo' ? <button className="btn sm pri" onClick={() => setSel({ kind: 'checkout', f: x })}>پیگیری شد</button> : <span className="tiny sub">{x.by} · {x.contactedAt && ago(x.contactedAt)}</span>}</td>
                        <td onClick={(e) => e.stopPropagation()}><MoreButton items={() => checkoutMenu(x)} /></td>
                      </tr>
                    ))}</tbody>
                  </table>
                  {!list.length && <div className="empty">{tab === 'todo' ? 'خرید نیمه‌کاره‌ای نیست 🎉' : 'هنوز کسی پیگیری نشده.'}</div>}
                </div>
              );
            })()}
          </div>
        </>
      ) : (
        <>
          <div className="card small sub">
            {kind === 'renewal'
              ? 'کسایی که پکیج پولی داشتن و توی ۴۵ روز گذشته تموم شده، ولی دوباره نخریدن. مشتری‌ای که یه بار خریده، با یه تماس خیلی راحت‌تر برمی‌گرده.'
              : 'کسایی که دوره‌ی ۱۵ روزه‌ی رایگانشون توی ۴۵ روز گذشته تموم شده و هیچ پکیجی نخریدن. بپرس چی کم بود — جوابشون برای بهتر کردن اپ طلاست.'}
          </div>
          <Tabs tab={tab} setTab={setTab} todo={renTodo.length} />
          <div className="card flush">
            {!ren ? <div style={{ padding: 16 }}><Skel h={240} /></div> : (() => {
              const list = renList.filter((r) => (tab === 'todo' ? !r.contactedAt : !!r.contactedAt));
              return (
                <div className="tw">
                  <table className="t" style={{ minWidth: 700 }}>
                    <thead><tr><th>موبایل</th>{kind === 'renewal' && <th>آخرین پکیج</th>}<th>تموم شد</th>{kind === 'renewal' && <th className="n">دفعات خرید</th>}<th>آخرین فعالیت</th><th /><th /></tr></thead>
                    <tbody>{list.map((r) => (
                      <tr key={r.userId} className="click" onClick={() => openUser(r.userId)} {...ctx(() => renewMenu(r))}>
                        <td><a className="b ltr num" href={`tel:${r.phone}`} onClick={(e) => e.stopPropagation()} style={{ color: 'var(--ink)' }}>{phone(r.phone)}</a>{r.note && <div className="tiny sub">{r.note}</div>}</td>
                        {kind === 'renewal' && <td className="small">{planOf(r.plan).name}</td>}
                        <td className="small sub">{ago(r.endedAt)}</td>
                        {kind === 'renewal' && <td className="n num small">{fa(r.paidCount)}</td>}
                        <td className="small sub">{r.lastSeen ? ago(r.lastSeen) : '—'}</td>
                        <td onClick={(e) => e.stopPropagation()}>{tab === 'todo' ? <button className="btn sm pri" onClick={() => setSel({ kind: 'renewal', r })}>پیگیری شد</button> : <span className="tiny sub">{r.by} · {r.contactedAt && ago(r.contactedAt)}</span>}</td>
                        <td onClick={(e) => e.stopPropagation()}><MoreButton items={() => renewMenu(r)} /></td>
                      </tr>
                    ))}</tbody>
                  </table>
                  {!list.length && <div className="empty">{tab === 'todo' ? 'کسی منتظر تماس نیست 🎉' : 'هنوز کسی پیگیری نشده.'}</div>}
                </div>
              );
            })()}
          </div>
        </>
      )}
      {sel && <Done t={sel} onClose={() => setSel(null)} />}
    </>
  );
}

function Tabs({ tab, setTab, todo }: { tab: 'todo' | 'done'; setTab: (t: 'todo' | 'done') => void; todo: number }) {
  return (
    <div className="chips">
      <button className={'chip' + (tab === 'todo' ? ' on' : '')} onClick={() => setTab('todo')}>منتظر تماس <span className="n">{num(todo)}</span></button>
      <button className={'chip' + (tab === 'done' ? ' on' : '')} onClick={() => setTab('done')}>پیگیری‌شده</button>
    </div>
  );
}

function Done({ t, onClose }: { t: Target; onClose: () => void }) {
  const [note, setNote] = useState('');
  const act = useAction();
  const ph = t.kind === 'checkout' ? t.f.phone : t.r.phone;
  const quick = t.kind === 'checkout'
    ? ['تماس گرفتم، بعداً می‌خره', 'جواب نداد', 'مشکل درگاه داشت', 'منصرف شد']
    : ['تمدید می‌کنه', 'جواب نداد', 'گرون بود', 'قابلیتی کم داشت', 'دیگه لازم نداره'];
  return (
    <Modal title={`پیگیری ${phone(ph)}`} onClose={onClose}>
      <div className="chips">{quick.map((x) => <button key={x} className={'chip' + (note === x ? ' on' : '')} onClick={() => setNote(x)}>{x}</button>)}</div>
      <label className="field">نتیجه<input className="inp" value={note} onChange={(e) => setNote(e.target.value)} /></label>
      <div className="row"><button className="btn pri" onClick={async () => {
        const ok = t.kind === 'checkout'
          ? await act(() => api.followup(t.f.token, true, note), 'ثبت شد', () => api.followup(t.f.token, false, ''))
          : await act(() => api.renewFollowup(t.r.userId, true, note), 'ثبت شد', () => api.renewFollowup(t.r.userId, false, ''));
        if (ok) onClose();
      }}>ثبت</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}
