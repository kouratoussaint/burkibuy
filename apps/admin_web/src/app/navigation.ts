/** Entrée du menu de l'admin (maquette 10). */
export interface NavItem {
  path: string
  label: string
  /** Au moins une de ces permissions est requise pour afficher l'entrée. */
  anyOf: readonly string[]
  /** Jalon de livraison si le module n'est pas encore disponible. */
  milestone?: string
}

export const NAV_ITEMS: readonly NavItem[] = [
  { path: '/', label: 'Tableau de bord', anyOf: ['stats.read', 'orders.read'], milestone: 'J7' },
  { path: '/commandes', label: 'Commandes', anyOf: ['orders.read'] },
  { path: '/production', label: 'Production', anyOf: ['production.read'], milestone: 'J8' },
  { path: '/catalogue', label: 'Catalogue', anyOf: ['catalog.manage', 'stock.read'] },
  { path: '/avis', label: 'Avis clients', anyOf: ['catalog.manage'] },
  { path: '/personnalisation', label: 'Personnalisation', anyOf: ['zones.manage', 'templates.manage'] },
  { path: '/tarification', label: 'Tarification', anyOf: ['pricing.read', 'pricing.manage'] },
  { path: '/clients', label: 'Clients', anyOf: ['customers.read'], milestone: 'J7' },
  { path: '/livraisons', label: 'Livraisons', anyOf: ['deliveries.manage'], milestone: 'J8' },
  { path: '/paiements', label: 'Paiements', anyOf: ['payments.record'], milestone: 'J8' },
  { path: '/utilisateurs', label: 'Utilisateurs & Rôles', anyOf: ['users.manage'] },
  { path: '/statistiques', label: 'Statistiques & Rapports', anyOf: ['stats.read'], milestone: 'J7' },
  { path: '/fichiers', label: 'Fichiers de production', anyOf: ['production.files'], milestone: 'J8' },
  { path: '/notifications', label: 'Notifications', anyOf: ['notifications.manage'] },
  { path: '/parametres', label: 'Paramètres', anyOf: ['settings.manage'], milestone: 'J7' },
]

/** Menu filtré selon les permissions renvoyées par le serveur. */
export function visibleNavItems(permissions: ReadonlySet<string>): NavItem[] {
  return NAV_ITEMS.filter((item) => item.anyOf.some((p) => permissions.has(p)))
}
