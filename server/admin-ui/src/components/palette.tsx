import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { api } from '../api';
import type { User, Tx, Coupon, Ticket } from '../api/types';
import { planOf } from '../api/config';
import { openUser } from '../lib/bus';
import { fa, en, jdate, toman } from '../lib/format';
import { Icon } from './ui';

/*
 * Ctrl+K (⌘K): one box that finds anything — a phone number, a payment's tracking code,
 * a discount code, a ticket — or jumps to a page.
 */

type Hit = { key: string; group: string; title: string; sub?: string; icon: () => ReactNode; run: () => void };
type Page = { id: string; label: string; icon: () => ReactNode };

const digits = (s: string) => en(s).replace(/\D/g, '');

export function Palette({ pages, go, onClose }: { pages: Page[]; go: (p: any) => void; onClose: () => void }) {
  const [q, setQ] = useState('');
  const [hi, setHi] = useState(0);
  const [d, setD] = useState<{ users: User[]; txs: Tx[]; coupons: Coupon[] } | null>(null);
  const [tickets, setTickets] = useState<Ticket[]>([]);
  const input = useRef<HTMLInputElement>(null);
  const list = useRef<HTMLDivElement>(null);

  useEffect(() => {
    input.current?.focus();
    api.raw().then((x) => setD({ users: x.users, txs: x.txs, coupons: x.coupons ?? [] })).catch(() => {});
    if (pages.some((p) => p.id === 'support')) api.tickets().then((t) => setTickets(t.list)).catch(() => {});
  }, [pages]);

  const hits = useMemo<Hit[]>(() => {
    const t = q.trim();
    const num = digits(t);
    const low = t.toLowerCase();
    const out: Hit[] = [];
    const nav = pages.filter((p) => !t || p.label.includes(t)).slice(0, t ? 5 : 8);
    for (const p of nav) out.push({ key: 'p:' + p.id, group: 'برو به', title: p.label, icon: p.icon, run: () => go(p.id) });
    if (!t || !d) return out;
    const users = d.users.filter((u) => (num.length >= 3 && u.phone.includes(num)) || (u.note ?? '').includes(t) || (u.tags ?? []).some((x) => x.includes(t))).slice(0, 8);
    for (const u of users) out.push({ key: 'u:' + u.id, group: 'کاربرها', title: fa(u.phone), sub: [planOf(u.plan).name, ...(u.tags ?? []), u.note ?? ''].filter(Boolean).join(' · '), icon: Icon.store, run: () => { go('users'); setTimeout(() => openUser(u.id), 50); } });
    if (num.length >= 4 || low.length >= 4) {
      const txs = d.txs.filter((x) => (x.ref && digits(x.ref).includes(num) && num.length >= 4) || (x.ref ?? '').toLowerCase().includes(low)).slice(0, 5);
      for (const x of txs) out.push({ key: 't:' + x.id, group: 'پرداخت‌ها', title: `${fa(x.ref ?? '')} · ${toman(x.amount)} تومان`, sub: jdate(x.at), icon: Icon.wallet, run: () => { if (x.storeId) { go('users'); setTimeout(() => openUser(x.storeId!), 50); } else go('finance'); } });
    }
    const coupons = d.coupons.filter((c) => c.code.toLowerCase().includes(low)).slice(0, 5);
    for (const c of coupons) out.push({ key: 'c:' + c.code, group: 'کدهای تخفیف', title: c.code, sub: `${fa(c.percent)}٪ · ${fa(c.uses)} از ${fa(c.maxUses)}`, icon: Icon.tag, run: () => go('coupons') });
    const ts = tickets.filter((x) => x.subject.includes(t) || (num.length >= 3 && x.phone.includes(num))).slice(0, 5);
    for (const x of ts) out.push({ key: 'k:' + x.id, group: 'تیکت‌ها', title: x.subject, sub: fa(x.phone), icon: Icon.chat, run: () => { sessionStorage.setItem('inzo-open-ticket', x.id); go('support'); } });
    return out;
  }, [q, d, tickets, pages, go]);

  useEffect(() => setHi(0), [q]);
  useEffect(() => { list.current?.querySelector('.hi')?.scrollIntoView({ block: 'nearest' }); }, [hi]);

  const run = (h?: Hit) => { if (!h) return; onClose(); h.run(); };
  let lastGroup = '';
  return (
    <div className="modalwrap palette-wrap" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div className="palette" role="dialog" aria-label="جستجو">
        <div className="pin">
          <Icon.search />
          <input ref={input} value={q} onChange={(e) => setQ(e.target.value)} placeholder="شماره، کد پیگیری، کد تخفیف، تیکت یا اسم صفحه…"
            onKeyDown={(e) => {
              if (e.key === 'ArrowDown') { e.preventDefault(); setHi((h) => Math.min(hits.length - 1, h + 1)); }
              else if (e.key === 'ArrowUp') { e.preventDefault(); setHi((h) => Math.max(0, h - 1)); }
              else if (e.key === 'Enter') run(hits[hi]);
              else if (e.key === 'Escape') onClose();
            }} />
          <kbd>Esc</kbd>
        </div>
        <div className="plist" ref={list}>
          {hits.map((h, i) => {
            const head = h.group !== lastGroup ? (lastGroup = h.group) : null;
            return (
              <div key={h.key}>
                {head && <div className="pg">{head}</div>}
                <button className={'pi' + (i === hi ? ' hi' : '')} onMouseEnter={() => setHi(i)} onClick={() => run(h)}>
                  <span className="ic"><h.icon /></span>
                  <span className="sp" style={{ minWidth: 0 }}><span className="t">{h.title}</span>{h.sub && <span className="s">{h.sub}</span>}</span>
                </button>
              </div>
            );
          })}
          {q.trim() && d && hits.length === 0 && <div className="empty">چیزی پیدا نشد</div>}
          {!d && q.trim() && <div className="empty">در حال بارگذاری…</div>}
        </div>
        <div className="pfoot tiny sub"><span><kbd>↑</kbd><kbd>↓</kbd> جابه‌جایی</span><span><kbd>Enter</kbd> باز کردن</span><span className="sp" /><span>برای باز کردن از هر جا: <kbd>Ctrl</kbd>+<kbd>K</kbd></span></div>
      </div>
    </div>
  );
}
