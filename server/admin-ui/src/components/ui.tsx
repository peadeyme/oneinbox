import { useEffect, useState, type ReactNode } from 'react';
import { useToasts, dropToast } from '../lib/hooks';
import { pct, toman, short, jdate, parseJ, today, DAY, weekStart, monthStart, yearStart, addJMonths, fa } from '../lib/format';
import type { UserStatus } from '../api/types';

const P = { width: 19, height: 19, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', strokeWidth: 1.8, strokeLinecap: 'round' as const, strokeLinejoin: 'round' as const };
export const Icon = {
  home: () => <svg {...P}><path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z" /></svg>,
  wallet: () => <svg {...P}><path d="M3 7a2 2 0 0 1 2-2h13v4" /><path d="M3 7v11a2 2 0 0 0 2 2h15V9H5a2 2 0 0 1-2-2z" /><circle cx="16" cy="14.5" r="1.2" /></svg>,
  store: () => <svg {...P}><path d="M4 9h16l-1.5-5h-13z" /><path d="M5 9v11h14V9" /><path d="M10 20v-5h4v5" /></svg>,
  ai: () => <svg {...P}><path d="M12 3v3M12 18v3M3 12h3M18 12h3" /><rect x="7" y="7" width="10" height="10" rx="3" /><path d="M10 12h4" /></svg>,
  chat: () => <svg {...P}><path d="M4 5h16v11H8l-4 4z" /></svg>,
  tag: () => <svg {...P}><path d="M3 12V4h8l10 10-8 8z" /><circle cx="7.5" cy="8.5" r="1.3" /></svg>,
  team: () => <svg {...P}><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20a6.5 6.5 0 0 1 13 0" /><path d="M16 4.5a3.5 3.5 0 0 1 0 7M21.5 20a6.5 6.5 0 0 0-4-6" /></svg>,
  log: () => <svg {...P}><path d="M6 3h9l4 4v14H6z" /><path d="M9 11h7M9 15h7M9 7h3" /></svg>,
  chart: () => <svg {...P}><path d="M4 20V10M10 20V4M16 20v-7M22 20H2" /></svg>,
  plus: () => <svg {...P}><path d="M12 5v14M5 12h14" /></svg>,
  x: () => <svg {...P}><path d="M6 6l12 12M18 6 6 18" /></svg>,
  down: () => <svg {...P}><path d="M12 4v12M6 11l6 6 6-6M4 20h16" /></svg>,
  menu: () => <svg {...P}><path d="M4 7h16M4 12h16M4 17h16" /></svg>,
  out: () => <svg {...P}><path d="M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10" /></svg>,
  moon: () => <svg {...P}><path d="M20 14.5A8 8 0 0 1 9.5 4 8 8 0 1 0 20 14.5z" /></svg>,
  alert: () => <svg {...P}><path d="M12 3 2 20h20z" /><path d="M12 10v4M12 17h.01" /></svg>,
  gear: () => <svg {...P}><circle cx="12" cy="12" r="3" /><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z" /></svg>,
  lock: () => <svg {...P}><rect x="5" y="11" width="14" height="10" rx="2" /><path d="M8 11V7a4 4 0 0 1 8 0v4" /></svg>,
  phone: () => <svg {...P}><path d="M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2z" /></svg>,
  bell: () => <svg {...P}><path d="M6 16V11a6 6 0 0 1 12 0v5l2 2H4z" /><path d="M10 20a2 2 0 0 0 4 0" /></svg>,
  link: () => <svg {...P}><path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1" /><path d="M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1" /></svg>,
  box: () => <svg {...P}><path d="M3 7.5 12 3l9 4.5v9L12 21l-9-4.5z" /><path d="M3 7.5 12 12l9-4.5M12 12v9" /></svg>,
  toggle: () => <svg {...P}><rect x="2" y="7" width="20" height="10" rx="5" /><circle cx="16" cy="12" r="2.5" /></svg>,
  bug: () => <svg {...P}><rect x="7" y="8" width="10" height="12" rx="5" /><path d="M9 8a3 3 0 0 1 6 0M3 13h4M17 13h4M4 7l3 2M20 7l-3 2M4 19l3-2M20 19l-3-2" /></svg>,
  copy: () => <svg {...P}><rect x="8" y="8" width="12" height="12" rx="2.5" /><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2" /></svg>,
  gift: () => <svg {...P}><rect x="3" y="8" width="18" height="4" rx="1" /><path d="M5 12v8h14v-8M12 8v12" /><path d="M12 8C10 4 6.5 4.5 7.5 7c.6 1 2.5 1 4.5 1zM12 8c2-4 5.5-3.5 4.5-1-.6 1-2.5 1-4.5 1z" /></svg>,
  edit: () => <svg {...P}><path d="M4 20h4L19 9l-4-4L4 16z" /><path d="M14 6l4 4" /></svg>,
  trash: () => <svg {...P}><path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13" /></svg>,
  eye: () => <svg {...P}><path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z" /><circle cx="12" cy="12" r="3" /></svg>,
  undo: () => <svg {...P}><path d="M9 14 4 9l5-5" /><path d="M4 9h11a5 5 0 0 1 0 10h-3" /></svg>,
  user: () => <svg {...P}><circle cx="12" cy="8" r="4" /><path d="M4 21a8 8 0 0 1 16 0" /></svg>,
  check: () => <svg {...P}><path d="M5 12.5 10 17l9-10" /></svg>,
  search: () => <svg {...P}><circle cx="11" cy="11" r="7" /><path d="m20 20-4-4" /></svg>,
};

export function Logo({ size = 32 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 200 200" aria-hidden="true">
      <path d="M100 34 A66 66 0 1 1 34 100" fill="none" stroke="#4F3BD8" strokeWidth="26" strokeLinecap="round" />
      <circle cx="38" cy="76" r="9" fill="#B3A8FF" /><circle cx="58" cy="50" r="11" fill="#7C69F0" /><circle cx="84" cy="36" r="13" fill="#FF7A59" />
    </svg>
  );
}

export function Toasts() {
  const t = useToasts();
  return (
    <div className="toasts" aria-live="polite">
      {t.map((x) => (
        <div key={x.id} className={'toast' + (x.bad ? ' bad' : '')}>
          <span>{x.text}</span>
          {x.undo && <button className="undo" onClick={() => { dropToast(x.id); x.undo!(); }}>برگردون</button>}
          {x.undo && <i className="timer" />}
        </div>
      ))}
    </div>
  );
}

/** Change vs previous period. `invert` for costs (going up is bad). */
export function Delta({ cur, prev, invert }: { cur: number; prev: number; invert?: boolean }) {
  if (!prev) return <span className="mute tiny">دوره‌ی قبل: —</span>;
  const d = (cur - prev) / Math.abs(prev);
  const up = d >= 0;
  const good = invert ? !up : up;
  return <span className={good ? 'good' : 'bad'}>{up ? '▲' : '▼'} {pct(Math.abs(d) * 100)} <span className="mute">نسبت به دوره‌ی قبل</span></span>;
}

export function Kpi({ label, value, unit = 'تومان', delta, hint, hero, money = true }: { label: string; value: number | string; unit?: string; delta?: ReactNode; hint?: string; hero?: boolean; money?: boolean }) {
  return (
    <div className={'card kpi' + (hero ? ' hero' : '')} title={hint}>
      <div className="lbl">{label}</div>
      <div className="val">{typeof value === 'number' && money ? toman(value) : value}{unit && <span className="unit">{unit}</span>}</div>
      {delta && <div className="delta">{delta}</div>}
    </div>
  );
}

export function Modal({ title, onClose, children }: { title: string; onClose: () => void; children: ReactNode }) {
  useEsc(onClose);
  return (
    <div className="modalwrap" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div className="modal" role="dialog" aria-modal="true" aria-label={title}>
        <div className="row"><h2 className="sp">{title}</h2><button className="btn ghost sm" onClick={onClose} aria-label="بستن"><Icon.x /></button></div>
        {children}
      </div>
    </div>
  );
}
export function Drawer({ onClose, children }: { onClose: () => void; children: ReactNode }) {
  useEsc(onClose);
  return <div className="scrim" onMouseDown={(e) => e.target === e.currentTarget && onClose()}><div className="drawer" role="dialog" aria-modal="true">{children}</div></div>;
}
function useEsc(f: () => void) {
  useEffect(() => { const h = (e: KeyboardEvent) => e.key === 'Escape' && f(); window.addEventListener('keydown', h); return () => window.removeEventListener('keydown', h); }, [f]);
}

export const STATUS: Record<UserStatus, [string, string]> = {
  active: ['اشتراک فعال', 'p-good'], expiring: ['تمدید نزدیک', 'p-warn'], trial: ['دوره‌ی رایگان', 'p-brand'], expired: ['منقضی', 'p-mute'], suspended: ['معلق', 'p-bad'],
};
export const StatusPill = ({ s }: { s: UserStatus }) => <span className={'pill ' + STATUS[s][1]}>{STATUS[s][0]}</span>;

export function Skel({ h = 120 }: { h?: number }) { return <div className="skel" style={{ height: h }} />; }

export function ChartTip({ active, payload, label, fmt = toman }: any) {
  if (!active || !payload?.length) return null;
  return (
    <div className="tip">
      <div className="b" style={{ marginBottom: 4 }}>{label}</div>
      {payload.map((p: any) => <div className="r" key={p.dataKey}><span><span className="dot" style={{ background: p.color, marginLeft: 6 }} />{p.name}</span><span className="num b">{fmt(p.value)}</span></div>)}
    </div>
  );
}
export const axisTick = { fontSize: 11, fill: 'var(--mute)', fontFamily: 'Vazirmatn' };
export const shortTick = (v: number) => short(v);

// ---------- Jalali date range ----------
export type Range = { from: number; to: number; preset: string };
export const PRESETS: { id: string; label: string; make: () => [number, number] }[] = [
  { id: 'today', label: 'امروز', make: () => [today(), today()] },
  { id: 'yesterday', label: 'دیروز', make: () => [today() - DAY, today() - DAY] },
  { id: 'week', label: 'این هفته', make: () => [weekStart(today()), today()] },
  { id: 'lastweek', label: 'هفته‌ی قبل', make: () => [weekStart(today()) - 7 * DAY, weekStart(today()) - DAY] },
  { id: 'month', label: 'این ماه', make: () => [monthStart(today()), today()] },
  { id: 'lastmonth', label: 'ماه قبل', make: () => { const m = monthStart(today()); return [addJMonths(m, -1), m - DAY]; } },
  { id: '30', label: '۳۰ روز اخیر', make: () => [today() - 29 * DAY, today()] },
  { id: '90', label: '۹۰ روز اخیر', make: () => [today() - 89 * DAY, today()] },
  { id: 'year', label: 'امسال', make: () => [yearStart(today()), today()] },
  { id: 'all', label: 'از ابتدا', make: () => [today() - 400 * DAY, today()] },
];
export const makeRange = (id: string): Range => { const p = PRESETS.find((x) => x.id === id)!; const [from, to] = p.make(); return { from, to, preset: id }; };

export function RangePicker({ value, onChange }: { value: Range; onChange: (r: Range) => void }) {
  const [a, setA] = useState(jdate(value.from));
  const [b, setB] = useState(jdate(value.to));
  useEffect(() => { setA(jdate(value.from)); setB(jdate(value.to)); }, [value.from, value.to]);
  const fa_ = parseJ(a), fb = parseJ(b);
  const bad = !fa_ || !fb || fa_ > fb;
  return (
    <div className="col" style={{ gap: 8 }}>
      <div className="chips">
        {PRESETS.map((p) => <button key={p.id} className={'chip' + (value.preset === p.id ? ' on' : '')} onClick={() => onChange(makeRange(p.id))}>{p.label}</button>)}
      </div>
      <div className="row small">
        <span className="sub">بازه‌ی دلخواه:</span>
        <label className="row" style={{ gap: 6 }}>از <input className="inp ltr num" style={{ width: 118, textAlign: 'center', height: 34 }} value={a} onChange={(e) => setA(e.target.value)} placeholder="۱۴۰۵/۰۸/۰۱" aria-label="از تاریخ" /></label>
        <label className="row" style={{ gap: 6 }}>تا <input className="inp ltr num" style={{ width: 118, textAlign: 'center', height: 34 }} value={b} onChange={(e) => setB(e.target.value)} placeholder="۱۴۰۵/۰۸/۳۰" aria-label="تا تاریخ" /></label>
        <button className="btn sm dark" disabled={bad} onClick={() => !bad && onChange({ from: fa_!, to: fb!, preset: 'custom' })}>اعمال</button>
        <span className="mute tiny">{bad ? 'تاریخ رو به شکل ۱۴۰۵/۰۸/۰۱ بنویس' : `${fa(Math.round((fb! - fa_!) / DAY) + 1)} روز`}</span>
      </div>
    </div>
  );
}
