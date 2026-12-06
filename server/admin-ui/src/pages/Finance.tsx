import { useState, useMemo } from 'react';
import { ResponsiveContainer, ComposedChart, Bar, Line, XAxis, YAxis, CartesianGrid, Tooltip } from 'recharts';
import { api, type Report, type Gran } from '../api';
import type { Admin, TxKind, PayMethod } from '../api/types';
import { METHODS, TX_KINDS, EXPENSE_CATS, planOf } from '../api/config';
import { useQuery, useAction, toast } from '../lib/hooks';
import { ctx } from '../components/menu';
import { openUser, copy } from '../lib/bus';
import { exportXlsx } from '../lib/export';
import { Kpi, Delta, Skel, ChartTip, axisTick, shortTick, RangePicker, makeRange, Modal, Icon, type Range } from '../components/ui';
import { toman, pct, num, jdate, jtime, parseJ, parseMoney, today, fa } from '../lib/format';

type Tab = 'report' | 'ledger' | 'expenses';

export default function Finance({ me }: { me: Admin }) {
  const [tab, setTab] = useState<Tab>('report');
  const [range, setRange] = useState<Range>(makeRange('month'));
  const [gran, setGran] = useState<Gran>('day');
  const days = (range.to - range.from) / 86400000 + 1;
  const g: Gran = gran === 'day' && days > 120 ? 'week' : gran;
  const { data: rep } = useQuery(() => api.report(range.from, range.to, g), [range.from, range.to, g]);

  return (
    <>
      <div className="top">
        <div><h1>حسابداری</h1><div className="sub small">همه‌ی مبالغ به تومان · مالیات بر ارزش افزوده و کارمزد درگاه جدا حساب می‌شه · نرخ‌ها در تنظیمات</div></div>
        <div className="row">
          <div className="seg" role="tablist">
            {([['report', 'گزارش مالی'], ['ledger', 'دفتر تراکنش‌ها'], ['expenses', 'هزینه‌ها']] as [Tab, string][]).map(([k, l]) => <button key={k} role="tab" aria-selected={tab === k} className={tab === k ? 'on' : ''} onClick={() => setTab(k)}>{l}</button>)}
          </div>
          {rep && <ExportBtn rep={rep} range={range} />}
        </div>
      </div>

      <div className="card"><RangePicker value={range} onChange={setRange} /></div>

      {tab === 'report' && (rep ? <ReportView rep={rep} gran={g} setGran={setGran} days={days} /> : <><div className="grid kpis">{Array.from({ length: 8 }, (_, i) => <Skel key={i} h={96} />)}</div><Skel h={340} /></>)}
      {tab === 'ledger' && <Ledger range={range} me={me} />}
      {tab === 'expenses' && <Expenses range={range} rep={rep} me={me} />}
    </>
  );
}

function ExportBtn({ rep, range }: { rep: Report; range: Range }) {
  const [busy, setBusy] = useState(false);
  return (
    <button className="btn" disabled={busy} onClick={async () => {
      setBusy(true);
      const txs = await api.txs({ from: range.from, to: range.to });
      const t = rep.totals;
      exportXlsx(`Inzo-Accounting-${jdate(range.from).replace(/\//g, '-')}_${jdate(range.to).replace(/\//g, '-')}`, [
        { name: 'خلاصه', rows: [
          ['فروش ناخالص', t.gross], ['بازپرداخت', -t.refunds], ['مالیات بر ارزش افزوده', -t.vat], ['کارمزد درگاه', -t.fees], ['درآمد خالص', t.net],
          ['هزینه‌ها', -t.expenses], ['سود', t.profit], ['درآمد شناسایی‌شده', Math.round(t.recognized)], ['درآمد پیش‌دریافت (انتهای دوره)', Math.round(t.deferred)],
          ...rep.expensesByCat.map((c) => [`هزینه — ${c.cat}`, -c.amount] as [string, number]),
        ].map(([k, v]) => ({ شرح: k as string, 'مبلغ (تومان)': v as number })) },
        { name: 'دوره‌ها', rows: rep.buckets.map((b) => ({ دوره: b.label, 'فروش ناخالص': b.gross, بازپرداخت: b.refunds, 'درآمد خالص': Math.round(b.net), هزینه: b.expenses, سود: Math.round(b.profit), 'تعداد فروش': b.sales })) },
        { name: 'تراکنش‌ها', rows: txs.map((x) => ({ تاریخ: jdate(x.at), ساعت: jtime(x.at), نوع: TX_KINDS[x.kind], موبایل: x.storeName ?? '', پلن: x.plan ? planOf(x.plan).name : '', 'روش پرداخت': x.method ? METHODS[x.method]?.name ?? x.method : '', دسته: x.category ?? '', مبلغ: x.kind === 'refund' || x.kind === 'expense' ? -x.amount : x.amount, کارمزد: x.fee, مالیات: x.vat, 'شماره پیگیری': x.ref ?? '', توضیح: x.note ?? '', 'ثبت‌کننده': x.by ?? '' })) },
      ]);
      setBusy(false);
    }}><Icon.down /> خروجی اکسل</button>
  );
}

