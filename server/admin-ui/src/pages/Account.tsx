import { useEffect, useState } from 'react';
import QRCode from 'qrcode';
import { api } from '../api';
import type { Admin } from '../api/types';
import { ROLES } from '../api/config';
import { useAction, bump, toast } from '../lib/hooks';
import { Modal } from '../components/ui';
import { Logins } from './Team';

/** My account: password and two-step login. Forced open when the password must be changed. */
export default function Account({ me, force, need2fa, onClose }: { me: Admin; force: boolean; need2fa?: boolean; onClose: () => void }) {
  const [cur, setCur] = useState('');
  const [next, setNext] = useState('');
  const [setup, setSetup] = useState<{ secret: string; url: string; qr: string } | null>(null);
  const [code, setCode] = useState('');
  const [offPw, setOffPw] = useState('');
  const [offCode, setOffCode] = useState('');
  const [logins, setLogins] = useState(false);
  const act = useAction();

  useEffect(() => { if (!setup) return; QRCode.toDataURL(setup.url, { margin: 1, width: 200 }).then((qr) => setSetup((s) => (s ? { ...s, qr } : s))); }, [setup?.url]);

  return (
    <Modal title={force ? 'اول رمزت رو عوض کن' : need2fa ? 'اول ورود دومرحله‌ای رو روشن کن' : 'حساب من'} onClose={force ? () => toast('اول رمز جدید بذار', true) : need2fa ? () => toast('اول ورود دومرحله‌ای رو روشن کن', true) : onClose}>
      <div className="small sub">{me.name} · <span className="ltr">{me.username}</span> · {ROLES[me.role].name}</div>

      {!force && need2fa && <div className="small" style={{ margin: '10px 0' }}>این حساب به پول و اطلاعات همه‌ی فروشگاه‌ها دسترسی داره؛ برای همین فقط با رمز باز نمی‌شه. یک دقیقه وقت می‌بره.</div>}
      {(force || !need2fa) && <div className="card" style={{ background: 'var(--soft)', boxShadow: 'none' }}>
        <h3 style={{ marginBottom: 8 }}>تغییر رمز</h3>
        <label className="field">رمز فعلی<input className="inp ltr" type="password" autoComplete="current-password" value={cur} onChange={(e) => setCur(e.target.value)} /></label>
        <label className="field">رمز جدید (دست‌کم ۱۰ حرف)<input className="inp ltr" type="password" autoComplete="new-password" value={next} onChange={(e) => setNext(e.target.value)} /></label>
        <button className="btn pri" disabled={!cur || next.length < 10} onClick={async () => { if (await act(() => api.changePassword(cur, next), 'رمز عوض شد')) { setCur(''); setNext(''); bump(); } }}>ذخیره‌ی رمز</button>
      </div>}

      {!force && (
        <div className="card" style={{ background: 'var(--soft)', boxShadow: 'none' }}>
          <h3 style={{ marginBottom: 6 }}>ورود دومرحله‌ای {me.twofa ? <span className="pill p-good">روشن</span> : <span className="pill p-warn">خاموش</span>}</h3>
          {!me.twofa && !setup && <>
            <div className="small sub">با روشن کردنش، برای ورود علاوه بر رمز، کد ۶ رقمی برنامه‌ی Google Authenticator یا 2FAS لازمه.</div>
            <button className="btn pri" style={{ marginTop: 10 }} onClick={async () => { try { setSetup({ ...(await api.twofaStart()), qr: '' }); } catch (e: any) { toast(e.message, true); } }}>روشن کردن</button>
          </>}
          {!me.twofa && setup && <>
            <div className="small">۱. برنامه‌ی Authenticator رو باز کن و این کد رو اسکن کن:</div>
            <div style={{ textAlign: 'center', margin: '10px 0' }}>{setup.qr ? <img src={setup.qr} width={200} height={200} alt="QR" style={{ borderRadius: 12, background: '#fff', padding: 6 }} /> : '…'}</div>
            <div className="tiny sub">یا این کلید رو دستی وارد کن: <span className="mono ltr" style={{ userSelect: 'all' }}>{setup.secret}</span></div>
            <div className="small" style={{ marginTop: 10 }}>۲. کد ۶ رقمی‌ای که نشون می‌ده:</div>
            <div className="row" style={{ flexWrap: 'nowrap' }}>
              <input className="inp ltr num sp" style={{ letterSpacing: 6, textAlign: 'center' }} inputMode="numeric" maxLength={6} value={code} onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))} />
              <button className="btn pri" disabled={code.length !== 6} onClick={async () => { if (await act(() => api.twofaEnable(code), 'ورود دومرحله‌ای روشن شد')) { setSetup(null); setCode(''); bump(); } }}>تأیید</button>
            </div>
          </>}
          {me.twofa && <>
            <div className="small sub">برای خاموش کردن، رمزت و کد ۶ رقمی رو وارد کن.</div>
            <div className="row" style={{ flexWrap: 'nowrap', marginTop: 8 }}>
              <input className="inp ltr sp" type="password" value={offPw} onChange={(e) => setOffPw(e.target.value)} />
              <input className="inp ltr num" style={{ width: 90 }} inputMode="numeric" maxLength={6} placeholder="کد" value={offCode} onChange={(e) => setOffCode(e.target.value.replace(/\D/g, ''))} />
              <button className="btn danger" disabled={!offPw || offCode.length !== 6} onClick={async () => { if (confirm('ورود دومرحله‌ای خاموش بشه؟')) { if (await act(() => api.twofaDisable(offPw, offCode), 'خاموش شد')) { setOffPw(''); setOffCode(''); bump(); } } }}>خاموش کردن</button>
            </div>
          </>}
        </div>
      )}
      {!force && !need2fa && (
        <div className="card" style={{ background: 'var(--soft)', boxShadow: 'none' }}>
          <h3 style={{ marginBottom: 6 }}>دستگاه‌ها</h3>
          <div className="small sub">ببین کِی و از کجا وارد شدی؛ اگه ورودی رو نمی‌شناسی، از بقیه‌ی دستگاه‌ها خارج شو.</div>
          <div className="row" style={{ marginTop: 10 }}>
            <button className="btn" onClick={() => setLogins(true)}>سابقه‌ی ورود</button>
            <button className="btn" onClick={() => act(() => api.signoutAdmin(me.id), 'از بقیه‌ی دستگاه‌ها خارج شدی')}>خروج از بقیه‌ی دستگاه‌ها</button>
          </div>
        </div>
      )}
      {logins && <Logins a={me} onClose={() => setLogins(false)} />}
    </Modal>
  );
}
