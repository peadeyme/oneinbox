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
  const [story, setStory] = useState(false);
  const act = useAction();
  return (
    <>
      <div className="top"><div><h1>پیام به کاربرها</h1><div className="sub small">پیام‌ها توی چت «INZO» (فقط تب «همه») دیده می‌شن · استوری برای قابلیت‌های جدید · یادآوری پیامکی</div></div><div className="row"><button className="btn" onClick={() => setStory(true)}><Icon.plus /> استوری جدید</button><button className="btn pri" onClick={() => setAdd(true)}><Icon.plus /> پیام جدید</button></div></div>
      <Stories />
      {error && <div className="card bad">{error}</div>}
      <div className="split">
        <div className="card flush">
          {!data ? <div style={{ padding: 16 }}><Skel h={240} /></div> : data.list.length === 0 ? <div className="empty">هنوز پیامی نفرستادی.</div> : data.list.map((m) => (
            <div key={m.id} className="list-item" style={{ padding: '14px 16px', alignItems: 'flex-start' }}>
              {m.image && <img src={m.image} alt="" style={{ width: 56, height: 56, objectFit: 'cover', borderRadius: 10, marginInlineEnd: 12 }} />}
              <div className="sp" style={{ minWidth: 0 }}>
                <div className="row" style={{ gap: 8 }}><span className="b">{m.title}</span>{m.button && <span className="pill p-mute">دکمه: {m.button}</span>}{m.minVersion && <span className="pill p-mute">نسخه {fa(m.minVersion)}+</span>}<span className={'pill ' + (!m.active ? 'p-mute' : m.endsAt && m.endsAt < Date.now() ? 'p-mute' : 'p-good')}>{!m.active ? 'متوقف' : m.endsAt && m.endsAt < Date.now() ? 'تمام‌شده' : 'فعال'}</span></div>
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
      {story && <NewStory counts={data?.counts ?? {}} onClose={() => setStory(false)} />}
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

/** A file from the computer → data: URL (sent to the panel's server, stored in Inzo's own storage). */
function readFile(f: File): Promise<string> {
  return new Promise((ok, bad) => {
    const r = new FileReader();
    r.onload = () => ok(String(r.result));
    r.onerror = () => bad(new Error('فایل خونده نشد'));
    r.readAsDataURL(f);
  });
}

const INSTA = '@inzo.chat';

/** How it looks in the app's INZO chat. */
function Bubble({ title, body, image, button }: { title: string; body: string; image?: string; button?: string }) {
  return (
    <div style={{ background: '#F2F2F7', borderRadius: 18, padding: 12 }}>
      <div className="row" style={{ gap: 8, marginBottom: 8 }}>
        <div style={{ width: 30, height: 30, borderRadius: 15, background: '#6C4CF1', color: '#fff', display: 'grid', placeItems: 'center', fontWeight: 800, fontSize: 11 }}>IN</div>
        <b style={{ letterSpacing: 1 }}>INZO</b><span className="tiny" style={{ color: '#6C4CF1' }}>✔</span>
      </div>
      <div style={{ background: '#fff', borderRadius: 16, overflow: 'hidden', maxWidth: 280 }}>
        {image && <img src={image} alt="" style={{ width: '100%', display: 'block', maxHeight: 180, objectFit: 'cover' }} />}
        <div style={{ padding: '8px 12px' }}>
          {title && <div className="b small">{title}</div>}
          <div className="small" style={{ whiteSpace: 'pre-wrap' }}>{body || '…'}</div>
        </div>
        {button && <div style={{ borderTop: '1px solid #eee', padding: 8, textAlign: 'center', color: '#6C4CF1', fontWeight: 700 }} className="small">{button}</div>}
      </div>
    </div>
  );
}

function Compose({ counts, onClose }: { counts: Record<string, number>; onClose: () => void }) {
  const [v, setV] = useState({ title: '', body: '', link: '', button: '', audience: 'all' as Audience, phone: '', until: '', minVersion: '' });
  const [image, setImage] = useState<string>('');
  const act = useAction();
  const until = v.until ? parseJ(v.until) : null;
  const ok = v.title.trim() && v.body.trim() && (v.audience !== 'user' || v.phone.trim()) && (!v.until || until) && (!v.button.trim() || v.link.trim());
  return (
    <Modal title="پیام جدید در چت INZO" onClose={onClose}>
      <div className="grid" style={{ gridTemplateColumns: '1fr 260px', gap: 16, alignItems: 'start' }}>
        <div>
          <label className="field">برای<select className="inp" value={v.audience} onChange={(e) => setV({ ...v, audience: e.target.value as Audience })}>{Object.entries(AUDIENCES).map(([k, l]) => <option key={k} value={k}>{l}{k !== 'user' && counts[k] != null ? ` — ${num(counts[k])} نفر` : ''}</option>)}</select></label>
          {v.audience === 'user' && <label className="field">شماره موبایل<input className="inp ltr num" value={v.phone} onChange={(e) => setV({ ...v, phone: e.target.value })} placeholder="09…" /></label>}
          <label className="field">عنوان<input className="inp" maxLength={120} value={v.title} onChange={(e) => setV({ ...v, title: e.target.value })} /></label>
          <label className="field">متن<textarea className="inp" rows={4} maxLength={1000} value={v.body} onChange={(e) => setV({ ...v, body: e.target.value })} /></label>
          <label className="field">عکس (اختیاری، تا ۶ مگ)<input className="inp" type="file" accept="image/jpeg,image/png,image/webp" onChange={async (e) => { const f = e.target.files?.[0]; setImage(f ? await readFile(f) : ''); }} /></label>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <label className="field">لینک (اختیاری)<input className="inp ltr" value={v.link} onChange={(e) => setV({ ...v, link: e.target.value })} placeholder="https://  یا  @inzo.chat" /></label>
            <label className="field">متن دکمه<input className="inp" maxLength={40} value={v.button} onChange={(e) => setV({ ...v, button: e.target.value })} placeholder="مثلاً: ببین" /></label>
          </div>
          <div className="row small" style={{ gap: 6, marginBottom: 8 }}>
            <button className="btn sm" onClick={() => setV({ ...v, link: INSTA, button: v.button || 'پیج اینستاگرام اینزو' })}>دکمه‌ی پیج اینستاگرام</button>
          </div>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <label className="field">نمایش تا (اختیاری)<input className="inp ltr num" value={v.until} onChange={(e) => setV({ ...v, until: e.target.value })} placeholder="۱۴۰۵/۰۹/۳۰" /></label>
            <label className="field">فقط نسخه‌ی … به بالا<input className="inp ltr num" value={v.minVersion} onChange={(e) => setV({ ...v, minVersion: e.target.value })} placeholder="0.36" /></label>
          </div>
        </div>
        <div><div className="tiny sub" style={{ marginBottom: 6 }}>پیش‌نمایش</div><Bubble title={v.title} body={v.body} image={image} button={v.button || (v.link ? 'باز کن' : '')} /></div>
      </div>
      <div className="row"><button className="btn pri" disabled={!ok} onClick={async () => { if (await act(() => api.saveMessage({ title: v.title, body: v.body, link: v.link || undefined, button: v.button || undefined, image: image || undefined, minVersion: v.minVersion || undefined, audience: v.audience, phone: v.phone || undefined, endsAt: until ? until + 86399000 : undefined }), 'پیام فرستاده شد')) onClose(); }}>بفرست</button><button className="btn" onClick={onClose}>انصراف</button></div>
      <div className="tiny sub">توی چت «INZO» بالای تب «همه» میاد (نه تب کانال‌ها). اگه کاربر جواب بده، توی «پشتیبانی» با موضوع «گفتگو در چت INZO» میاد و جوابت دوباره توی همون چت دیده می‌شه.</div>
    </Modal>
  );
}

function Stories() {
  const { data, error } = useQuery(() => api.stories(), []);
  const act = useAction();
  if (error) return <div className="card bad">{error}</div>;
  if (!data || data.list.length === 0) return null;
  return (
    <div className="card" style={{ marginBottom: 16 }}>
      <h2 style={{ marginBottom: 10 }}>استوری‌های INZO</h2>
      <div className="row" style={{ gap: 12, overflowX: 'auto', alignItems: 'flex-start' }}>
        {data.list.map((s) => {
          const live = s.active && (!s.endsAt || s.endsAt > Date.now());
          return (
            <div key={s.id} style={{ width: 120, flex: '0 0 auto' }}>
              <div style={{ width: 120, height: 200, borderRadius: 14, overflow: 'hidden', background: '#000', opacity: live ? 1 : 0.45, position: 'relative' }}>
                {s.video ? <video src={s.media} muted style={{ width: '100%', height: '100%', objectFit: 'cover' }} /> : <img src={s.media} alt="" style={{ width: '100%', height: '100%', objectFit: 'cover' }} />}
              </div>
              <div className="tiny" style={{ marginTop: 6, minHeight: 32 }}>{s.caption || '—'}</div>
              <div className="tiny sub">{fa(s.seen)} دیدن · {fa(s.clicks)} کلیک{s.reach ? ` · از ${fa(s.reach)}` : ''}</div>
              <div className="tiny sub">{s.minVersion ? `نسخه ${fa(s.minVersion)}+ · ` : ''}{s.endsAt ? `تا ${jdate(s.endsAt)}` : ''}</div>
              <button className={'switch' + (s.active ? ' on' : '')} aria-label="فعال/متوقف" onClick={() => act(() => api.toggleStory(s.id))} />
            </div>
          );
        })}
      </div>
    </div>
  );
}

function NewStory({ counts, onClose }: { counts: Record<string, number>; onClose: () => void }) {
  const [v, setV] = useState({ caption: '', link: INSTA, button: 'پیج اینستاگرام اینزو', audience: 'all' as Audience, minVersion: '', days: 7 });
  const [media, setMedia] = useState('');
  const [busy, setBusy] = useState(false);
  const act = useAction();
  const video = media.startsWith('data:video');
  return (
    <Modal title="استوری جدید INZO" onClose={onClose}>
      <div className="grid" style={{ gridTemplateColumns: '1fr 180px', gap: 16, alignItems: 'start' }}>
        <div>
          <label className="field">عکس یا ویدیوی عمودی (۹:۱۶؛ عکس تا ۶ مگ، ویدیو تا ۲۰ مگ)<input className="inp" type="file" accept="image/jpeg,image/png,image/webp,video/mp4,video/quicktime" onChange={async (e) => { const f = e.target.files?.[0]; setMedia(f ? await readFile(f) : ''); }} /></label>
          <label className="field">متن روی استوری (اختیاری)<input className="inp" maxLength={300} value={v.caption} onChange={(e) => setV({ ...v, caption: e.target.value })} placeholder="مثلاً: حالا با نگه داشتن لوگو با دستیار حرف بزن" /></label>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <label className="field">لینک<input className="inp ltr" value={v.link} onChange={(e) => setV({ ...v, link: e.target.value })} placeholder="@inzo.chat  یا  https://  یا  inzo://assistant" /></label>
            <label className="field">متن دکمه<input className="inp" maxLength={40} value={v.button} onChange={(e) => setV({ ...v, button: e.target.value })} /></label>
          </div>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr 1fr' }}>
            <label className="field">برای<select className="inp" value={v.audience} onChange={(e) => setV({ ...v, audience: e.target.value as Audience })}>{Object.entries(AUDIENCES).filter(([k]) => k !== 'user' && k !== 'ids').map(([k, l]) => <option key={k} value={k}>{l}{counts[k] != null ? ` — ${num(counts[k])}` : ''}</option>)}</select></label>
            <label className="field">فقط نسخه‌ی … به بالا<input className="inp ltr num" value={v.minVersion} onChange={(e) => setV({ ...v, minVersion: e.target.value })} placeholder="0.36" /></label>
            <label className="field">چند روز بمونه<input className="inp ltr num" value={fa(v.days)} onChange={(e) => setV({ ...v, days: Math.max(1, Math.min(30, Number(e.target.value.replace(/[۰-۹]/g, (c) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c))).replace(/\D/g, '')) || 1)) })} /></label>
          </div>
          <div className="tiny sub">لینک‌های داخل برنامه: inzo://assistant (دستیار) · inzo://studio · inzo://settings · inzo://subscription</div>
        </div>
        <div style={{ width: 180, height: 320, borderRadius: 16, background: '#111', overflow: 'hidden', position: 'relative' }}>
          {media && (video ? <video src={media} muted autoPlay loop style={{ width: '100%', height: '100%', objectFit: 'cover' }} /> : <img src={media} alt="" style={{ width: '100%', height: '100%', objectFit: 'cover' }} />)}
          {v.caption && <div style={{ position: 'absolute', bottom: 56, left: 10, right: 10, color: '#fff', fontWeight: 700, fontSize: 13, textShadow: '0 1px 4px #000' }}>{v.caption}</div>}
          {v.link && <div style={{ position: 'absolute', bottom: 14, left: 24, right: 24, background: '#fff', borderRadius: 18, padding: '7px 0', textAlign: 'center', fontSize: 12, fontWeight: 700, color: '#111' }}>{v.button || 'ببین'}</div>}
        </div>
      </div>
      <div className="row"><button className="btn pri" disabled={!media || busy} onClick={async () => { setBusy(true); const done = await act(() => api.saveStory({ media, caption: v.caption || undefined, link: v.link || undefined, button: v.button || undefined, audience: v.audience, minVersion: v.minVersion || undefined, days: v.days }), 'استوری گذاشته شد'); setBusy(false); if (done) onClose(); }}>{busy ? 'در حال آپلود…' : 'بذار'}</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}
