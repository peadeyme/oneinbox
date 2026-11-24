// The panel's only door to the server (admin.inzochat.ir/api.php).
// Reads come from one "data" call that is cached until something changes;
// every change is a POST that the server checks for permission and logs.
import type { User, UserStatus, Tx, TxKind, PayMethod, PlanId, Admin, Role, Coupon, Settings, LoginCode, AuditEntry } from './types';
import { report as buildReport, totals, type Gran } from './finance';
import { applyRates, planOf, TRIAL_DAYS } from './config';
import { DAY, today, addJMonths, monthStart, toJ, MONTHS, fa } from '../lib/format';

export type { Report, Gran, Totals, Bucket } from './finance';

const ENDPOINT = (import.meta.env.VITE_API as string | undefined) ?? 'api.php';

async function call<T = any>(r: string, body?: unknown): Promise<T> {
  const res = await fetch(`${ENDPOINT}?r=${r}`, {
    method: body === undefined ? 'GET' : 'POST',
    credentials: 'same-origin',
    headers: body === undefined ? {} : { 'Content-Type': 'application/json', 'X-Inzo': '1' },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  let j: any = null;
  try { j = await res.json(); } catch { /* not json */ }
  if (!res.ok || (j && j.error)) {
    if (res.status === 401 && r !== 'login') { cache = null; onLoggedOut?.(); }
    throw new Error(j?.error ?? 'ارتباط با سرور برقرار نشد.');
  }
  return j as T;
}

export let onLoggedOut: (() => void) | null = null;
export const setOnLoggedOut = (f: () => void) => { onLoggedOut = f; };

interface Data {
  users: User[]; txs: Tx[]; money: boolean; now: number;
  rates: { vat: number; fees: Partial<Record<PayMethod, number>> };
  coupons?: Coupon[]; admins?: Admin[]; settings?: Settings; codes?: LoginCode[]; smsLog?: boolean;
}
let cache: Promise<Data> | null = null;
let cacheAt = 0;
function data(): Promise<Data> {
  if (!cache || Date.now() - cacheAt > 60_000) {
    cacheAt = Date.now();
    cache = call<Data>('data').then((d) => { applyRates(d.rates); return d; });
    cache.catch(() => { cache = null; });
  }
  return cache;
}
/** Drop the cache after a change so every screen re-reads. */
const fresh = <T,>(p: Promise<T>) => p.then((v) => { cache = null; return v; });

export function statusOf(s: User, now = Date.now()): UserStatus {
  if (s.suspended) return 'suspended';
  if (s.subEnd < now) return 'expired';
  if (s.plan === 'trial') return 'trial';
  if (s.subEnd - now < 7 * DAY) return 'expiring';
  return 'active';
}

export interface UserFilter { q?: string; status?: UserStatus | 'all'; plan?: PlanId | 'all'; mode?: 'business' | 'personal' | 'all'; sort?: 'new' | 'end' | 'paid' | 'seen'; page?: number }
export interface UserRow extends User { status: UserStatus; paid: number }

function paidMap(txs: Tx[]) {
  const m = new Map<string, number>();
  for (const t of txs) if (t.storeId && (t.kind === 'sale' || t.kind === 'renewal')) m.set(t.storeId, (m.get(t.storeId) ?? 0) + t.amount);
  for (const t of txs) if (t.storeId && t.kind === 'refund') m.set(t.storeId, (m.get(t.storeId) ?? 0) - t.amount);
  return m;
}
const userLabel = (u?: User) => (u ? fa(u.phone) : '');

export const api = {
  // ---------- auth ----------
  async me(): Promise<Admin | null> { return (await call<{ me: Admin | null }>('me')).me; },
  async login(username: string, password: string, code?: string): Promise<{ me?: Admin; needCode?: boolean }> {
    cache = null;
    return call('login', { username, password, code });
  },
  async logout() { cache = null; await call('logout', {}); },
  async changePassword(current: string, next: string) { return call('password', { current, next }); },
  async twofaStart(): Promise<{ secret: string; url: string }> { return call('twofaStart', {}); },
  async twofaEnable(code: string) { return call('twofaEnable', { code }); },
  async twofaDisable(password: string) { return call('twofaDisable', { password }); },

  // ---------- dashboard ----------
  async dashboard() {
    const d = await data();
    const now = Date.now(), t0 = today();
    const st = d.users.map((s) => statusOf(s, now));
    const count = (k: UserStatus) => st.filter((x) => x === k).length;
    const paidActive = d.users.filter((s, i) => s.plan !== 'trial' && (st[i] === 'active' || st[i] === 'expiring'));
    // monthly value of running packages, without VAT
    const mrr = paidActive.reduce((a, s) => { const p = planOf(s.plan); return p.months ? a + p.price / (1 + (d.rates.vat ?? 0)) / p.months : a; }, 0);
    const ended = d.users.filter((s) => s.createdAt + TRIAL_DAYS * DAY < now && s.createdAt + TRIAL_DAYS * DAY > now - 30 * DAY);
    const paidIds = new Set(d.txs.filter((t) => t.kind === 'sale' && planOf(t.plan!).months).map((t) => t.storeId));
    const conv = ended.length ? ended.filter((s) => paidIds.has(s.id)).length / ended.length : 0;
    const churned = d.users.filter((s) => s.plan !== 'trial' && s.subEnd < now && s.subEnd > now - 30 * DAY).length;
    const churn = churned / Math.max(1, paidActive.length + churned);
    const days = Array.from({ length: 30 }, (_, i) => t0 - (29 - i) * DAY);
    const rev = days.map((day) => ({ day, gross: 0, signups: 0 }));
    for (const t of d.txs) if ((t.kind === 'sale' || t.kind === 'renewal') && t.at >= days[0]) { const i = Math.floor((t.at - days[0]) / DAY); if (rev[i]) rev[i].gross += t.amount; }
    for (const s of d.users) if (s.createdAt >= days[0]) { const i = Math.floor((s.createdAt - days[0]) / DAY); if (rev[i]) rev[i].signups++; }
    const m30 = totals(d.txs, t0 - 29 * DAY, t0);
    const p30 = totals(d.txs, t0 - 59 * DAY, t0 - 30 * DAY);
    const active24 = d.users.filter((u) => (u.lastSeen ?? 0) > now - DAY).length;
    const personal = d.users.filter((u) => u.mode === 'personal').length;
    const signupsToday = d.users.filter((u) => u.createdAt >= t0).length;
    return {
      money: d.money, mrr, arr: mrr * 12, active: paidActive.length, trial: count('trial'), expiring: count('expiring'), expired: count('expired'), suspended: count('suspended'),
      total: d.users.length, conv, churn, rev, m30, p30, active24, personal, signupsToday,
      funnel: { signups: ended.length, paid: ended.filter((s) => paidIds.has(s.id)).length },
      smsLog: d.smsLog ?? false, settings: d.settings,
    };
  },

  async cohorts() {
    const d = await data();
    const now = Date.now();
    if (!d.users.length || !d.money) return [];
    const first = monthStart(Math.min(...d.users.map((s) => s.createdAt)));
    const rows: { label: string; size: number; paid: number; cells: (number | null)[] }[] = [];
    const subs = new Map<string, Tx[]>();
    for (const t of d.txs) if (t.storeId && (t.kind === 'sale' || t.kind === 'renewal') && planOf(t.plan!).months) (subs.get(t.storeId) ?? subs.set(t.storeId, []).get(t.storeId)!).push(t);
    const activeAt = (sid: string, t: number) => (subs.get(sid) ?? []).some((x) => x.at <= t && t < addJMonths(x.at, planOf(x.plan!).months));
    for (let m = first; m < now; m = addJMonths(m, 1)) {
      const next = addJMonths(m, 1);
      const cohort = d.users.filter((s) => s.createdAt >= m && s.createdAt < next);
      if (!cohort.length) continue;
      const cells: (number | null)[] = [];
      for (let k = 1; k <= 8; k++) {
        const at = addJMonths(m, k) + 20 * DAY;
        cells.push(at > now ? null : cohort.filter((s) => activeAt(s.id, at)).length / cohort.length);
      }
      const j = toJ(m);
      rows.push({ label: `${MONTHS[j.jm - 1]} ${fa(j.jy)}`, size: cohort.length, paid: cohort.filter((s) => subs.has(s.id)).length / cohort.length, cells });
    }
    return rows;
  },

  // ---------- finance ----------
  async report(from: number, to: number, gran: Gran) { return buildReport((await data()).txs, from, to, gran); },
  async txs(f: { from: number; to: number; kind?: TxKind | 'all'; method?: PayMethod | 'all'; q?: string; category?: string }) {
    const d = await data();
    const b = f.to + DAY;
    const names = new Map(d.users.map((s) => [s.id, userLabel(s)]));
    let list = d.txs.filter((t) => t.at >= f.from && t.at < b);
    if (f.kind && f.kind !== 'all') list = list.filter((t) => t.kind === f.kind);
    if (f.method && f.method !== 'all') list = list.filter((t) => t.method === f.method);
    if (f.category && f.category !== 'all') list = list.filter((t) => t.category === f.category);
    if (f.q) {
      const q = f.q.trim();
      const qe = q.replace(/[۰-۹]/g, (c) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c)));
      list = list.filter((t) => (t.storeId && d.users.find((u) => u.id === t.storeId)?.phone.includes(qe)) || (t.note ?? '').includes(q) || (t.ref ?? '').includes(qe) || (t.category ?? '').includes(q) || (t.coupon ?? '').includes(q.toUpperCase()));
    }
    return list.map((t) => ({ ...t, storeName: t.storeId ? names.get(t.storeId) : undefined }));
  },
  async addExpense(e: { at: number; amount: number; category: string; note: string; ref?: string }) { return fresh(call('addExpense', e)); },
  async deleteTx(txId: string) { return fresh(call('deleteTx', { txId })); },
  async refund(txId: string, note: string) { return fresh(call('refund', { txId, note })); },

  // ---------- users ----------
  async users(f: UserFilter) {
    const d = await data();
    const now = Date.now(); const paid = paidMap(d.txs);
    let rows: UserRow[] = d.users.map((s) => ({ ...s, status: statusOf(s, now), paid: paid.get(s.id) ?? 0 }));
    const counts = { all: rows.length, trial: 0, active: 0, expiring: 0, expired: 0, suspended: 0 } as Record<string, number>;
    for (const r of rows) counts[r.status]++;
    if (f.q) {
      const q = f.q.trim().replace(/[۰-۹]/g, (c) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c))).replace(/\s/g, '');
      rows = rows.filter((r) => r.phone.includes(q) || r.id === q || (r.note ?? '').includes(f.q!.trim()));
    }
    if (f.status && f.status !== 'all') rows = rows.filter((r) => r.status === f.status);
    if (f.plan && f.plan !== 'all') rows = rows.filter((r) => r.plan === f.plan);
    if (f.mode && f.mode !== 'all') rows = rows.filter((r) => r.mode === f.mode);
    const sort = f.sort ?? 'new';
    rows.sort((a, b) => sort === 'new' ? b.createdAt - a.createdAt : sort === 'end' ? a.subEnd - b.subEnd : sort === 'seen' ? (b.lastSeen ?? 0) - (a.lastSeen ?? 0) : b.paid - a.paid);
    const page = f.page ?? 0, size = 40;
    return { rows: rows.slice(page * size, page * size + size), all: rows, total: rows.length, counts, pages: Math.ceil(rows.length / size), money: d.money };
  },
  async user(id: string) {
    const d = await data();
    const s = d.users.find((x) => x.id === id);
    if (!s) throw new Error('پیدا نشد');
    let log: AuditEntry[] = [];
    try { if (d.admins) log = (await call<{ list: AuditEntry[] }>('audit')).list.filter((a) => a.userId === id); } catch { /* not owner */ }
    return { user: { ...s, status: statusOf(s), paid: paidMap(d.txs).get(id) ?? 0 } as UserRow, txs: d.txs.filter((t) => t.storeId === id), log, money: d.money };
  },
  async extend(id: string, plan: PlanId, method: PayMethod, amount: number, ref: string) { return fresh(call('extend', { id, plan, method, amount, ref })); },
  async gift(id: string, days: number, reason: string) { return fresh(call('gift', { id, days, reason })); },
  async aiGift(id: string, n: number) { return fresh(call('aiGift', { id, n })); },
  async suspend(id: string, reason: string) { return fresh(call('suspend', { id, reason })); },
  async unsuspend(id: string) { return fresh(call('unsuspend', { id })); },
  async setNote(id: string, note: string) { return fresh(call('note', { id, note })); },
  async signOutUser(id: string) { return fresh(call('signout', { id })); },

  // ---------- coupons ----------
  async coupons() { return (await data()).coupons ?? []; },
  async addCoupon(c: Coupon) { return fresh(call('addCoupon', c)); },
  async toggleCoupon(code: string) { return fresh(call('toggleCoupon', { code })); },

  // ---------- team, audit, settings ----------
  async team() { return (await data()).admins ?? []; },
  async saveAdmin(a: { id?: string; name: string; username: string; role: Role; active: boolean; password?: string; resetTwofa?: boolean }) { return fresh(call('saveAdmin', a)); },
  async audit(q?: string) {
    const list = (await call<{ list: AuditEntry[] }>('audit')).list;
    if (!q) return list;
    return list.filter((a) => a.by.includes(q) || a.action.includes(q) || a.target.includes(q) || (a.detail ?? '').includes(q));
  },
  async settings() { const d = await data(); return { settings: d.settings!, codes: d.codes ?? [], smsLog: d.smsLog ?? false }; },
  async saveSettings(s: Partial<Settings>) { return fresh(call('settings', s)); },
  async codes() { const d = await data(); return { codes: d.codes ?? [], smsLog: d.smsLog ?? false }; },
  refresh() { cache = null; },
};
export type Api = typeof api;
