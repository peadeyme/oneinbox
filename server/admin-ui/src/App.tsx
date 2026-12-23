import { Component, useEffect, useState, type ReactNode } from 'react';
import { api, setOnLoggedOut } from './api';
import type { Admin } from './api/types';
import { ROLES } from './api/config';
import { useQuery, bump } from './lib/hooks';
import { Icon, Logo, Toasts } from './components/ui';
import { MenuHost } from './components/menu';
import { Palette } from './components/palette';
import { onOpenUser } from './lib/bus';
import { UserDrawer } from './pages/Users';
import { fa } from './lib/format';
import Dashboard from './pages/Dashboard';
import Finance from './pages/Finance';
import Users from './pages/Users';
import Coupons from './pages/Coupons';
import Team from './pages/Team';
import Audit from './pages/Audit';
import Settings from './pages/Settings';
import Followups from './pages/Followups';
import Messages from './pages/Messages';
import Partners from './pages/Partners';
import Plans from './pages/Plans';
import Features from './pages/Features';
import Support from './pages/Support';
import Ai from './pages/Ai';
import Crashes from './pages/Crashes';
import Account from './pages/Account';
import { Growth, Release, VoiceAi, Money2, Connections, Stability } from './pages/V5';
import Net from './pages/Net';
import Receipts from './pages/Receipts';
import Bot from './pages/Bot';

type PageId = 'dashboard' | 'finance' | 'money2' | 'followups' | 'receipts' | 'bot' | 'coupons' | 'partners' | 'plans' | 'users' | 'growth' | 'messages' | 'support' | 'net' | 'connections' | 'features' | 'release' | 'voiceai' | 'ai' | 'crashes' | 'stability' | 'team' | 'audit' | 'settings';
type Badge = 'support' | 'crashes' | 'followups' | 'receipts';
const PAGES: { id: PageId; label: string; icon: () => ReactNode; group?: string; badge?: Badge }[] = [
  { id: 'dashboard', label: 'داشبورد', icon: Icon.home },
  { id: 'finance', label: 'حسابداری', icon: Icon.wallet, group: 'فروش' },
  { id: 'money2', label: 'مالی پیشرفته', icon: Icon.wallet },
  { id: 'followups', label: 'پیگیری خرید ناتمام', icon: Icon.phone, badge: 'followups' },
  { id: 'receipts', label: 'رسیدهای کارت‌به‌کارت', icon: Icon.check, badge: 'receipts' },
  { id: 'coupons', label: 'کد تخفیف', icon: Icon.tag },
  { id: 'partners', label: 'همکاران و پیج‌ها', icon: Icon.link },
  { id: 'plans', label: 'پکیج‌ها و قیمت‌ها', icon: Icon.box },
  { id: 'users', label: 'کاربران و اشتراک‌ها', icon: Icon.store, group: 'کاربران' },
  { id: 'growth', label: 'رشد و رضایت', icon: Icon.home },
  { id: 'messages', label: 'پیام‌ها و یادآورها', icon: Icon.bell },
  { id: 'bot', label: 'ربات تلگرام و آپدیت', icon: Icon.chat },
  { id: 'support', label: 'پشتیبانی', icon: Icon.chat, badge: 'support' },
  { id: 'net', label: 'اینزو به اینزو', icon: Icon.store },
  { id: 'connections', label: 'اتصال‌ها و سایت‌ها', icon: Icon.link },
  { id: 'features', label: 'قابلیت‌های برنامه', icon: Icon.toggle, group: 'سیستم' },
  { id: 'release', label: 'انتشار و نسخه‌ها', icon: Icon.box },
  { id: 'voiceai', label: 'صدا و هزینه‌ی هوش مصنوعی', icon: Icon.ai },
  { id: 'ai', label: 'هوش مصنوعی', icon: Icon.ai },
  { id: 'crashes', label: 'خطاهای برنامه', icon: Icon.bug, badge: 'crashes' },
  { id: 'stability', label: 'پایداری و امنیت', icon: Icon.gear },
  { id: 'team', label: 'تیم و دسترسی‌ها', icon: Icon.team },
  { id: 'audit', label: 'گزارش تغییرات', icon: Icon.log },
  { id: 'settings', label: 'تنظیمات و پشتیبان', icon: Icon.gear },
];

