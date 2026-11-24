import { useEffect, useRef, useState } from 'react';
import { api } from '../api';
import type { Ticket, TicketStatus } from '../api/types';
import { useQuery, useAction } from '../lib/hooks';
import { Skel } from '../components/ui';
import { ago, fa, jdate, jtime } from '../lib/format';

const ST: Record<TicketStatus, [string, string]> = { open: ['باز', 'p-warn'], waiting: ['منتظر کاربر', 'p-brand'], closed: ['بسته', 'p-mute'] };
const QUICK = ['سلام، ممنون از پیامتون. در حال بررسی هستیم و خبرتون می‌کنیم.', 'لطفاً برنامه رو یک‌بار کامل ببندید و دوباره باز کنید و نتیجه رو بگید.', 'مشکل برطرف شد. اگه باز هم پیش اومد همین‌جا بنویسید.', 'لطفاً نسخه‌ی برنامه و مدل گوشی رو بفرستید.'];

export default function Support() {
  const [tab, setTab] = useState<TicketStatus | 'all'>('open');
  const [q, setQ] = useState('');
  const [sel, setSel] = useState<string | null>(null);
  const { data, error } = useQuery(() => api.tickets(), []);
  const list = (data?.list ?? []).filter((t) => (tab === 'all' || t.status === tab) && (!q || t.phone.includes(q) || t.subject.includes(q)));
  const cnt = (s: TicketStatus) => data?.list.filter((t) => t.status === s).length ?? 0;
  const cur = data?.list.find((t) => t.id === sel) ?? null;
  return (
    <>
      <div className="top"><div><h1>پشتیبانی</h1><div className="sub small">پیام‌هایی که کاربرها از داخل برنامه می‌فرستن</div></div></div>
      {error && <div className="card bad">{error}</div>}
      <div className="split">
        <div className="card flush" style={{ display: cur ? undefined : 'block' }} data-hide-mobile={cur ? '1' : undefined}>
          <div className="row" style={{ padding: 12, gap: 8 }}>
            <div className="seg">{(['open', 'waiting', 'closed', 'all'] as const).map((s) => <button key={s} className={tab === s ? 'on' : ''} onClick={() => setTab(s)}>{s === 'all' ? 'همه' : ST[s][0]}{s !== 'all' && cnt(s) > 0 ? ` ${fa(cnt(s))}` : ''}</button>)}</div>
            <input className="inp sp" style={{ minWidth: 140 }} placeholder="جستجوی شماره یا موضوع" value={q} onChange={(e) => setQ(e.target.value)} />
          </div>
          {!data && !error ? <div style={{ padding: 16 }}><Skel h={200} /></div> : list.map((t) => (
            <div key={t.id} className="list-item" style={{ padding: '12px 16px', cursor: 'pointer', background: sel === t.id ? 'var(--soft)' : undefined }} onClick={() => setSel(t.id)}>
              <div className="sp" style={{ minWidth: 0 }}>
                <div className="b" style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{t.priority === 'high' && <span className="bad">● </span>}{t.subject}</div>
                <div className="tiny sub"><span className="ltr">{fa(t.phone)}</span> · {fa(t.count)} پیام{t.assignee ? ` · ${t.assignee}` : ''}</div>
              </div>
              <div className="col" style={{ alignItems: 'flex-end', gap: 4 }}><span className={'pill ' + ST[t.status][1]}>{ST[t.status][0]}</span><span className="tiny sub">{ago(t.updatedAt)}</span></div>
            </div>
          ))}
          {data && !list.length && <div className="empty">{tab === 'open' ? 'تیکت بازی نیست 🎉' : 'چیزی پیدا نشد'}</div>}
        </div>
        {cur ? <Thread t={cur} team={data?.team ?? []} onBack={() => setSel(null)} /> : <div className="card empty hide-mobile">یک گفتگو رو انتخاب کن</div>}
      </div>
      <div className="card small sub">نکته: پشتیبانی داخل برنامه از نسخه‌ی بعدی اپ فعال می‌شه؛ تا اون موقع این صفحه خالی می‌مونه.</div>
    </>
  );
}

function Thread({ t, team, onBack }: { t: Ticket; team: string[]; onBack: () => void }) {
  const { data: msgs } = useQuery(() => api.ticket(t.id), [t.id, t.updatedAt]);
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
      <div className="chips">{QUICK.map((s, i) => <button key={i} className="chip" onClick={() => setText(s)}>{s.slice(0, 22)}…</button>)}</div>
      <textarea className="inp" rows={3} value={text} onChange={(e) => setText(e.target.value)} placeholder="پاسخ…" />
      <div className="row"><button className="btn pri" disabled={!text.trim()} onClick={() => send(false)}>ارسال</button><button className="btn" disabled={!text.trim()} onClick={() => send(true)}>ارسال و بستن</button></div>
    </div>
  );
}
