import { type Payout, WALLETS } from '../boutique/api'
import { dateTime, localPhone } from '../site/format'
import { INK, logo, MUTED, pdfMoney, spaces } from './exporter'

/** Reçu d'un retrait envoyé au vendeur, en PDF A5 (lot 4). */
export async function downloadPayoutReceipt(p: Payout, shop: string): Promise<void> {
  const [{ jsPDF }, lg] = await Promise.all([import('jspdf'), logo().catch(() => null)])
  const doc = new jsPDF({ unit: 'mm', format: 'a5' })
  const right = doc.internal.pageSize.getWidth() - 14
  if (lg) doc.addImage(lg.data, 'PNG', 14, 12, (14 * lg.w) / lg.h, 14)
  doc.setFont('helvetica', 'bold').setFontSize(16).setTextColor(...INK)
  doc.text('Reçu de retrait', 14, 42)
  doc.setFont('helvetica', 'normal').setFontSize(10).setTextColor(...MUTED)
  doc.text(p.number, 14, 48)
  doc.setFont('helvetica', 'bold').setFontSize(24).setTextColor(...INK)
  doc.text(pdfMoney(p.amount_fcfa), 14, 64)
  let y = 78
  const rows: [string, string | null | undefined][] = [
    ['Boutique', shop],
    ['Envoyé sur', `${WALLETS[p.method]}, ${localPhone(p.phone)}`],
    ['Au nom de', p.holder],
    ['Demandé le', dateTime(p.requested_at)],
    ['Envoyé le', p.decided_at && dateTime(p.decided_at)],
    ['Référence', p.reference],
  ]
  doc.setDrawColor(229, 231, 235).setFontSize(10)
  for (const [label, value] of rows) {
    if (!value) continue
    doc.line(14, y - 6, right, y - 6)
    doc.setFont('helvetica', 'normal').setTextColor(...MUTED).text(label, 14, y)
    doc.setFont('helvetica', 'bold').setTextColor(...INK).text(spaces(value), right, y, { align: 'right' })
    y += 10
  }
  doc.setFont('helvetica', 'normal').setFontSize(8).setTextColor(...MUTED)
  doc.text(spaces(`Document édité le ${dateTime(new Date().toISOString())} par BurkiBuy.`), 14, doc.internal.pageSize.getHeight() - 12)
  doc.save(`burkibuy-retrait-${p.number}.pdf`)
}
