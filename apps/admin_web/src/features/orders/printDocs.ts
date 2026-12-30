import { z } from 'zod'
import { download, logo } from '../../lib/exporter'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import { STATUS_LABELS, type OrderStatus } from './ordersApi'

/**
 * Lot P2-C (D103) : bons de préparation (2 par page A4, à découper) et étiquettes de livraison (4 par page A4,
 * format A6), en PDF pour une imprimante de bureau. Noir et blanc ; logo officiel repris tel quel.
 */
const printOrderSchema = z.object({
  id: z.string(),
  number: z.string(),
  created_at: z.string(),
  status: z.string(),
  customer: z.string(),
  phone: z.string().nullable(),
  fulfillment: z.enum(['delivery', 'pickup']),
  city: z.string().nullable(),
  district: z.string().nullable(),
  landmark: z.string().nullable(),
  note: z.string().nullable(),
  team_notes: z.array(z.string()),
  items: z.array(
    z.object({ product: z.string(), color: z.string().nullable(), size: z.string().nullable(), quantity: z.number() }),
  ),
  total_fcfa: z.number(),
  /** Dû sans la livraison, payée en espèces au livreur (B87). */
  due_fcfa: z.number().optional(),
  delivery_apart: z.boolean().optional(),
  delivery_fee_fcfa: z.number().optional(),
  paid_fcfa: z.number(),
  balance_fcfa: z.number(),
  courier: z.string().nullable(),
})
export type PrintOrder = z.infer<typeof printOrderSchema>
/** Livraison que le client remet au livreur en espèces. */
const courierFee = (o: PrintOrder) => (o.fulfillment === 'delivery' && o.delivery_apart ? (o.delivery_fee_fcfa ?? 0) : 0)
export type PrintKind = 'slips' | 'labels' | 'both'

export async function getPrintOrders(ids: string[], teamNotes: boolean): Promise<PrintOrder[]> {
  const { data, error } = await supabase.rpc('admin_print_orders', { p_ids: ids, p_team_notes: teamNotes })
  if (error) throw new Error(toFrench(error))
  return z.array(printOrderSchema).parse(data)
}

export async function getOrdersToPrepare(): Promise<string[]> {
  const { data, error } = await supabase.rpc('admin_orders_to_prepare')
  if (error) throw new Error(toFrench(error))
  return z.array(z.string()).parse(data ?? [])
}

export async function markPreparing(ids: string[]): Promise<number> {
  const { data, error } = await supabase.rpc('admin_mark_preparing', { p_ids: ids })
  if (error) throw new Error(toFrench(error))
  return z.number().parse(data)
}

/** Police PDF standard (WinAnsi) : on remplace les caractères qu'elle ne sait pas tracer. */
const t = (x: string) =>
  x
    .replace(/[\u00a0\u202f]/g, ' ')
    .replace(/[−–]/g, '-')
    .replace(/→/g, '>')
const money = (n: number) => `${new Intl.NumberFormat('fr-FR').format(n).replace(/[\u00a0\u202f]/g, ' ')} F`
const dateTime = (iso: string) => {
  const d = new Date(iso)
  const two = (n: number) => String(n).padStart(2, '0')
  return `${two(d.getDate())}/${two(d.getMonth() + 1)}/${d.getFullYear()} ${two(d.getHours())}:${two(d.getMinutes())}`
}
/** « +22670000001 » → « +226 70 00 00 01 » ; autre format laissé tel quel. */
export const phone = (p: string | null) => {
  const m = /^\+226(\d{2})(\d{2})(\d{2})(\d{2})$/.exec(p ?? '')
  return m ? `+226 ${m[1]} ${m[2]} ${m[3]} ${m[4]}` : (p ?? '')
}
const pieces = (o: PrintOrder) => o.items.reduce((a, i) => a + i.quantity, 0)
const place = (o: PrintOrder) =>
  o.fulfillment === 'pickup'
    ? 'Boutique BurkiBuy'
    : [o.city, o.district].filter(Boolean).join(' · ') || 'Adresse à préciser'
/** Nombre de lignes d'articles au-delà duquel un bon prend une page entière. */
export const SLIP_MAX_ROWS = 9

