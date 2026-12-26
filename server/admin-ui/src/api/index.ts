// The panel's only door to the server (admin.inzochat.ir/api.php).
// Reads come from one "data" call that is cached until something changes;
// every change is a POST that the server checks for permission and logs.
import type { User, UserStatus, Tx, TxKind, PayMethod, PlanId, Admin, Role, Coupon, Settings, LoginCode, AuditEntry, Followup, InAppMessage, InzoStory, Reminder, Partner, Payout, PlanRow, Feature, Ticket, TicketMsg, TicketStatus, AiData, Crash, Backup, Audience, TimelineEvent, Renewal, Canned, GiftAudience, AdminLogin, SmsCredit, ZernioStatus, ZernioLog } from './types';
import { report as buildReport, totals, type Gran } from './finance';
import { applyRates, planOf, TRIAL_DAYS } from './config';
import { DAY, today, addJMonths, monthStart, toJ, MONTHS, fa } from '../lib/format';

export type { Report, Gran, Totals, Bucket } from './finance';

const ENDPOINT = (import.meta.env.VITE_API as string | undefined) ?? 'api.php';

export async function call<T = any>(r: string, body?: unknown): Promise<T> {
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
  health?: { cron: number | null; backup: number | null }; smsCredit?: SmsCredit | null; security?: { t: string; sub: string }[]; openTickets?: number; newCrashes?: number; sharedDevices?: number; followupsTodo?: number; receiptsOpen?: number; maxDevices?: number;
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

export interface UserFilter { q?: string; status?: UserStatus | 'all'; plan?: PlanId | 'all'; mode?: 'business' | 'personal' | 'all'; sort?: 'new' | 'end' | 'paid' | 'seen'; page?: number; platform?: string; shared?: boolean; tag?: string }
export interface UserRow extends User { status: UserStatus; paid: number }

function paidMap(txs: Tx[]) {
  const m = new Map<string, number>();
  for (const t of txs) if (t.storeId && (t.kind === 'sale' || t.kind === 'renewal')) m.set(t.storeId, (m.get(t.storeId) ?? 0) + t.amount);
  for (const t of txs) if (t.storeId && t.kind === 'refund') m.set(t.storeId, (m.get(t.storeId) ?? 0) - t.amount);
  return m;
}
const userLabel = (u?: User) => (u ? fa(u.phone) : '');
const startOfDayMs = (t: number) => { const x = new Date(t); x.setHours(0, 0, 0, 0); return x.getTime(); };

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
  async twofaDisable(password: string, code: string) { return call('twofaDisable', { password, code }); },

  // ---------- dashboard ----------
  /** Dashboard for [from, to] (default: the last 30 days), compared with the same length just before. */
  async dashboard(range?: { from: number; to: number }) {
    const d = await data();
    const now = Date.now(), t0 = today();
    const from = range ? range.from : t0 - 29 * DAY, to = range ? range.to : t0 + DAY - 1;
    const len = Math.max(1, Math.round((startOfDayMs(to) - from) / DAY) + 1);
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
    const days = Array.from({ length: Math.min(len, 400) }, (_, i) => from + i * DAY);
    const rev = days.map((day) => ({ day, gross: 0, signups: 0 }));
    for (const t of d.txs) if ((t.kind === 'sale' || t.kind === 'renewal') && t.at >= from && t.at <= to) { const i = Math.floor((t.at - from) / DAY); if (rev[i]) rev[i].gross += t.amount; }
    for (const s of d.users) if (s.createdAt >= from && s.createdAt <= to) { const i = Math.floor((s.createdAt - from) / DAY); if (rev[i]) rev[i].signups++; }
    const m30 = totals(d.txs, from, startOfDayMs(to));
    const p30 = totals(d.txs, from - len * DAY, from - DAY);
    const signupsIn = d.users.filter((u) => u.createdAt >= from && u.createdAt <= to).length;
    const signupsPrev = d.users.filter((u) => u.createdAt >= from - len * DAY && u.createdAt < from).length;
    const active24 = d.users.filter((u) => (u.lastSeen ?? 0) > now - DAY).length;
    const personal = d.users.filter((u) => u.mode === 'personal').length;
    const signupsToday = d.users.filter((u) => u.createdAt >= t0).length;
    return {
      money: d.money, mrr, arr: mrr * 12, active: paidActive.length, trial: count('trial'), expiring: count('expiring'), expired: count('expired'), suspended: count('suspended'),
      total: d.users.length, conv, churn, rev, m30, p30, active24, personal, signupsToday, signupsIn, signupsPrev, len, smsCredit: d.smsCredit ?? null, security: d.security ?? [],
      funnel: { signups: ended.length, paid: ended.filter((s) => paidIds.has(s.id)).length },
      smsLog: d.smsLog ?? false, settings: d.settings, health: d.health, openTickets: d.openTickets ?? 0, newCrashes: d.newCrashes ?? 0, sharedDevices: d.sharedDevices ?? 0, followupsTodo: d.followupsTodo ?? 0, receiptsOpen: d.receiptsOpen ?? 0,
      platforms: d.users.reduce((a, u) => { if (u.platform) a[u.platform] = (a[u.platform] ?? 0) + 1; return a; }, {} as Record<string, number>),
      channels: d.users.reduce((a, u) => { for (const c of u.usage?.channels ?? []) a[c] = (a[c] ?? 0) + 1; return a; }, {} as Record<string, number>),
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
      rows = rows.filter((r) => r.phone.includes(q) || r.id === q || (r.note ?? '').includes(f.q!.trim()) || (r.tags ?? []).some((t) => t.includes(f.q!.trim())));
    }
    if (f.status && f.status !== 'all') rows = rows.filter((r) => r.status === f.status);
    if (f.plan && f.plan !== 'all') rows = rows.filter((r) => r.plan === f.plan);
    if (f.mode && f.mode !== 'all') rows = rows.filter((r) => r.mode === f.mode);
    if (f.platform && f.platform !== 'all') rows = rows.filter((r) => (r.platform ?? 'none') === f.platform);
    if (f.shared) rows = rows.filter((r) => r.sharedDevice > 0);
    if (f.tag) rows = rows.filter((r) => (r.tags ?? []).includes(f.tag!));
    counts.shared = d.users.filter((u) => u.sharedDevice > 0).length;
    const tags: Record<string, number> = {};
    for (const u of d.users) for (const t of u.tags ?? []) tags[t] = (tags[t] ?? 0) + 1;
    const sort = f.sort ?? 'new';
    rows.sort((a, b) => sort === 'new' ? b.createdAt - a.createdAt : sort === 'end' ? a.subEnd - b.subEnd : sort === 'seen' ? (b.lastSeen ?? 0) - (a.lastSeen ?? 0) : b.paid - a.paid);
    const page = f.page ?? 0, size = 40;
    return { rows: rows.slice(page * size, page * size + size), all: rows, total: rows.length, counts, tags, pages: Math.ceil(rows.length / size), money: d.money };
  },
  async user(id: string) {
    const d = await data();
    const s = d.users.find((x) => x.id === id);
    if (!s) throw new Error('پیدا نشد');
    let log: AuditEntry[] = [];
    try { if (d.admins) log = (await call<{ list: AuditEntry[] }>('audit')).list.filter((a) => a.userId === id); } catch { /* not owner */ }
    return { user: { ...s, status: statusOf(s), paid: paidMap(d.txs).get(id) ?? 0 } as UserRow, txs: d.txs.filter((t) => t.storeId === id), log, money: d.money, maxDevicesDefault: d.maxDevices ?? 3 };
  },
  async extend(id: string, plan: PlanId, method: PayMethod, amount: number, ref: string) { return fresh(call('extend', { id, plan, method, amount, ref })); },
  async gift(id: string, days: number, reason: string) { return fresh(call('gift', { id, days, reason })); },
  async aiGift(id: string, n: number) { return fresh(call('aiGift', { id, n })); },
  async setAppsOff(id: string, off: string[]) { return fresh(call('appsOff', { id, off })); },
  async setMaxDevices(id: string, n: number) { return fresh(call('maxDevices', { id, n })); },
  async setAiCap(id: string, cap: number | null) { return fresh(call('aiCap', { id, cap })); },
  async setLegalHold(id: string, on: boolean) { return fresh(call('legalHold', { id, on })); },
  async devices(id: string) { return call<{ list: { id: string; name: string; platform: string; version: string | null; lastSeen: number; since: number }[]; limit: number }>('devices', { id }); },
  async dropDevice(id: string, sid: string) { return fresh(call('dropDevice', { id, sid })); },
  async shopTeam(id: string) { return call<{ list: { id: string; name: string; phone: string | null; role: string; perms: string[]; maxDevices: number; status: string; devices: number; lastSeenMs: number | null }[]; max: number }>('team', { id }); },
  async teamRevoke(id: string, member: string) { return fresh(call('teamRevoke', { id, member })); },
  async suspend(id: string, reason: string) { return fresh(call('suspend', { id, reason })); },
  async unsuspend(id: string) { return fresh(call('unsuspend', { id })); },
  async setNote(id: string, note: string) { return fresh(call('note', { id, note })); },
  async signOutUser(id: string) { return fresh(call('signout', { id })); },

  // ---------- coupons ----------
  async coupons() { return (await data()).coupons ?? []; },
  async addCoupon(c: Coupon) { return fresh(call<{ ok: true; codes?: string[]; batch?: string }>('addCoupon', c)); },
  async editCoupon(c: Coupon) { return fresh(call('editCoupon', c)); },
  async couponUsers(code: string) { return (await call<{ list: { userId: string; phone: string; item: string; amount: number; at: number }[] }>('couponUsers', { code })).list; },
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
  /** Everything loaded, for the Ctrl+K search. */
  async raw() { return data(); },

  // ---------- v0.4 ----------
  async giftBulk(g: { audience: GiftAudience; platform?: string; ids?: string[]; days?: number; reason?: string; msgTitle?: string; msgBody?: string; dry?: boolean }) {
    return g.dry ? call<{ count: number }>('giftBulk', g) : fresh(call<{ ok: true; count: number }>('giftBulk', g));
  },
  async aiGiftBulk(ids: string[], n: number) { return fresh(call('aiGiftBulk', { ids, n })); },
  async setTags(id: string, tags: string[]) { return fresh(call('setTags', { id, tags })); },
  async tagBulk(ids: string[], tag: string, remove = false) { return fresh(call('tagBulk', { ids, tag, remove })); },
  async timeline(id: string) { return (await call<{ list: TimelineEvent[] }>('timeline', { id })).list; },
  async renewals() { return (await call<{ list: Renewal[] }>('renewals')).list; },
  async renewFollowup(id: string, done: boolean, note: string) { return call('renewFollowup', { id, done, note }); },
  async deleteAdmin(id: string) { return fresh(call('deleteAdmin', { id })); },
  async adminLogins(id?: string) { return (await call<{ list: AdminLogin[] }>('adminLogins', { id })).list; },
  async signoutAdmin(id?: string) { return call('signoutAdmin', { id }); },
  async canned() { return (await call<{ list: Canned[] }>('canned')).list; },
  async saveCanned(c: { id?: string; title: string; text: string }) { return call('saveCanned', c); },
  async removeCanned(id: string) { return call('removeCanned', { id }); },
  async smsCredit() { return fresh(call<{ credit: SmsCredit | null }>('smsCredit', {})); },
  // ---------- v0.5: Instagram & WhatsApp (Zernio) ----------
  async zernio() { return call<ZernioStatus>('zernio', {}); },
  async baleWebhook() { return call<{ ok: boolean; error?: string; note?: string }>('baleWebhook', {}); },
  async zernioWebhook() { return call<{ ok: boolean; error?: string; url?: string }>('zernioWebhook', {}); },
  async zernioCap(cap: number) { return call('zernioCap', { cap }); },
  async zernioLog() { return (await call<{ list: ZernioLog[] }>('zernioLog', {})).list; },
  async badges() { const d = await data(); return { support: d.openTickets ?? 0, crashes: d.newCrashes ?? 0, followups: d.followupsTodo ?? 0, receipts: d.receiptsOpen ?? 0 }; },

  // ---------- v0.3 ----------
  async followups() { return (await call<{ list: Followup[] }>('followups')).list; },
  async followup(token: string, done: boolean, note: string) { return call('followup', { token, done, note }); },

  async messages() { return call<{ list: InAppMessage[]; counts: Record<string, number> }>('messages'); },
  async saveMessage(m: { title: string; body: string; link?: string; audience: Audience; phone?: string; userId?: string; ids?: string[]; startsAt?: number; endsAt?: number; image?: string; button?: string; minVersion?: string }) { return call('saveMessage', m); },
  async stories() { return call<{ list: InzoStory[] }>('stories'); },
  async saveStory(s: { media: string; caption?: string; link?: string; button?: string; audience: Audience; minVersion?: string; days: number }) { return call('saveStory', s); },
  async toggleStory(id: string) { return call('toggleStory', { id }); },
  async toggleMessage(id: string) { return call('toggleMessage', { id }); },
  async editMessage(m: { id: string; title: string; body: string; link?: string; button?: string; endsAt?: number | null }) { return call('editMessage', m); },
  async deleteMessage(id: string) { return call('deleteMessage', { id }); },
  async editStory(s: { id: string; media?: string; caption?: string; link?: string; button?: string; endsAt?: number | null }) { return call('editStory', s); },
  async deleteStory(id: string) { return call('deleteStory', { id }); },
  async deleteCoupon(x: { code?: string; batch?: string }) { return call('deleteCoupon', x); },
  async reminders() { return call<{ settings: { sub: boolean; subDays: number; trial: boolean; trialDays: number }; templates: { sub: boolean; trial: boolean }; smsLog: boolean; list: Reminder[] }>('reminders'); },
  async saveReminders(s: { sub: boolean; subDays: number; trial: boolean; trialDays: number }) { return call('saveReminders', s); },

  async partners() { return call<{ list: Partner[]; payouts: Payout[]; money: boolean }>('partners'); },
  async savePartner(p: Partial<Partner>) { return fresh(call('savePartner', p)); },
  async payout(partnerId: string, amount: number, note: string) { return fresh(call('payout', { partnerId, amount, note })); },

  async plans() { return call<{ list: PlanRow[]; packPercent: number; trialDays: number; trialAi: number; personalAi: number; personalReplies: number }>('plans'); },
  async savePersonal(ai: number, replies: number) { return call('savePersonal', { ai, replies }); },
  async savePack(p: { id: string; active: boolean; percent: number }) { return fresh(call('savePlan', p)); },
  async savePlan(p: { id: string; price: number; aiMonth: number; active: boolean; sale: number; saleUntil?: number | null }) { return fresh(call('savePlan', p)); },

  async features() { return (await call<{ list: Feature[] }>('features')).list; },
  async saveFeature(f: { key: string; enabled: boolean; platforms: string[]; minVersion?: string | null }) { return call('saveFeature', f); },

  async backups() { return call<{ list: Backup[]; last: number | null; cron: number | null; report: { configured: boolean; bot: string; on: boolean } }>('backups'); },
  async backupNow() { return call<{ name: string }>('backupNow', {}); },
  backupUrl: (name: string) => `${ENDPOINT}?r=backupFile&name=${encodeURIComponent(name)}`,
  async reportTest() { return call('reportTest', {}); },
  async reportFlag(on: boolean) { return call('reportFlag', { on }); },

  async tickets() { return call<{ list: Ticket[]; team: string[] }>('tickets'); },
  async ticket(id: string) { return call<{ msgs: TicketMsg[]; rating: number | null }>('ticket', { id }); },
  async reply(id: string, text: string, close: boolean) { return fresh(call('reply', { id, text, close })); },
  async assign(id: string, who: string) { return call('assign', { id, who }); },
  async ticketStatus(id: string, status: TicketStatus, priority?: 'normal' | 'high') { return fresh(call('ticketStatus', { id, status, priority })); },

  async ai() { return call<AiData>('ai'); },
  async tools() { return call<{ tools: any[]; base: string }>('tools'); },
  speakUrl(text: string, lang: string, model = '', voice = '') { return `${ENDPOINT}?r=toolSpeak&lang=${lang}&model=${encodeURIComponent(model)}&voice=${encodeURIComponent(voice)}&text=${encodeURIComponent(text)}&t=${Date.now()}`; },
  async voiceSave(model: string, voice: string) { return call('voiceSave', { model, voice }); },
  async toolToggle(tool: string) { return fresh(call('toolToggle', { tool })); },
  async toolTest(a: { tool: string; data: string; mime: string; text: string; to: string; scale: string; language: string }) { return call<{ ok: boolean; result: string; ms: number; code: string; raw?: string; preview?: string | null }>('toolTest', a); },
  async saveProvider(p: { id: string; key: string; note: string }) { return call('saveProvider', p); },
  async toggleProvider(id: string) { return call('toggleProvider', { id }); },
  async removeProvider(id: string) { return call('removeProvider', { id }); },
  async saveModel(m: { id: string; provider: string; label: string; inPrice: number; outPrice: number }) { return call('saveModel', m); },
  async removeModel(id: string) { return call('removeModel', { id }); },
  async setRoute(feature: string, field: 'main' | 'backup', model: string) { return call('setRoute', { feature, field, model }); },
  async saveAiSettings(s: { monthlyCap: number; alertAt: number; planCaps?: Record<string, number> }) { return call('saveAiSettings', s); },
  async testModel(model: string, prompt: string) { return call<{ text: string; in: number; out: number; ms: number; cost: number }>('testModel', { model, prompt }); },

  async crashes() { return call<{ list: Crash[]; minVersion: string }>('crashes'); },
  async resolveCrashes(ids: string[]) { return call('resolveCrashes', { ids }); },
  async resolveCrash(id: string, resolved: boolean) { return call('resolveCrash', { id, resolved }); },
};
export type Api = typeof api;
