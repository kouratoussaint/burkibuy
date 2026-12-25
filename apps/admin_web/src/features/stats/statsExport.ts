import {
  download,
  exportName,
  exportWorkbook,
  INK,
  logo,
  MUTED,
  ORANGE,
  pdfMoney,
  type ExportSpec,
} from '../../lib/exporter'
import {
  basket,
  buildReport,
  DEFAULT_RULES,
  type ReportRules,
  cancelRate,
  DAYS,
  fmt,
  growth,
  heatGrid,
  methods,
  pct,
  rangeLabel,
  returningRate,
  SLOTS,
  trend,
  valuePerCustomer,
  type Stats,
  type Trend,
  profitTiles,
} from './statsApi'
import type { Profit } from './profitApi'

/** Parties exportables (cases à cocher de la feuille d'export Android, toutes cochées sur le Web). */
export const PARTS = {
  summary: 'Chiffres clés',
  series: 'Évolution',
  methods: 'Moyens de paiement',
  products: 'Articles et catégories',
  places: 'Remise et quartiers',
  customers: 'Clients',
  quality: 'Rapidité et qualité',
} as const
export type Part = keyof typeof PARTS

type Row = (string | number | null)[]
const sheet = (title: string, headers: string[], rows: Row[], money: number[] = []): ExportSpec<Row> => ({
  title,
  filename: '',
  columns: headers.map((h, i) => ({
    header: h,
    value: (r: Row) => r[i],
    money: money.includes(i),
    width: i === 0 ? 30 : 16,
  })),
  rows,
})

export function keyFigures(s: Stats): { label: string; cur: string | number; prev: string | number; t: Trend }[] {
  const c = s.current
  const p = s.previous
  const out: { label: string; cur: string | number; prev: string | number; t: Trend }[] = []
  if (s.can_finance) {
    out.push({
      label: 'Montant encaissé',
      cur: c.cashed_fcfa,
      prev: p.cashed_fcfa,
      t: trend(c.cashed_fcfa, p.cashed_fcfa),
    })
    out.push({
      label: 'Montant commandé',
      cur: c.ordered_fcfa,
      prev: p.ordered_fcfa,
      t: trend(c.ordered_fcfa, p.ordered_fcfa),
    })
    out.push({ label: 'Panier moyen', cur: basket(c), prev: basket(p), t: trend(basket(c), basket(p)) })
  }
  out.push({ label: 'Commandes', cur: c.orders, prev: p.orders, t: trend(c.orders, p.orders, 'diff') })
  out.push({
    label: 'Articles vendus',
    cur: c.items_sold,
    prev: p.items_sold,
    t: trend(c.items_sold, p.items_sold, 'diff'),
  })
  out.push({
    label: 'Taux d’annulation (%)',
    cur: cancelRate(c),
    prev: cancelRate(p),
    t: trend(cancelRate(c), cancelRate(p), 'pts', true),
  })
  out.push({
    label: 'Clients actifs',
    cur: c.active_customers,
    prev: p.active_customers,
    t: trend(c.active_customers, p.active_customers, 'diff'),
  })
  out.push({
    label: 'Nouveaux clients',
    cur: c.new_customers,
    prev: p.new_customers,
    t: trend(c.new_customers, p.new_customers, 'diff'),
  })
  out.push({
    label: 'Taux de réachat (%)',
    cur: returningRate(c),
    prev: returningRate(p),
    t: trend(returningRate(c), returningRate(p), 'pts'),
  })
  if (s.can_finance)
    out.push({
      label: 'Valeur par client',
      cur: valuePerCustomer(c),
      prev: valuePerCustomer(p),
      t: trend(valuePerCustomer(c), valuePerCustomer(p)),
    })
  out.push({
    label: 'Délai moyen de remise (jours)',
    cur: c.handover_days ?? '—',
    prev: p.handover_days ?? '—',
    t: trend(c.handover_days, p.handover_days, 'days', true),
  })
  out.push({
    label: 'Note moyenne des avis',
    cur: c.rating ?? '—',
    prev: p.rating ?? '—',
    t: trend(c.rating, p.rating, 'rating'),
  })
  return out
}

const periodLine = (s: Stats) => `${rangeLabel(s.from, s.to)} · comparé au ${rangeLabel(s.prev_from, s.prev_to)}`

