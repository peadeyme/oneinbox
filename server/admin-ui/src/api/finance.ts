// Accounting math. On the real server this runs in SQL; the shapes stay the same.
import type { Tx, PayMethod } from './types';
import { planOf, METHODS, PLANS, PACKS, SITE_PLANS } from './config';
import { DAY, weekStart, monthStart, addJMonths, toJ, MONTHS, fa, jdate } from '../lib/format';

export type Gran = 'day' | 'week' | 'month';

export interface Totals {
  gross: number; refunds: number; fees: number; vat: number; net: number;
  expenses: number; profit: number; sales: number; newSales: number; renewals: number; refundCount: number;
  recognized: number; deferred: number; margin: number;
}
export interface Bucket { key: number; label: string; gross: number; net: number; expenses: number; profit: number; refunds: number; sales: number }
export interface Report {
  from: number; to: number; gran: Gran;
  totals: Totals; prev: Totals;
  buckets: Bucket[];
  byMethod: { id: PayMethod; name: string; color: string; gross: number; fees: number; count: number }[];
  byPlan: { id: string; name: string; gross: number; count: number }[];
  byKind: { newGross: number; renewGross: number };
  expensesByCat: { cat: string; amount: number }[];
}

const isIncome = (t: Tx) => t.kind === 'sale' || t.kind === 'renewal';

/** Portion of a subscription's net (ex-VAT) value that falls inside [a,b). */
function recognizedIn(t: Tx, a: number, b: number) {
  const months = planOf(t.plan!).months;
  // AI packs (no period): fully earned on the day they're sold
  if (!months) return t.at >= a && t.at < b ? t.amount - t.vat : 0;
  const start = t.at, end = addJMonths(t.at, months);
  const ov = Math.max(0, Math.min(b, end) - Math.max(a, start));
  return ((t.amount - t.vat) * ov) / (end - start);
}

export function totals(txs: Tx[], from: number, to: number): Totals {
  const b = to + DAY; // inclusive end day
  let gross = 0, refunds = 0, fees = 0, vat = 0, expenses = 0, sales = 0, newSales = 0, renewals = 0, refundCount = 0, recognized = 0, deferred = 0;
  const refunded = new Set(txs.filter((t) => t.kind === 'refund').map((t) => t.of));
  for (const t of txs) {
    if (isIncome(t)) {
      if (t.at < b && !refunded.has(t.id)) {
        recognized += recognizedIn(t, from, b);
        const months = planOf(t.plan!).months;
        const end = addJMonths(t.at, months);
        if (months && end > b) deferred += ((t.amount - t.vat) * (end - Math.max(b, t.at))) / (end - t.at);
      }
    }
    if (t.at < from || t.at >= b) continue;
    if (isIncome(t)) { gross += t.amount; fees += t.fee; vat += t.vat; sales++; t.kind === 'sale' ? newSales++ : renewals++; }
    else if (t.kind === 'refund') { refunds += t.amount; fees += t.fee; vat -= t.vat; refundCount++; }
    else if (t.kind === 'expense') expenses += t.amount;
  }
  const net = gross - refunds - fees - vat;
  return { gross, refunds, fees, vat, net, expenses, profit: net - expenses, sales, newSales, renewals, refundCount, recognized, deferred, margin: net ? (net - expenses) / net : 0 };
}

function bucketStart(t: number, g: Gran) { return g === 'day' ? new Date(t).setHours(0, 0, 0, 0) : g === 'week' ? weekStart(t) : monthStart(t); }
function nextBucket(t: number, g: Gran) { return g === 'day' ? t + DAY : g === 'week' ? t + 7 * DAY : addJMonths(t, 1); }
function label(t: number, g: Gran) {
  const j = toJ(t);
  if (g === 'month') return `${MONTHS[j.jm - 1]} ${fa(String(j.jy).slice(2))}`;
  if (g === 'week') return `${fa(j.jd)} ${MONTHS[j.jm - 1].slice(0, 3)}`;
  return `${fa(j.jd)}/${fa(j.jm)}`;
}

export function report(txs: Tx[], from: number, to: number, gran: Gran): Report {
  const len = to - from + DAY;
  const t = totals(txs, from, to);
  const prev = totals(txs, from - len, from - DAY);
  const map = new Map<number, Bucket>();
  for (let k = bucketStart(from, gran); k <= to; k = nextBucket(k, gran))
    map.set(k, { key: k, label: label(k, gran), gross: 0, net: 0, expenses: 0, profit: 0, refunds: 0, sales: 0 });
  const byMethod = new Map<PayMethod, { gross: number; fees: number; count: number }>();
  const byPlan = new Map<string, { gross: number; count: number }>();
  const cats = new Map<string, number>();
  let newGross = 0, renewGross = 0;
  const b = to + DAY;
  for (const x of txs) {
    if (x.at < from || x.at >= b) continue;
    const bk = map.get(bucketStart(x.at, gran));
    if (isIncome(x)) {
      const n = x.amount - x.fee - x.vat;
      if (bk) { bk.gross += x.amount; bk.net += n; bk.sales++; }
      const mk = (x.method ?? 'gateway') as PayMethod;
      const m = byMethod.get(mk) ?? { gross: 0, fees: 0, count: 0 };
      m.gross += x.amount; m.fees += x.fee; m.count++; byMethod.set(mk, m);
      const p = byPlan.get(x.plan!) ?? { gross: 0, count: 0 };
      p.gross += x.amount; p.count++; byPlan.set(x.plan!, p);
      x.kind === 'sale' ? (newGross += x.amount) : (renewGross += x.amount);
    } else if (x.kind === 'refund') {
      if (bk) { bk.refunds += x.amount; bk.net -= x.amount - x.vat + x.fee; }
    } else if (x.kind === 'expense') {
      if (bk) bk.expenses += x.amount;
      cats.set(x.category ?? 'متفرقه', (cats.get(x.category ?? 'متفرقه') ?? 0) + x.amount);
    }
  }
  const buckets = [...map.values()].map((k) => ({ ...k, profit: k.net - k.expenses }));
  return {
    from, to, gran, totals: t, prev, buckets,
    byMethod: (Object.keys(METHODS) as PayMethod[]).map((id) => ({ id, name: METHODS[id].name, color: METHODS[id].color, ...(byMethod.get(id) ?? { gross: 0, fees: 0, count: 0 }) })),
    byPlan: [...PLANS.filter((p) => p.months), ...SITE_PLANS, ...PACKS].map((p) => ({ id: p.id, name: p.name, ...(byPlan.get(p.id) ?? { gross: 0, count: 0 }) })),
    byKind: { newGross, renewGross },
    expensesByCat: [...cats.entries()].map(([cat, amount]) => ({ cat, amount })).sort((a, b) => b.amount - a.amount),
  };
}

export const rangeLabel = (from: number, to: number) => `${jdate(from)} تا ${jdate(to)}`;
