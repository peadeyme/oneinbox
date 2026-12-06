import { useState, type CSSProperties } from 'react';
import { api } from '../api';
import type { Audience, Admin, InAppMessage, InzoStory } from '../api/types';
import { AUDIENCES } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Skel, Icon } from '../components/ui';
import { num, fa, ago, jdate, parseJ, pct } from '../lib/format';

export default function Messages({ me }: { me: Admin }) {
  const { data, error } = useQuery(() => api.messages(), []);
  const { data: rem } = useQuery(() => api.reminders(), []);
  const [add, setAdd] = useState(false);
  const [story, setStory] = useState(false);
  const [editing, setEditing] = useState<InAppMessage | null>(null);
  const owner = me.role === 'owner';
  const act = useAction();
  return (
    <>
      <div className="top"><div><h1>پیام به کاربرها</h1><div className="sub small">پیام‌ها توی چت «INZO» (فقط تب «همه») دیده می‌شن · استوری برای قابلیت‌های جدید · یادآوری پیامکی</div></div><div className="row"><button className="btn" onClick={() => setStory(true)}><Icon.plus /> استوری جدید</button><button className="btn pri" onClick={() => setAdd(true)}><Icon.plus /> پیام جدید</button></div></div>
      <Stories owner={owner} />
      {error && <div className="card bad">{error}</div>}
      <div className="split">
        <div className="card flush">
          {!data ? <div style={{ padding: 16 }}><Skel h={240} /></div> : data.list.length === 0 ? <div className="empty">هنوز پیامی نفرستادی.</div> : data.list.map((m) => (
            <div key={m.id} className="list-item" style={{ padding: '14px 16px', alignItems: 'flex-start' }}>
              {m.image && <Img src={m.image} style={{ width: 56, height: 56, borderRadius: 10, marginInlineEnd: 12, flex: '0 0 auto' }} />}
              <div className="sp" style={{ minWidth: 0 }}>
                <div className="row" style={{ gap: 8 }}><span className="b">{m.title}</span>{m.button && <span className="pill p-mute">دکمه: {m.button}</span>}{m.minVersion && <span className="pill p-mute">نسخه {fa(m.minVersion)}+</span>}<span className={'pill ' + (!m.active ? 'p-mute' : m.endsAt && m.endsAt < Date.now() ? 'p-mute' : 'p-good')}>{!m.active ? 'متوقف' : m.endsAt && m.endsAt < Date.now() ? 'تمام‌شده' : 'فعال'}</span></div>
                <div className="small" style={{ margin: '4px 0', whiteSpace: 'pre-wrap' }}>{m.body}</div>
                <div className="tiny sub">{AUDIENCES[m.audience]} · {fa(m.seen)} از {fa(m.reach)} نفر دیدن{m.reach ? ` (${pct((m.seen / m.reach) * 100, 0)})` : ''} · {m.by} · {ago(m.startsAt)}{m.endsAt ? ` · تا ${jdate(m.endsAt)}` : ''}</div>
              </div>
              <div className="row" style={{ gap: 6, flex: '0 0 auto' }}>
                {owner && <button className="btn sm ghost" title="ویرایش" aria-label="ویرایش" onClick={() => setEditing(m)}><Icon.edit /></button>}
                {owner && <button className="btn sm ghost" title="حذف" aria-label="حذف" onClick={() => confirm(`پیام «${m.title}» برای همه حذف بشه؟ برگشت نداره.`) && act(() => api.deleteMessage(m.id), 'حذف شد')}><Icon.trash /></button>}
                <button className={'switch' + (m.active ? ' on' : '')} aria-label="فعال/متوقف" onClick={() => act(() => api.toggleMessage(m.id))} />
              </div>
            </div>
          ))}
        </div>
        <Reminders data={rem} canEdit={me.role !== 'finance'} />
      </div>
      {editing && <EditMessage m={editing} onClose={() => setEditing(null)} />}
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
      <label className="row small" style={{ padding: '6px 0' }}><button disabled={!canEdit} className={'switch' + (s.sub ? ' on' : '')} onClick={() => setV({ ...s, sub: !s.sub })} aria-label="یادآوری تمدید" /> تمدید اشتراک، <input className="inp num" style={{ width: 54, height: 32, textAlign: 'center' }} value={fa(s.subDays)} onChange={(e) => setV({ ...s, subDays: Number(e.target.value.replace(/[۰-۹]/g, (c) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c))).replace(/\D/g, '')) || 1 })} /> روز قبل {!data.templates.sub && !data.smsLog && <span className="pill p-bad" title="کد قالب پیامک تمدید رو توی config.php با کلید sms_template_sub بذار">قالب ندارد</span>}</label>
      <label className="row small" style={{ padding: '6px 0' }}><button disabled={!canEdit} className={'switch' + (s.trial ? ' on' : '')} onClick={() => setV({ ...s, trial: !s.trial })} aria-label="یادآوری دوره‌ی رایگان" /> پایان دوره‌ی رایگان، <input className="inp num" style={{ width: 54, height: 32, textAlign: 'center' }} value={fa(s.trialDays)} onChange={(e) => setV({ ...s, trialDays: Number(e.target.value.replace(/[۰-۹]/g, (c) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c))).replace(/\D/g, '')) || 1 })} /> روز قبل {!data.templates.trial && !data.smsLog && <span className="pill p-bad" title="کد قالب پیامک پایان دوره‌ی رایگان رو توی config.php با کلید sms_template_trial بذار">قالب ندارد</span>}</label>
      {((!data.templates.sub && s.sub) || (!data.templates.trial && s.trial)) && !data.smsLog && <div className="tiny sub" style={{ marginBottom: 6 }}>«قالب ندارد» یعنی قالب پیامکش توی سرویس پیامک ثبت نشده. قالب رو توی پنل سرویس پیامک بساز و کدش رو توی config.php بذار: {!data.templates.sub && <span className="ltr">sms_template_sub</span>}{!data.templates.sub && !data.templates.trial && ' و '}{!data.templates.trial && <span className="ltr">sms_template_trial</span>}. تا اون موقع این یادآوری فرستاده نمی‌شه.</div>}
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

