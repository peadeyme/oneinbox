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

/** Wrap a mutation: runs it, refreshes data, shows a toast. */
export function useAction() {
  return useCallback(async (fn: () => Promise<unknown>, ok?: string) => {
    try { await fn(); bump(); if (ok) toast(ok); return true; }
    catch (e: any) { toast(e?.message ?? 'خطا', true); return false; }
  }, []);
}

type Toast = { id: number; text: string; bad: boolean };
let toasts: Toast[] = [];
const tsubs = new Set<(t: Toast[]) => void>();
export function toast(text: string, bad = false) {
  const t = { id: Date.now() + Math.random(), text, bad };
  toasts = [...toasts, t]; tsubs.forEach((f) => f(toasts));
  setTimeout(() => { toasts = toasts.filter((x) => x.id !== t.id); tsubs.forEach((f) => f(toasts)); }, 3200);
}
export function useToasts() {
  const [t, setT] = useState(toasts);
  useEffect(() => { tsubs.add(setT); return () => { tsubs.delete(setT); }; }, []);
  return t;
}
