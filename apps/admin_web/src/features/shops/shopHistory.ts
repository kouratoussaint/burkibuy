import type { IconName } from '../../ui/Icon'
import type { ShopHistoryItem } from './shopsApi'

/** Sens d'une couleur (planche Repères du lot C1). */
export type Tone = 'ok' | 'wait' | 'info' | 'bad' | 'mute'
const money = (n: number) => `${new Intl.NumberFormat('fr-FR').format(n).replace(/\s/g, '\u202f')}\u202fF`

/** Une entrée de l'historique : icône, sens, titre et détail. */
export function historyLine(h: ShopHistoryItem): { icon: IconName; tone: Tone; title: string; detail: string | null } {
  const d = (h.data ?? {}) as Record<string, unknown>
  const by = h.by ? `Par ${h.by}` : null
  switch (h.kind) {
    case 'opened':
      return { icon: 'shop', tone: 'ok', title: 'Boutique ouverte', detail: by }
    case 'status':
      return d.to === 'suspended'
        ? { icon: 'lock', tone: 'bad', title: 'Boutique suspendue', detail: by }
        : d.to === 'closed'
          ? { icon: 'x', tone: 'mute', title: 'Boutique fermée', detail: by }
          : { icon: 'check', tone: 'ok', title: 'Boutique rouverte', detail: by }
    case 'commission':
      return {
        icon: 'wallet',
        tone: 'info',
        title: d.commission_rate == null ? 'Commission : taux général' : `Commission propre : ${String(d.commission_rate).replace('.', ',')} %`,
        detail: by,
      }
    case 'cod':
      return { icon: 'truck', tone: 'info', title: d.cod_enabled ? 'Paiement à la livraison accepté' : 'Paiement à la livraison coupé', detail: by }
    case 'banner_removed':
      return { icon: 'x', tone: 'bad', title: 'Bannière retirée', detail: [d.reason, by].filter(Boolean).join(' ') || null }
    case 'carrier':
      return {
        icon: 'truck',
        tone: 'info',
        title: d.carrier === 'platform' ? 'Livrée par BurkiBuy' : d.carrier === 'seller' ? 'Livre elle-même' : 'Livraison : règle générale',
        detail: by,
      }
    case 'debt_blocked':
      return { icon: 'lock', tone: 'bad', title: `Bloquée : ${money(Number(d.debt ?? 0))} dus`, detail: null }
    case 'debt_reopened':
      return { icon: 'check', tone: 'ok', title: 'Rouverte, somme due réglée', detail: null }
    case 'badge_request':
      return { icon: 'shield', tone: 'wait', title: 'Vérification demandée', detail: null }
    case 'badge_approved':
      return { icon: 'shield', tone: 'ok', title: 'Vérification accordée', detail: by }
    case 'badge_rejected':
      return { icon: 'shield', tone: 'bad', title: 'Vérification refusée', detail: by }
    case 'payout_paid':
      return { icon: 'send', tone: 'ok', title: `Retrait envoyé : ${money(Number(d.amount_fcfa ?? 0))}`, detail: by }
    case 'settlement':
      return { icon: 'wallet', tone: 'ok', title: `Somme due réglée : ${money(Number(d.amount_fcfa ?? 0))}`, detail: by }
    default:
      return { icon: 'info', tone: 'mute', title: h.kind, detail: by }
  }
}
