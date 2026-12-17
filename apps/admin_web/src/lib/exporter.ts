import logoUrl from '../assets/brand/logo.png'
// Reçus : logo officiel version fond blanc (choix du 16/12/2026, D67), fichier reçu tel quel.
import receiptLogoUrl from '../assets/brand/logo-fond-blanc.png'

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
  /** Nom du fichier sans extension (« monmood-commandes-2026-12-16 »). */
  filename: string
  columns: ExportColumn<T>[]
  rows: T[]
  /** Ligne de total : somme des colonnes de montants. */
  totals?: boolean
}

export const spaces = (s: string) => s.replace(/[  ]/g, ' ')
export const pdfMoney = (n: number) => `${spaces(new Intl.NumberFormat('fr-FR').format(n))} F`
const today = () => new Date().toISOString().slice(0, 10)
export const exportName = (what: string) => `monmood-${what}-${today()}`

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
    backgroundColor: '#FF7A00',
    color: '#111827',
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

export const ORANGE: [number, number, number] = [255, 122, 0]
export const INK: [number, number, number] = [17, 24, 39]
export const MUTED: [number, number, number] = [75, 85, 99]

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
    headStyles: { fillColor: ORANGE, textColor: INK, fontStyle: 'bold' },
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
    doc.text(`MON MOOD. · ${spec.title}`, 14, doc.internal.pageSize.getHeight() - 8)
    doc.text(`Page ${p} / ${pages}`, pageW - 14, doc.internal.pageSize.getHeight() - 8, { align: 'right' })
  }
  download(doc.output('blob'), `${spec.filename}.pdf`)
}

// ------------------------------------------------------------------------------------------------ Reçu PDF
export interface ReceiptData {
  shop: {
    name: string
    whatsapp?: string | null
    phone?: string | null
    address?: string | null
    city?: string | null
    rccm?: string | null
    ifu?: string | null
    footer?: string | null
  }
  receipt_number: string
  received_at: string
  amount_fcfa: number
  method: string
  reference: string | null
  voided: boolean
  void_reason: string | null
  received_by: string | null
  order: {
    number: string
    created_at: string
    fulfillment: 'delivery' | 'pickup'
    items_total_fcfa: number
    delivery_fee_fcfa: number
    discount_fcfa?: number
    promo_code?: string | null
    total_fcfa: number
    customer: string
    phone: string | null
    items: { title: string; quantity: number; total_fcfa: number }[]
  }
  paid_at_receipt_fcfa: number
  paid_fcfa: number
}

export const RECEIPT_METHODS: Record<string, string> = {
  cash: 'Espèces',
  orange_money: 'Orange Money',
  moov_money: 'Moov Money',
  mobile_money: 'Mobile money',
  other: 'Autre',
}

