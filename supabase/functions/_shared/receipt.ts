// Reçu d'encaissement PDF (D66), partagé : la console Web le télécharge, l'expéditeur des e-mails (Deno, admin-mailer)
// le joint à l'e-mail « Paiement reçu » (D96). Sans dépendance : jsPDF et jspdf-autotable sont passés par l'appelant.
// Logo : version fond blanc reçue le 13/12/2026 (D67), fichier tel quel.

// eslint-disable-next-line @typescript-eslint/no-explicit-any
type Doc = any
// eslint-disable-next-line @typescript-eslint/no-explicit-any
type JsPdf = new (options: { unit: 'mm'; format: 'a5' }) => any
// eslint-disable-next-line @typescript-eslint/no-explicit-any
type AutoTable = (doc: any, options: any) => unknown
/** Image du logo : données (base64 ou octets) et dimensions en pixels. */
export interface ReceiptLogo {
  data: string | Uint8Array
  w: number
  h: number
}

export const ORANGE: [number, number, number] = [48, 110, 53]
export const INK: [number, number, number] = [17, 24, 39]
export const MUTED: [number, number, number] = [75, 85, 99]
export const spaces = (s: string) => s.replace(/[\u202F\u00A0]/g, ' ')
export const pdfMoney = (n: number) => `${spaces(new Intl.NumberFormat('fr-FR').format(n))} F`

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
    /** Sans la livraison, payée en espèces au livreur (B87) ; absent : le total. */
    due_fcfa?: number
    delivery_apart?: boolean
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

/** Reçu d'encaissement au format A5 (même présentation que le reçu de l'application). [now] : date d'édition. */
export function drawReceipt(
  jsPDF: JsPdf,
  autoTable: AutoTable,
  r: ReceiptData,
  lg: ReceiptLogo | null,
  now = new Date(),
): Doc {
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
      ...(r.order.fulfillment === 'delivery' ? [r.order.delivery_fee_fcfa === 0 ? ['Livraison', '', 'Gratuite'] : [r.order.delivery_apart ? 'Livraison, en espèces au livreur' : 'Livraison', '', pdfMoney(r.order.delivery_fee_fcfa)]] : []),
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
  const end = (doc.lastAutoTable as { finalY: number }).finalY + 6
  const rest = Math.max((r.order.due_fcfa ?? r.order.total_fcfa) - r.paid_at_receipt_fcfa, 0)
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
  doc.text(`Édité le ${now.toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })}`, W / 2, H - 7, {
    align: 'center',
  })
  return doc
}

/** Lignes d'en-tête du reçu : nom et téléphones, adresse, RCCM et IFU ; une ligne vide est omise (lot F2). */
export function receiptShopLines(shop: {
  name: string
  whatsapp?: string | null
  phone?: string | null
  email?: string | null
  address?: string | null
  city?: string | null
  rccm?: string | null
  ifu?: string | null
}): string[] {
  const join = (...parts: (string | null | undefined | false)[]) => parts.filter(Boolean).join(' · ')
  return [
    join(shop.name, shop.phone && `Tél. ${shop.phone}`, shop.whatsapp && `WhatsApp ${shop.whatsapp}`),
    join(shop.email),
    join(shop.address, shop.city),
    join(shop.rccm && `RCCM ${shop.rccm}`, shop.ifu && `IFU ${shop.ifu}`),
  ].filter((l) => l !== '')
}
