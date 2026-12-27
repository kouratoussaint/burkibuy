import { NAV_ITEMS, groupedNavItems, navItemFor, visibleNavItems, allowedNavItems } from './navigation'

describe('Menu de la console Web v3 filtré par permissions', () => {
  it('ne montre rien à un compte sans permission', () => {
    expect(visibleNavItems(new Set())).toEqual([])
  })

  it('montre « Équipe et rôles » seulement avec users.manage', () => {
    const labels = (perms: string[]) => visibleNavItems(new Set(perms)).map((i) => i.label)
    expect(labels(['orders.read'])).not.toContain('Équipe et rôles')
    expect(labels(['users.manage'])).toContain('Équipe et rôles')
  })

  it('réunit captures et journal dans « Paiements » et ne montre que les modules livrés', () => {
    const labels = visibleNavItems(
      new Set(['orders.read', 'pricing.read', 'payments.record', 'customers.read', 'stats.read', 'stats.finance']),
    ).map((i) => i.label)
    expect(labels).toEqual([
      'Tableau de bord',
      'Statistiques',
      'Chiffres par boutique',
      'Commandes',
      'Paiements',
      'Clients',
    ])
    expect(visibleNavItems(new Set(['deliveries.manage'])).map((i) => i.label)).toEqual(['Livraisons'])
  })

  it('personnalisation masquée tant qu’elle est en pause', () => {
    const perms = new Set(['catalog.manage', 'zones.manage', 'templates.manage'])
    expect(visibleNavItems(perms).map((i) => i.label)).toEqual([
      'Articles',
      'Marques',
      'Avis',
      'Guides des tailles',
      'Accueil et bannières',
      'Promotions et codes',
    ])
    expect(visibleNavItems(perms, { personalization: true }).map((i) => i.label)).toContain('Personnalisation')
  })

  it('range « Données de test » dans Paramètres : page permise, absente du menu', () => {
    const perms = new Set(['settings.manage'])
    expect(visibleNavItems(perms).map((i) => i.label)).toEqual(['Paramètres', 'Textes juridiques'])
    expect(allowedNavItems(perms).map((i) => i.path)).toContain('/donnees-test')
  })

  it('place de marché : chaque droit ouvre sa page (B20)', () => {
    expect(visibleNavItems(new Set(['shops.read'])).map((i) => i.label)).toEqual(['Boutiques', 'Signalements'])
    expect(visibleNavItems(new Set(['shops.verify'])).map((i) => i.label)).toEqual(['Demandes de badge'])
    expect(visibleNavItems(new Set(['shops.payouts'])).map((i) => i.label)).toEqual(['Versements', 'Chiffres par boutique'])
  })

  it('groupe le menu par métier, dans l’ordre de la maquette', () => {
    const all = new Set(NAV_ITEMS.flatMap((i) => [...i.anyOf]))
    const groups = groupedNavItems(visibleNavItems(all)).map((g) => g.group)
    expect(groups).toEqual(['Pilotage', 'Place de marché', 'Ventes', 'Catalogue', 'Boutique', 'Administration'])
  })

  it('retrouve l’entrée d’une page, y compris une sous-page', () => {
    expect(navItemFor('/catalogue/produits/12')?.label).toBe('Articles')
    expect(navItemFor('/catalogue/marques')?.label).toBe('Marques')
    expect(navItemFor('/commandes')?.group).toBe('Ventes')
    expect(navItemFor('/inconnue')).toBeUndefined()
  })
})
