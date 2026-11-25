// Opening a user's file from anywhere (search, context menus, other pages).
type F = (id: string) => void;
const subs = new Set<F>();
export const openUser = (id: string) => subs.forEach((f) => f(id));
export const onOpenUser = (f: F) => { subs.add(f); return () => { subs.delete(f); }; };

export const copy = async (text: string) => {
  try { await navigator.clipboard.writeText(text); return true; } catch { return false; }
};
