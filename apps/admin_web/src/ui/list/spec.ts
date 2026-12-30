import { type ExportSpec, tableData } from '../../lib/exporter'

/** Impression, copie et regroupement communs à toutes les listes (lot 2, B100). */
const esc = (v: unknown) =>
  String(v ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!)
const text = (v: string | number | null) => (typeof v === 'number' ? v.toLocaleString('fr-FR') : (v ?? ''))

/** Page à imprimer : titre et tableau, sans le menu de la console. */
export function printHtml<T>(spec: ExportSpec<T>): string {
  const cells = (tag: string, row: (string | number | null)[]) =>
    row.map((v, i) => `<${tag}${spec.columns[i]?.money ? ' class="n"' : ''}>${esc(text(v))}</${tag}>`).join('')
  return `<!doctype html><html lang="fr"><head><meta charset="utf-8"><title>${esc(spec.title)}</title><style>
    body{font:12px/1.4 Inter,Arial,sans-serif;color:#111827;margin:16mm 12mm}h1{font-size:18px;margin:0 0 2px}p{margin:0 0 12px;color:#4b5563}
    table{border-collapse:collapse;width:100%}th,td{border-bottom:1px solid #d1d5db;padding:6px 8px;text-align:left;vertical-align:top}
    th{border-bottom:2px solid #306e35}.n{text-align:right;white-space:nowrap}tr{break-inside:avoid}</style></head><body>
    <h1>BurkiBuy, ${esc(spec.title)}</h1><p>${esc(spec.subtitle)}</p><table><thead><tr>${cells(
      'th',
      spec.columns.map((c) => c.header),
    )}</tr></thead><tbody>${tableData(spec)
      .map((r) => `<tr>${cells('td', r)}</tr>`)
      .join('')}</tbody></table></body></html>`
}

export function printSpec<T>(spec: ExportSpec<T>): void {
  const frame = document.createElement('iframe')
  frame.style.cssText = 'position:fixed;width:0;height:0;border:0'
  frame.title = 'Impression'
  frame.onload = () => {
    const w = frame.contentWindow
    if (!w) return
    w.onafterprint = () => frame.remove()
    w.focus()
    w.print()
  }
  frame.srcdoc = printHtml(spec)
  document.body.append(frame)
}

/** Copie en colonnes, à coller dans un tableur ou un message. */
export async function copySpec<T>(spec: ExportSpec<T>): Promise<void> {
  const rows = [spec.columns.map((c) => c.header), ...tableData({ ...spec, totals: false })]
  const body = rows.map((r) => r.map((v) => String(v ?? '').replace(/[\t\n]+/g, ' ')).join('\t')).join('\n')
  if (!navigator.clipboard) throw new Error('La copie n’est pas possible dans ce navigateur.')
  await navigator.clipboard.writeText(body)
}

export interface Group<T> {
  id: string
  label: string
  rows: T[]
}

/** Regroupe en gardant l'ordre des lignes : le premier groupe est celui de la première ligne. */
export function groupRows<T>(rows: T[], by: ((row: T) => { id: string; label: string }) | null): Group<T>[] {
  if (!by) return rows.length ? [{ id: '', label: '', rows }] : []
  const map = new Map<string, Group<T>>()
  for (const r of rows) {
    const { id, label } = by(r)
    const g = map.get(id)
    if (g) g.rows.push(r)
    else map.set(id, { id, label, rows: [r] })
  }
  return [...map.values()]
}

/** Valeurs présentes et leur nombre, pour le panneau des filtres. */
export function facet<T>(rows: T[], value: (row: T) => { id: string; label: string } | null): { id: string; label: string; count: number }[] {
  const map = new Map<string, { id: string; label: string; count: number }>()
  for (const r of rows) {
    const v = value(r)
    if (!v) continue
    const f = map.get(v.id)
    if (f) f.count++
    else map.set(v.id, { ...v, count: 1 })
  }
  return [...map.values()].sort((a, b) => a.label.localeCompare(b.label, 'fr'))
}

/** « mardi 30/12/2026 » : groupe par jour. */
export function dayGroup(iso: string): { id: string; label: string } {
  const d = new Date(iso)
  const label = `${d.toLocaleDateString('fr-FR', { weekday: 'long' })} ${d.toLocaleDateString('fr-FR')}`
  return { id: d.toLocaleDateString('sv-SE'), label: label.charAt(0).toUpperCase() + label.slice(1) }
}
