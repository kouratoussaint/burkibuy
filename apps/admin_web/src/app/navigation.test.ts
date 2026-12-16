import { NAV_ITEMS, visibleNavItems } from './navigation'

describe('Menu de l’admin filtré par permissions', () => {
  it('ne montre rien à un compte sans permission', () => {
    expect(visibleNavItems(new Set())).toEqual([])
  })

  it('montre « Utilisateurs & Rôles » seulement avec users.manage', () => {
    const labels = (perms: string[]) => visibleNavItems(new Set(perms)).map((i) => i.label)
    expect(labels(['orders.read'])).not.toContain('Utilisateurs & Rôles')
    expect(labels(['users.manage'])).toContain('Utilisateurs & Rôles')
  })

  it('ne montre que les modules livrés (boutique d’abord)', () => {
    const labels = visibleNavItems(
      new Set(['orders.read', 'pricing.read', 'payments.record', 'customers.read', 'stats.read', 'stats.finance']),
    ).map((i) => i.label)
    expect(labels).toEqual([
      'Tableau de bord',
      'Commandes',
      'Tarification',
      'Clients',
      'Captures de paiement',
      'Paiements',
    ])
    expect(visibleNavItems(new Set(['deliveries.manage'])).map((i) => i.label)).toEqual(['Livraisons'])
  })

  it('personnalisation masquée tant qu’elle est en pause', () => {
    const perms = new Set(['catalog.manage', 'zones.manage', 'templates.manage'])
    expect(visibleNavItems(perms).map((i) => i.label)).toEqual(['Catalogue', 'Avis clients', 'Accueil et bannières'])
    expect(visibleNavItems(perms, { personalization: true }).map((i) => i.label)).toContain('Personnalisation')
  })

  it('reprend les 14 entrées de la maquette du tableau de bord Web, plus « Avis clients » et « Données de test »', () => {
    expect(NAV_ITEMS).toHaveLength(19)
    expect(visibleNavItems(new Set(['settings.manage'])).map((i) => i.label)).toEqual(['Paramètres', 'Données de test'])
    expect(visibleNavItems(new Set(['catalog.manage'])).map((i) => i.label)).toContain('Avis clients')
  })
})
