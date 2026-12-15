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
  { path: '/donnees-test', label: 'Données de test', anyOf: ['settings.manage'] },
]

/** Modules liés à la personnalisation, masqués tant qu'elle est en pause (D20). */
export const PERSONALIZATION_PATHS: readonly string[] = ['/personnalisation']

/**
 * Menu filtré selon les permissions renvoyées par le serveur. Les modules pas encore livrés et, tant que la
 * personnalisation est en pause, ceux qui la concernent ne sont pas affichés (boutique d'abord, D20).
 */
export function visibleNavItems(permissions: ReadonlySet<string>, options: { personalization?: boolean } = {}): NavItem[] {
  return NAV_ITEMS.filter(
    (item) =>
      !item.milestone &&
      (options.personalization || !PERSONALIZATION_PATHS.includes(item.path)) &&
      item.anyOf.some((p) => permissions.has(p)),
  )
}
