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
  review_demo: boolean; signups_open: boolean; min_version: string; notice: string;
  vat_rate: number; fee_gateway: number; fee_bale: number; fee_card: number;
  sms: string; zarinpal: 'sandbox' | 'live' | 'missing'; review_phone: string; php: string;
}
export interface LoginCode { phone: string; code: string | null; at: number; used: boolean; expired: boolean }