/** A picture that says so when its file is gone, instead of a broken image. */
function Img({ src, style }: { src: string; style?: CSSProperties }) {
  const [bad, setBad] = useState(false);
  if (bad) return <div className="tiny" style={{ ...style, display: 'flex', alignItems: 'center', justifyContent: 'center', textAlign: 'center', background: 'var(--soft, #f3f1fb)', color: 'var(--bad, #c0392b)', padding: 6 }}>فایل پیدا نشد{'\n'}— جایگزین کن</div>;
  return <img src={src} alt="" onError={() => setBad(true)} style={{ objectFit: 'cover', ...style }} />;
}

function StoryCard({ s, owner, onEdit }: { s: InzoStory; owner: boolean; onEdit: () => void }) {
  const act = useAction();
  const [bad, setBad] = useState(false);
  const live = s.active && (!s.endsAt || s.endsAt > Date.now());
  return (
    <div style={{ width: 132, flex: '0 0 auto', display: 'flex', flexDirection: 'column', gap: 4 }}>
      <div style={{ width: 132, height: 220, borderRadius: 14, overflow: 'hidden', background: '#111', opacity: live ? 1 : 0.5, position: 'relative' }}>
        {bad ? <div className="tiny" style={{ height: '100%', display: 'flex', alignItems: 'center', justifyContent: 'center', textAlign: 'center', color: '#fff', padding: 10 }}>فایل پیدا نشد — با ✎ جایگزینش کن</div>
          : s.video ? <video src={s.media} muted onError={() => setBad(true)} style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
          : <img src={s.media} alt="" onError={() => setBad(true)} style={{ width: '100%', height: '100%', objectFit: 'cover' }} />}
        {s.caption && <div className="tiny" style={{ position: 'absolute', bottom: s.link ? 40 : 8, left: 8, right: 8, color: '#fff', fontWeight: 700, textShadow: '0 1px 4px #000', overflow: 'hidden', display: '-webkit-box', WebkitLineClamp: 3, WebkitBoxOrient: 'vertical' }}>{s.caption}</div>}
        {s.link && <div className="tiny" style={{ position: 'absolute', bottom: 8, left: 14, right: 14, background: '#fff', color: '#111', borderRadius: 14, padding: '4px 0', textAlign: 'center', fontWeight: 700, overflow: 'hidden', whiteSpace: 'nowrap', textOverflow: 'ellipsis' }}>{s.button || 'ببین'}</div>}
      </div>
      <div className="tiny sub">{fa(s.seen)} دیدن · {fa(s.clicks)} کلیک{s.reach ? ` · از ${fa(s.reach)}` : ''}</div>
      <div className="tiny sub" style={{ minHeight: 16 }}>{s.minVersion ? `نسخه ${fa(s.minVersion)}+ · ` : ''}{s.endsAt ? `${s.endsAt < Date.now() ? 'تموم شد' : 'تا'} ${jdate(s.endsAt)}` : ''}</div>
      <div className="row" style={{ gap: 4, justifyContent: 'space-between' }}>
        <button className={'switch' + (s.active ? ' on' : '')} aria-label="فعال/متوقف" onClick={() => act(() => api.toggleStory(s.id))} />
        {owner && <span className="row" style={{ gap: 2 }}>
          <button className="btn sm ghost" title="ویرایش" aria-label="ویرایش" onClick={onEdit}><Icon.edit /></button>
          <button className="btn sm ghost" title="حذف" aria-label="حذف" onClick={() => confirm('این استوری برای همه حذف بشه؟ برگشت نداره.') && act(() => api.deleteStory(s.id), 'حذف شد')}><Icon.trash /></button>
        </span>}
      </div>
    </div>
  );
}

