import * as XLSX from 'xlsx';

/** Download rows as an Excel file (RTL sheet). */
export function exportXlsx(name: string, sheets: { name: string; rows: Record<string, string | number>[] }[]) {
  const wb = XLSX.utils.book_new();
  wb.Workbook = { Views: [{ RTL: true }] };
  for (const s of sheets) {
    const ws = XLSX.utils.json_to_sheet(s.rows);
    const keys = Object.keys(s.rows[0] ?? {});
    ws['!cols'] = keys.map((k) => ({ wch: Math.max(k.length, ...s.rows.slice(0, 200).map((r) => String(r[k] ?? '').length)) + 2 }));
    XLSX.utils.book_append_sheet(wb, ws, s.name.slice(0, 31));
  }
  XLSX.writeFile(wb, `${name}.xlsx`);
}
