import { useEffect, useRef, useState } from 'react';
import { ctx, MoreButton, type MenuItem } from '../components/menu';
import { openUser, copy } from '../lib/bus';
import { Modal, Icon } from '../components/ui';
import { toast } from '../lib/hooks';
import { api } from '../api';
import type { Ticket, TicketStatus, Canned } from '../api/types';
import { useQuery, useAction } from '../lib/hooks';
import { Skel } from '../components/ui';
import { ago, fa, jdate, jtime } from '../lib/format';

const ST: Record<TicketStatus, [string, string]> = { open: ['باز', 'p-warn'], waiting: ['منتظر کاربر', 'p-brand'], closed: ['بسته', 'p-mute'] };
const stars = (n: number) => '★'.repeat(n) + '☆'.repeat(5 - n);

export default function Support() {
  const [tab, setTab] = useState<TicketStatus | 'all'>('open');
  const [q, setQ] = useState('');
  const [sel, setSel] = useState<string | null>(() => { const t = sessionStorage.getItem('inzo-open-ticket'); sessionStorage.removeItem('inzo-open-ticket'); return t; });
  const [cannedOpen, setCannedOpen] = useState(false);
  const { data, error } = useQuery(() => api.tickets(), []);
  const act = useAction();
  const menu = (t: Ticket): MenuItem[] => [
    { header: t.subject },
    { label: 'باز کردن', icon: <Icon.chat />, onClick: () => setSel(t.id) },
    { label: 'پرونده‌ی کاربر', icon: <Icon.user />, onClick: () => openUser(t.userId) },
    { label: 'کپی شماره', icon: <Icon.copy />, onClick: async () => { await copy(t.phone); toast('کپی شد'); } },
    '-',
    ...(data?.team ?? []).map((u) => ({ label: `سپردن به ${u}`, icon: <Icon.team />, disabled: t.assignee === u, onClick: () => act(() => api.assign(t.id, u), 'سپرده شد') })),
    '-',
    { label: t.priority === 'high' ? 'عادی کن' : 'فوری کن', icon: <Icon.alert />, onClick: () => act(() => api.ticketStatus(t.id, t.status, t.priority === 'high' ? 'normal' : 'high')) },
    t.status === 'closed'
      ? { label: 'باز کردن دوباره', icon: <Icon.undo />, onClick: () => act(() => api.ticketStatus(t.id, 'open'), 'باز شد') }
      : { label: 'بستن', icon: <Icon.check />, onClick: () => act(() => api.ticketStatus(t.id, 'closed'), 'بسته شد', () => api.ticketStatus(t.id, t.status)) },
  ];
  const list = (data?.list ?? []).filter((t) => (tab === 'all' || t.status === tab) && (!q || t.phone.includes(q) || t.subject.includes(q)));
  const cnt = (s: TicketStatus) => data?.list.filter((t) => t.status === s).length ?? 0;
  const cur = data?.list.find((t) => t.id === sel) ?? null;
  const rated = (data?.list ?? []).filter((t) => t.rating);
  const avg = rated.length ? rated.reduce((a, t) => a + (t.rating ?? 0), 0) / rated.length : null;
  return (
    <>
      <div className="top"><div><h1>پشتیبانی</h1><div className="sub small">پیام‌هایی که کاربرها از داخل برنامه می‌فرستن{avg !== null && <> · میانگین رضایت <b>{fa(avg.toFixed(1))}</b> از ۵ ({fa(rated.length)} امتیاز)</>}</div></div><button className="btn" onClick={() => setCannedOpen(true)}><Icon.edit /> جواب‌های آماده</button></div>
      {error && <div className="card bad">{error}</div>}
      <div className="split">
        <div className="card flush" style={{ display: cur ? undefined : 'block' }} data-hide-mobile={cur ? '1' : undefined}>
          <div className="row" style={{ padding: 12, gap: 8 }}>
            <div className="seg">{(['open', 'waiting', 'closed', 'all'] as const).map((s) => <button key={s} className={tab === s ? 'on' : ''} onClick={() => setTab(s)}>{s === 'all' ? 'همه' : ST[s][0]}{s !== 'all' && cnt(s) > 0 ? ` ${fa(cnt(s))}` : ''}</button>)}</div>
            <input className="inp sp" style={{ minWidth: 140 }} placeholder="جستجوی شماره یا موضوع" value={q} onChange={(e) => setQ(e.target.value)} />
          </div>
          {!data && !error ? <div style={{ padding: 16 }}><Skel h={200} /></div> : list.map((t) => (
            <div key={t.id} className="list-item" style={{ padding: '12px 16px', cursor: 'pointer', background: sel === t.id ? 'var(--soft)' : undefined }} onClick={() => setSel(t.id)} {...ctx(() => menu(t))}>
              <div className="sp" style={{ minWidth: 0 }}>
                <div className="b" style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{t.priority === 'high' && <span className="bad">● </span>}{t.subject}</div>
                <div className="tiny sub"><span className="ltr">{fa(t.phone)}</span> · {fa(t.count)} پیام{t.assignee ? ` · ${t.assignee}` : ''}</div>
              </div>
              <div className="col" style={{ alignItems: 'flex-end', gap: 4 }}><span className={'pill ' + ST[t.status][1]}>{ST[t.status][0]}</span><span className="tiny sub">{t.rating ? <span className="stars" title={`${t.rating} از ۵`}>{stars(t.rating)}</span> : ago(t.updatedAt)}</span></div>
              <span onClick={(e) => e.stopPropagation()}><MoreButton items={() => menu(t)} /></span>
            </div>
          ))}
          {data && !list.length && <div className="empty">{tab === 'open' ? 'تیکت بازی نیست 🎉' : 'چیزی پیدا نشد'}</div>}
        </div>
        {cur ? <Thread t={cur} team={data?.team ?? []} onBack={() => setSel(null)} /> : <div className="card empty hide-mobile">یک گفتگو رو انتخاب کن</div>}
      </div>
      {cannedOpen && <CannedModal onClose={() => setCannedOpen(false)} />}
    </>
  );
}

