import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Tableau de bord (lot 8.5) : RPC admin_dashboard. Montants absents sans stats.finance, stock sans stock.read. */
const schema = z.object({
  from: z.string(),
  to: z.string(),
  can_finance: z.boolean(),
  can_stock: z.boolean(),
  orders: z.object({
    placed: z.number(),
    cancelled: z.number(),
    handed_over: z.number(),
    by_status: z.record(z.string(), z.number()),
  }),
  to_handle: z.object({
    to_confirm: z.number(),
    to_prepare: z.number(),
    ready_for_pickup: z.number(),
    out_for_delivery: z.number(),
    delivery_failed: z.number(),
  }),
  finance: z
    .object({
      ordered_fcfa: z.number(),
      cashed_fcfa: z.number(),
      average_basket_fcfa: z.number(),
      outstanding_fcfa: z.number(),
      handed_over_unpaid_fcfa: z.number(),
      // Lot C1 : une définition par chiffre, la même sur les deux consoles.
      cashed_sellers_fcfa: z.number().default(0),
      for_sellers_fcfa: z.number().default(0),
      to_collect_orders: z.number().default(0),
      cod_upcoming_fcfa: z.number().default(0),
    })
    .nullable(),
  days: z.array(
    z.object({
      day: z.string(),
      orders: z.number(),
      ordered_fcfa: z.number().optional(),
      cashed_fcfa: z.number().optional(),
    }),
  ),
  top_products: z.array(
    z.object({ product_id: z.string(), name: z.string(), quantity: z.number(), amount_fcfa: z.number().optional() }),
  ),
  customers: z.object({ new: z.number(), buyers: z.number() }),
  stock_alerts: z
    .object({
      count: z.number(),
      items: z.array(
        z.object({
          product_name: z.string(),
          sku: z.string().nullable(),
          size: z.string().nullable(),
          color_name: z.string().nullable(),
          available: z.number(),
          threshold: z.number(),
        }),
      ),
    })
    .nullable(),
})
export type Dashboard = z.infer<typeof schema>

export async function getDashboard(from: string, to: string): Promise<Dashboard> {
  const { data, error } = await supabase.rpc('admin_dashboard', { p_from: from, p_to: to })
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}

export const iso = (d: Date) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`

export const dm = (isoDay: string) => `${isoDay.slice(8, 10)}/${isoDay.slice(5, 7)}`

/** Mêmes définitions que la migration 20261215380000 et l'écran Android. */
export const DEFINITIONS: readonly (readonly [string, string])[] = [
  ['Ventes', 'commandes non annulées de toutes les boutiques, à la date de la commande.'],
  ['Encaissé par BurkiBuy', 'mobile money vérifié par l’équipe et espèces reçues par un livreur de BurkiBuy, à la date de réception.'],
  ['Encaissé par les vendeurs', 'espèces reçues par les vendeurs à la livraison ou au retrait, à la date de réception.'],
  ['Pour les vendeurs', 'aujourd’hui : argent disponible des vendeurs et retraits demandés, pas encore envoyés.'],
  ['Reste à encaisser', 'aujourd’hui : commandes déjà livrées ou retirées, pas encore payées entièrement.'],
  ['À payer à la livraison', 'aujourd’hui : commandes en cours, pas encore remises, payées au livreur ou au vendeur.'],
  ['Stock bas', 'articles de la boutique BurkiBuy au seuil d’alerte ou en rupture ; les ruptures des vendeurs sont sur leur fiche.'],
  ['Encaissé par moyen', 'total d’« Encaissé par BurkiBuy » et d’« Encaissé par les vendeurs », par moyen de paiement.'],
  ['Commandes', 'commandes créées sur la période, annulées comprises.'],
  ['Panier moyen', 'ventes divisées par le nombre de commandes non annulées.'],
  ['Meilleures ventes', 'quantités des commandes non annulées de la période, par article.'],
  ['Nouveaux clients', 'comptes clients créés sur la période (équipe exclue).'],
  ['Clients acheteurs', 'clients ayant passé au moins une commande non annulée sur la période.'],
]

const reportSchema = z.array(
  z.object({
    number: z.string(),
    day: z.string(),
    customer: z.string(),
    status: z.string(),
    fulfillment: z.enum(['delivery', 'pickup']),
    total_fcfa: z.number(),
    ordered_fcfa: z.number(),
    paid_fcfa: z.number(),
    balance_fcfa: z.number(),
  }),
)
export type OrdersReport = z.infer<typeof reportSchema>

/** Rapport « commandé / encaissé » par commande (lot 8.6, stats.finance). */
export async function getOrdersReport(from: string, to: string): Promise<OrdersReport> {
  const { data, error } = await supabase.rpc('admin_orders_report', { p_from: from, p_to: to })
  if (error) throw new Error(toFrench(error))
  return reportSchema.parse(data)
}

/**
 * CSV pour Excel en français : séparateur « ; », BOM UTF-8, montants entiers sans séparateur de milliers,
 * ligne de totaux en fin de fichier.
 */
export function reportToCsv(rows: OrdersReport, statusLabel: (s: string) => string): string {
  const cell = (v: string | number) => {
    const s = String(v)
    return /[";\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s
  }
  const sum = (k: 'ordered_fcfa' | 'paid_fcfa' | 'balance_fcfa') => rows.reduce((a, r) => a + r[k], 0)
  const lines = [
    [
      'Commande',
      'Date',
      'Client',
      'Statut',
      'Mode',
      'Total (FCFA)',
      'Commandé (FCFA)',
      'Encaissé (FCFA)',
      'Reste à payer (FCFA)',
    ],
    ...rows.map((r) => [
      r.number,
      `${r.day.slice(8, 10)}/${r.day.slice(5, 7)}/${r.day.slice(0, 4)}`,
      r.customer,
      statusLabel(r.status),
      r.fulfillment === 'delivery' ? 'Livraison' : 'Retrait',
      r.total_fcfa,
      r.ordered_fcfa,
      r.paid_fcfa,
      r.balance_fcfa,
    ]),
    ['Total', '', '', '', '', '', sum('ordered_fcfa'), sum('paid_fcfa'), sum('balance_fcfa')],
  ]
  return '﻿' + lines.map((l) => l.map(cell).join(';')).join('\r\n') + '\r\n'
}
