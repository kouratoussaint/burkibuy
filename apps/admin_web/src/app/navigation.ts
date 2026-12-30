import type { IconName } from '../ui/Icon'

/** Compteur de travail affiché à côté d'une entrée du menu (lu dans console_overview / console_header). */
export type NavBadge = 'to_confirm' | 'proofs' | 'low_stock' | 'returns_open' | 'reports_open' | 'badges_pending' | 'brands_pending' | 'payouts_pending'

/** Entrée du menu de la console Web v3 (maquettes W3 validées le 16/12/2026). */
export interface NavItem {
  path: string
  label: string
  group: NavGroup
  icon: IconName
  /** Au moins une de ces permissions est requise pour afficher l'entrée. */
  anyOf: readonly string[]
  badge?: NavBadge
  /** Jalon de livraison si le module n'est pas encore disponible. */
  milestone?: string
  /** Page atteinte autrement que par le menu (ex. depuis Paramètres). */
  hidden?: boolean
}

export const NAV_GROUPS = ['Pilotage', 'Commandes', 'Place de marché', 'Catalogue', 'Vitrine', 'Administration'] as const
export type NavGroup = (typeof NAV_GROUPS)[number]

/**
 * Menu regroupé (lot C2, maquette C2-1-W-Menu validée le 29/12/2026) : mêmes groupes que le menu « Plus » de
 * l'application. Les outils d'atelier (production, fichiers de production, personnalisation, tarification) sont
 * retirés de la console ; leurs données restent en base.
 */
export const NAV_ITEMS: readonly NavItem[] = [
  {
    path: '/tableau-de-bord',
    label: 'Tableau de bord',
    group: 'Pilotage',
    icon: 'chart',
    anyOf: ['stats.read', 'orders.read'],
  },
  {
    path: '/statistiques',
    label: 'Statistiques',
    group: 'Pilotage',
    icon: 'star',
    anyOf: ['stats.read', 'orders.read'],
  },
  { path: '/depenses', label: 'Dépenses', group: 'Pilotage', icon: 'wallet', anyOf: ['expenses.manage'] },
  { path: '/commandes', label: 'Commandes', group: 'Commandes', icon: 'box', anyOf: ['orders.read'], badge: 'to_confirm' },
  {
    path: '/captures',
    label: 'Captures à vérifier',
    group: 'Commandes',
    icon: 'receipt',
    anyOf: ['payments.record'],
    badge: 'proofs',
  },
  {
    path: '/paiements',
    label: 'Encaissements et caisse',
    group: 'Commandes',
    icon: 'wallet',
    anyOf: ['payments.record', 'payments.void'],
  },
  {
    path: '/livraisons',
    label: 'Livraisons',
    group: 'Commandes',
    icon: 'truck',
    anyOf: ['deliveries.manage', 'orders.manage'],
  },
  { path: '/retours', label: 'Retours', group: 'Commandes', icon: 'ret', anyOf: ['orders.manage'], badge: 'returns_open' },
  { path: '/clients', label: 'Clients', group: 'Commandes', icon: 'users', anyOf: ['customers.read'] },
  { path: '/vendeurs', label: 'Boutiques', group: 'Place de marché', icon: 'shop', anyOf: ['shops.read'] },
  {
    path: '/retraits',
    label: 'Retraits et sommes dues',
    group: 'Place de marché',
    icon: 'send',
    anyOf: ['shops.payouts'],
    badge: 'payouts_pending',
  },
  {
    path: '/chiffres-boutiques',
    label: 'Chiffres par boutique',
    group: 'Place de marché',
    icon: 'chart',
    anyOf: ['shops.payouts', 'stats.finance'],
  },
  {
    path: '/signalements',
    label: 'Signalements',
    group: 'Place de marché',
    icon: 'flag',
    anyOf: ['shops.read'],
    badge: 'reports_open',
  },
  {
    path: '/badges',
    label: 'Demandes de vérification',
    group: 'Place de marché',
    icon: 'shield',
    anyOf: ['shops.verify'],
    badge: 'badges_pending',
  },
  { path: '/avis', label: 'Avis', group: 'Place de marché', icon: 'star', anyOf: ['catalog.manage'] },
  {
    path: '/catalogue/marques',
    label: 'Marques',
    group: 'Place de marché',
    icon: 'tag',
    anyOf: ['catalog.manage'],
    badge: 'brands_pending',
  },
  { path: '/catalogue', label: 'Articles', group: 'Catalogue', icon: 'bag', anyOf: ['catalog.manage'] },
  { path: '/stock', label: 'Stock', group: 'Catalogue', icon: 'stock', anyOf: ['stock.read'], badge: 'low_stock' },
  { path: '/fournisseurs', label: 'Fournisseurs', group: 'Catalogue', icon: 'truck', anyOf: ['stock.read'] },
  { path: '/guides-tailles', label: 'Guide des tailles', group: 'Catalogue', icon: 'ruler', anyOf: ['catalog.manage'] },
  {
    path: '/accueil-boutique',
    label: 'Accueil et bannières',
    group: 'Vitrine',
    icon: 'eye',
    anyOf: ['catalog.manage'],
  },
  { path: '/promotions', label: 'Promotions et codes', group: 'Vitrine', icon: 'tag', anyOf: ['catalog.manage'] },
  { path: '/notifications', label: 'Notifications', group: 'Vitrine', icon: 'bell', anyOf: ['notifications.manage'] },
  { path: '/utilisateurs', label: 'Équipe et rôles', group: 'Administration', icon: 'users', anyOf: ['users.manage', 'roles.manage'] },
  { path: '/parametres', label: 'Paramètres', group: 'Administration', icon: 'gear', anyOf: ['settings.manage'] },
  {
    path: '/textes-juridiques',
    label: 'Textes juridiques',
    group: 'Administration',
    icon: 'doc',
    anyOf: ['settings.manage'],
  },
  { path: '/journal', label: 'Journal des opérations', group: 'Administration', icon: 'list', anyOf: ['audit.read'] },
  // Lot C2 : de nouveau dans le menu, en bas d'Administration.
  { path: '/donnees-test', label: 'Données de test', group: 'Administration', icon: 'flask', anyOf: ['settings.manage'] },
]

/** Pages accessibles selon les permissions renvoyées par le serveur ; les modules pas encore livrés sont omis. */
export function allowedNavItems(permissions: ReadonlySet<string>): NavItem[] {
  return NAV_ITEMS.filter((item) => !item.milestone && item.anyOf.some((p) => permissions.has(p)))
}

/** Entrées affichées dans le menu (les pages rangées ailleurs, comme Données de test, n'y sont pas). */
export function visibleNavItems(permissions: ReadonlySet<string>): NavItem[] {
  return allowedNavItems(permissions).filter((item) => !item.hidden)
}

/** Menu regroupé par métier, dans l'ordre de NAV_GROUPS ; groupes vides omis. */
export function groupedNavItems(items: readonly NavItem[]): { group: NavGroup; items: NavItem[] }[] {
  return NAV_GROUPS.map((group) => ({ group, items: items.filter((i) => i.group === group) })).filter(
    (g) => g.items.length > 0,
  )
}

/** Entrée du menu correspondant à une adresse (la plus longue qui la préfixe), pour le titre et le fil d'Ariane. */
export function navItemFor(pathname: string): NavItem | undefined {
  let best: NavItem | undefined
  for (const item of NAV_ITEMS) {
    if (pathname === item.path || pathname.startsWith(`${item.path}/`)) {
      if (!best || item.path.length > best.path.length) best = item
    }
  }
  return best
}
