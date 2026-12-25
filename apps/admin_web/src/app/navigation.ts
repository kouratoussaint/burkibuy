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

export const NAV_GROUPS = ['Pilotage', 'Place de marché', 'Ventes', 'Catalogue', 'Boutique', 'Administration'] as const
export type NavGroup = (typeof NAV_GROUPS)[number]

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
    icon: 'spark',
    anyOf: ['stats.read', 'orders.read'],
  },
  { path: '/depenses', label: 'Dépenses', group: 'Pilotage', icon: 'wallet', anyOf: ['expenses.manage'] },
  { path: '/vendeurs', label: 'Vendeurs', group: 'Place de marché', icon: 'bag', anyOf: ['shops.read'] },
  {
    path: '/signalements',
    label: 'Signalements',
    group: 'Place de marché',
    icon: 'bell',
    anyOf: ['shops.read'],
    badge: 'reports_open',
  },
  {
    path: '/badges',
    label: 'Demandes de badge',
    group: 'Place de marché',
    icon: 'shield',
    anyOf: ['shops.verify'],
    badge: 'badges_pending',
  },
  {
    path: '/versements',
    label: 'Versements',
    group: 'Place de marché',
    icon: 'wallet',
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
  { path: '/commandes', label: 'Commandes', group: 'Ventes', icon: 'box', anyOf: ['orders.read'], badge: 'to_confirm' },
  {
    path: '/paiements',
    label: 'Paiements',
    group: 'Ventes',
    icon: 'wallet',
    anyOf: ['payments.record', 'payments.void'],
    badge: 'proofs',
  },
  {
    path: '/livraisons',
    label: 'Livraisons',
    group: 'Ventes',
    icon: 'truck',
    anyOf: ['deliveries.manage', 'orders.manage'],
  },
  { path: '/retours', label: 'Retours', group: 'Ventes', icon: 'ret', anyOf: ['orders.manage'], badge: 'returns_open' },
  { path: '/clients', label: 'Clients', group: 'Ventes', icon: 'users', anyOf: ['customers.read'] },
  {
    path: '/production',
    label: 'Production',
    group: 'Ventes',
    icon: 'shirt',
    anyOf: ['production.read'],
    milestone: 'J8',
  },
  { path: '/catalogue', label: 'Articles', group: 'Catalogue', icon: 'shirt', anyOf: ['catalog.manage'] },
  { path: '/catalogue/marques', label: 'Marques', group: 'Catalogue', icon: 'tag', anyOf: ['catalog.manage'], badge: 'brands_pending' },
  { path: '/stock', label: 'Stock', group: 'Catalogue', icon: 'grid', anyOf: ['stock.read'], badge: 'low_stock' },
  { path: '/fournisseurs', label: 'Fournisseurs', group: 'Catalogue', icon: 'truck', anyOf: ['stock.read'] },
  { path: '/avis', label: 'Avis', group: 'Catalogue', icon: 'star', anyOf: ['catalog.manage'] },
  { path: '/guides-tailles', label: 'Guides des tailles', group: 'Catalogue', icon: 'list', anyOf: ['catalog.manage'] },
  {
    path: '/personnalisation',
    label: 'Personnalisation',
    group: 'Catalogue',
    icon: 'palette',
    anyOf: ['zones.manage', 'templates.manage'],
  },
  {
    path: '/tarification',
    label: 'Tarification',
    group: 'Catalogue',
    icon: 'tag',
    anyOf: ['pricing.read', 'pricing.manage'],
  },
  {
    path: '/accueil-boutique',
    label: 'Accueil et bannières',
    group: 'Boutique',
    icon: 'layout',
    anyOf: ['catalog.manage'],
  },
  { path: '/promotions', label: 'Promotions et codes', group: 'Boutique', icon: 'tag', anyOf: ['catalog.manage'] },
  { path: '/notifications', label: 'Notifications', group: 'Boutique', icon: 'bell', anyOf: ['notifications.manage'] },
  { path: '/utilisateurs', label: 'Équipe et rôles', group: 'Administration', icon: 'user', anyOf: ['users.manage', 'roles.manage'] },
  {
    path: '/statistiques',
    label: 'Statistiques & Rapports',
    group: 'Pilotage',
    icon: 'chart',
    anyOf: ['stats.read'],
    milestone: 'J7',
  },
  {
    path: '/fichiers',
    label: 'Fichiers de production',
    group: 'Ventes',
    icon: 'doc',
    anyOf: ['production.files'],
    milestone: 'J8',
  },
  { path: '/parametres', label: 'Paramètres', group: 'Administration', icon: 'gear', anyOf: ['settings.manage'] },
  {
    path: '/textes-juridiques',
    label: 'Textes juridiques',
    group: 'Administration',
    icon: 'doc',
    anyOf: ['settings.manage'],
  },
  { path: '/journal', label: 'Journal des opérations', group: 'Administration', icon: 'list', anyOf: ['audit.read'] },
  // Rangée dans Paramètres (maquette W3) : la page reste, le menu ne la montre plus.
  {
    path: '/donnees-test',
    label: 'Données de test',
    group: 'Administration',
    icon: 'flask',
    anyOf: ['settings.manage'],
    hidden: true,
  },
]

/** Modules liés à la personnalisation, masqués tant qu'elle est en pause (D20). */
/** Tarification : règles de prix des devis de personnalisation (lot 6.x), inutiles pour la boutique (16/12/2026). */
export const PERSONALIZATION_PATHS: readonly string[] = ['/personnalisation', '/tarification']

/**
 * Pages accessibles selon les permissions renvoyées par le serveur. Les modules pas encore livrés et, tant que la
 * personnalisation est en pause, ceux qui la concernent ne sont pas proposés (boutique d'abord, D20).
 */
export function allowedNavItems(
  permissions: ReadonlySet<string>,
  options: { personalization?: boolean } = {},
): NavItem[] {
  return NAV_ITEMS.filter(
    (item) =>
      !item.milestone &&
      (options.personalization || !PERSONALIZATION_PATHS.includes(item.path)) &&
      item.anyOf.some((p) => permissions.has(p)),
  )
}

/** Entrées affichées dans le menu (les pages rangées ailleurs, comme Données de test, n'y sont pas). */
export function visibleNavItems(
  permissions: ReadonlySet<string>,
  options: { personalization?: boolean } = {},
): NavItem[] {
  return allowedNavItems(permissions, options).filter((item) => !item.hidden)
}

/** Menu regroupé par métier, dans l'ordre Pilotage, Ventes, Catalogue, Boutique, Administration ; groupes vides omis. */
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
