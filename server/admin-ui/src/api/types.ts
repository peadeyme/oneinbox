// Shapes returned by the server (server/inzo/admin/api.php).

export type PlanId = 'trial' | 'm3' | 'm6' | 'm12' | 'ai500' | 'ai1500' | 'ai5000';
export type PayMethod = 'gateway' | 'bale' | 'card';
export type UserStatus = 'trial' | 'active' | 'expiring' | 'expired' | 'suspended';

export interface Plan { id: PlanId | string; name: string; months: number; price: number; aiQuota: number }

export interface User {
  id: string;
  phone: string;
  plan: PlanId;
  mode: 'business' | 'personal';
  createdAt: number;
  subStart: number;
  subEnd: number;
  suspended: boolean;
  suspendReason?: string | null;
  note?: string | null;
  aiUsed: number;
  aiExtra: number;
  aiQuota: number;
  lastSeen?: number | null;
  devices: number;
  platform?: string | null;
  appVersion?: string | null;
  model?: string | null;
  sharedDevice: number;
  usage?: { day: string; channels: string[]; msgs_in: number; msgs_out: number; auto_replies: number; ai_replies: number; chats: number; orders: number; products: number } | null;
  partner?: string | null;
}

export type TxKind = 'sale' | 'renewal' | 'refund' | 'expense';
export interface Tx {
  id: string;
  at: number;
  kind: TxKind;
  amount: number;
  method?: PayMethod;
  storeId?: string;
  plan?: PlanId;
  fee: number;
  vat: number;
  category?: string;
  note?: string | null;
  by?: string | null;
  ref?: string | null;
  coupon?: string | null;
  listPrice?: number | null;
  refunded?: boolean;
  of?: string;
}

export type Role = 'owner' | 'finance' | 'support' | 'marketing';
export interface Admin { id: string; name: string; username: string; role: Role; active: boolean; lastSeen: number; twofa: boolean; mustChange: boolean; pages: string[] }

export interface AuditEntry { id: string; at: number; by: string; action: string; target: string; detail?: string; userId?: string | null }

export interface Coupon { code: string; percent: number; uses: number; maxUses: number; until: number; active: boolean }

export interface Settings {
  review_demo: boolean; signups_open: boolean; web_sales: boolean; min_version: string; notice: string;
  vat_rate: number; fee_gateway: number; fee_bale: number; fee_card: number;
  sms: string; zarinpal: 'sandbox' | 'live' | 'missing'; review_phone: string; php: string;
}
export interface LoginCode { phone: string; code: string | null; at: number; used: boolean; expired: boolean }

export interface Followup { token: string; userId: string; phone: string; item: string; amount: number; status: string; coupon?: string | null; at: number; tries: number; contactedAt?: number | null; note?: string | null; by?: string | null; plan: string; subEnd: number }
export type Audience = 'all' | 'trial' | 'trial_ending' | 'paid' | 'expiring' | 'expired' | 'business' | 'personal' | 'user';
export interface InAppMessage { id: string; title: string; body: string; link?: string | null; audience: Audience; userId?: string | null; startsAt: number; endsAt?: number | null; active: boolean; by?: string | null; seen: number; reach: number }
export interface Reminder { phone: string; kind: 'sub' | 'trial'; at: number; status: 'sent' | 'logged' | 'failed'; userId: string }
export interface Partner { id: string; name: string; handle?: string | null; code: string; discount: number; commission: number; active: boolean; note?: string | null; createdAt: number; signups: number; buyers: number; orders: number; sales: number; earned: number; paidOut: number; balance: number }
export interface Payout { id: string; partnerId: string; amount: number; at: number; note?: string | null; by?: string | null }
export interface PlanRow { id: string; title: string; months: number; ai: number; basePrice: number; baseAi: number; price: number; aiMonth: number; active: boolean; sale: number; saleUntil?: number | null; now: number }
export interface Feature { key: string; name: string; description: string; enabled: boolean; platforms: string[]; minVersion?: string | null; updatedAt?: number | null }
export type TicketStatus = 'open' | 'waiting' | 'closed';
export interface Ticket { id: string; userId: string; phone: string; subject: string; status: TicketStatus; priority: 'normal' | 'high'; assignee?: string | null; createdAt: number; updatedAt: number; count: number }
export interface TicketMsg { from: 'user' | 'admin'; by?: string | null; text: string; at: number }
export interface AiData {
  providers: { id: string; name: string; keyMasked: string; enabled: boolean; note?: string | null; addedAt: number }[];
  known: Record<string, string>;
  models: { id: string; provider: string; label: string; inPrice: number; outPrice: number }[];
  routes: { id: string; main: string; backup: string }[];
  settings: { monthlyCap: number; alertAt: number };
  byFeature: Record<string, { messages: number; cost: number }>;
  days: Record<string, number>; spent: number; msgs: number; forecast: number;
  top: { userId: string; phone: string; n: number }[];
}
export interface Crash { id: string; message: string; stack?: string | null; platform?: string | null; versions: string[]; devices: string[]; count: number; firstAt: number; lastAt: number; resolved: boolean }
export interface Backup { name: string; size: number; at: number }
