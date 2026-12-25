import logoUrl from '../assets/brand/logo.png'
// Reçus : logo officiel version fond blanc (choix du 16/12/2026, D67), fichier reçu tel quel.
import receiptLogoUrl from '../assets/brand/logo-fond-blanc.png'
import {
  drawReceipt,
  INK,
  MUTED,
  ORANGE,
  pdfMoney,
  spaces,
  type ReceiptData,
} from '../../../../supabase/functions/_shared/receipt'

export {
  INK,
  MUTED,
  ORANGE,
  pdfMoney,
  RECEIPT_METHODS,
  receiptShopLines,
  spaces,
  type ReceiptData,
} from '../../../../supabase/functions/_shared/receipt'

/**
 * Exports Excel (.xlsx) et PDF de la console (16/12/2026, D65). Les bibliothèques sont chargées au premier export
 * seulement. Montants en nombres dans Excel (format « 9 000 »), en « 9 000 F » dans le PDF. Le logo officiel est
 * repris tel quel.
 */
export interface ExportColumn<T> {
  header: string
  value: (row: T) => string | number | null | undefined
  /** Montant en FCFA : nombre dans Excel, « 9 000 F » dans le PDF, aligné à droite. */
  money?: boolean
  /** Largeur Excel en caractères. */
  width?: number
}

export interface ExportSpec<T> {
  /** Titre du document (« Commandes »). */
  title: string
  /** Précision sous le titre (période, filtre). */
  subtitle?: string
  /** Nom du fichier sans extension (« burkibuy-commandes-2026-12-16 »). */
  filename: string
  columns: ExportColumn<T>[]
  rows: T[]
  /** Ligne de total : somme des colonnes de montants. */
  totals?: boolean
}

const today = () => new Date().toISOString().slice(0, 10)
export const exportName = (what: string) => `burkibuy-${what}-${today()}`

/** Valeurs des cellules, ligne de total comprise. */
export function tableData<T>(spec: ExportSpec<T>): (string | number | null)[][] {
  const body = spec.rows.map((r) => spec.columns.map((c) => c.value(r) ?? null))
  if (spec.totals && spec.rows.length > 0) {
    body.push(
      spec.columns.map((c, i) =>
        c.money
          ? body.reduce((a, row) => a + (typeof row[i] === 'number' ? (row[i] as number) : 0), 0)
          : i === 0
            ? 'Total'
            : null,
      ),
    )
  }
  return body
}

export function download(blob: Blob, name: string) {
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = name
  document.body.appendChild(a)
  a.click()
  a.remove()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}

/** Feuille Excel d'un export : en-tête orange, montants au format « 9 000 », ligne de total en gras. */
function sheetOf<T>(spec: ExportSpec<T>) {
  const header = spec.columns.map((c) => ({
    value: c.header,
    fontWeight: 'bold' as const,
    backgroundColor: '#306E35',
    color: '#FFFFFF',
  }))
  const data = tableData(spec)
  const last = spec.totals && spec.rows.length > 0 ? data.length - 1 : -1
  const rows = data.map((row, ri) =>
    row.map((v, ci) => {
      const bold = ri === last ? { fontWeight: 'bold' as const } : {}
      if (v === null) return null
      if (typeof v === 'number')
        return { value: v, type: Number, format: spec.columns[ci]?.money ? '#,##0' : '0', ...bold }
      return { value: String(v), type: String, ...bold }
    }),
  )
  return {
    data: [header, ...rows],
    sheet: spec.title.replace(/[\\/?*[\]:]/g, ' ').slice(0, 31),
    columns: spec.columns.map((c) => ({ width: c.width ?? Math.max(10, Math.min(40, c.header.length + 4)) })),
    stickyRowsCount: 1,
  }
}

export async function exportExcel<T>(spec: ExportSpec<T>): Promise<void> {
  const { default: writeXlsxFile } = await import('write-excel-file/browser')
  const { data, ...options } = sheetOf(spec)
  const blob = await writeXlsxFile(data, options).toBlob()
  download(blob, `${spec.filename}.xlsx`)
}

/** Classeur Excel à plusieurs onglets (un par partie, statistiques v6). Les feuilles vides sont omises. */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export async function exportWorkbook(filename: string, specs: ExportSpec<any>[]): Promise<void> {
  const { default: writeXlsxFile } = await import('write-excel-file/browser')
  const sheets = specs.filter((s) => s.rows.length > 0).map(sheetOf)
  if (sheets.length === 0) throw new Error('Aucune donnée à exporter sur cette période.')
  const blob = await writeXlsxFile(sheets).toBlob()
  download(blob, `${filename}.xlsx`)
}

