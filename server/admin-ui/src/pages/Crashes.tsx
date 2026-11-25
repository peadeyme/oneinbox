import { useState } from 'react';
import { api } from '../api';
import { PLATFORMS } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { Skel, Icon } from '../components/ui';
import { ctx } from '../components/menu';
import { copy } from '../lib/bus';
import { toast } from '../lib/hooks';
import { ago, fa, num, jdate } from '../lib/format';

export default function Crashes() {
  const [show, setShow] = useState<'new' | 'done'>('new');
  const [open, setOpen] = useState<string | null>(null);
  const { data, error } = useQuery(() => api.crashes(), []);
  const act = useAction();
  const list = (data ?? []).filter((c) => (show === 'new') !== c.resolved);
  return (
    <>
      <div className="top">
        <div><h1>خطاهای برنامه</h1><div className="sub small">خطاهایی که برنامه روی گوشی کاربرها ثبت می‌کنه — خطاهای یکسان یکی شمرده می‌شن</div></div>
        <div className="seg"><button className={show === 'new' ? 'on' : ''} onClick={() => setShow('new')}>بررسی‌نشده</button><button className={show === 'done' ? 'on' : ''} onClick={() => setShow('done')}>حل‌شده</button></div>
      </div>
      {error && <div className="card bad">{error}</div>}
      <div className="card flush">
        {!data && !error ? <div style={{ padding: 16 }}><Skel h={200} /></div> : list.map((c) => (
          <div key={c.id} style={{ borderBottom: '1px solid var(--line)' }}>
            <div className="list-item" style={{ padding: '12px 16px', cursor: 'pointer' }} onClick={() => setOpen(open === c.id ? null : c.id)} {...ctx(() => [
              { label: 'کپی خطا', icon: <Icon.copy />, onClick: async () => { await copy(`${c.message}\n${c.stack ?? ''}`); toast('کپی شد'); } },
              c.resolved
                ? { label: 'دوباره باز کن', icon: <Icon.undo />, onClick: () => act(() => api.resolveCrash(c.id, false), 'برگشت به بررسی‌نشده') }
                : { label: 'حل شد', icon: <Icon.check />, onClick: () => act(() => api.resolveCrash(c.id, true), 'حل‌شده علامت خورد', () => api.resolveCrash(c.id, false)) },
            ])}>
              <div className="sp" style={{ minWidth: 0 }}>
                <div className="b mono ltr" style={{ textAlign: 'left', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', fontSize: 13 }}>{c.message}</div>
                <div className="tiny sub">{c.platform ? PLATFORMS[c.platform] ?? c.platform : ''} · نسخه‌ی <span className="ltr">{c.versions.join(', ')}</span> · {fa(c.devices.length)} دستگاه · اولین بار {jdate(c.firstAt)}</div>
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
        ))}
        {data && !list.length && <div className="empty">{show === 'new' ? 'خطای بررسی‌نشده‌ای نیست' : 'چیزی نیست'}</div>}
      </div>
      <div className="card small sub">ثبت خطا از نسخه‌ی بعدی برنامه فعال می‌شه. اگه خطایی که «حل شد» زدی دوباره رخ بده، خودکار برمی‌گرده به بررسی‌نشده.</div>
    </>
  );
}
