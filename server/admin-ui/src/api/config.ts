import type { Plan, PayMethod, Role, TxKind } from './types';

// Same ids and prices as the app and the server (server/inzo/lib/plans.php).
export const PLANS: Plan[] = [
  { id: 'trial', name: 'آزمایشی ۱۵ روزه', months: 0, price: 0, aiQuota: 50 },
  { id: 'm3', name: '۳ ماهه', months: 3, price: 2_900_000, aiQuota: 800 },
  { id: 'm6', name: '۶ ماهه', months: 6, price: 5_200_000, aiQuota: 1000 },
  { id: 'm12', name: '۱۲ ماهه', months: 12, price: 9_500_000, aiQuota: 1500 },
];
/** Extra AI message packs (no months — revenue counts when sold). */
export const PACKS: Plan[] = [
  { id: 'ai500', name: '۱٫۲۵ میلیون توکن (حدود ۵۰۰ پیام)', months: 0, price: 450_000, aiQuota: 0 },
  { id: 'ai1500', name: '۳٫۷۵ میلیون توکن (حدود ۱٬۵۰۰ پیام)', months: 0, price: 1_200_000, aiQuota: 0 },
  { id: 'ai5000', name: '۱۲٫۵ میلیون توکن (حدود ۵٬۰۰۰ پیام)', months: 0, price: 3_500_000, aiQuota: 0 },
];
/** The shop website, alone and together with the subscription. */
export const SITE_PLANS: Plan[] = [
  { id: 'site3', name: 'سایت ۳ ماهه', months: 0, price: 2_100_000, aiQuota: 0 },
  { id: 'site6', name: 'سایت ۶ ماهه', months: 0, price: 3_600_000, aiQuota: 0 },
  { id: 'site12', name: 'سایت ۱۲ ماهه', months: 0, price: 6_000_000, aiQuota: 0 },
  { id: 'pack3', name: 'اشتراک + سایت ۳ ماهه', months: 3, price: 4_500_000, aiQuota: 800 },
  { id: 'pack6', name: 'اشتراک + سایت ۶ ماهه', months: 6, price: 7_920_000, aiQuota: 1000 },
  { id: 'pack12', name: 'اشتراک + سایت ۱۲ ماهه', months: 12, price: 13_950_000, aiQuota: 1500 },
];
const ALL = [...PLANS, ...PACKS, ...SITE_PLANS];
export const planOf = (id: string): Plan => ALL.find((p) => p.id === id) ?? { id, name: id, months: 0, price: 0, aiQuota: 0 };
export const TRIAL_DAYS = 15;

/** AI is counted in «message» units of 2,500 tokens and shown as tokens: 800 → «۲ میلیون توکن». */
export const AI_TOKENS_PER_UNIT = 2500;
export function aiTokens(units: number): string {
  const t = units * AI_TOKENS_PER_UNIT;
  const f = (v: number) => (+v.toFixed(2)).toLocaleString('fa-IR');
  return t >= 1_000_000 ? `${f(t / 1_000_000)} میلیون توکن` : t >= 1000 ? `${f(t / 1000)} هزار توکن` : `${t.toLocaleString('fa-IR')} توکن`;
}

/** Rates come from the server (Settings page); these are only the starting values. */
export const RATES = { vat: 0.1 };
export const METHODS: Record<PayMethod, { name: string; fee: number; color: string }> = {
  gateway: { name: 'زرین‌پال', fee: 0.01, color: '#4F3BD8' },
  bale: { name: 'بله‌پی', fee: 0.01, color: '#2E9E6A' },
  card: { name: 'کارت‌به‌کارت / دستی', fee: 0, color: '#E8A23C' },
};
export function applyRates(r: { vat: number; fees: Partial<Record<PayMethod, number>> }) {
  RATES.vat = r.vat;
  for (const k of Object.keys(METHODS) as PayMethod[]) if (r.fees[k] != null) METHODS[k].fee = r.fees[k]!;
}

export const TX_KINDS: Record<TxKind, string> = { sale: 'خرید', renewal: 'تمدید', refund: 'بازپرداخت', expense: 'هزینه' };

export const EXPENSE_CATS = ['سرور و زیرساخت', 'هوش مصنوعی', 'پیامک', 'حقوق و دستمزد', 'تبلیغات', 'اجاره‌ی دفتر', 'ابزار و نرم‌افزار', 'اکانت اپ‌استور و گوگل‌پلی', 'مالیات و عوارض', 'حقوقی و ثبت', 'متفرقه'];

export const ROLES: Record<Role, { name: string; desc: string; pages: string[] }> = {
  owner: { name: 'مدیر کل', desc: 'دسترسی کامل', pages: ['dashboard', 'finance', 'money2', 'followups', 'coupons', 'partners', 'plans', 'users', 'growth', 'messages', 'support', 'net', 'connections', 'features', 'release', 'voiceai', 'ai', 'crashes', 'stability', 'team', 'audit', 'settings'] },
  finance: { name: 'مالی', desc: 'حسابداری، فروش و کاربران', pages: ['dashboard', 'finance', 'money2', 'followups', 'coupons', 'partners', 'plans', 'users', 'growth'] },
  support: { name: 'پشتیبانی', desc: 'کاربران، پیام‌ها، تیکت‌ها و خطاها', pages: ['dashboard', 'followups', 'users', 'growth', 'messages', 'support', 'net', 'connections', 'crashes'] },
  marketing: { name: 'بازاریابی', desc: 'کد تخفیف، همکاران و پیام‌ها', pages: ['dashboard', 'coupons', 'partners', 'growth', 'messages'] },
};

export const AUDIENCES: Record<string, string> = {
  all: 'همه‌ی کاربرها', trial: 'در دوره‌ی رایگان', trial_ending: 'دوره‌ی رایگانشون رو به اتمامه (۳ روز)', paid: 'اشتراک پولی فعال',
  expiring: 'اشتراکشون ۷ روز دیگه تموم می‌شه', expired: 'اشتراک تمام‌شده', business: 'حالت کسب‌وکار', personal: 'حالت شخصی', user: 'یک کاربر خاص',
};
export const PLATFORMS: Record<string, string> = { ios: 'آیفون', android: 'اندروید', windows: 'ویندوز', web: 'وب' };
export const CHANNEL_NAMES: Record<string, string> = { telegram: 'تلگرام', bale: 'بله', rubika: 'روبیکا', instagram: 'اینستاگرام', whatsapp: 'واتس‌اپ', site: 'سایت', eitaa: 'ایتا', gmail: 'جیمیل' };
export const AI_FEATURES: Record<string, string> = { autoreply: 'پاسخ خودکار', seller: 'فروشنده‌ی هوشمند', assistant: 'دستیار', analytics: 'تحلیل پیج', postToProduct: 'پست به محصول', voice: 'ویس به متن (دستیار)', speak: 'صدای دستیار' };