function Thread({ t, team, onBack }: { t: Ticket; team: string[]; onBack: () => void }) {
  const { data: th } = useQuery(() => api.ticket(t.id), [t.id, t.updatedAt]);
  const { data: canned } = useQuery(() => api.canned(), []);
  const msgs = th?.msgs;
  const [text, setText] = useState('');
  const act = useAction();
  const end = useRef<HTMLDivElement>(null);
  useEffect(() => { end.current?.scrollIntoView({ block: 'nearest' }); }, [msgs]);
  const send = async (close: boolean) => { if (await act(() => api.reply(t.id, text.trim(), close), close ? 'ارسال و بسته شد' : 'ارسال شد')) setText(''); };
  return (
    <div className="card col thread" style={{ gap: 10 }}>
      <div className="row">
        <button className="btn sm show-mobile" onClick={onBack}>→ برگشت</button>
        <div className="sp" style={{ minWidth: 0 }}><div className="b">{t.subject}</div><div className="tiny sub"><a className="ltr" href={`tel:${t.phone}`}>{fa(t.phone)}</a> · {jdate(t.createdAt)}</div></div>
      </div>
      <div className="row" style={{ gap: 6 }}>
        <select className="inp" style={{ width: 'auto' }} value={t.status} onChange={(e) => act(() => api.ticketStatus(t.id, e.target.value as TicketStatus))}>{Object.entries(ST).map(([k, [l]]) => <option key={k} value={k}>{l}</option>)}</select>
        <select className="inp" style={{ width: 'auto' }} value={t.assignee ?? ''} onChange={(e) => act(() => api.assign(t.id, e.target.value), 'سپرده شد')}><option value="">بدون مسئول</option>{team.map((u) => <option key={u} value={u}>{u}</option>)}</select>
        <button className={'btn sm' + (t.priority === 'high' ? ' pri' : '')} onClick={() => act(() => api.ticketStatus(t.id, t.status, t.priority === 'high' ? 'normal' : 'high'))}>{t.priority === 'high' ? 'فوری' : 'عادی'}</button>
      </div>
      <div className="col" style={{ gap: 8, maxHeight: '52vh', overflowY: 'auto', padding: '4px 2px' }}>
        {!msgs ? <Skel h={120} /> : msgs.map((m, i) => (
          <div key={i} className={'msg ' + m.from}><div style={{ whiteSpace: 'pre-wrap' }}>{m.text}</div><div className="tiny" style={{ opacity: 0.7, marginTop: 4 }}>{m.from === 'admin' ? (m.by ?? 'پشتیبانی') + ' · ' : ''}{jtime(m.at)} {jdate(m.at)}</div></div>
        ))}
        <div ref={end} />
      </div>
      {th?.rating ? <div className="small">امتیاز کاربر: <span className="stars">{stars(th.rating)}</span></div> : null}
      <div className="chips">{(canned ?? []).map((c) => <button key={c.id} className="chip" title={c.text} onClick={() => setText((x) => (x ? x + '\n' : '') + c.text)}>{c.title}</button>)}</div>
      <textarea className="inp" rows={3} value={text} onChange={(e) => setText(e.target.value)} placeholder="پاسخ…" />
      <div className="row"><button className="btn pri" disabled={!text.trim()} onClick={() => send(false)}>ارسال</button><button className="btn" disabled={!text.trim()} onClick={() => send(true)}>ارسال و بستن</button></div>
    </div>
  );
}

function CannedModal({ onClose }: { onClose: () => void }) {
  const { data } = useQuery(() => api.canned(), []);
  const [edit, setEdit] = useState<Partial<Canned> | null>(null);
  const act = useAction();
  return (
    <Modal title="جواب‌های آماده" onClose={onClose}>
      {!edit ? (
        <>
          {(data ?? []).map((c) => (
            <div key={c.id} className="list-item">
              <div className="sp" style={{ minWidth: 0 }}><div className="b small">{c.title}</div><div className="tiny sub" style={{ whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{c.text}</div></div>
              <button className="btn sm" onClick={() => setEdit(c)}>ویرایش</button>
              <button className="btn sm ghost" aria-label="حذف" onClick={() => confirm('حذف بشه؟') && act(() => api.removeCanned(c.id), 'حذف شد', () => api.saveCanned({ title: c.title, text: c.text }))}><Icon.trash /></button>
            </div>
          ))}
          {data && !data.length && <div className="small mute">هنوز جوابی نساختی.</div>}
          <button className="btn pri" onClick={() => setEdit({ title: '', text: '' })}>+ جواب جدید</button>
        </>
      ) : (
        <>
          <label className="field">عنوان کوتاه (روی دکمه)<input className="inp" value={edit.title ?? ''} onChange={(e) => setEdit({ ...edit, title: e.target.value })} autoFocus /></label>
          <label className="field">متن جواب<textarea className="inp" rows={5} value={edit.text ?? ''} onChange={(e) => setEdit({ ...edit, text: e.target.value })} /></label>
          <div className="row"><button className="btn pri" disabled={!edit.title?.trim() || !edit.text?.trim()} onClick={async () => { if (await act(() => api.saveCanned({ id: edit.id, title: edit.title!.trim(), text: edit.text!.trim() }), 'ذخیره شد')) setEdit(null); }}>ذخیره</button><button className="btn" onClick={() => setEdit(null)}>برگشت</button></div>
        </>
      )}
    </Modal>
  );
}