const groupOf = (id: PageId) => { let g = ''; for (const p of PAGES) { if (p.group) g = p.group; if (p.id === id) return g; } return ''; };

const readHash = () => (location.hash.replace('#/', '').split('?')[0] || 'dashboard') as PageId;

export default function App() {
  const { data: me, loading } = useQuery(() => api.me(), []);
  const { data: badges } = useQuery(() => (me ? api.badges() : Promise.resolve(null)), [me?.id]);
  const [page, setPage] = useState<PageId>(readHash());
  const [open, setOpen] = useState(false);
  const [account, setAccount] = useState(false);
  const [palette, setPalette] = useState(false);
  const [userId, setUserId] = useState<string | null>(null);
  const [theme, setTheme] = useState<string>(() => { try { return localStorage.getItem('inzo-theme') ?? 'light'; } catch { return 'light'; } });
  useEffect(() => { const f = () => setPage(readHash()); window.addEventListener('hashchange', f); return () => window.removeEventListener('hashchange', f); }, []);
  useEffect(() => { document.documentElement.dataset.theme = theme; try { localStorage.setItem('inzo-theme', theme); } catch { /* ignore */ } }, [theme]);
  useEffect(() => setOnLoggedOut(() => bump()), []);
  useEffect(() => onOpenUser(setUserId), []);
  // Ctrl+K / ⌘K anywhere opens the search
  useEffect(() => {
    const h = (e: KeyboardEvent) => { if ((e.ctrlKey || e.metaKey) && (e.key === 'k' || e.key === 'K' || e.code === 'KeyK')) { e.preventDefault(); setPalette((v) => !v); } };
    window.addEventListener('keydown', h);
    return () => window.removeEventListener('keydown', h);
  }, []);

  if (loading && !me) return null;
  if (!me) return <><Login /><Toasts /></>;

  // a first password, or two-step sign-in for the owner and finance: nothing else opens before it
  if (me.mustChange || me.must2fa) return <><Account me={me} force={me.mustChange} need2fa={me.must2fa} onClose={() => {}} /><Toasts /></>;

  const allowed = me.pages?.length ? me.pages : ROLES[me.role].pages;
  const cur = allowed.includes(page) ? page : 'dashboard';
  const go = (p: PageId) => { location.hash = '#/' + p; setOpen(false); };

  return (
    <div className="app">
      <aside className={'side' + (open ? ' open' : '')} aria-label="منوی پنل">
        <div className="brandrow"><Logo /><div><div className="xb ltr" style={{ fontSize: 18 }}>Inzo</div><div className="tiny sub">پنل مدیریت</div></div></div>
        <button className="searchbtn" onClick={() => { setPalette(true); setOpen(false); }}><Icon.search /><span className="sp">جستجو…</span><kbd>Ctrl K</kbd></button>
        {PAGES.filter((p) => allowed.includes(p.id)).map((p, i, arr) => (
          <div key={p.id}>
            {groupOf(p.id) !== (i ? groupOf(arr[i - 1].id) : '') && <div className="navsep">{groupOf(p.id)}</div>}
            <button className={'nav' + (cur === p.id ? ' on' : '')} onClick={() => go(p.id)} aria-current={cur === p.id ? 'page' : undefined}>
              <p.icon /><span>{p.label}</span>
              {p.badge && badges && (badges as any)[p.badge] > 0 && <span className="badge">{fa((badges as any)[p.badge])}</span>}
            </button>
          </div>
        ))}
        <div className="sp" />
        {!me.twofa && <button className="card small" style={{ background: 'var(--warn-bg, #FFF4E0)', boxShadow: 'none', padding: 10, border: 0, textAlign: 'right', cursor: 'pointer', color: 'var(--ink)' }} onClick={() => setAccount(true)}>🔐 ورود دومرحله‌ای‌ات خاموشه — روشنش کن</button>}
        <div className="mecard">
          <button className="who" onClick={() => setAccount(true)} title="حساب من">
            <span className="avatar">{me.name[0]}</span>
            <span className="nm"><b>{me.name}</b><small>{ROLES[me.role].name}{me.twofa ? ' · ورود دومرحله‌ای' : ''}</small></span>
          </button>
          <button className="btn ghost sm" title="حالت تیره/روشن" aria-label="حالت تیره یا روشن" onClick={() => setTheme(theme === 'dark' ? 'light' : 'dark')}><Icon.moon /></button>
          <button className="btn ghost sm" title="خروج" aria-label="خروج" onClick={async () => { await api.logout(); bump(); }}><Icon.out /></button>
        </div>
        <div className="tiny mute" style={{ padding: '10px 6px 0' }}>نسخه‌ی ۰٫۵</div>
      </aside>
      {open && <div className="scrim" style={{ zIndex: 30 }} onClick={() => setOpen(false)} />}
      <main className="main">
        <button className="btn burger" onClick={() => setOpen(true)} aria-label="منو" style={{ alignSelf: 'flex-start' }}><Icon.menu /> منو</button>
        <Boundary key={cur}><Page id={cur} me={me} go={go} /></Boundary>
      </main>
      {account && <Account me={me} force={false} onClose={() => setAccount(false)} />}
      {palette && <Palette pages={PAGES.filter((p) => allowed.includes(p.id))} go={go} onClose={() => setPalette(false)} />}
      {userId && <UserDrawer id={userId} me={me} onClose={() => setUserId(null)} />}
      <MenuHost />
      <Toasts />
    </div>
  );
}

