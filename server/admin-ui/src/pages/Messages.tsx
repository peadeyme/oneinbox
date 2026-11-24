import { useState } from 'react';
import { api } from '../api';
import type { Audience, Admin } from '../api/types';
import { AUDIENCES } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Skel, Icon } from '../components/ui';
import { num, fa, ago, jdate, parseJ, pct } from '../lib/format';

export default function Messages({ me }: { me: Admin }) {
  const { data, error } = useQuery(() => api.messages(), []);
  const { data: rem } = useQuery(() => api.reminders(), []);
  const [add, setAdd] = useState(false);
  const act = useAction();
  return (
    <>
      <div className="top"><div><h1>پیام به کاربرها</h1><div className="sub small">پیام داخل برنامه برای یک گروه یا یک نفر · یادآوری پیامکی تمدید</div></div><button className="btn pri" onClick={() => setAdd(true)}><Icon.plus /> پیام جدید</button></div>
      {error && <div className="card bad">{error}</div>}
      <div className="split">
        <div className="card flush">
          {!data ? <div style={{ padding: 16 }}><Skel h={240} /></div> : data.list.length === 0 ? <div className="empty">هنوز پیامی نفرستادی.</div> : data.list.map((m) => (
            <div key={m.id} className="list-item" style={{ padding: '14px 16px', alignItems: 'flex-start' }}>
              <div className="sp" style={{ minWidth: 0 }}>
                <div className="row" style={{ gap: 8 }}><span className="b">{m.title}</span><span className={'pill ' + (!m.active ? 'p-mute' : m.endsAt && m.endsAt < Date.now() ? 'p-mute' : 'p-good')}>{!m.active ? 'متوقف' : m.endsAt && m.endsAt < Date.now() ? 'تمام‌شده' : 'فعال'}</span></div>
                <div className="small" style={{ margin: '4px 0', whiteSpace: 'pre-wrap' }}>{m.body}</div>
                <div className="tiny sub">{AUDIENCES[m.audience]} · {fa(m.seen)} از {fa(m.reach)} نفر دیدن{m.reach ? ` (${pct((m.seen / m.reach) * 100, 0)})` : ''} · {m.by} · {ago(m.startsAt)}{m.endsAt ? ` · تا ${jdate(m.endsAt)}` : ''}</div>
              </div>
              <button className={'switch' + (m.active ? ' on' : '')} aria-label="فعال/متوقف" onClick={() => act(() => api.toggleMessage(m.id))} />
            </div>
          ))}
        </div>
        <Reminders data={rem} canEdit={me.role !== 'finance'} />
      </div>
      {add && <Compose counts={data?.counts ?? {}} onClose={() => setAdd(false)} />}
    </>
  );
}