function Stories({ owner }: { owner: boolean }) {
  const { data, error } = useQuery(() => api.stories(), []);
  const [editing, setEditing] = useState<InzoStory | null>(null);
  const [showOld, setShowOld] = useState(false);
  if (error) return <div className="card bad">{error}</div>;
  if (!data || data.list.length === 0) return null;
  const now = Date.now();
  const live = data.list.filter((s) => !s.endsAt || s.endsAt > now);
  const old = data.list.filter((s) => s.endsAt && s.endsAt <= now);
  return (
    <div className="card" style={{ marginBottom: 16 }}>
      <h2 style={{ marginBottom: 10 }}>استوری‌های INZO</h2>
      {live.length === 0 ? <div className="small mute" style={{ marginBottom: 8 }}>الان استوری در حال نمایشی نیست.</div> : (
        <div className="row" style={{ gap: 14, overflowX: 'auto', alignItems: 'flex-start', paddingBottom: 4 }}>
          {live.map((s) => <StoryCard key={s.id} s={s} owner={owner} onEdit={() => setEditing(s)} />)}
        </div>
      )}
      {old.length > 0 && <>
        <button className="btn sm ghost" style={{ marginTop: 10 }} onClick={() => setShowOld(!showOld)}>تموم‌شده‌ها ({fa(old.length)}) {showOld ? '▴' : '▾'}</button>
        {showOld && <div className="row" style={{ gap: 14, overflowX: 'auto', alignItems: 'flex-start', marginTop: 10, paddingBottom: 4 }}>
          {old.map((s) => <StoryCard key={s.id} s={s} owner={owner} onEdit={() => setEditing(s)} />)}
        </div>}
      </>}
      {editing && <EditStory s={editing} onClose={() => setEditing(null)} />}
    </div>
  );
}

