// Inzo to Inzo (0.49): counts only — the panel can't read chats. Reports show only
// the reported message (and the earlier ones the reporter added).
import { useState } from 'react';
import { call } from '../api';
import type { Admin } from '../api/types';
import { useQuery, useAction } from '../lib/hooks';
import { Kpi, Modal, Skel } from '../components/ui';
import { openUser } from '../lib/bus';
import { ago, fa, jdate, num } from '../lib/format';

const REASONS: Record<string, string> = { spam: 'هرزنامه', scam: 'کلاهبرداری', abuse: 'توهین یا مزاحمت', illegal: 'کالای غیرمجاز', fake: 'جعل هویت', other: 'چیز دیگه' };
const STATUS: Record<string, [string, string]> = {
  open: ['باز', 'p-warn'], warned: ['هشدار داده شد', 'p-brand'], limited: ['محدود شد', 'p-bad'], banned: ['بسته شد', 'p-bad'], dismissed: ['رد شد', 'p-mute'],
};

type Shop = { id: string; phone: string; handle: string; title: string; warned: number; limitedUntil: number | null; banned: boolean; reports: number };
type Report = {
  id: string; at: number; reason: string; note: string; text: string; verified: boolean; context: { id: number; mine: boolean; at: string; text: string }[];
  hasMedia: boolean; status: string; decisionNote: string; decidedBy: string | null; decidedAt: number | null; reporter: Shop; reported: Shop;
};

function Who({ s }: { s: Shop }) {
  return (
    <span style={{ cursor: 'pointer' }} onClick={() => openUser(s.id)}>
      <b>{s.title || '—'}</b> {s.handle && <span className="ltr sub">@{s.handle}</span>} <span className="tiny sub ltr">{fa(s.phone)}</span>
      {s.banned && <span className="pill p-bad" style={{ marginInlineStart: 6 }}>بسته</span>}
      {s.limitedUntil && <span className="pill p-warn" style={{ marginInlineStart: 6 }}>محدود تا {jdate(s.limitedUntil)}</span>}
      {s.reports > 1 && <span className="tiny sub" style={{ marginInlineStart: 6 }}>{fa(s.reports)} گزارش</span>}
    </span>
  );
}