export function statsSheets(s: Stats, parts: readonly Part[] = Object.keys(PARTS) as Part[]): ExportSpec<Row>[] {
  const has = (p: Part) => parts.includes(p)
  const out: ExportSpec<Row>[] = []
  if (has('summary')) {
    const k = keyFigures(s)
    out.push(
      sheet(
        'Chiffres clés',
        ['Indicateur', 'Période', 'Période précédente', 'Évolution'],
        [[`Période : ${periodLine(s)}`, null, null, null], ...k.map((x) => [x.label, x.cur, x.prev, x.t?.text ?? '—'])],
      ),
    )
  }
  if (has('series'))
    out.push(
      sheet(
        'Évolution',
        s.can_finance ? ['Date', 'Commandes', 'Commandé', 'Encaissé'] : ['Date', 'Commandes'],
        s.series.map((x) =>
          s.can_finance ? [x.at, x.orders, x.ordered_fcfa ?? 0, x.cashed_fcfa ?? 0] : [x.at, x.orders],
        ),
        [2, 3],
      ),
    )
  if (has('methods') && s.can_finance) {
    out.push(
      sheet(
        'Moyens de paiement',
        ['Moyen', 'Encaissé', 'Part (%)'],
        [
          ...methods(s).map((m) => [m.label, m.amount, m.share]),
          ['Reste à encaisser', s.outstanding_fcfa ?? 0, null],
          ['dont commandes déjà remises', s.handed_over_unpaid_fcfa ?? 0, null],
        ],
        [1],
      ),
    )
  }
  if (has('products')) {
    const totalQ = s.by_category.reduce((a, x) => a + x.quantity, 0)
    out.push(
      sheet(
        'Catégories',
        s.can_finance ? ['Catégorie', 'Pièces', 'Part (%)', 'Commandé'] : ['Catégorie', 'Pièces', 'Part (%)'],
        s.by_category.map((c) => [
          c.name,
          c.quantity,
          pct(c.quantity, totalQ),
          ...(s.can_finance ? [c.amount_fcfa ?? 0] : []),
        ]),
        [3],
      ),
    )
    out.push(
      sheet(
        'Articles',
        s.can_finance
          ? ['Article', 'Pièces', 'Commandé', 'Pièces période précédente', 'Évolution (%)']
          : ['Article', 'Pièces', 'Pièces période précédente', 'Évolution (%)'],
        s.top_products.map((t) => [
          t.name,
          t.quantity,
          ...(s.can_finance ? [t.amount_fcfa ?? 0] : []),
          t.previous_quantity,
          growth(t.quantity, t.previous_quantity),
        ]),
        s.can_finance ? [2] : [],
      ),
    )
  }
  if (has('places')) {
    const total = s.fulfillment.delivery + s.fulfillment.pickup
    out.push(
      sheet(
        'Remise et quartiers',
        ['Mode ou quartier', 'Commandes', 'Part (%)'],
        [
          ['Livraison', s.fulfillment.delivery, pct(s.fulfillment.delivery, total)],
          ['Retrait', s.fulfillment.pickup, pct(s.fulfillment.pickup, total)],
          ...s.districts.map((d) => [`Quartier : ${d.name}`, d.orders, pct(d.orders, s.fulfillment.delivery)]),
        ],
      ),
    )
  }
  if (has('customers')) {
    const c = s.current
    out.push(
      sheet(
        'Clients',
        ['Indicateur', 'Valeur'],
        [
          ['Clients actifs', c.active_customers],
          ['Avec compte', c.active_customers - c.guest_customers],
          ['Invités (sans compte)', c.guest_customers],
          ['Nouveaux clients (1re commande)', c.new_customers],
          ['Clients fidèles (2 commandes et +)', c.returning_customers],
          ['Taux de réachat (%)', returningRate(c)],
          ['Délai moyen entre deux commandes (jours)', s.habits.days_between_orders ?? null],
          ['Commandes par client actif', s.habits.orders_per_customer ?? null],
          ...(s.can_finance
            ? ([
                ['Valeur par client (F)', valuePerCustomer(c)],
                ['Panier moyen nouveau client (F)', s.habits.basket_new_fcfa ?? null],
                ['Panier moyen client fidèle (F)', s.habits.basket_returning_fcfa ?? null],
              ] as Row[])
            : []),
          ['Clients ayant laissé un avis', c.reviewers],
          ...s.new_by_week.map((w) => [`Nouveaux clients, semaine du ${w.week}`, w.customers] as Row),
        ],
      ),
    )
    if (s.top_customers)
      out.push(
        sheet(
          'Meilleurs clients',
          s.can_finance ? ['Client', 'Commandes', 'Commandé'] : ['Client', 'Commandes'],
          s.top_customers.map((t) => [t.name, t.orders, ...(s.can_finance ? [t.amount_fcfa ?? 0] : [])]),
          [2],
        ),
      )
    if (s.to_relaunch)
      out.push(
        sheet(
          'À relancer',
          ['Client', 'WhatsApp', 'Jours sans commande', 'Commandes'],
          s.to_relaunch.map((t) => [t.name, t.whatsapp, t.days, t.orders]),
        ),
      )
    if (s.dues)
      out.push(
        sheet(
          'Reste à payer',
          ['Client', 'Commande', 'Reste'],
          s.dues.map((d) => [d.name, d.number, d.balance_fcfa]),
          [2],
        ),
      )
  }
  if (has('quality')) {
    const c = s.current
    out.push(
      sheet(
        'Rapidité et qualité',
        ['Indicateur', 'Valeur'],
        [
          ['Reçue → confirmée (minutes)', c.confirm_minutes ?? null],
          ['Commande → remise (jours)', c.handover_days ?? null],
          [
            'Captures vérifiées en moins d’1 h (%)',
            c.proofs_reviewed > 0 ? pct(c.proofs_fast, c.proofs_reviewed) : null,
          ],
          ['Annulations', c.cancelled],
          ['Motif le plus fréquent', s.cancel_reason],
          ['Demandes de retour', c.returns],
          ['Note moyenne des avis', c.rating ?? null],
          ['Avis publiés', c.reviews],
        ],
      ),
    )
    const g = heatGrid(s)
    out.push(
      sheet(
        'Jours et heures',
        ['Tranche', ...DAYS],
        SLOTS.map((sl, r) => [sl.title, ...g[r]!]),
      ),
    )
  }
  return out
}