const logoCache = new Map<string, Promise<{ data: string; w: number; h: number }>>()
/** Logo officiel en image intégrable (lu une fois par fichier). */
export function logo(url = logoUrl): Promise<{ data: string; w: number; h: number }> {
  const cached = logoCache.get(url)
  if (cached) return cached
  const loaded: Promise<{ data: string; w: number; h: number }> = fetch(url)
    .then((r) => r.blob())
    .then(
      (b) =>
        new Promise((resolve, reject) => {
          const reader = new FileReader()
          reader.onload = () => {
            const img = new Image()
            img.onload = () => resolve({ data: String(reader.result), w: img.naturalWidth, h: img.naturalHeight })
            img.onerror = reject
            img.src = String(reader.result)
          }
          reader.onerror = reject
          reader.readAsDataURL(b)
        }),
    )
  logoCache.set(url, loaded)
  return loaded
}

export async function exportPdf<T>(spec: ExportSpec<T>): Promise<void> {
  const [{ jsPDF }, { autoTable }, lg] = await Promise.all([
    import('jspdf'),
    import('jspdf-autotable'),
    logo().catch(() => null),
  ])
  const doc = new jsPDF({ orientation: spec.columns.length > 6 ? 'landscape' : 'portrait', unit: 'mm', format: 'a4' })
  const pageW = doc.internal.pageSize.getWidth()
  if (lg) doc.addImage(lg.data, 'PNG', 14, 10, (14 * lg.w) / lg.h, 14)
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(16)
    .setTextColor(...INK)
  doc.text(spec.title, pageW - 14, 16, { align: 'right' })
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(9)
    .setTextColor(...MUTED)
  doc.text(
    [spec.subtitle, `Édité le ${new Date().toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })}`]
      .filter(Boolean)
      .join(' · '),
    pageW - 14,
    22,
    { align: 'right' },
  )
  const data = tableData(spec)
  const last = spec.totals && spec.rows.length > 0 ? data.length - 1 : -1
  autoTable(doc, {
    startY: 30,
    head: [spec.columns.map((c) => c.header)],
    body: data.map((row) =>
      row.map((v, i) =>
        v === null ? '' : spec.columns[i]?.money && typeof v === 'number' ? pdfMoney(v) : spaces(String(v)),
      ),
    ),
    styles: {
      font: 'helvetica',
      fontSize: 8.5,
      cellPadding: 2,
      textColor: INK,
      lineColor: [229, 231, 235],
      lineWidth: 0.1,
    },
    headStyles: { fillColor: ORANGE, textColor: [255, 255, 255], fontStyle: 'bold' },
    alternateRowStyles: { fillColor: [249, 250, 251] },
    columnStyles: Object.fromEntries(spec.columns.map((c, i) => [i, c.money ? { halign: 'right' as const } : {}])),
    didParseCell: (h) => {
      if (h.section === 'body' && h.row.index === last) h.cell.styles.fontStyle = 'bold'
    },
    margin: { left: 14, right: 14, bottom: 16 },
  })
  const pages = doc.getNumberOfPages()
  for (let p = 1; p <= pages; p++) {
    doc.setPage(p)
    doc.setFontSize(8).setTextColor(...MUTED)
    doc.text(`BurkiBuy · ${spec.title}`, 14, doc.internal.pageSize.getHeight() - 8)
    doc.text(`Page ${p} / ${pages}`, pageW - 14, doc.internal.pageSize.getHeight() - 8, { align: 'right' })
  }
  download(doc.output('blob'), `${spec.filename}.pdf`)
}

// ------------------------------------------------------------------------------------------------ Reçu PDF
/** Reçu d'encaissement au format A5, téléchargé (dessin partagé avec l'e-mail « Paiement reçu »). */
export async function receiptPdf(r: ReceiptData): Promise<void> {
  const [{ jsPDF }, { autoTable }, lg] = await Promise.all([
    import('jspdf'),
    import('jspdf-autotable'),
    logo(receiptLogoUrl).catch(() => null),
  ])
  const doc = drawReceipt(jsPDF, autoTable, r, lg)
  download(doc.output('blob'), `recu-${r.receipt_number}.pdf`)
}