export interface PrintLayout {
  /** Pages de bons : chaque page porte une ou deux commandes. */
  slipPages: PrintOrder[][]
  /** Pages d'étiquettes : quatre commandes par page au plus. */
  labelPages: PrintOrder[][]
}

/** Répartition sur les pages A4 : deux bons par page (un seul si la commande a beaucoup d'articles), quatre étiquettes. */
export function layout(orders: PrintOrder[], kind: PrintKind): PrintLayout {
  const slipPages: PrintOrder[][] = []
  if (kind !== 'labels') {
    let pending: PrintOrder | null = null
    for (const o of orders) {
      if (o.items.length > SLIP_MAX_ROWS) {
        slipPages.push([o])
      } else if (pending) {
        slipPages.push([pending, o])
        pending = null
      } else {
        pending = o
      }
    }
    if (pending) slipPages.push([pending])
  }
  const labelPages: PrintOrder[][] = []
  if (kind !== 'slips') for (let i = 0; i < orders.length; i += 4) labelPages.push(orders.slice(i, i + 4))
  return { slipPages, labelPages }
}

type Doc = InstanceType<typeof import('jspdf').jsPDF>
const INK: [number, number, number] = [17, 24, 39]
const MUTED: [number, number, number] = [75, 85, 99]
const LINE: [number, number, number] = [209, 213, 219]

function dashed(doc: Doc, x1: number, y1: number, x2: number, y2: number) {
  doc.setDrawColor(156, 163, 175).setLineWidth(0.3)
  doc.setLineDashPattern([2, 1.5], 0)
  doc.line(x1, y1, x2, y2)
  doc.setLineDashPattern([], 0)
}