function Page({ id, me, go }: { id: PageId; me: Admin; go: (p: PageId) => void }) {
  switch (id) {
    case 'dashboard': return <Dashboard me={me} go={go} />;
    case 'finance': return <Finance me={me} />;
    case 'users': return <Users me={me} />;
    case 'coupons': return <Coupons me={me} />;
    case 'team': return <Team me={me} />;
    case 'audit': return <Audit />;
    case 'settings': return <Settings />;
    case 'followups': return <Followups />;
    case 'messages': return <Messages me={me} />;
    case 'partners': return <Partners />;
    case 'plans': return <Plans />;
    case 'features': return <Features />;
    case 'support': return <Support />;
    case 'ai': return <Ai />;
    case 'crashes': return <Crashes />;
    case 'growth': return <Growth me={me} />;
    case 'release': return <Release />;
    case 'voiceai': return <VoiceAi />;
    case 'money2': return <Money2 me={me} />;
    case 'net': return <Net me={me} />;
    case 'receipts': return <Receipts me={me} />;
    case 'bot': return <Bot me={me} />;
    case 'connections': return <Connections />;
    case 'stability': return <Stability me={me} />;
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

class Boundary extends Component<{ children: ReactNode }, { err: string | null }> {
  state = { err: null as string | null };
  static getDerivedStateFromError(e: unknown) { return { err: String((e as Error)?.message ?? e) }; }
  render() {
    if (this.state.err) return <div className="card col"><h2>این صفحه با خطا روبه‌رو شد</h2><div className="small sub">صفحه رو دوباره باز کن؛ اگه تکرار شد این متن رو بفرست:</div><div className="mono ltr tiny" style={{ textAlign: 'left' }}>{this.state.err}</div><button className="btn" style={{ alignSelf: 'flex-start' }} onClick={() => location.reload()}>بارگذاری دوباره</button></div>;
    return this.props.children;
  }
}
