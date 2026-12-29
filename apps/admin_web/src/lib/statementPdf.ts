import type { Statement } from '../features/shops/shopsApi'
import { download, INK, logo, MUTED, ORANGE, pdfMoney, RECEIPT_METHODS, spaces } from './exporter'
import { dayLabel, monthLabel, statementFilename, statementLines } from './statement'

const signed = (n: number) => (n < 0 ? `− ${pdfMoney(-n)}` : pdfMoney(n))

/** Relevé mensuel en PDF A4 (lot C3) : en-tête, totaux, résumé, commandes du mois, retraits. */
export async function downloadStatementPdf(s: Statement): Promise<void> {
  const [{ jsPDF }, { autoTable }, lg] = await Promise.all([import('jspdf'), import('jspdf-autotable'), logo().catch(() => null)])
  const doc = new jsPDF({ unit: 'mm', format: 'a4' })
  const pageW = doc.internal.pageSize.getWidth()
  if (lg) doc.addImage(lg.data, 'PNG', 14, 10, (14 * lg.w) / lg.h, 14)
  doc.setFont('helvetica', 'bold').setFontSize(16).setTextColor(...INK)
  doc.text(spaces(`Relevé de ${monthLabel(s.month)}`), pageW - 14, 16, { align: 'right' })
  doc.setFont('helvetica', 'normal').setFontSize(9).setTextColor(...MUTED)
  doc.text(spaces(`Du ${dayLabel(s.month)} au ${dayLabel(s.to)} · émis le ${dayLabel(s.issued_on)}`), pageW - 14, 22, { align: 'right' })
  doc.text('BURKIBUY · Ouagadougou · contact@burkibuy.com', 14, 30)

  doc.setFillColor(243, 244, 246).roundedRect(14, 34, pageW - 28, 14, 2, 2, 'F')
  doc.setFont('helvetica', 'bold').setFontSize(10).setTextColor(...INK)
  doc.text(spaces(s.shop.name), 18, 40)
  doc.setFont('helvetica', 'normal').setFontSize(9).setTextColor(...MUTED)
  doc.text(
    spaces([s.shop.owner, s.shop.phone, [s.shop.city, s.shop.district].filter(Boolean).join(', ')].filter(Boolean).join(' · ')),
    18,
    45,
  )

  const table = (startY: number, head: string[] | null, body: string[][], right: number[], boldLast = false) =>
    autoTable(doc, {
      startY,
      head: head ? [head] : undefined,
      body,
      theme: 'plain',
      styles: { font: 'helvetica', fontSize: 9, cellPadding: 2, textColor: INK, lineColor: [229, 231, 235], lineWidth: { bottom: 0.1 } },
      headStyles: { fillColor: [243, 244, 246], fontStyle: 'bold' },
      columnStyles: Object.fromEntries(right.map((i) => [i, { halign: 'right' as const }])),
      didParseCell: (h) => {
        if (boldLast && h.section === 'body' && h.row.index === body.length - 1) h.cell.styles.fontStyle = 'bold'
      },
    })
  const after = () => (doc as unknown as { lastAutoTable: { finalY: number } }).lastAutoTable.finalY
  const heading = (y: number, t: string) => {
    doc.setFont('helvetica', 'bold').setFontSize(11).setTextColor(...ORANGE)
    doc.text(t, 14, y)
  }

  heading(58, 'Résumé')
  table(61, null, statementLines(s).map((l) => [spaces(l.label), l.total ? pdfMoney(l.amount) : signed(l.amount)]), [1], true)

  heading(after() + 10, 'Commandes du mois')
  table(
    after() + 13,
    ['Commande', 'Date', 'Ventes', 'Livraison', 'Commission', 'Paiement'],
    s.orders.length
      ? s.orders.map((o) => [
          o.number,
          dayLabel(o.date),
          pdfMoney(o.sales_fcfa),
          pdfMoney(o.delivery_fcfa),
          pdfMoney(o.commission_fcfa),
          o.methods.map((m) => RECEIPT_METHODS[m] ?? m).join(', '),
        ])
      : [['Aucune vente ce mois-ci', '', '', '', '', '']],
    [2, 3, 4],
  )

  heading(after() + 10, 'Retraits envoyés')
  table(
    after() + 13,
    ['Retrait', 'Date', 'Moyen', 'Montant'],
    s.payouts.length
      ? s.payouts.map((p) => [p.number, dayLabel(p.date), RECEIPT_METHODS[p.method] ?? p.method, pdfMoney(p.amount_fcfa)])
      : [['Aucun retrait ce mois-ci', '', '', '']],
    [3],
  )

  const pageH = doc.internal.pageSize.getHeight()
  doc.setFont('helvetica', 'normal').setFontSize(8).setTextColor(...MUTED)
  doc.text(
    'Relevé établi à partir des commandes livrées et payées. Une question : contact@burkibuy.com ou WhatsApp 65 25 82 01. Développé par FasoSoft.',
    14,
    pageH - 10,
    { maxWidth: pageW - 28 },
  )
  download(doc.output('blob'), `${statementFilename(s)}.pdf`)
}