function drawSlip(
  doc: Doc,
  autoTable: typeof import('jspdf-autotable').autoTable,
  o: PrintOrder,
  top: number,
  height: number,
  lg: { data: string; w: number; h: number } | null,
) {
  const M = 12
  const W = 210
  let y = top + 10
  if (lg) doc.addImage(lg.data, 'PNG', M, y - 2, (lg.w / lg.h) * 10, 10)
  const lx = M + (lg ? (lg.w / lg.h) * 10 + 4 : 0)
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(7.5)
    .setTextColor(...MUTED)
    .text('BON DE PRÉPARATION', lx, y + 1)
  doc
    .setFontSize(17)
    .setTextColor(...INK)
    .text(o.number, lx, y + 8)
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(8)
    .setTextColor(...MUTED)
    .text(`Commande du ${dateTime(o.created_at)}`, W - M, y + 1, { align: 'right' })
  doc.text(t(`Étape : ${STATUS_LABELS[o.status as OrderStatus] ?? o.status}`), W - M, y + 5.5, { align: 'right' })
  y += 11
  doc
    .setDrawColor(...INK)
    .setLineWidth(0.6)
    .line(M, y, W - M, y)
  y += 5
  doc.setFont('helvetica', 'bold').setFontSize(7).setTextColor(107, 114, 128).text('CLIENT', M, y)
  doc.text('REMISE', 88, y)
  doc
    .setFontSize(9)
    .setTextColor(...INK)
    .text(t(o.customer), M, y + 4.5)
  doc.setFont('helvetica', 'normal').text(phone(o.phone), M, y + 9)
  doc
    .setFont('helvetica', 'bold')
    .text(t(`${o.fulfillment === 'pickup' ? 'Retrait' : 'Livraison'} · ${place(o)}`), 88, y + 4.5, {
      maxWidth: W - M - 88,
    })
  if (o.landmark && o.fulfillment === 'delivery')
    doc
      .setFont('helvetica', 'normal')
      .setTextColor(...MUTED)
      .text(t(o.landmark), 88, y + 9, { maxWidth: W - M - 88 })
  y += 13
  autoTable(doc, {
    startY: y,
    margin: { left: M, right: M },
    theme: 'plain',
    styles: {
      font: 'helvetica',
      fontSize: o.items.length > 6 ? 8 : 9,
      cellPadding: 1.6,
      textColor: INK,
      lineColor: LINE,
    },
    headStyles: { fillColor: [243, 244, 246], textColor: [55, 65, 81], fontSize: 7.5, fontStyle: 'bold' },
    bodyStyles: { lineWidth: { bottom: 0.2 } },
    columnStyles: {
      0: { cellWidth: 'auto' },
      1: { cellWidth: 34 },
      2: { cellWidth: 18, halign: 'center', fontStyle: 'bold' },
      3: { cellWidth: 14, halign: 'center', fontStyle: 'bold' },
      4: { cellWidth: 14 },
    },
    head: [['Article', 'Couleur', 'Taille', 'Qté', 'Prêt']],
    body: o.items.map((i) => [t(i.product), t(i.color ?? '—'), t(i.size ?? '—'), String(i.quantity), '']),
    didDrawCell: (data) => {
      if (data.section === 'body' && data.column.index === 4) {
        const s = 3.6
        doc
          .setDrawColor(...INK)
          .setLineWidth(0.35)
          .rect(data.cell.x + (data.cell.width - s) / 2, data.cell.y + (data.cell.height - s) / 2, s, s)
      }
    },
  })
  y = (doc as unknown as { lastAutoTable: { finalY: number } }).lastAutoTable.finalY + 4.5
  const n = pieces(o)
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(8.5)
    .setTextColor(...INK)
    .text(t(`${n} pièce${n > 1 ? 's' : ''}`), M, y)
  doc
    .setFont('helvetica', 'normal')
    .text(
      t(`Total ${money(o.total_fcfa)} · payé ${money(o.paid_fcfa)} · reste à encaisser ${money(o.balance_fcfa)}${courierFee(o) ? ` · livreur ${money(courierFee(o))}` : ''}`),
      W - M,
      y,
      { align: 'right' },
    )
  y += 3
  const note = (label: string, text: string, dash: boolean) => {
    const lines = doc.setFontSize(8.5).splitTextToSize(t(`${label} ${text}`), W - 2 * M - 6) as string[]
    const h = lines.length * 3.8 + 3
    doc.setDrawColor(...(dash ? INK : LINE)).setLineWidth(0.3)
    if (dash) doc.setLineDashPattern([1.2, 1], 0)
    doc.roundedRect(M, y + 1.5, W - 2 * M, h, 1.5, 1.5, 'S')
    doc.setLineDashPattern([], 0)
    doc.setTextColor(...INK).text(lines, M + 3, y + 5.2)
    y += h + 2
  }
  if (o.note) note('Note du client :', o.note, false)
  if (o.team_notes.length) note('Note de l’équipe :', o.team_notes.join(' · '), true)
  const foot = top + height - 8
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(8.5)
    .setTextColor(...INK)
  doc.text(t('Préparé par : ______________________'), M, foot)
  doc.text(t('Vérifié par : ______________________'), 108, foot)
}