export async function exportStatsExcel(s: Stats, parts?: readonly Part[]): Promise<void> {
  await exportWorkbook(exportName('statistiques'), statsSheets(s, parts))
}

// ------------------------------------------------------------------------------------------------ Rapport PDF
/** Police PDF standard (WinAnsi) : on remplace les caractères qu'elle ne sait pas tracer. */
const t = (x: string) =>
  x
    .replace(/[\u00a0\u202f]/g, ' ')
    .replace(/−/g, '-')
    .replace(/→/g, '>')
const GREEN: [number, number, number] = [5, 150, 105]
const RED: [number, number, number] = [220, 38, 38]

export async function statsReportPdf(
  s: Stats,
  periodName: string,
  author: string | null,
  rules: ReportRules = DEFAULT_RULES,
  profit: Profit | null = null,
): Promise<void> {
  const [{ jsPDF }, { autoTable }, lg] = await Promise.all([
    import('jspdf'),
    import('jspdf-autotable'),
    logo().catch(() => null),
  ])
  const r = buildReport(s, periodName, rules, profit)
  const doc = new jsPDF({ unit: 'mm', format: 'a4' })
  const W = doc.internal.pageSize.getWidth()
  const H = doc.internal.pageSize.getHeight()
  const M = 16
  doc.setFillColor(...ORANGE).rect(0, 0, W, 4, 'F')
  if (lg) doc.addImage(lg.data, 'PNG', M, 10, (14 * lg.w) / lg.h, 14)
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(8.5)
    .setTextColor(...MUTED)
  doc.text(`Édité le ${new Date().toLocaleDateString('fr-FR')}`, W - M, 14, { align: 'right' })
  if (author) doc.text(t(`par ${author}`), W - M, 18.5, { align: 'right' })
  doc.text(t(`Rapport de la boutique · ${rangeLabel(s.from, s.to)}`), M, 32)
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(17)
    .setTextColor(...INK)
  const head = doc.splitTextToSize(t(r.headline), W - 2 * M) as string[]
  doc.text(head, M, 40)
  let y = 40 + head.length * 7
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(9)
    .setTextColor(...MUTED)
  const sum = doc.splitTextToSize(t(r.summary), W - 2 * M) as string[]
  doc.text(sum, M, y - 1)
  y += sum.length * 4 + 3

  // Huit chiffres clés
  const c = s.current
  const p = s.previous
  const tiles: [string, string, Trend][] = s.can_finance
    ? [
        ['Encaissé', pdfMoney(c.cashed_fcfa), trend(c.cashed_fcfa, p.cashed_fcfa)],
        ['Commandé', pdfMoney(c.ordered_fcfa), trend(c.ordered_fcfa, p.ordered_fcfa)],
        ['Commandes', fmt(c.orders), trend(c.orders, p.orders, 'diff')],
        ['Clients actifs', fmt(c.active_customers), trend(c.active_customers, p.active_customers, 'diff')],
        ['Panier moyen', pdfMoney(basket(c)), trend(basket(c), basket(p))],
        ['Annulations', `${cancelRate(c)} %`, trend(cancelRate(c), cancelRate(p), 'pts', true)],
        [
          'Délai de remise',
          c.handover_days != null ? `${fmt(c.handover_days, 1)} j` : '—',
          trend(c.handover_days, p.handover_days, 'days', true),
        ],
        ['Note des avis', c.rating != null ? `${fmt(c.rating, 1)} / 5` : '—', trend(c.rating, p.rating, 'rating')],
      ]
    : [
        ['Commandes', fmt(c.orders), trend(c.orders, p.orders, 'diff')],
        ['Articles vendus', fmt(c.items_sold), trend(c.items_sold, p.items_sold, 'diff')],
        ['Clients actifs', fmt(c.active_customers), trend(c.active_customers, p.active_customers, 'diff')],
        ['Nouveaux clients', fmt(c.new_customers), trend(c.new_customers, p.new_customers, 'diff')],
        ['Taux de réachat', `${returningRate(c)} %`, trend(returningRate(c), returningRate(p), 'pts')],
        ['Annulations', `${cancelRate(c)} %`, trend(cancelRate(c), cancelRate(p), 'pts', true)],
        [
          'Délai de remise',
          c.handover_days != null ? `${fmt(c.handover_days, 1)} j` : '—',
          trend(c.handover_days, p.handover_days, 'days', true),
        ],
        ['Note des avis', c.rating != null ? `${fmt(c.rating, 1)} / 5` : '—', trend(c.rating, p.rating, 'rating')],
      ]
  tiles.push(...profitTiles(profit))
  const tw = (W - 2 * M - 3 * 3) / 4
  tiles.forEach(([label, value, tr], i) => {
    const x = M + (i % 4) * (tw + 3)
    const ty = y + Math.floor(i / 4) * 21
    doc.setDrawColor(229, 231, 235).setLineWidth(0.25).roundedRect(x, ty, tw, 18, 2, 2, 'S')
    doc
      .setFont('helvetica', 'normal')
      .setFontSize(7.5)
      .setTextColor(...MUTED)
      .text(t(label), x + 3, ty + 5)
    doc
      .setFont('helvetica', 'bold')
      .setFontSize(12)
      .setTextColor(...INK)
      .text(t(value), x + 3, ty + 11.5)
    if (tr) {
      doc.setFontSize(7.5).setTextColor(...(tr.good ? GREEN : RED))
      doc.text(t(tr.text), x + 3, ty + 15.8)
    }
  })
  y += Math.ceil(tiles.length / 4) * 21 + 3

  // Points forts / à surveiller
  const bw = (W - 2 * M - 4) / 2
  const lines = (items: string[]) => items.map((x) => doc.splitTextToSize(t(x), bw - 11) as string[])
  doc.setFont('helvetica', 'normal').setFontSize(8.5)
  const sL = lines(r.strengths.length ? r.strengths : ['Rien de marquant sur cette période.'])
  const wL = lines(r.watch.length ? r.watch : ['Rien à signaler.'])
  const hOf = (ls: string[][]) => 11 + ls.reduce((a, l) => a + l.length * 3.8 + 1.6, 0)
  const bh = Math.max(hOf(sL), hOf(wL))
  const box = (
    x: number,
    title: string,
    fill: [number, number, number],
    dot: [number, number, number],
    ls: string[][],
  ) => {
    doc.setFillColor(...fill).roundedRect(x, y, bw, bh, 2.5, 2.5, 'F')
    doc
      .setFont('helvetica', 'bold')
      .setFontSize(9.5)
      .setTextColor(...INK)
      .text(title, x + 4, y + 6.5)
    doc.setFont('helvetica', 'normal').setFontSize(8.5)
    let ly = y + 12
    for (const l of ls) {
      doc.setFillColor(...dot).circle(x + 5, ly - 1.1, 0.9, 'F')
      doc.setTextColor(...INK).text(l, x + 8, ly)
      ly += l.length * 3.8 + 1.6
    }
  }
  box(M, 'Points forts', [220, 247, 236], GREEN, sL)
  box(M + bw + 4, 'À surveiller', [254, 243, 199], [217, 119, 6], wL)
  y += bh + 8

  // Graphique commandé / encaissé + « en bref »
  const cw = (W - 2 * M) * 0.56
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(9.5)
    .setTextColor(...INK)
  doc.text(s.can_finance ? 'Commandé et encaissé' : 'Commandes', M, y)
  const gx = M
  const gy = y + 4
  const gh = 38
  const vals = s.series.map((x) => (s.can_finance ? [x.ordered_fcfa ?? 0, x.cashed_fcfa ?? 0] : [x.orders, x.orders]))
  const max = Math.max(1, ...vals.flat())
  const n = Math.max(1, s.series.length - 1)
  const px = (i: number) => gx + (i / n) * cw
  const py = (v: number) => gy + gh - (v / max) * gh
  doc.setDrawColor(229, 231, 235).setLineWidth(0.2)
  for (let k = 0; k <= 2; k++) doc.line(gx, gy + (gh * k) / 2, gx + cw, gy + (gh * k) / 2)
  const draw = (idx: 0 | 1, color: [number, number, number]) => {
    doc.setDrawColor(...color).setLineWidth(0.6)
    for (let i = 1; i < vals.length; i++) doc.line(px(i - 1), py(vals[i - 1]![idx]!), px(i), py(vals[i]![idx]!))
  }
  if (vals.length === 1) {
    doc.setFillColor(...ORANGE).circle(px(0), py(vals[0]![0]!), 0.8, 'F')
  } else {
    draw(0, ORANGE)
    if (s.can_finance) draw(1, INK)
  }
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(6.5)
    .setTextColor(...MUTED)
  const step = Math.max(1, Math.ceil(s.series.length / 6))
  s.series.forEach((x, i) => {
    if (i % step === 0) doc.text(`${x.at.slice(8, 10)}/${x.at.slice(5, 7)}`, px(i), gy + gh + 4, { align: 'center' })
  })
  if (s.can_finance) {
    doc.setFillColor(...ORANGE).rect(gx, gy + gh + 7, 3, 1.2, 'F')
    doc.text('Commandé', gx + 4.5, gy + gh + 8)
    doc.setFillColor(...INK).rect(gx + 22, gy + gh + 7, 3, 1.2, 'F')
    doc.text('Encaissé', gx + 26.5, gy + gh + 8)
  }

  const bx = M + cw + 8
  const bwid = W - M - bx
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(9.5)
    .setTextColor(...INK)
    .text('En bref', bx, y)
  let by = y + 6
  for (const [k, v] of r.brief) {
    doc
      .setFont('helvetica', 'normal')
      .setFontSize(8.5)
      .setTextColor(...MUTED)
      .text(t(k), bx, by)
    doc
      .setFont('helvetica', 'bold')
      .setTextColor(...INK)
      .text(t(v), bx + bwid, by, { align: 'right', maxWidth: bwid - 30 })
    doc
      .setDrawColor(238, 240, 243)
      .setLineWidth(0.2)
      .line(bx, by + 2.2, bx + bwid, by + 2.2)
    by += 7
  }

  // Page 2 : détail
  doc.addPage()
  doc.setFillColor(...ORANGE).rect(0, 0, W, 4, 'F')
  doc
    .setFont('helvetica', 'bold')
    .setFontSize(13)
    .setTextColor(...INK)
    .text('Détail de la période', M, 16)
  doc
    .setFont('helvetica', 'normal')
    .setFontSize(8.5)
    .setTextColor(...MUTED)
    .text(t(periodLine(s)), M, 21.5)
  const table = (title: string, headers: string[], body: (string | number)[][], right: number[]) => {
    if (body.length === 0) return
    const last = (doc as unknown as { lastAutoTable?: { finalY: number } }).lastAutoTable
    const start = last ? last.finalY + 10 : 34
    doc
      .setFont('helvetica', 'bold')
      .setFontSize(10)
      .setTextColor(...INK)
      .text(t(title), M, start - 2)
    autoTable(doc, {
      startY: start,
      head: [headers.map(t)],
      body: body.map((row) => row.map((v) => t(String(v)))),
      styles: { font: 'helvetica', fontSize: 8.5, cellPadding: 1.8, textColor: INK },
      headStyles: { fillColor: ORANGE, textColor: [255, 255, 255], fontStyle: 'bold' },
      alternateRowStyles: { fillColor: [249, 250, 251] },
      columnStyles: Object.fromEntries(right.map((i) => [i, { halign: 'right' as const }])),
      margin: { left: M, right: M, bottom: 16 },
    })
  }
  table(
    'Articles',
    s.can_finance ? ['Article', 'Pièces', 'Commandé', 'Évol.'] : ['Article', 'Pièces', 'Évol.'],
    s.top_products.map((x) => {
      const g = growth(x.quantity, x.previous_quantity)
      return [
        x.name,
        x.quantity,
        ...(s.can_finance ? [pdfMoney(x.amount_fcfa ?? 0)] : []),
        g == null ? 'nouveau' : `${g > 0 ? '+' : ''}${g} %`,
      ]
    }),
    s.can_finance ? [1, 2, 3] : [1, 2],
  )
  const totalQ = s.by_category.reduce((a, x) => a + x.quantity, 0)
  table(
    'Ventes par catégorie',
    s.can_finance ? ['Catégorie', 'Pièces', 'Part', 'Commandé'] : ['Catégorie', 'Pièces', 'Part'],
    s.by_category.map((x) => [
      x.name,
      x.quantity,
      `${pct(x.quantity, totalQ)} %`,
      ...(s.can_finance ? [pdfMoney(x.amount_fcfa ?? 0)] : []),
    ]),
    [1, 2, 3],
  )
  if (s.can_finance)
    table(
      'Encaissé par moyen',
      ['Moyen', 'Encaissé', 'Part'],
      methods(s).map((m) => [m.label, pdfMoney(m.amount), `${m.share} %`]),
      [1, 2],
    )
  if (s.top_customers)
    table(
      'Meilleurs clients',
      s.can_finance ? ['Client', 'Commandes', 'Commandé'] : ['Client', 'Commandes'],
      s.top_customers.map((x) => [x.name, x.orders, ...(s.can_finance ? [pdfMoney(x.amount_fcfa ?? 0)] : [])]),
      [1, 2],
    )
  table(
    'Rapidité et qualité',
    ['Indicateur', 'Valeur'],
    [
      ['Reçue > confirmée', c.confirm_minutes != null ? `${fmt(c.confirm_minutes)} min` : '—'],
      ['Commande > remise', c.handover_days != null ? `${fmt(c.handover_days, 1)} jour` : '—'],
      ['Captures vérifiées en moins d’1 h', c.proofs_reviewed > 0 ? `${pct(c.proofs_fast, c.proofs_reviewed)} %` : '—'],
      ['Annulations', `${c.cancelled}${s.cancel_reason ? ` · ${s.cancel_reason}` : ''}`],
      ['Demandes de retour', c.returns],
      ['Note moyenne des avis', c.rating != null ? `${fmt(c.rating, 1)} / 5 · ${c.reviews} avis` : '—'],
    ],
    [1],
  )

  const pages = doc.getNumberOfPages()
  for (let pg = 1; pg <= pages; pg++) {
    doc.setPage(pg)
    doc
      .setDrawColor(229, 231, 235)
      .setLineWidth(0.2)
      .line(M, H - 13, W - M, H - 13)
    doc
      .setFont('helvetica', 'normal')
      .setFontSize(7.5)
      .setTextColor(...MUTED)
    doc.text('BurkiBuy · Rapport de la boutique', M, H - 8)
    doc.text(`Page ${pg} / ${pages}`, W - M, H - 8, { align: 'right' })
  }
  download(doc.output('blob'), `${exportName('rapport')}.pdf`)
}
