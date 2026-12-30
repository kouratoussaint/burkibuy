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

  it('captures à vérifier à part, encaissements et caisse ensemble (lot C2)', () => {
    const labels = visibleNavItems(
      new Set(['orders.read', 'pricing.read', 'payments.record', 'customers.read', 'stats.read', 'stats.finance']),
    ).map((i) => i.label)
    expect(labels).toEqual([
      'Tableau de bord',
      'Statistiques',
      'Commandes',
      'Captures à vérifier',
      'Encaissements et caisse',
      'Clients',
      'Chiffres par boutique',
    ])
    expect(visibleNavItems(new Set(['deliveries.manage'])).map((i) => i.label)).toEqual(['Livraisons'])
  })

  it('outils d’atelier retirés : ni production, ni personnalisation, ni tarification (lot C2)', () => {
    const labels = NAV_ITEMS.map((i) => i.label)
    for (const l of ['Production', 'Fichiers de production', 'Personnalisation', 'Tarification']) expect(labels).not.toContain(l)
    const perms = new Set(['catalog.manage', 'zones.manage', 'templates.manage', 'pricing.manage'])
    expect(visibleNavItems(perms).map((i) => i.label)).toEqual([
      'Avis',
      'Marques',
      'Articles',
      'Guide des tailles',
      'Accueil et bannières',
      'Promotions et codes',
    ])
  })

  it('« Données de test » de nouveau dans le menu, en bas d’Administration (lot C2)', () => {
    const perms = new Set(['settings.manage'])
    expect(visibleNavItems(perms).map((i) => i.label)).toEqual(['Paramètres', 'Textes juridiques', 'Données de test'])
    expect(allowedNavItems(perms).map((i) => i.path)).toContain('/donnees-test')
  })

  it('place de marché : chaque droit ouvre sa page (B20)', () => {
    expect(visibleNavItems(new Set(['shops.read'])).map((i) => i.label)).toEqual(['Boutiques', 'Signalements'])
    expect(visibleNavItems(new Set(['shops.verify'])).map((i) => i.label)).toEqual(['Demandes de vérification'])
    expect(visibleNavItems(new Set(['shops.payouts'])).map((i) => i.label)).toEqual([
      'Retraits et sommes dues',
      'Chiffres par boutique',
    ])
  })

  it('groupe le menu par métier, comme le menu « Plus » de l’application (lot C2)', () => {
    const all = new Set(NAV_ITEMS.flatMap((i) => [...i.anyOf]))
    const groups = groupedNavItems(visibleNavItems(all)).map((g) => g.group)
    expect(groups).toEqual(['Pilotage', 'Commandes', 'Place de marché', 'Catalogue', 'Vitrine', 'Administration'])
  })

  it('retrouve l’entrée d’une page, y compris une sous-page', () => {
    expect(navItemFor('/catalogue/produits/12')?.label).toBe('Articles')
    expect(navItemFor('/catalogue/marques')?.label).toBe('Marques')
    expect(navItemFor('/commandes')?.group).toBe('Commandes')
    expect(navItemFor('/captures')?.label).toBe('Captures à vérifier')
    expect(navItemFor('/inconnue')).toBeUndefined()
  })
})
