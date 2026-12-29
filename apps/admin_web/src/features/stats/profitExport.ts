import { exportName, exportWorkbook, type ExportSpec } from '../../lib/exporter'
import { rangeLabel } from './statsApi'
import type { Profit } from './profitApi'

/** Export Excel de Statistiques › Gain de BurkiBuy (P2-B, lot C4) : un onglet par partie. */
export async function exportProfitExcel(pr: Profit): Promise<void> {
  const c = pr.current
  const p = pr.previous
  const period = rangeLabel(pr.from, pr.to)
  const summary: ExportSpec<[string, number | null, number | null]> = {
    title: 'Gain de BurkiBuy',
    subtitle: `${period} · comparaison : ${rangeLabel(pr.prev_from, pr.prev_to)}`,
    filename: exportName('gain-burkibuy'),
    columns: [
      { header: 'Chiffre', value: (r) => r[0], width: 34 },
      { header: 'Période', value: (r) => r[1], money: true },
      { header: 'Période précédente', value: (r) => r[2], money: true },
    ],
    rows: [
      ['Ventes des vendeurs', c.seller_sales_fcfa, p.seller_sales_fcfa],
      ['Commission sur les ventes des vendeurs', c.commission_fcfa, p.commission_fcfa],
      ['Ventes de la boutique BurkiBuy (livraison comprise)', c.sales_fcfa, p.sales_fcfa],
      ['dont frais de livraison (non comptés)', c.delivery_fees_fcfa, p.delivery_fees_fcfa],
      ['Ventes d’articles à coût connu', c.known_sales_fcfa, p.known_sales_fcfa],
      ['Ventes sans prix d’achat (hors calcul)', c.unknown_sales_fcfa, p.unknown_sales_fcfa],
      ['Coût des articles vendus', c.cost_fcfa, p.cost_fcfa],
      ['Marge de la boutique BurkiBuy', c.gross_margin_fcfa, p.gross_margin_fcfa],
      ['Dépenses', c.expenses_fcfa, p.expenses_fcfa],
      ['Gain de BurkiBuy', c.profit_fcfa, p.profit_fcfa],
    ],
  }
  const products: ExportSpec<Profit['current']['products'][number]> = {
    title: 'Articles',
    subtitle: period,
    filename: exportName('gain-articles'),
    columns: [
      { header: 'Article', value: (r) => r.name, width: 34 },
      { header: 'Pièces', value: (r) => r.pieces },
      { header: 'Ventes', value: (r) => r.sales_fcfa, money: true },
      { header: 'Marge', value: (r) => (r.unknown ? null : r.margin_fcfa), money: true },
      { header: 'Marge (%)', value: (r) => (r.unknown ? 'coût inconnu' : r.margin_pct) },
    ],
    rows: c.products,
  }
  const cats: ExportSpec<Profit['current']['by_category'][number]> = {
    title: 'Catégories',
    subtitle: period,
    filename: exportName('gain-categories'),
    columns: [
      { header: 'Catégorie', value: (r) => r.name, width: 28 },
      { header: 'Ventes', value: (r) => r.sales_fcfa, money: true },
      { header: 'Marge', value: (r) => r.margin_fcfa, money: true },
      { header: 'Marge (%)', value: (r) => r.margin_pct },
    ],
    rows: c.by_category,
  }
  const exp: ExportSpec<Profit['current']['expenses_by_category'][number]> = {
    title: 'Dépenses',
    subtitle: period,
    filename: exportName('gain-depenses'),
    columns: [
      { header: 'Catégorie', value: (r) => r.name, width: 28 },
      { header: 'Montant', value: (r) => r.amount_fcfa, money: true },
    ],
    rows: c.expenses_by_category,
    totals: true,
  }
  await exportWorkbook(exportName('gain-burkibuy'), [summary, products, cats, exp])
}
