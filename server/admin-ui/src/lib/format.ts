import { toJalaali, toGregorian, jalaaliMonthLength } from 'jalaali-js';

const FA = '۰۱۲۳۴۵۶۷۸۹';
export const fa = (v: string | number) => String(v).replace(/\d/g, (d) => FA[+d]);
export const en = (s: string) =>
  s.replace(/[۰-۹]/g, (d) => String(FA.indexOf(d))).replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)));

/** 12500000 -> "۱۲٬۵۰۰٬۰۰۰" */
export const num = (n: number) => fa(Math.round(n).toLocaleString('en-US').replace(/,/g, '٬'));
export const toman = (n: number) => `${n < 0 ? '−' : ''}${num(Math.abs(n))}`;
/** Short form for charts: ۱۲٫۵م (million) / ۱٫۲ میلیارد */
export const short = (n: number) => {
  const a = Math.abs(n);
  if (a >= 1e9) return fa((n / 1e9).toFixed(1).replace('.0', '')).replace('.', '٫') + ' میلیارد';
  if (a >= 1e6) return fa((n / 1e6).toFixed(1).replace('.0', '')).replace('.', '٫') + ' م';
  if (a >= 1e3) return fa(Math.round(n / 1e3)) + ' هزار';
  return fa(Math.round(n));
};
export const pct = (n: number, digits = 1) => '٪' + fa(n.toFixed(digits).replace(/\.0$/, '')).replace('.', '٫');
export const parseMoney = (s: string) => Number(en(s).replace(/[^\d]/g, '')) || 0;

export const MONTHS = ['فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', 'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'];
export const WEEKDAYS = ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج'];

/** All dates in the app are "day keys": local midnight epoch ms. */
export const DAY = 86400000;
export const startOfDay = (t: number) => { const d = new Date(t); d.setHours(0, 0, 0, 0); return d.getTime(); };
export const today = () => startOfDay(Date.now());

export type J = { jy: number; jm: number; jd: number };
export const toJ = (t: number): J => { const d = new Date(t); return toJalaali(d.getFullYear(), d.getMonth() + 1, d.getDate()); };
export const fromJ = (jy: number, jm: number, jd: number) => {
  const g = toGregorian(jy, jm, jd);
  return new Date(g.gy, g.gm - 1, g.gd).getTime();
};
export const monthLen = jaalaliLen;
function jaalaliLen(jy: number, jm: number) { return jalaaliMonthLength(jy, jm); }

export const jdate = (t: number) => { const j = toJ(t); return fa(`${j.jy}/${String(j.jm).padStart(2, '0')}/${String(j.jd).padStart(2, '0')}`); };
export const jdateLong = (t: number) => { const j = toJ(t); return `${fa(j.jd)} ${MONTHS[j.jm - 1]} ${fa(j.jy)}`; };
export const jmonth = (t: number) => { const j = toJ(t); return `${MONTHS[j.jm - 1]} ${fa(j.jy)}`; };
export const jtime = (t: number) => { const d = new Date(t); return fa(`${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`); };

/** Parse "1405/08/24" (fa or en digits) -> day key or null */
export const parseJ = (s: string): number | null => {
  const m = en(s).trim().match(/^(\d{4})[/\-.](\d{1,2})[/\-.](\d{1,2})$/);
  if (!m) return null;
  const jy = +m[1], jm = +m[2], jd = +m[3];
  if (jm < 1 || jm > 12 || jd < 1 || jd > jaalaliLen(jy, jm)) return null;
  return fromJ(jy, jm, jd);
};

/** Saturday-based week start (Iranian week) */
export const weekStart = (t: number) => { const d = new Date(startOfDay(t)); const back = (d.getDay() + 1) % 7; return d.getTime() - back * DAY; };
export const monthStart = (t: number) => { const j = toJ(t); return fromJ(j.jy, j.jm, 1); };
export const yearStart = (t: number) => fromJ(toJ(t).jy, 1, 1);
export const addJMonths = (t: number, n: number) => {
  const j = toJ(t); let m = j.jm - 1 + n; const y = j.jy + Math.floor(m / 12); m = ((m % 12) + 12) % 12;
  return fromJ(y, m + 1, Math.min(j.jd, jaalaliLen(y, m + 1)));
};

export const ago = (t: number) => {
  const s = Math.round((Date.now() - t) / 1000);
  if (s < 60) return 'همین الان';
  if (s < 3600) return `${fa(Math.floor(s / 60))} دقیقه پیش`;
  if (s < 86400) return `${fa(Math.floor(s / 3600))} ساعت پیش`;
  if (s < 86400 * 30) return `${fa(Math.floor(s / 86400))} روز پیش`;
  return jdate(t);
};