function ReportView({ rep, gran, setGran, days }: { rep: Report; gran: Gran; setGran: (g: Gran) => void; days: number }) {
  const t = rep.totals, p = rep.prev;
  const [view, setView] = useState<'chart' | 'table'>('chart');
  const methodTotal = rep.byMethod.reduce((a, m) => a + m.gross, 0) || 1;
  return (
    <>
      <div className="grid kpis">
        <Kpi hero label="سود خالص" value={t.profit} delta={<>حاشیه‌ی سود {pct(t.margin * 100)}</>} />
        <Kpi label="فروش ناخالص" value={t.gross} delta={<Delta cur={t.gross} prev={p.gross} />} />
        <Kpi label="درآمد خالص" value={t.net} hint="فروش منهای بازپرداخت، مالیات و کارمزد" delta={<Delta cur={t.net} prev={p.net} />} />
        <Kpi label="هزینه‌ها" value={t.expenses} delta={<Delta cur={t.expenses} prev={p.expenses} invert />} />
        <Kpi label="کارمزد درگاه" value={t.fees} delta={<span className="sub">{pct((t.fees / (t.gross || 1)) * 100)} از فروش</span>} />
        <Kpi label="مالیات بر ارزش افزوده" value={t.vat} delta={<span className="sub">باید به حساب مالیات واریز بشه</span>} />
        <Kpi label="بازپرداخت" value={t.refunds} delta={<span className="sub">{num(t.refundCount)} مورد</span>} />
        <Kpi label="تعداد فروش" value={num(t.sales)} unit="" money={false} delta={<span className="sub">{num(t.newSales)} جدید · {num(t.renewals)} تمدید · میانگین {toman(t.sales ? t.gross / t.sales : 0)}</span>} />
      </div>

      <div className="split">
        <div className="card">
          <div className="cardhead">
            <h2>درآمد خالص، هزینه و سود</h2>
            <div className="row">
              <div className="seg">{([['day', 'روزانه'], ['week', 'هفتگی'], ['month', 'ماهانه']] as [Gran, string][]).map(([k, l]) => <button key={k} className={gran === k ? 'on' : ''} disabled={k === 'day' && days > 120} onClick={() => setGran(k)}>{l}</button>)}</div>
              <div className="seg"><button className={view === 'chart' ? 'on' : ''} onClick={() => setView('chart')}>نمودار</button><button className={view === 'table' ? 'on' : ''} onClick={() => setView('table')}>جدول</button></div>
            </div>
          </div>
          {view === 'chart' ? (
            <>
              <div className="legend" style={{ marginBottom: 6 }}><span><i className="dot" style={{ background: 'var(--brand)' }} />درآمد خالص</span><span><i className="dot" style={{ background: 'var(--lilac)' }} />هزینه</span><span><i className="dot" style={{ background: 'var(--coral)' }} />سود</span></div>
              <div style={{ height: 320 }}>
                <ResponsiveContainer>
                  <ComposedChart data={rep.buckets} margin={{ top: 6, right: 0, left: 0, bottom: 0 }}>
                    <CartesianGrid vertical={false} stroke="var(--line)" />
                    <XAxis dataKey="label" tick={axisTick} tickLine={false} axisLine={false} minTickGap={8} />
                    <YAxis tick={axisTick} tickFormatter={shortTick} tickLine={false} axisLine={false} orientation="left" width={66} />
                    <Tooltip content={<ChartTip />} cursor={{ fill: 'var(--hover)' }} />
                    <Bar dataKey="net" name="درآمد خالص" fill="var(--brand)" radius={[5, 5, 0, 0]} maxBarSize={22} />
                    <Bar dataKey="expenses" name="هزینه" fill="var(--lilac)" radius={[5, 5, 0, 0]} maxBarSize={22} />
                    <Line dataKey="profit" name="سود" stroke="var(--coral)" strokeWidth={2.2} dot={rep.buckets.length < 16} />
                  </ComposedChart>
                </ResponsiveContainer>
              </div>
            </>
          ) : (
            <div className="tw" style={{ maxHeight: 380, overflowY: 'auto' }}>
              <table className="t">
                <thead><tr><th>دوره</th><th className="n">فروش ناخالص</th><th className="n">بازپرداخت</th><th className="n">درآمد خالص</th><th className="n">هزینه</th><th className="n">سود</th><th className="n">تعداد</th></tr></thead>
                <tbody>{rep.buckets.map((b) => <tr key={b.key}><td>{b.label}</td><td className="n">{toman(b.gross)}</td><td className="n">{toman(b.refunds)}</td><td className="n">{toman(b.net)}</td><td className="n">{toman(b.expenses)}</td><td className={'n b ' + (b.profit < 0 ? 'bad' : '')}>{toman(b.profit)}</td><td className="n">{num(b.sales)}</td></tr>)}</tbody>
                <tfoot><tr><td>جمع</td><td className="n">{toman(t.gross)}</td><td className="n">{toman(t.refunds)}</td><td className="n">{toman(t.net)}</td><td className="n">{toman(t.expenses)}</td><td className="n">{toman(t.profit)}</td><td className="n">{num(t.sales)}</td></tr></tfoot>
              </table>
            </div>
          )}
        </div>

        <div className="card">
          <div className="cardhead"><h2>صورت سود و زیان</h2></div>
          <PL rows={[
            ['فروش ناخالص', t.gross, 'b'],
            ['بازپرداخت', -t.refunds],
            ['مالیات بر ارزش افزوده', -t.vat],
            ['کارمزد درگاه', -t.fees],
            ['درآمد خالص', t.net, 'total'],
            ...rep.expensesByCat.map((c) => [c.cat, -c.amount] as [string, number]),
            ['جمع هزینه‌ها', -t.expenses, 'b'],
            ['سود (زیان) دوره', t.profit, 'total'],
          ]} />
          <div className="stat" style={{ marginTop: 12 }}>
            <div className="row small"><span className="sp">درآمد شناسایی‌شده در این دوره</span><span className="b num">{toman(t.recognized)}</span></div>
            <div className="row small"><span className="sp">پیش‌دریافت (ماه‌های باقی‌مونده‌ی اشتراک‌ها)</span><span className="b num">{toman(t.deferred)}</span></div>
            <div className="tiny sub" style={{ marginTop: 4 }}>پول اشتراک ۱۲ ماهه یکجا میاد ولی ماه‌به‌ماه «درآمد» حساب می‌شه؛ بقیه‌اش بدهی به مشتریه تا ماهش برسه.</div>
          </div>
        </div>
      </div>

      <div className="grid g3">
        <div className="card">
          <div className="cardhead"><h2>روش پرداخت</h2></div>
          {/* a way nobody paid with and that's switched off (Bale Pay) isn't worth a row */}
          {rep.byMethod.filter((m) => m.count > 0 || m.id !== 'bale').map((m) => (
            <div key={m.id} style={{ padding: '8px 0' }}>
              <div className="row small"><span className="dot" style={{ background: m.color }} /><span className="sp">{m.name} <span className="mute">· {num(m.count)} فروش</span></span><span className="b num">{toman(m.gross)}</span></div>
              <div className="bar" style={{ marginTop: 5 }}><i style={{ width: `${(m.gross / methodTotal) * 100}%`, background: m.color }} /></div>
              <div className="tiny sub" style={{ marginTop: 3 }}>کارمزد: {toman(m.fees)} ({pct(METHODS[m.id].fee * 100, 0)})</div>
            </div>
          ))}
        </div>
        <div className="card">
          <div className="cardhead"><h2>پلن‌ها</h2></div>
          {rep.byPlan.map((pl) => (
            <div key={pl.id} className="list-item"><span className="sp"><span className="b">{pl.name}</span><span className="small sub" style={{ display: 'block' }}>{num(pl.count)} فروش · {toman(planOf(pl.id).price)} تومان</span></span><span className="b num">{toman(pl.gross)}</span></div>
          ))}
          <div className="stat" style={{ marginTop: 10 }}>
            <div className="row small"><span className="sp">از مشتری جدید</span><span className="b num">{toman(rep.byKind.newGross)}</span></div>
            <div className="row small"><span className="sp">از تمدید</span><span className="b num">{toman(rep.byKind.renewGross)}</span></div>
          </div>
        </div>
        <div className="card">
          <div className="cardhead"><h2>هزینه‌ها بر اساس دسته</h2></div>
          {rep.expensesByCat.length === 0 && <div className="sub small">در این بازه هزینه‌ای ثبت نشده.</div>}
          {rep.expensesByCat.map((c) => (
            <div key={c.cat} style={{ padding: '7px 0' }}>
              <div className="row small"><span className="sp">{c.cat}</span><span className="b num">{toman(c.amount)}</span><span className="mute tiny" style={{ width: 44, textAlign: 'left' }}>{pct((c.amount / (t.expenses || 1)) * 100, 0)}</span></div>
              <div className="bar" style={{ marginTop: 5 }}><i style={{ width: `${(c.amount / (rep.expensesByCat[0]?.amount || 1)) * 100}%`, background: 'var(--lilac)' }} /></div>
            </div>
          ))}
        </div>
      </div>
    </>
  );
}