function Reminders({ data, canEdit }: { data: Awaited<ReturnType<typeof api.reminders>> | null; canEdit: boolean }) {
  const [v, setV] = useState<any>(null);
  const act = useAction();
  if (!data) return <Skel h={300} />;
  const s = v ?? data.settings;
  return (
    <div className="card">
      <h2 style={{ marginBottom: 4 }}>یادآوری پیامکی</h2>
      <div className="small sub" style={{ marginBottom: 8 }}>هر ساعت چک می‌شه (۱۰ صبح تا ۹ شب) و به هر نفر برای هر تاریخ پایان فقط یک بار پیامک می‌ره.</div>
      {data.smsLog && <div className="pill p-warn" style={{ marginBottom: 8 }}>پیامک هنوز وصل نیست — فعلاً فقط ثبت می‌شه</div>}
      <label className="row small" style={{ padding: '6px 0' }}><button disabled={!canEdit} className={'switch' + (s.sub ? ' on' : '')} onClick={() => setV({ ...s, sub: !s.sub })} aria-label="یادآوری تمدید" /> تمدید اشتراک، <input className="inp num" style={{ width: 54, height: 32, textAlign: 'center' }} value={fa(s.subDays)} onChange={(e) => setV({ ...s, subDays: Number(e.target.value.replace(/[۰-۹]/g, (c) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c))).replace(/\D/g, '')) || 1 })} /> روز قبل {!data.templates.sub && !data.smsLog && <span className="pill p-bad">قالب ندارد</span>}</label>
      <label className="row small" style={{ padding: '6px 0' }}><button disabled={!canEdit} className={'switch' + (s.trial ? ' on' : '')} onClick={() => setV({ ...s, trial: !s.trial })} aria-label="یادآوری دوره‌ی رایگان" /> پایان دوره‌ی رایگان، <input className="inp num" style={{ width: 54, height: 32, textAlign: 'center' }} value={fa(s.trialDays)} onChange={(e) => setV({ ...s, trialDays: Number(e.target.value.replace(/[۰-۹]/g, (c) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c))).replace(/\D/g, '')) || 1 })} /> روز قبل {!data.templates.trial && !data.smsLog && <span className="pill p-bad">قالب ندارد</span>}</label>
      {v && <button className="btn pri sm" onClick={async () => { if (await act(() => api.saveReminders(v), 'ذخیره شد')) setV(null); }}>ذخیره</button>}
      <h3 style={{ margin: '14px 0 6px' }}>آخرین یادآوری‌ها</h3>
      {data.list.length === 0 && <div className="small mute">هنوز یادآوری‌ای نرفته.</div>}
      {data.list.slice(0, 20).map((r, i) => (
        <div key={i} className="row small" style={{ padding: '5px 0', borderBottom: '1px solid var(--line)' }}>
          <span className="ltr num sp" style={{ textAlign: 'right' }}>{fa(r.phone)}</span>
          <span className="sub">{r.kind === 'sub' ? 'تمدید' : 'دوره‌ی رایگان'}</span>
          <span className={'pill ' + (r.status === 'sent' ? 'p-good' : r.status === 'failed' ? 'p-bad' : 'p-mute')}>{r.status === 'sent' ? 'ارسال شد' : r.status === 'failed' ? 'ناموفق' : 'ثبت (تست)'}</span>
          <span className="tiny sub" style={{ width: 70 }}>{ago(r.at)}</span>
        </div>
      ))}
    </div>
  );
}

function Compose({ counts, onClose }: { counts: Record<string, number>; onClose: () => void }) {
  const [v, setV] = useState({ title: '', body: '', link: '', audience: 'all' as Audience, phone: '', until: '' });
  const act = useAction();
  const until = v.until ? parseJ(v.until) : null;
  const ok = v.title.trim() && v.body.trim() && (v.audience !== 'user' || v.phone.trim()) && (!v.until || until);
  return (
    <Modal title="پیام جدید داخل برنامه" onClose={onClose}>
      <label className="field">برای<select className="inp" value={v.audience} onChange={(e) => setV({ ...v, audience: e.target.value as Audience })}>{Object.entries(AUDIENCES).map(([k, l]) => <option key={k} value={k}>{l}{k !== 'user' && counts[k] != null ? ` — ${num(counts[k])} نفر` : ''}</option>)}</select></label>
      {v.audience === 'user' && <label className="field">شماره موبایل<input className="inp ltr num" value={v.phone} onChange={(e) => setV({ ...v, phone: e.target.value })} placeholder="09…" /></label>}
      <label className="field">عنوان<input className="inp" maxLength={120} value={v.title} onChange={(e) => setV({ ...v, title: e.target.value })} /></label>
      <label className="field">متن<textarea className="inp" rows={4} maxLength={1000} value={v.body} onChange={(e) => setV({ ...v, body: e.target.value })} /></label>
      <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
        <label className="field">لینک (اختیاری)<input className="inp ltr" value={v.link} onChange={(e) => setV({ ...v, link: e.target.value })} placeholder="https://" /></label>
        <label className="field">نمایش تا (اختیاری)<input className="inp ltr num" value={v.until} onChange={(e) => setV({ ...v, until: e.target.value })} placeholder="۱۴۰۵/۰۹/۳۰" /></label>
      </div>
      <div className="row"><button className="btn pri" disabled={!ok} onClick={async () => { if (await act(() => api.saveMessage({ title: v.title, body: v.body, link: v.link || undefined, audience: v.audience, phone: v.phone || undefined, endsAt: until ? until + 86399000 : undefined }), 'پیام فرستاده شد')) onClose(); }}>بفرست</button><button className="btn" onClick={onClose}>انصراف</button></div>
      <div className="tiny sub">کاربر دفعه‌ی بعد که برنامه رو باز کنه می‌بینه.</div>
    </Modal>
  );
}
