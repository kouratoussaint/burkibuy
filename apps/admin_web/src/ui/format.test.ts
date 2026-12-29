import { dateOnly, dateTime, dateTimeShort, initialsOf, money, timeOnly } from './format'

describe('Formats de la console v3', () => {
  it('donne deux initiales, même avec un seul mot', () => {
    expect(initialsOf('Awa Zongo')).toBe('AZ')
    expect(initialsOf('Mariam Ouédraogo Sanou')).toBe('MS')
    expect(initialsOf('moussa')).toBe('MO')
    expect(initialsOf('  ')).toBe('?')
    expect(initialsOf(null)).toBe('?')
  })

  it('date courte des listes (lot C5) : l’année seulement si elle change', () => {
    const now = new Date(2026, 11, 29)
    expect(dateTimeShort(new Date(2026, 11, 29, 16, 29).toISOString(), now)).toBe('29/12 · 16:29')
    expect(dateTimeShort(new Date(2025, 11, 3, 8, 5).toISOString(), now)).toBe('03/12/2025 · 08:05')
  })

  it('écrit les montants avec des espaces simples', () => {
    expect(money(9000)).toBe('9 000 F')
    expect(money(1948000, 'FCFA')).toBe('1 948 000 FCFA')
    expect(money(null)).toBe('—')
  })

  it('écrit la date et l’heure comme l’application : « 19/12/2026 à 13:20 »', () => {
    const d = new Date(2026, 11, 19, 13, 20)
    expect(dateTime(d)).toBe('19/12/2026 à 13:20')
    expect(dateTime(d.toISOString())).toBe('19/12/2026 à 13:20')
    expect(dateOnly(new Date(2026, 0, 5, 7, 3))).toBe('05/01/2026')
    expect(timeOnly(new Date(2026, 0, 5, 7, 3))).toBe('07:03')
    expect(dateTime(null)).toBe('—')
  })
})

describe('Couleur des rôles', () => {
  it('suit le code du rôle', async () => {
    const { roleTone } = await import('./format')
    expect(['super_admin', 'manager', 'vendeur', 'caissier', 'livraison', 'designer'].map(roleTone)).toEqual([
      'admin',
      'manager',
      'seller',
      'cashier',
      'courier',
      'other',
    ])
  })
})