export default function Net({ me }: { me: Admin }) {
  const { data: d, error } = useQuery(() => call<any>('net'), []);
  const [open, setOpen] = useState<Report | null>(null);
  const [f, setF] = useState<'open' | 'all'>('open');
  const act = useAction();
  if (error) return <div className="card bad">{error}</div>;
  if (!d) return <Skel h={300} />;
  const reports: Report[] = d.reports.filter((r: Report) => f === 'all' || r.status === 'open');
  const maxDay = Math.max(1, ...d.days.map((x: any) => x.messages));
  return (
    <>
      <div className="top"><div><h1>اینزو به اینزو</h1><div className="sub small">ارتباط فروشگاه‌ها با هم · محتوای گفتگوها روی گوشی قفل می‌شه و پنل هیچ راهی برای خوندنشون نداره؛ فقط پیام‌های گزارش‌شده</div></div></div>
      <div className="grid kpis">
        <Kpi label="فروشگاه با شناسه" value={num(d.profiles)} unit={`${fa(d.listed)} در فهرست · ${fa(d.wholesale)} عمده`} money={false} />
        <Kpi label="ارتباط فعال" value={num(d.links)} unit={`${fa(d.pending)} منتظر جواب · ${fa(d.blocked)} بلاک`} money={false} />
        <Kpi label="پیام در ۷ روز" value={num(d.messages7)} unit="پیام (فقط شمارش)" money={false} />
        <Kpi label="گزارش باز" value={num(d.openReports)} unit={`${fa(d.adopted)} محصول اضافه‌شده از فروشگاه دیگه`} money={false} />
      </div>
      <div className="card">
        <div className="cardhead"><h2>پیام‌ها و ارتباط‌های تازه — ۱۴ روز</h2></div>
        <div className="row" style={{ alignItems: 'flex-end', gap: 6, height: 120, direction: 'ltr' }}>
          {d.days.map((x: any) => (
            <div key={x.day} title={`${jdate(new Date(x.day).getTime())}: ${fa(x.messages)} پیام، ${fa(x.links)} ارتباط`} style={{ flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 4 }}>
              <div style={{ width: '100%', height: Math.round((96 * x.messages) / maxDay) + 2, background: 'var(--brand)', borderRadius: 4 }} />
              <div className="tiny sub">{fa(new Date(x.day).getDate())}</div>
            </div>
          ))}
        </div>
      </div>
      <div className="card flush">
        <div className="cardhead" style={{ padding: '14px 16px 0' }}>
          <h2>گزارش‌ها</h2>
          <div className="seg"><button className={f === 'open' ? 'on' : ''} onClick={() => setF('open')}>باز</button><button className={f === 'all' ? 'on' : ''} onClick={() => setF('all')}>همه</button></div>
        </div>
        {reports.length === 0 ? <div className="empty small sub" style={{ padding: 16 }}>{f === 'open' ? 'گزارش بازی نیست 👌' : 'هنوز گزارشی نیومده.'}</div> : (
          <div className="tw"><table className="t">
            <thead><tr><th>کی</th><th>گزارش‌شده</th><th>دلیل</th><th>پیام</th><th>وضعیت</th><th /></tr></thead>
            <tbody>{reports.map((r) => (
              <tr key={r.id} className="click" onClick={() => setOpen(r)}>
                <td className="tiny">{ago(r.at)}</td>
                <td><Who s={r.reported} /></td>
                <td><span className="pill p-mute">{REASONS[r.reason] ?? r.reason}</span></td>
                <td className="small" style={{ maxWidth: 320, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{r.text}</td>
                <td><span className={'pill ' + (STATUS[r.status]?.[1] ?? '')}>{STATUS[r.status]?.[0] ?? r.status}</span></td>
                <td><button className="btn sm">بررسی</button></td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
      </div>
      {d.restricted.length > 0 && (
        <div className="card">
          <div className="cardhead"><h2>محدود و بسته‌شده‌ها</h2></div>
          {d.restricted.map((s: Shop) => (
            <div key={s.id} className="row small" style={{ padding: '6px 0', borderBottom: '1px solid var(--line)' }}>
              <span className="sp"><Who s={s} /></span>
              {me.role === 'owner' && <button className="btn sm" onClick={() => confirm('محدودیت برداشته بشه؟') && act(() => call('netLift', { userId: s.id }), 'برداشته شد')}>برداشتن محدودیت</button>}
            </div>
          ))}
        </div>
      )}
      {open && <ReportModal r={open} me={me} onClose={() => setOpen(null)} />}
    </>
  );
}

function ReportModal({ r, me, onClose }: { r: Report; me: Admin; onClose: () => void }) {
  const [note, setNote] = useState('');
  const [days, setDays] = useState(7);
  const [media, setMedia] = useState<{ kind: string; data: string } | null>(null);
  const act = useAction();
  const decide = async (action: string, label: string) => {
    if (action === 'ban' && !confirm('دسترسی «اینزو به اینزو» این فروشگاه کامل بسته بشه؟')) return;
    if (await act(() => call('netDecide', { id: r.id, action, note, days }), label)) onClose();
  };
  return (
    <Modal title={`گزارش — ${REASONS[r.reason] ?? r.reason}`} onClose={onClose}>
      <div className="small" style={{ marginBottom: 8 }}>گزارش‌دهنده: <Who s={r.reporter} /></div>
      <div className="small" style={{ marginBottom: 12 }}>گزارش‌شده: <Who s={r.reported} /></div>
      {r.note && <div className="card small" style={{ marginBottom: 10 }}>توضیح گزارش‌دهنده: {r.note}</div>}
      {r.context.length > 0 && (
        <div style={{ marginBottom: 8 }}>
          <div className="tiny sub" style={{ marginBottom: 4 }}>پیام‌های قبلش (گزارش‌دهنده انتخاب کرده):</div>
          {r.context.map((c) => (
            <div key={c.id} className="small" style={{ padding: '6px 10px', margin: '3px 0', borderRadius: 10, background: c.mine ? 'var(--soft, #f3f1fb)' : 'var(--line)', whiteSpace: 'pre-wrap' }}>
              <span className="tiny sub">{c.mine ? 'گزارش‌دهنده' : 'گزارش‌شده'} · {ago(new Date(c.at).getTime())}</span><br />{c.text}
            </div>
          ))}
        </div>
      )}
      <div className="tiny sub" style={{ marginBottom: 4 }}>پیام گزارش‌شده {r.verified ? '✓ (تأیید شد که واقعاً از همین فروشگاه رسیده)' : '(باز نشد)'}:</div>
      <div className="card" style={{ whiteSpace: 'pre-wrap', borderColor: 'var(--bad, #c0392b)' }}>{r.text}</div>
      {r.hasMedia && !media && <button className="btn sm" style={{ marginBottom: 10 }} onClick={async () => { try { setMedia(await call<any>('netReportMedia', { id: r.id })); } catch (e) { alert(String((e as Error).message ?? e)); } }}>نمایش عکس/ویس همین پیام</button>}
      {media && (media.kind === 'image' ? <img src={media.data} alt="" style={{ maxWidth: '100%', maxHeight: 320, borderRadius: 10, marginBottom: 10 }} /> : <audio controls src={media.data} style={{ width: '100%', marginBottom: 10 }} />)}
      {r.status !== 'open' && <div className="small sub" style={{ marginBottom: 10 }}>تصمیم: {STATUS[r.status]?.[0]} {r.decidedBy ? `— ${r.decidedBy}` : ''} {r.decidedAt ? `(${jdate(r.decidedAt)})` : ''} {r.decisionNote && `· ${r.decisionNote}`}</div>}
      <div className="row small" style={{ gap: 6, marginBottom: 10 }}>
        <span className="sub">مدرک بیشتر (پیام در چت INZO):</span>
        <button className="btn sm" onClick={() => act(() => call('netAsk', { id: r.id, who: 'reporter' }), 'از گزارش‌دهنده خواسته شد')}>از گزارش‌دهنده</button>
        <button className="btn sm" onClick={() => act(() => call('netAsk', { id: r.id, who: 'reported' }), 'از گزارش‌شده خواسته شد')}>از گزارش‌شده</button>
      </div>
      <label className="field">توضیح تصمیم (به کاربر هم گفته می‌شه)<input className="inp" value={note} maxLength={500} onChange={(e) => setNote(e.target.value)} /></label>
      <div className="row" style={{ gap: 6, flexWrap: 'wrap' }}>
        <button className="btn" onClick={() => decide('dismiss', 'رد شد')}>رد گزارش</button>
        <button className="btn" onClick={() => decide('warn', 'هشدار رفت')}>هشدار</button>
        <span className="row small" style={{ gap: 4 }}>
          <input className="inp num" style={{ width: 54, height: 34, textAlign: 'center' }} value={fa(days)} onChange={(e) => setDays(Math.max(1, Math.min(90, Number(e.target.value.replace(/[۰-۹]/g, (c) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c))).replace(/\D/g, '')) || 1)))} /> روز
          <button className="btn" onClick={() => decide('limit', 'محدود شد')}>محدود کن</button>
        </span>
        {me.role === 'owner' && <button className="btn danger" onClick={() => decide('ban', 'بسته شد')}>بستن کامل</button>}
      </div>
    </Modal>
  );
}
