import { useEffect, useState, type ReactNode } from 'react';
import { api, setOnLoggedOut } from './api';
import type { Admin } from './api/types';
import { ROLES } from './api/config';
import { useQuery, bump } from './lib/hooks';
import { Icon, Logo, Toasts } from './components/ui';
import Dashboard from './pages/Dashboard';
import Finance from './pages/Finance';
import Users from './pages/Users';
import Coupons from './pages/Coupons';
import Team from './pages/Team';
import Audit from './pages/Audit';
import Settings from './pages/Settings';
import Soon from './pages/Soon';
import Account from './pages/Account';

type PageId = 'dashboard' | 'finance' | 'users' | 'support' | 'coupons' | 'ai' | 'team' | 'audit' | 'settings';
const PAGES: { id: PageId; label: string; icon: () => ReactNode; group?: string }[] = [
  { id: 'dashboard', label: 'داشبورد', icon: Icon.home },
  { id: 'finance', label: 'حسابداری', icon: Icon.wallet },
  { id: 'users', label: 'کاربران و اشتراک‌ها', icon: Icon.store },
  { id: 'coupons', label: 'کد تخفیف', icon: Icon.tag },
  { id: 'support', label: 'پشتیبانی', icon: Icon.chat },
  { id: 'ai', label: 'مدل‌های هوش مصنوعی', icon: Icon.ai, group: 'سیستم' },
  { id: 'team', label: 'تیم و دسترسی‌ها', icon: Icon.team },
  { id: 'audit', label: 'گزارش تغییرات', icon: Icon.log },
  { id: 'settings', label: 'تنظیمات', icon: Icon.gear },
];
const SOON: PageId[] = ['support', 'ai'];

const readHash = () => (location.hash.replace('#/', '').split('?')[0] || 'dashboard') as PageId;

export default function App() {
  const { data: me, loading } = useQuery(() => api.me(), []);
  const [page, setPage] = useState<PageId>(readHash());
  const [open, setOpen] = useState(false);
  const [account, setAccount] = useState(false);
  const [theme, setTheme] = useState<string>(() => { try { return localStorage.getItem('inzo-theme') ?? 'light'; } catch { return 'light'; } });
  useEffect(() => { const f = () => setPage(readHash()); window.addEventListener('hashchange', f); return () => window.removeEventListener('hashchange', f); }, []);
  useEffect(() => { document.documentElement.dataset.theme = theme; try { localStorage.setItem('inzo-theme', theme); } catch { /* ignore */ } }, [theme]);
  useEffect(() => setOnLoggedOut(() => bump()), []);

  if (loading && !me) return null;
  if (!me) return <><Login /><Toasts /></>;

  const allowed = me.pages?.length ? me.pages : ROLES[me.role].pages;
  const cur = allowed.includes(page) ? page : 'dashboard';
  const go = (p: PageId) => { location.hash = '#/' + p; setOpen(false); };

  return (
    <div className="app">
      <aside className={'side' + (open ? ' open' : '')} aria-label="منوی پنل">
        <div className="brandrow"><Logo /><div><div className="xb ltr" style={{ fontSize: 18 }}>Inzo</div><div className="tiny sub">پنل مدیریت</div></div></div>
        {PAGES.filter((p) => allowed.includes(p.id)).map((p) => (
          <div key={p.id}>
            {p.group && <div className="navsep">{p.group}</div>}
            <button className={'nav' + (cur === p.id ? ' on' : '')} onClick={() => go(p.id)} aria-current={cur === p.id ? 'page' : undefined}>
              <p.icon /><span>{p.label}</span>
              {SOON.includes(p.id) && <span className="pill p-mute" style={{ marginInlineStart: 'auto', fontSize: 10.5 }}>به‌زودی</span>}
            </button>
          </div>
        ))}
        <div className="sp" />
        {!me.twofa && <button className="card small" style={{ background: 'var(--warn-bg, #FFF4E0)', boxShadow: 'none', padding: 10, border: 0, textAlign: 'right', cursor: 'pointer', color: 'var(--ink)' }} onClick={() => setAccount(true)}>🔐 ورود دومرحله‌ای‌ات خاموشه — روشنش کن</button>}
        <div className="card" style={{ background: 'var(--soft)', boxShadow: 'none', padding: 12, marginTop: 12 }}>
          <div className="row" style={{ gap: 10 }}>
            <button className="avatar" style={{ border: 0, cursor: 'pointer' }} onClick={() => setAccount(true)} title="حساب من">{me.name[0]}</button>
            <button className="sp" style={{ minWidth: 0, background: 'none', border: 0, textAlign: 'right', cursor: 'pointer', color: 'var(--ink)', padding: 0 }} onClick={() => setAccount(true)}><div className="b">{me.name}</div><div className="tiny sub">{ROLES[me.role].name}</div></button>
            <button className="btn ghost sm" title="حالت تیره/روشن" aria-label="حالت تیره یا روشن" onClick={() => setTheme(theme === 'dark' ? 'light' : 'dark')}><Icon.moon /></button>
            <button className="btn ghost sm" title="خروج" aria-label="خروج" onClick={async () => { await api.logout(); bump(); }}><Icon.out /></button>
          </div>
        </div>
        <div className="tiny mute" style={{ padding: '10px 6px 0' }}>نسخه‌ی ۰٫۲</div>
      </aside>
      {open && <div className="scrim" style={{ zIndex: 30 }} onClick={() => setOpen(false)} />}
      <main className="main">
        <button className="btn burger" onClick={() => setOpen(true)} aria-label="منو" style={{ alignSelf: 'flex-start' }}><Icon.menu /> منو</button>
        <Page id={cur} me={me} go={go} />
      </main>
      {(account || me.mustChange) && <Account me={me} force={me.mustChange} onClose={() => setAccount(false)} />}
      <Toasts />
    </div>
  );
}