function PL({ rows }: { rows: [string, number, string?][] }) {
  return (
    <div>
      {rows.map(([k, v, s], i) => (
        <div key={i} className="row small" style={{ padding: s === 'total' ? '10px 0' : '6px 0', borderTop: s === 'total' ? '1px solid var(--line2)' : undefined, fontWeight: s ? 700 : 400, fontSize: s === 'total' ? 14.5 : undefined }}>
          <span className="sp" style={{ paddingRight: s ? 0 : 10 }}>{k}</span>
          <span className={'num ' + (v < 0 && s === 'total' ? 'bad' : '')}>{toman(v)}</span>
        </div>
      ))}
    </div>
  );
}

// ---------------- Ledger ----------------
function Ledger({ range, me }: { range: Range; me: Admin }) {
  const [kind, setKind] = useState<TxKind | 'all'>('all');
  const [method, setMethod] = useState<PayMethod | 'all'>('all');
  const [q, setQ] = useState('');
  const [limit, setLimit] = useState(100);
  const [refund, setRefund] = useState<string | null>(null);
  const act = useAction();
  const { data } = useQuery(() => api.txs({ from: range.from, to: range.to, kind, method, q }), [range.from, range.to, kind, method, q]);
  const sum = useMemo(() => (data ?? []).reduce((a, x) => a + (x.kind === 'sale' || x.kind === 'renewal' ? x.amount : -x.amount), 0), [data]);
  const canEdit = me.role === 'owner' || me.role === 'finance';
  return (
    <div className="card flush">
      <div className="row" style={{ padding: '14px 16px' }}>
        <div className="chips">{(['all', 'sale', 'renewal', 'refund', 'expense'] as const).map((k) => <button key={k} className={'chip' + (kind === k ? ' on' : '')} onClick={() => setKind(k)}>{k === 'all' ? 'همه' : TX_KINDS[k]}</button>)}</div>
        <select className="inp" value={method} onChange={(e) => setMethod(e.target.value as any)} aria-label="روش پرداخت"><option value="all">همه‌ی روش‌ها</option>{Object.entries(METHODS).map(([k, m]) => <option key={k} value={k}>{m.name}</option>)}</select>
        <input className="inp sp" style={{ minWidth: 200 }} placeholder="جستجو: موبایل، شماره پیگیری، کد تخفیف، توضیح…" value={q} onChange={(e) => setQ(e.target.value)} />
        <span className="small sub">{data ? `${num(data.length)} تراکنش · جمع: ` : ''}{data && <b className="num">{toman(sum)}</b>}</span>
      </div>
      <div className="tw">
        <table className="t" style={{ minWidth: 1100 }}>
          <thead><tr><th>تاریخ</th><th>نوع</th><th>شرح</th><th>روش</th><th className="n">مبلغ</th><th className="n">کارمزد</th><th className="n">مالیات</th><th className="n">خالص</th><th>پیگیری</th><th>ثبت‌کننده</th><th /></tr></thead>
          <tbody>
            {!data && <tr><td colSpan={11}><Skel h={200} /></td></tr>}
            {data?.slice(0, limit).map((x) => {
              const inc = x.kind === 'sale' || x.kind === 'renewal';
              const net = inc ? x.amount - x.fee - x.vat : x.kind === 'refund' ? -(x.amount - x.vat + x.fee) : -x.amount;
              return (
                <tr key={x.id} {...ctx(() => [
                  ...(x.storeId ? [{ label: 'پرونده‌ی کاربر', icon: <Icon.user />, onClick: () => openUser(x.storeId!) }] : []),
                  { label: 'کپی کد پیگیری', icon: <Icon.copy />, disabled: !x.ref, onClick: async () => { await copy(x.ref ?? ''); toast('کپی شد'); } },
                  { label: 'کپی مبلغ', icon: <Icon.copy />, onClick: async () => { await copy(String(x.amount)); toast('کپی شد'); } },
                  ...(canEdit && inc && !x.refunded ? ['-' as const, { label: 'بازپرداخت…', icon: <Icon.undo />, danger: true, onClick: () => setRefund(x.id) }] : []),
                  ...(canEdit && x.kind === 'expense' ? ['-' as const, { label: 'حذف هزینه', icon: <Icon.trash />, danger: true, onClick: () => confirm('این هزینه حذف بشه؟') && act(() => api.deleteTx(x.id), 'حذف شد') }] : []),
                ])} className={x.storeId ? 'click' : ''} onClick={() => x.storeId && openUser(x.storeId)}>
                  <td className="num" style={{ whiteSpace: 'nowrap' }}>{jdate(x.at)} <span className="mute tiny">{jtime(x.at)}</span></td>
                  <td><span className={'pill ' + (x.kind === 'sale' ? 'p-good' : x.kind === 'renewal' ? 'p-brand' : x.kind === 'refund' ? 'p-warn' : 'p-mute')}>{TX_KINDS[x.kind]}</span></td>
                  <td>{x.storeName ? <><span className="b ltr num">{x.storeName}</span> <span className="sub small">· {planOf(x.plan!).name}</span></> : <><span className="b">{x.category}</span> <span className="sub small">· {x.note}</span></>}</td>
                  <td className="small">{x.method ? METHODS[x.method]?.name ?? x.method : '—'}</td>
                  <td className={'n b ' + (inc ? '' : 'bad')}>{inc ? '' : '−'}{toman(x.amount)}</td>
                  <td className="n small sub">{x.fee ? toman(x.fee) : '—'}</td>
                  <td className="n small sub">{x.vat ? toman(x.vat) : '—'}</td>
                  <td className={'n ' + (net < 0 ? 'bad' : 'good')}>{toman(net)}</td>
                  <td className="mono sub">{x.ref ? fa(x.ref) : ''}</td>
                  <td className="small sub">{x.by ?? 'خودکار'}</td>
                  <td onClick={(e) => e.stopPropagation()}>{canEdit && inc && !x.refunded && <button className="btn sm ghost" onClick={() => setRefund(x.id)}>بازپرداخت</button>}{canEdit && x.kind === 'expense' && <button className="btn sm ghost bad" onClick={() => confirm('این هزینه حذف بشه؟') && act(() => api.deleteTx(x.id), 'حذف شد')}>حذف</button>}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
        {data && data.length === 0 && <div className="empty">در این بازه تراکنشی با این فیلتر نیست.</div>}
      </div>
      {data && data.length > limit && <div style={{ padding: 14, textAlign: 'center' }}><button className="btn" onClick={() => setLimit(limit + 200)}>نمایش بیشتر ({num(data.length - limit)} مورد دیگه)</button></div>}
      {refund && <RefundModal id={refund} onClose={() => setRefund(null)} />}
    </div>
  );
}

function RefundModal({ id, onClose }: { id: string; onClose: () => void }) {
  const [note, setNote] = useState('درخواست مشتری');
  const act = useAction();
  return (
    <Modal title="بازپرداخت" onClose={onClose}>
      <div className="small sub">مبلغ کامل برمی‌گرده، کارمزد و مالیاتش از حساب‌ها کم می‌شه و اشتراک به همون اندازه کوتاه می‌شه.</div>
      <label className="field">دلیل<input className="inp" value={note} onChange={(e) => setNote(e.target.value)} /></label>
      <div className="row"><button className="btn danger" onClick={async () => { if (await act(() => api.refund(id, note), 'بازپرداخت ثبت شد')) onClose(); }}>ثبت بازپرداخت</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

// ---------------- Expenses ----------------
function Expenses({ range, rep, me }: { range: Range; rep: Report | null; me: Admin }) {
  const [cat, setCat] = useState('all');
  const act = useAction();
  const { data } = useQuery(() => api.txs({ from: range.from, to: range.to, kind: 'expense', category: cat }), [range.from, range.to, cat]);
  const [f, setF] = useState({ date: jdate(today()), category: EXPENSE_CATS[0], amount: '', note: '', ref: '' });
  const at = parseJ(f.date), amount = parseMoney(f.amount);
  const ok = at && amount > 0 && f.note.trim();
  const canEdit = me.role === 'owner' || me.role === 'finance';
  return (
    <div className="split" style={{ gridTemplateColumns: 'minmax(0,1fr) 360px' }}>
      <div className="card flush">
        <div className="row" style={{ padding: '14px 16px' }}>
          <h2 className="sp">هزینه‌های ثبت‌شده</h2>
          <select className="inp" value={cat} onChange={(e) => setCat(e.target.value)} aria-label="دسته"><option value="all">همه‌ی دسته‌ها</option>{EXPENSE_CATS.map((c) => <option key={c}>{c}</option>)}</select>
          <span className="small sub">جمع: <b className="num">{toman((data ?? []).reduce((a, x) => a + x.amount, 0))}</b></span>
        </div>
        <div className="tw">
          <table className="t" style={{ minWidth: 640 }}>
            <thead><tr><th>تاریخ</th><th>دسته</th><th>توضیح</th><th className="n">مبلغ</th><th>ثبت‌کننده</th><th /></tr></thead>
            <tbody>{data?.map((x) => (
              <tr key={x.id}>
                <td className="num">{jdate(x.at)}</td><td><span className="pill p-mute">{x.category}</span></td><td>{x.note}{x.ref && <span className="mute tiny"> · پیگیری {fa(x.ref)}</span>}</td>
                <td className="n b">{toman(x.amount)}</td><td className="small sub">{x.by}</td>
                <td>{canEdit && <button className="btn sm ghost bad" onClick={() => confirm('این هزینه حذف بشه؟') && act(() => api.deleteTx(x.id), 'حذف شد')}>حذف</button>}</td>
              </tr>
            ))}</tbody>
          </table>
          {data && !data.length && <div className="empty">هزینه‌ای نیست.</div>}
        </div>
      </div>
      <div className="col">
        {canEdit && (
          <form className="card col" onSubmit={async (e) => { e.preventDefault(); if (!ok) return; if (await act(() => api.addExpense({ at: at! + 12 * 3600_000, amount, category: f.category, note: f.note.trim(), ref: f.ref.trim() || undefined }), 'هزینه ثبت شد')) setF({ ...f, amount: '', note: '', ref: '' }); }}>
            <h2>ثبت هزینه‌ی جدید</h2>
            <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
              <label className="field">تاریخ<input className="inp ltr num" value={f.date} onChange={(e) => setF({ ...f, date: e.target.value })} /></label>
              <label className="field">دسته<select className="inp" value={f.category} onChange={(e) => setF({ ...f, category: e.target.value })}>{EXPENSE_CATS.map((c) => <option key={c}>{c}</option>)}</select></label>
            </div>
            <label className="field">مبلغ (تومان)<input className="inp num" inputMode="numeric" value={f.amount ? toman(amount) : ''} onChange={(e) => setF({ ...f, amount: e.target.value })} placeholder="۰" /></label>
            <label className="field">توضیح<input className="inp" value={f.note} onChange={(e) => setF({ ...f, note: e.target.value })} placeholder="مثلاً: تمدید سرور آبان" /></label>
            <label className="field">شماره‌ی فاکتور / پیگیری (اختیاری)<input className="inp ltr" value={f.ref} onChange={(e) => setF({ ...f, ref: e.target.value })} /></label>
            {f.date && !at && <div className="tiny bad">تاریخ رو به شکل ۱۴۰۵/۰۸/۲۴ بنویس</div>}
            <button className="btn pri" disabled={!ok}>ثبت</button>
          </form>
        )}
        {rep && <div className="card"><h2 style={{ marginBottom: 8 }}>سهم هر دسته</h2>{rep.expensesByCat.map((c) => <div key={c.cat} className="row small" style={{ padding: '5px 0' }}><span className="sp">{c.cat}</span><span className="num b">{toman(c.amount)}</span></div>)}<div className="row small b" style={{ borderTop: '1px solid var(--line2)', paddingTop: 8, marginTop: 4 }}><span className="sp">جمع</span><span className="num">{toman(rep.totals.expenses)}</span></div></div>}
      </div>
    </div>
  );
}