function drawLabel(doc: Doc, o: PrintOrder, x: number, y: number, lg: { data: string; w: number; h: number } | null) {
  const w = 105 - 8
  const h = 148.5 - 8
  const p = 6
  x += 4
  y += 4
  doc.setDrawColor(229, 231, 235).setLineWidth(0.3).rect(x, y, w, h)
  let cy = y + p + 4
  if (lg) doc.addImage(lg.data, 'PNG', x + p, cy - 4, (lg.w / lg.h) * 6, 6)
  const n = pieces(o)
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(7.5)
    .setTextColor(...MUTED)
    .text(
      t(`${dateTime(o.created_at).slice(0, 10)} · ${n} article${n > 1 ? 's' : ''}`),
      x + p + (lg ? (lg.w / lg.h) * 6 + 2 : 0),
      cy,
    )
  cy += 11
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(25)
    .setTextColor(...INK)
    .text(o.number, x + p, cy)
  cy += 7
  doc
    .setFontSize(7.5)
    .setTextColor(...MUTED)
    .text(o.fulfillment === 'pickup' ? 'RETRAIT EN BOUTIQUE' : 'LIVRAISON', x + p, cy)
  cy += 7
  doc
    .setFontSize(15)
    .setTextColor(...INK)
    .text(t(o.customer), x + p, cy, { maxWidth: w - 2 * p })
  cy += 6.5
  doc.setFontSize(12).text(phone(o.phone), x + p, cy)
  cy += 7
  doc.setFontSize(10.5).text(t(place(o)), x + p, cy, { maxWidth: w - 2 * p })
  if (o.landmark && o.fulfillment === 'delivery') {
    const lines = doc
      .setFont('helvetica', 'normal')
      .setFontSize(9)
      .setTextColor(...MUTED)
      .splitTextToSize(t(o.landmark), w - 2 * p) as string[]
    doc.text(lines.slice(0, 3), x + p, cy + 5)
  }
  const paid = o.balance_fcfa === 0
  const by = y + h - p - 17
  const bw = w - 2 * p - 26
  doc.setDrawColor(...INK).setLineWidth(0.6)
  if (paid) doc.rect(x + p, by, bw, 17)
  else doc.setFillColor(...INK).rect(x + p, by, bw, 17, 'FD')
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(7)
    .setTextColor(...(paid ? INK : ([255, 255, 255] as [number, number, number])))
    .text(paid ? 'PAYÉ' : t('À ENCAISSER'), x + p + 3, by + 5)
  doc.setFontSize(16).text(money(paid ? (o.due_fcfa ?? o.total_fcfa) : o.balance_fcfa), x + p + 3, by + 13)
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(7.5)
    .setTextColor(...MUTED)
  if (courierFee(o)) doc.text(t(`Livraison ${money(courierFee(o))}`), x + w - p, by + 2.5, { align: 'right' })
  if (o.fulfillment === 'delivery') doc.text('Livreur', x + w - p, by + 7, { align: 'right' })
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(9)
    .setTextColor(...INK)
    .text(t(o.courier ?? '—'), x + w - p, by + 12, { align: 'right', maxWidth: 24 })
}

/** Construit le PDF des bons et/ou étiquettes. */
export async function buildPrintPdf(orders: PrintOrder[], kind: PrintKind): Promise<Blob> {
  const [{ jsPDF }, { autoTable }, lg] = await Promise.all([
    import('jspdf'),
    import('jspdf-autotable'),
    logo().catch(() => null),
  ])
  const doc = new jsPDF({ unit: 'mm', format: 'a4' })
  const { slipPages, labelPages } = layout(orders, kind)
  let first = true
  const newPage = () => {
    if (!first) doc.addPage()
    first = false
  }
  for (const pg of slipPages) {
    newPage()
    if (pg.length === 1 && pg[0]!.items.length > SLIP_MAX_ROWS) {
      drawSlip(doc, autoTable, pg[0]!, 0, 297, lg)
      continue
    }
    drawSlip(doc, autoTable, pg[0]!, 0, 148.5, lg)
    dashed(doc, 0, 148.5, 210, 148.5)
    doc.setFontSize(8).setTextColor(156, 163, 175).text('- - découper - -', 105, 147.3, { align: 'center' })
    if (pg[1]) drawSlip(doc, autoTable, pg[1], 148.5, 148.5, lg)
  }
  for (const pg of labelPages) {
    newPage()
    pg.forEach((o, i) => drawLabel(doc, o, (i % 2) * 105, Math.floor(i / 2) * 148.5, lg))
    dashed(doc, 105, 0, 105, 297)
    dashed(doc, 0, 148.5, 210, 148.5)
  }
  return doc.output('blob')
}

export const printFileName = (kind: PrintKind, orders: PrintOrder[]) =>
  `burkibuy-${kind === 'labels' ? 'etiquettes' : kind === 'both' ? 'bons-etiquettes' : 'bons'}-${
    orders.length === 1 ? orders[0]!.number : `${orders.length}-commandes`
  }`

/** Ouvre le PDF dans un onglet pour l'imprimer ; à défaut (fenêtre bloquée), le télécharge. */
export function openPdf(blob: Blob, name: string) {
  const url = URL.createObjectURL(blob)
  const win = window.open(url, '_blank')
  if (!win) download(blob, `${name}.pdf`)
  setTimeout(() => URL.revokeObjectURL(url), 60_000)
}