function EditMessage({ m, onClose }: { m: InAppMessage; onClose: () => void }) {
  const [v, setV] = useState({ title: m.title, body: m.body, link: m.link ?? '', button: m.button ?? '', until: m.endsAt ? jdate(m.endsAt) : '' });
  const act = useAction();
  const until = v.until ? parseJ(v.until) : null;
  const ok = v.title.trim() && v.body.trim() && (!v.until || until) && (!v.button.trim() || v.link.trim());
  return (
    <Modal title="ویرایش پیام" onClose={onClose}>
      <div className="grid" style={{ gridTemplateColumns: '1fr 260px', gap: 16, alignItems: 'start' }}>
        <div>
          <label className="field">عنوان<input className="inp" maxLength={120} value={v.title} onChange={(e) => setV({ ...v, title: e.target.value })} /></label>
          <label className="field">متن<textarea className="inp" rows={4} maxLength={1000} value={v.body} onChange={(e) => setV({ ...v, body: e.target.value })} /></label>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <label className="field">لینک<input className="inp ltr" value={v.link} onChange={(e) => setV({ ...v, link: e.target.value })} /></label>
            <label className="field">متن دکمه<input className="inp" maxLength={40} value={v.button} onChange={(e) => setV({ ...v, button: e.target.value })} /></label>
          </div>
          <label className="field">نمایش تا (خالی = همیشه)<input className="inp ltr num" value={v.until} onChange={(e) => setV({ ...v, until: e.target.value })} placeholder="۱۴۰۵/۰۹/۳۰" /></label>
          <div className="tiny sub">مخاطب‌ها و عکس عوض نمی‌شن؛ برای اون‌ها پیام جدید بفرست.</div>
        </div>
        <div><div className="tiny sub" style={{ marginBottom: 6 }}>پیش‌نمایش</div><Bubble title={v.title} body={v.body} image={m.image ?? undefined} button={v.button || (v.link ? 'باز کن' : '')} /></div>
      </div>
      <div className="row"><button className="btn pri" disabled={!ok} onClick={async () => { if (await act(() => api.editMessage({ id: m.id, title: v.title, body: v.body, link: v.link || undefined, button: v.button || undefined, endsAt: until ? until + 86399000 : null }), 'ذخیره شد')) onClose(); }}>ذخیره</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

function EditStory({ s, onClose }: { s: InzoStory; onClose: () => void }) {
  const [v, setV] = useState({ caption: s.caption ?? '', link: s.link ?? '', button: s.button ?? '', until: s.endsAt ? jdate(s.endsAt) : '' });
  const [media, setMedia] = useState('');
  const [busy, setBusy] = useState(false);
  const act = useAction();
  const until = v.until ? parseJ(v.until) : null;
  const shown = media || s.media;
  const video = media ? media.startsWith('data:video') : s.video;
  return (
    <Modal title="ویرایش استوری" onClose={onClose}>
      <div className="grid" style={{ gridTemplateColumns: '1fr 180px', gap: 16, alignItems: 'start' }}>
        <div>
          <label className="field">جایگزین کردن عکس/ویدیو (اختیاری)<input className="inp" type="file" accept="image/jpeg,image/png,image/webp,video/mp4,video/quicktime" onChange={async (e) => { const f = e.target.files?.[0]; setMedia(f ? await readFile(f) : ''); }} /></label>
          <label className="field">متن روی استوری<input className="inp" maxLength={300} value={v.caption} onChange={(e) => setV({ ...v, caption: e.target.value })} /></label>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <label className="field">لینک<input className="inp ltr" value={v.link} onChange={(e) => setV({ ...v, link: e.target.value })} /></label>
            <label className="field">متن دکمه<input className="inp" maxLength={40} value={v.button} onChange={(e) => setV({ ...v, button: e.target.value })} /></label>
          </div>
          <label className="field">نمایش تا<input className="inp ltr num" value={v.until} onChange={(e) => setV({ ...v, until: e.target.value })} placeholder="۱۴۰۵/۰۹/۳۰" /></label>
          <div className="tiny sub">برای برگردوندن یه استوری تموم‌شده، تاریخ «نمایش تا» رو جلو ببر.</div>
        </div>
        <div style={{ width: 180, height: 320, borderRadius: 16, background: '#111', overflow: 'hidden' }}>
          {video ? <video src={shown} muted autoPlay loop style={{ width: '100%', height: '100%', objectFit: 'cover' }} /> : <Img src={shown} style={{ width: '100%', height: '100%' }} />}
        </div>
      </div>
      <div className="row"><button className="btn pri" disabled={busy || (!!v.until && !until)} onClick={async () => { setBusy(true); const done = await act(() => api.editStory({ id: s.id, media: media || undefined, caption: v.caption, link: v.link || undefined, button: v.button || undefined, endsAt: until ? until + 86399000 : undefined }), 'ذخیره شد'); setBusy(false); if (done) onClose(); }}>{busy ? 'در حال آپلود…' : 'ذخیره'}</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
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