function Page({ id, me, go }: { id: PageId; me: Admin; go: (p: PageId) => void }) {
  switch (id) {
    case 'dashboard': return <Dashboard me={me} go={go} />;
    case 'finance': return <Finance me={me} />;
    case 'users': return <Users me={me} />;
    case 'coupons': return <Coupons />;
    case 'team': return <Team me={me} />;
    case 'audit': return <Audit />;
    case 'settings': return <Settings />;
    case 'support': return <Soon kind="support" />;
    case 'ai': return <Soon kind="ai" />;
  }
}

function Login() {
  const [u, setU] = useState('');
  const [p, setP] = useState('');
  const [code, setCode] = useState('');
  const [step, setStep] = useState<'pass' | 'code'>('pass');
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState(false);
  return (
    <div className="login">
      <form className="card col" style={{ width: 'min(400px, 100%)', padding: 28, gap: 14 }} onSubmit={async (e) => {
        e.preventDefault(); setErr(''); setBusy(true);
        try {
          const r = await api.login(u.trim(), p, step === 'code' ? code : undefined);
          if (r.needCode) { setStep('code'); setBusy(false); return; }
          bump();
        } catch (x: any) { setErr(x.message); }
        setBusy(false);
      }}>
        <div className="row"><Logo size={40} /><div><div className="xb" style={{ fontSize: 20 }}>پنل مدیریت <span className="ltr">Inzo</span></div><div className="small sub">ورود اعضای تیم</div></div></div>
        {step === 'pass' ? <>
          <label className="field">نام کاربری<input className="inp ltr" value={u} onChange={(e) => setU(e.target.value)} autoComplete="username" autoFocus required /></label>
          <label className="field">رمز عبور<input className="inp ltr" type="password" value={p} onChange={(e) => setP(e.target.value)} autoComplete="current-password" required /></label>
        </> : <>
          <div className="small sub">کد ۶ رقمی برنامه‌ی Authenticator رو وارد کن.</div>
          <input className="inp ltr num" style={{ fontSize: 24, letterSpacing: 8, textAlign: 'center', height: 54 }} inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))} autoFocus />
        </>}
        {err && <div className="small bad">{err}</div>}
        <button className="btn pri" style={{ height: 44 }} disabled={busy}>{busy ? '…' : step === 'code' ? 'تأیید' : 'ورود'}</button>
        {step === 'code' && <button type="button" className="btn ghost sm" onClick={() => { setStep('pass'); setCode(''); setErr(''); }}>برگشت</button>}
      </form>
    </div>
  );
}
