import { useState } from 'react';
import { api } from '../api';
import type { Crash } from '../api/types';
import { PLATFORMS } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { Skel, Icon } from '../components/ui';
import { ctx } from '../components/menu';
import { copy } from '../lib/bus';
import { toast } from '../lib/hooks';
import { ago, fa, num, jdate } from '../lib/format';

/** «couldn't reach the server», timeouts, lost connections: the user's internet, not a bug. */
const isNetwork = (c: Crash) => /network|couldn.t reach|socketexception|timed? ?out|connection (closed|reset|refused|failed)|handshake|failed host lookup|clientexception/i.test(c.message);

/** 0.38.2 < 0.43.0 */
function older(v: string, min: string): boolean {
  const a = v.split('.').map((x) => parseInt(x, 10) || 0), b = min.split('.').map((x) => parseInt(x, 10) || 0);
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    if ((a[i] ?? 0) !== (b[i] ?? 0)) return (a[i] ?? 0) < (b[i] ?? 0);
  }
  return false;
}

export default function Crashes() {
  const [show, setShow] = useState<'new' | 'done'>('new');
  const [open, setOpen] = useState<string | null>(null);
  const [netOpen, setNetOpen] = useState(false);
  const { data, error } = useQuery(() => api.crashes(), []);
  const act = useAction();
  const min = data?.minVersion ?? '';
  // every version it happened on is below the lowest allowed one: nobody can hit it any more
  const stale = (c: Crash) => !!min && c.versions.length > 0 && c.versions.every((v) => older(v, min));
  const list = (data?.list ?? []).filter((c) => (show === 'new') !== c.resolved);
  const real = list.filter((c) => !isNetwork(c));
  const net = list.filter(isNetwork);

  const row = (c: Crash) => (
    <div key={c.id} style={{ borderBottom: '1px solid var(--line)', opacity: stale(c) ? 0.5 : 1 }}>
      <div className="list-item" style={{ padding: '12px 16px', cursor: 'pointer' }} onClick={() => setOpen(open === c.id ? null : c.id)} {...ctx(() => [
        { label: 'کپی خطا', icon: <Icon.copy />, onClick: async () => { await copy(`${c.message}\n${c.stack ?? ''}`); toast('کپی شد'); } },
        c.resolved
          ? { label: 'دوباره باز کن', icon: <Icon.undo />, onClick: () => act(() => api.resolveCrash(c.id, false), 'برگشت به بررسی‌نشده') }
          : { label: 'حل شد', icon: <Icon.check />, onClick: () => act(() => api.resolveCrash(c.id, true), 'حل‌شده علامت خورد', () => api.resolveCrash(c.id, false)) },
      ])}>
        <div className="sp" style={{ minWidth: 0 }}>
          <div className="b mono ltr" style={{ textAlign: 'left', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', fontSize: 13 }}>{c.message}</div>
          <div className="tiny sub">{c.platform ? PLATFORMS[c.platform] ?? c.platform : ''} – نسخه‌ی <span className="ltr">{c.versions.join(', ')}</span>{stale(c) ? ' (قدیمی‌تر از کمترین نسخه)' : ''} – {fa(c.devices.length)} دستگاه – اولین بار {jdate(c.firstAt)}</div>
        </div>
        <div className="col" style={{ alignItems: 'flex-end', gap: 4 }}><span className={'pill ' + (c.count >= 10 ? 'p-bad' : 'p-warn')}>{num(c.count)} بار</span><span className="tiny sub">{ago(c.lastAt)}</span></div>
      </div>
      {open === c.id && (
        <div style={{ padding: '0 16px 14px' }}>
          {c.stack && <pre className="mono ltr tiny" style={{ background: 'var(--soft)', padding: 10, borderRadius: 10, overflowX: 'auto', maxHeight: 260, whiteSpace: 'pre' }}>{c.stack}</pre>}
          {c.devices.length > 0 && <div className="tiny sub" style={{ margin: '6px 0' }}>دستگاه‌ها: <span className="ltr">{c.devices.slice(0, 8).join(' · ')}</span></div>}
          <div className="row"><button className="btn sm" onClick={() => navigator.clipboard?.writeText(`${c.message}\n${c.stack ?? ''}`)}>کپی</button><button className={'btn sm' + (c.resolved ? '' : ' pri')} onClick={() => act(() => api.resolveCrash(c.id, !c.resolved), c.resolved ? 'برگشت به بررسی‌نشده' : 'حل‌شده علامت خورد')}>{c.resolved ? 'دوباره باز کن' : 'حل شد'}</button></div>
        </div>
      )}
    </div>
  );

  const staleNew = real.filter((c) => stale(c) && !c.resolved);
  return (
    <>
      <div className="top">
        <div><h1>خطاهای برنامه</h1><div className="sub small">خطاهایی که برنامه روی گوشی کاربرها ثبت می‌کنه — خطاهای یکسان یکی شمرده می‌شن. خطاهای شبکه (اینترنت کاربر) جدا جمع شدن؛ نسخه‌های قدیمی‌تر از «کمترین نسخه» کم‌رنگ‌ان.</div></div>
        <div className="seg"><button className={show === 'new' ? 'on' : ''} onClick={() => setShow('new')}>بررسی‌نشده</button><button className={show === 'done' ? 'on' : ''} onClick={() => setShow('done')}>حل‌شده</button></div>
      </div>
      {error && <div className="card bad">{error}</div>}
      {show === 'new' && staleNew.length > 0 && (
        <div className="card row" style={{ alignItems: 'center' }}>
          <div className="sp small">{fa(staleNew.length)} خطا فقط روی نسخه‌های قدیمی‌تر از <span className="ltr">{min}</span> پیش اومده.</div>
          <button className="btn sm" onClick={() => act(() => api.resolveCrashes(staleNew.map((c) => c.id)), 'حل‌شده علامت خوردن')}>همه حل‌شده</button>
        </div>
      )}
      <div className="card flush">
        {!data && !error ? <div style={{ padding: 16 }}><Skel h={200} /></div> : real.map(row)}
        {data && !real.length && <div className="empty">{show === 'new' ? 'خطای بررسی‌نشده‌ای نیست' : 'چیزی نیست'}</div>}
      </div>
      {net.length > 0 && (
        <div className="card flush">
          <div className="list-item" style={{ padding: '12px 16px', cursor: 'pointer' }} onClick={() => setNetOpen(!netOpen)}>
            <div className="sp">
              <div className="b">خطاهای شبکه – {fa(net.length)} مورد، {num(net.reduce((a, c) => a + c.count, 0))} بار</div>
              <div className="tiny sub">به سرور نرسیدن، قطع اینترنت، پروکسی؛ معمولاً باگ برنامه نیستن.</div>
            </div>
            {show === 'new' && <button className="btn sm" onClick={(e) => { e.stopPropagation(); act(() => api.resolveCrashes(net.map((c) => c.id)), 'حل‌شده علامت خوردن'); }}>همه حل‌شده</button>}
            <Icon.down />
          </div>
          {netOpen && net.map(row)}
        </div>
      )}
      <div className="card small sub">اگه خطایی که «حل شد» زدی دوباره رخ بده، خودکار برمی‌گرده به بررسی‌نشده.</div>
    </>
  );
}
