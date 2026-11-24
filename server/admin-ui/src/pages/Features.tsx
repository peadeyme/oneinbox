import { useState } from 'react';
import { api } from '../api';
import type { Feature } from '../api/types';
import { PLATFORMS } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Skel } from '../components/ui';
import { ago } from '../lib/format';

export default function Features() {
  const { data, error } = useQuery(() => api.features(), []);
  const [edit, setEdit] = useState<Feature | null>(null);
  const act = useAction();
  return (
    <>
      <div className="top"><div><h1>قابلیت‌های برنامه</h1><div className="sub small">روشن/خاموش کردن هر قابلیت بدون انتشار نسخه‌ی جدید — مثلاً خاموش کردن دانلودر موقع بررسی اپل</div></div></div>
      {error && <div className="card bad">{error}</div>}
      <div className="card flush">
        {!data ? <div style={{ padding: 16 }}><Skel h={300} /></div> : data.map((f) => (
          <div key={f.key} className="list-item" style={{ padding: '14px 16px' }}>
            <button className={'switch' + (f.enabled ? ' on' : '')} aria-label={f.name} onClick={() => act(() => api.saveFeature({ ...f, enabled: !f.enabled }), f.enabled ? 'خاموش شد' : 'روشن شد')} />
            <div className="sp" style={{ minWidth: 0 }}>
              <div className="b">{f.name} <span className="tiny mute ltr">{f.key}</span></div>
              <div className="small sub">{f.description}</div>
              <div className="chips" style={{ marginTop: 4 }}>{f.platforms.map((p) => <span key={p} className="pill p-brand">{PLATFORMS[p] ?? p}</span>)}{f.minVersion && <span className="pill p-mute">از نسخه‌ی <span className="ltr">{f.minVersion}</span></span>}</div>
            </div>
            <span className="tiny sub" style={{ width: 90 }}>{f.updatedAt ? ago(f.updatedAt) : ''}</span>
            <button className="btn sm" onClick={() => setEdit(f)}>تنظیم</button>
          </div>
        ))}
      </div>
      <div className="card small sub">برنامه هر بار که باز می‌شه وضعیت قابلیت‌ها رو از سرور می‌گیره. بعد از تغییر، کاربرها با باز کردن دوباره‌ی برنامه نتیجه رو می‌بینن.</div>
      {edit && <EditFeature f={edit} onClose={() => setEdit(null)} />}
    </>
  );
}

function EditFeature({ f, onClose }: { f: Feature; onClose: () => void }) {
  const [plats, setPlats] = useState<string[]>(f.platforms);
  const [minv, setMinv] = useState(f.minVersion ?? '');
  const [on, setOn] = useState(f.enabled);
  const act = useAction();
  return (
    <Modal title={f.name} onClose={onClose}>
      <label className="row small"><input type="checkbox" checked={on} onChange={(e) => setOn(e.target.checked)} /> روشن</label>
      <div className="small sub">روی کدوم نسخه‌ها:</div>
      <div className="chips">{Object.entries(PLATFORMS).map(([k, l]) => <button key={k} className={'chip' + (plats.includes(k) ? ' on' : '')} onClick={() => setPlats(plats.includes(k) ? plats.filter((x) => x !== k) : [...plats, k])}>{l}</button>)}</div>
      <label className="field">فقط از این نسخه به بعد (خالی = همه)<input className="inp ltr" value={minv} onChange={(e) => setMinv(e.target.value)} placeholder="0.21" /></label>
      <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => api.saveFeature({ key: f.key, enabled: on, platforms: plats, minVersion: minv || null }), 'ذخیره شد')) onClose(); }}>ذخیره</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}
