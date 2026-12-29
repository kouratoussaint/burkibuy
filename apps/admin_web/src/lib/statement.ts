import type { Statement } from '../features/shops/shopsApi'

/**
 * Relevé mensuel du vendeur (lot C3, maquette C3-3-Releve) : mêmes lignes et même calcul que dans l'application.
 * Solde au début du mois, mouvements du mois, solde à la fin du mois (argent du vendeur, ou somme due à BurkiBuy).
 */
export interface StatementLine {
  label: string
  amount: number
  total?: boolean
}

const MONTHS = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre']

/** « novembre 2026 » pour « 2026-11-01 ». */
export function monthLabel(month: string): string {
  const [y, m] = month.split('-').map(Number)
  return `${MONTHS[(m ?? 1) - 1]} ${y}`
}

/** « 01/11/2026 » pour « 2026-11-01 » (ou une date et heure). */
export function dayLabel(date: string): string {
  const [y, m, d] = date.slice(0, 10).split('-')
  return `${d}/${m}/${y}`
}

/** Mouvement du mois : ce que le mois a ajouté (ou retiré) à l'argent du vendeur. */
export function monthMovement(s: Statement): number {
  const t = s.totals
  return (
    t.sales_fcfa + t.delivery_fcfa - t.commission_fcfa - t.cash_fcfa + t.returns_fcfa + t.settlements_fcfa + t.corrections_fcfa - t.payouts_fcfa
  )
}

export function statementLines(s: Statement): StatementLine[] {
  const t = s.totals
  const opening = s.balance_fcfa - monthMovement(s)
  const lines: StatementLine[] = [
    { label: `Solde au ${dayLabel(s.month)}`, amount: opening },
    { label: `Ventes livrées (${t.orders} commande${t.orders > 1 ? 's' : ''})`, amount: t.sales_fcfa },
    { label: 'Frais de livraison', amount: t.delivery_fcfa },
    { label: 'Commission BurkiBuy', amount: -t.commission_fcfa },
    { label: 'Espèces reçues par le vendeur (paiement à la livraison)', amount: -t.cash_fcfa },
  ]
  if (t.returns_fcfa !== 0) lines.push({ label: 'Retours remboursés', amount: t.returns_fcfa })
  if (t.settlements_fcfa !== 0) lines.push({ label: 'Sommes dues réglées à BurkiBuy', amount: t.settlements_fcfa })
  if (t.corrections_fcfa !== 0) lines.push({ label: 'Corrections', amount: t.corrections_fcfa })
  lines.push({ label: 'Retraits', amount: -t.payouts_fcfa })
  lines.push(
    s.balance_fcfa >= 0
      ? { label: `Argent du vendeur au ${dayLabel(s.to)}`, amount: s.balance_fcfa, total: true }
      : { label: `Somme due à BurkiBuy au ${dayLabel(s.to)}`, amount: -s.balance_fcfa, total: true },
  )
  return lines
}

export const statementFilename = (s: Statement) =>
  `burkibuy-releve-${s.shop.name.normalize('NFD').replace(/[^\w]+/g, '-').replace(/^-|-$/g, '').toLowerCase()}-${s.month.slice(0, 7)}`
