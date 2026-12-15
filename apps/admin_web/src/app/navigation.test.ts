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

  it('montre au caissier les paiements mais pas la production', () => {
    const labels = visibleNavItems(
      new Set(['orders.read', 'pricing.read', 'payments.record', 'customers.read', 'stats.read', 'stats.finance']),
    ).map((i) => i.label)
    expect(labels).toContain('Paiements')
    expect(labels).not.toContain('Production')
  })

  it('reprend les 14 entrées de la maquette du tableau de bord Web, plus « Avis clients » (lot 7.3)', () => {
    expect(NAV_ITEMS).toHaveLength(15)
    expect(visibleNavItems(new Set(['catalog.manage'])).map((i) => i.label)).toContain('Avis clients')
  })
})
