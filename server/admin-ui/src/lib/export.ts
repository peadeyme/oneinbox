import writeExcelFile from 'write-excel-file/browser';
import { readSheet } from 'read-excel-file/browser';

/** Download rows as an Excel file (RTL sheet). Every text cell is written as text, never as a formula. */
export async function exportXlsx(name: string, sheets: { name: string; rows: Record<string, string | number>[] }[]) {
  const all = sheets.map((s) => {
    const keys = Object.keys(s.rows[0] ?? {});
    const data = [
      keys.map((k) => ({ value: k, type: String, fontWeight: 'bold' as const })),
      ...s.rows.map((r) => keys.map((k) => (typeof r[k] === 'number' ? { value: r[k] as number, type: Number } : { value: String(r[k] ?? ''), type: String }))),
    ];
    return { data, sheet: s.name.slice(0, 31), rightToLeft: true, columns: keys.map((k) => ({ width: Math.max(k.length, ...s.rows.slice(0, 200).map((r) => String(r[k] ?? '').length)) + 2 })) };
  });
  await writeExcelFile(all as any).toFile(`${name}.xlsx`);
}

/** The first sheet of an .xlsx, or a .csv, as rows of text. Read here in the browser only. */
export async function readTable(f: File): Promise<string[][]> {
  if (/\.csv$/i.test(f.name)) return parseCsv(await f.text());
  const rows = await readSheet(f);
  return (rows as any[][]).map((r) => r.map((c) => (c == null ? '' : c instanceof Date ? c.toISOString().slice(0, 10) : String(c))));
}

export function parseCsv(t: string): string[][] {
  t = t.replace(/^\uFEFF/, '');
  const first = t.slice(0, t.search(/\r?\n|$/));
  const sep = [',', ';', '\t'].sort((a, b) => first.split(b).length - first.split(a).length)[0];
  const rows: string[][] = [[]];
  let cell = '', q = false;
  for (let i = 0; i < t.length; i++) {
    const c = t[i];
    if (q) {
      if (c === '"' && t[i + 1] === '"') { cell += '"'; i++; } else if (c === '"') q = false; else cell += c;
    } else if (c === '"' && cell === '') q = true;
    else if (c === sep) { rows[rows.length - 1].push(cell); cell = ''; }
    else if (c === '\n') { rows[rows.length - 1].push(cell.replace(/\r$/, '')); cell = ''; rows.push([]); }
    else cell += c;
  }
  rows[rows.length - 1].push(cell);
  return rows.filter((r) => r.some((x) => x.trim() !== ''));
}
