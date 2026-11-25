import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react';

/*
 * Right-click (or long-press on touch) menus.
 *   <tr {...ctx(() => [{ label: 'کپی شماره', onClick: ... }, '-', ...])}>
 */

export type MenuItem = { label: string; icon?: ReactNode; onClick: () => void; danger?: boolean; disabled?: boolean; hint?: string } | '-' | { header: string };

type Open = { x: number; y: number; items: MenuItem[]; touch?: boolean } | null;
let set: ((o: Open) => void) | null = null;

export function openMenu(x: number, y: number, items: MenuItem[], touch = false) {
  const clean = items.filter((it, i, a) => !(it === '-' && (i === 0 || a[i - 1] === '-' || i === a.length - 1)));
  set?.({ x, y, items: clean, touch });
}

/** Props that open a menu on right-click, or on a long press (≈0.45 s) on phones/tablets. */
export function ctx(items: () => MenuItem[]) {
  let timer: number | undefined;
  let start: { x: number; y: number } | null = null;
  let fired = 0;
  const cancel = () => { clearTimeout(timer); start = null; };
  return {
    'data-ctx': '',
    onContextMenu: (e: React.MouseEvent) => {
      e.preventDefault(); e.stopPropagation();
      if (Date.now() - fired < 800) return; // long-press already opened it
      openMenu(e.clientX, e.clientY, items());
    },
    onPointerDown: (e: React.PointerEvent) => {
      if (e.pointerType === 'mouse') return;
      start = { x: e.clientX, y: e.clientY };
      clearTimeout(timer);
      timer = window.setTimeout(() => {
        if (!start) return;
        fired = Date.now();
        navigator.vibrate?.(8);
        window.getSelection()?.removeAllRanges();
        openMenu(start.x, start.y, items(), true);
        start = null;
      }, 450);
    },
    onPointerMove: (e: React.PointerEvent) => {
      if (start && Math.hypot(e.clientX - start.x, e.clientY - start.y) > 10) cancel();
    },
    onPointerUp: cancel,
    onPointerCancel: cancel,
    onPointerLeave: cancel,
    // a long press must not also count as a tap
    onClickCapture: (e: React.MouseEvent) => { if (Date.now() - fired < 800) { e.stopPropagation(); e.preventDefault(); } },
  };
}

/** A "⋯" button that opens the same menu (for people who don't right-click). */
export function MoreButton({ items, label = 'گزینه‌ها' }: { items: () => MenuItem[]; label?: string }) {
  return (
    <button className="btn ghost sm more" aria-label={label} title={label}
      onClick={(e) => { e.stopPropagation(); const r = (e.currentTarget as HTMLElement).getBoundingClientRect(); openMenu(r.left, r.bottom + 4, items()); }}>
      <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><circle cx="5" cy="12" r="1.8" /><circle cx="12" cy="12" r="1.8" /><circle cx="19" cy="12" r="1.8" /></svg>
    </button>
  );
}

export function MenuHost() {
  const [o, setO] = useState<Open>(null);
  const [pos, setPos] = useState<{ left: number; top: number } | null>(null);
  const [hi, setHi] = useState(-1);
  const box = useRef<HTMLDivElement>(null);
  // after a long press the finger is still down; lifting it must not close the menu or press an item
  const armed = useRef(true);
  useEffect(() => {
    set = (v) => {
      armed.current = !v?.touch;
      if (v?.touch) {
        const arm = () => { window.setTimeout(() => { armed.current = true; }, 350); window.removeEventListener('pointerup', arm, true); window.removeEventListener('touchend', arm, true); };
        window.addEventListener('pointerup', arm, true); window.addEventListener('touchend', arm, true);
      }
      setO(v); setPos(null); setHi(-1);
    };
    return () => { set = null; };
  }, []);
  // keep it on screen
  useLayoutEffect(() => {
    if (!o || !box.current) return;
    const r = box.current.getBoundingClientRect();
    const left = Math.max(8, Math.min(o.x - r.width, window.innerWidth - r.width - 8));
    const top = Math.max(8, Math.min(o.y, window.innerHeight - r.height - 8));
    setPos({ left: o.x - r.width < 8 ? Math.min(o.x, window.innerWidth - r.width - 8) : left, top });
  }, [o]);
  useEffect(() => {
    if (!o) return;
    const opened = Date.now();
    const close = () => setO(null);
    // opening a menu can scroll its row into view; don't treat that as "scrolled away"
    const onScroll = () => { if (Date.now() - opened > 350) close(); };
    const items = o.items.map((it, i) => ({ it, i })).filter(({ it }) => typeof it === 'object' && 'onClick' in it && !it.disabled).map(({ i }) => i);
    const key = (e: KeyboardEvent) => {
      if (e.key === 'Escape') close();
      else if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        e.preventDefault();
        setHi((h) => { const k = items.indexOf(h); return items[(k + (e.key === 'ArrowDown' ? 1 : items.length - 1)) % items.length] ?? -1; });
      } else if (e.key === 'Enter') {
        setHi((h) => { const it = o.items[h]; if (it && typeof it === 'object' && 'onClick' in it) { close(); it.onClick(); } return h; });
      }
    };
    window.addEventListener('keydown', key);
    window.addEventListener('resize', close);
    window.addEventListener('scroll', onScroll, true);
    return () => { window.removeEventListener('keydown', key); window.removeEventListener('resize', close); window.removeEventListener('scroll', onScroll, true); };
  }, [o]);
  if (!o) return null;
  return (
    <div className="menuscrim" onMouseDown={() => { if (armed.current) setO(null); }} onClick={() => { if (armed.current) setO(null); }} onContextMenu={(e) => { e.preventDefault(); if (armed.current) setO(null); }}>
      <div ref={box} className="ctxmenu" role="menu" style={pos ? { left: pos.left, top: pos.top } : { left: -9999, top: -9999 }} onMouseDown={(e) => e.stopPropagation()}>
        {o.items.map((it, i) => {
          if (it === '-') return <div key={i} className="sep" role="separator" />;
          if ('header' in it) return <div key={i} className="mh">{it.header}</div>;
          return (
            <button key={i} role="menuitem" className={'mi' + (it.danger ? ' danger' : '') + (hi === i ? ' hi' : '')} disabled={it.disabled}
              onMouseEnter={() => setHi(i)} onClick={(e) => { e.stopPropagation(); if (!armed.current) return; setO(null); it.onClick(); }}>
              <span className="ic">{it.icon}</span><span className="sp">{it.label}</span>{it.hint && <span className="hint">{it.hint}</span>}
            </button>
          );
        })}
      </div>
    </div>
  );
}
