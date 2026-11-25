import { useEffect, useState, useCallback } from 'react';

// Any mutation calls bump(); every useQuery refetches.
let version = 0;
const subs = new Set<() => void>();
export const bump = () => { version++; subs.forEach((f) => f()); };

export function useQuery<T>(fn: () => Promise<T>, deps: unknown[]) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [v, setV] = useState(version);
  useEffect(() => { const f = () => setV(version); subs.add(f); return () => { subs.delete(f); }; }, []);
  useEffect(() => {
    let alive = true;
    setLoading(true);
    fn().then((d) => { if (alive) { setData(d); setError(null); } }).catch((e) => alive && setError(String(e.message ?? e))).finally(() => alive && setLoading(false));
    return () => { alive = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [...deps, v]);
  return { data, error, loading };
}

/**
 * Wrap a mutation: runs it, refreshes data, shows a toast.
 * With `undo`, the toast offers «برگردون» for a few seconds and runs it when tapped.
 */
export function useAction() {
  return useCallback(async (fn: () => Promise<unknown>, ok?: string, undo?: () => Promise<unknown>) => {
    try {
      await fn(); bump();
      if (ok) toast(ok, false, undo ? async () => { try { await undo(); bump(); toast('برگشت داده شد'); } catch (e: any) { toast(e?.message ?? 'خطا', true); } } : undefined);
      return true;
    }
    catch (e: any) { toast(e?.message ?? 'خطا', true); return false; }
  }, []);
}

export type Toast = { id: number; text: string; bad: boolean; undo?: () => void };
let toasts: Toast[] = [];
const tsubs = new Set<(t: Toast[]) => void>();
export function dropToast(id: number) { toasts = toasts.filter((x) => x.id !== id); tsubs.forEach((f) => f(toasts)); }
export function toast(text: string, bad = false, undo?: () => void) {
  const t = { id: Date.now() + Math.random(), text, bad, undo };
  toasts = [...toasts, t]; tsubs.forEach((f) => f(toasts));
  setTimeout(() => dropToast(t.id), undo ? 7000 : 3200);
}
export function useToasts() {
  const [t, setT] = useState(toasts);
  useEffect(() => { tsubs.add(setT); return () => { tsubs.delete(setT); }; }, []);
  return t;
}