/** Reçu d'encaissement au format A5 (même présentation que le reçu de l'application). */
export async function receiptPdf(r: ReceiptData): Promise<void> {
  const [{ jsPDF }, { autoTable }, lg] = await Promise.all([
    import('jspdf'),
    import('jspdf-autotable'),
    logo(receiptLogoUrl).catch(() => null),
  ])
  const doc = new jsPDF({ unit: 'mm', format: 'a5' })
  const W = doc.internal.pageSize.getWidth()
  const H = doc.internal.pageSize.getHeight()
  const at = (iso: string) => new Date(iso).toLocaleString('fr-FR', { dateStyle: 'long', timeStyle: 'short' })

  doc.setFillColor(...ORANGE).rect(0, 0, W, 4, 'F')
  if (lg) doc.addImage(lg.data, 'PNG', 12, 10, (16 * lg.w) / lg.h, 16)
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(18)
    .setTextColor(...INK)
    .text('Reçu', W - 12, 17, { align: 'right' })
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(10)
    .setTextColor(...MUTED)
    .text(r.receipt_number, W - 12, 23, { align: 'right' })
  doc.setFontSize(8.5)
  const header = receiptShopLines(r.shop)
  header.forEach((line, i) => doc.text(spaces(line), 12, 32 + i * 4))
  const sep = 32 + (header.length - 1) * 4 + 4

  doc.setDrawColor(229, 231, 235).line(12, sep, W - 12, sep)
  const rows: [string, string][] = [
    ['Date', at(r.received_at)],
    ['Client', [r.order.customer, r.order.phone].filter(Boolean).join(' · ')],
    ['Commande', `${r.order.number} du ${new Date(r.order.created_at).toLocaleDateString('fr-FR')}`],
    ['Moyen de paiement', RECEIPT_METHODS[r.method] ?? r.method],
  ]
  if (r.reference) rows.push(['Référence', r.reference])
  if (r.received_by) rows.push(['Encaissé par', r.received_by])
  let y = sep + 7
  doc.setFontSize(9)
  for (const [k, v] of rows) {
    doc.setTextColor(...MUTED).text(k, 12, y)
    doc.setTextColor(...INK).text(spaces(v), 50, y)
    y += 6
  }

  // Montant reçu, en grand, sur fond orange clair.
  doc.setFillColor(255, 231, 209).roundedRect(12, y, W - 24, 18, 3, 3, 'F')
  doc
    .setFontSize(9)
    .setTextColor(...INK)
    .text('Montant reçu', 17, y + 7)
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(18)
    .text(pdfMoney(r.amount_fcfa), W - 17, y + 12, { align: 'right' })
  doc.setFont('helvetica', 'normal')
  y += 24

  autoTable(doc, {
    startY: y,
    head: [['Article', 'Qté', 'Montant']],
    body: [
      ...r.order.items.map((i) => [spaces(i.title), String(i.quantity), pdfMoney(i.total_fcfa)]),
      ...(r.order.fulfillment === 'delivery' ? [['Livraison', '', pdfMoney(r.order.delivery_fee_fcfa)]] : []),
      ...(r.order.discount_fcfa
        ? [
            [
              r.order.promo_code ? `Remise (code ${r.order.promo_code})` : 'Remise',
              '',
              `-${pdfMoney(r.order.discount_fcfa)}`,
            ],
          ]
        : []),
      [
        { content: 'Total de la commande', colSpan: 2, styles: { fontStyle: 'bold' as const } },
        { content: pdfMoney(r.order.total_fcfa), styles: { fontStyle: 'bold' as const } },
      ],
    ],
    styles: { font: 'helvetica', fontSize: 8.5, cellPadding: 1.8, textColor: INK },
    headStyles: { fillColor: INK, textColor: [255, 255, 255] },
    columnStyles: { 1: { halign: 'center', cellWidth: 14 }, 2: { halign: 'right', cellWidth: 30 } },
    margin: { left: 12, right: 12 },
    theme: 'striped',
  })
  const end = (doc as unknown as { lastAutoTable: { finalY: number } }).lastAutoTable.finalY + 6
  const rest = Math.max(r.order.total_fcfa - r.paid_at_receipt_fcfa, 0)
  doc
    .setFontSize(9)
    .setTextColor(...MUTED)
    .text('Payé à cette date', 12, end)
  doc.setTextColor(...INK).text(pdfMoney(r.paid_at_receipt_fcfa), W - 12, end, { align: 'right' })
  doc.setTextColor(...MUTED).text('Reste à payer à cette date', 12, end + 6)
  doc
    .setFont('helvetica', 'bold')
    .setTextColor(...INK)
    .text(pdfMoney(rest), W - 12, end + 6, { align: 'right' })
  doc.setFont('helvetica', 'normal')

  if (r.voided) {
    doc.setTextColor(239, 68, 68).setFont('helvetica', 'bold').setFontSize(40)
    doc.text('ANNULÉ', W / 2, H / 2, { align: 'center', angle: 25 })
    doc
      .setFont('helvetica', 'normal')
      .setFontSize(9)
      .text(`Encaissement annulé : ${r.void_reason ?? ''}`, 12, end + 14)
  }
  if (r.shop.footer) {
    doc
      .setFont('helvetica', 'normal')
      .setFontSize(8.5)
      .setTextColor(...MUTED)
      .text(spaces(r.shop.footer), W / 2, H - 18, { align: 'center', maxWidth: W - 24 })
  }

  doc.setFontSize(8).setTextColor(...MUTED)
  doc.text('Merci pour votre achat. Ce reçu atteste du paiement indiqué ci-dessus.', W / 2, H - 12, { align: 'center' })
  doc.text(`Édité le ${new Date().toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })}`, W / 2, H - 7, {
    align: 'center',
  })
  download(doc.output('blob'), `recu-${r.receipt_number}.pdf`)
}

/** Lignes d'en-tête du reçu : nom et téléphones, adresse, RCCM et IFU ; une ligne vide est omise (lot F2). */
export function receiptShopLines(shop: {
  name: string
  whatsapp?: string | null
  phone?: string | null
  address?: string | null
  city?: string | null
  rccm?: string | null
  ifu?: string | null
}): string[] {
  const join = (...parts: (string | null | undefined | false)[]) => parts.filter(Boolean).join(' · ')
  return [
    join(shop.name, shop.phone && `Tél. ${shop.phone}`, shop.whatsapp && `WhatsApp ${shop.whatsapp}`),
    join(shop.address, shop.city),
    join(shop.rccm && `RCCM ${shop.rccm}`, shop.ifu && `IFU ${shop.ifu}`),
  ].filter((l) => l !== '')
}
