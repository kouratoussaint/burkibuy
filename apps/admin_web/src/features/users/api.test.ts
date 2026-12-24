import { adminUserSchema, displayName, toFrench } from './api'

describe('API Utilisateurs & Rôles', () => {
  it('valide une ligne renvoyée par admin_list_users', () => {
    const row = adminUserSchema.parse({
      user_id: '00000000-0000-4000-8000-000000000001',
      email: 'caisse@burkibuy.bf',
      first_name: null,
      last_name: null,
      whatsapp_e164: null,
      status: 'active',
      roles: ['caissier'],
      created_at: '2026-12-13T12:00:00Z',
      total_count: '3',
    })
    expect(row.total_count).toBe(3)
  })

  it('rejette un statut inconnu', () => {
    expect(() =>
      adminUserSchema.parse({
        user_id: '00000000-0000-4000-8000-000000000001',
        email: null,
        first_name: null,
        last_name: null,
        whatsapp_e164: null,
        status: 'deleted',
        roles: [],
        created_at: '2026-12-13T12:00:00Z',
        total_count: 1,
      }),
    ).toThrow()
  })

  it('affiche le nom complet, sinon l’e-mail', () => {
    expect(displayName({ first_name: 'Awa', last_name: 'Zongo', email: 'a@b.bf' })).toBe('Zongo Awa')
    expect(displayName({ first_name: null, last_name: null, email: 'a@b.bf' })).toBe('a@b.bf')
  })

  it('traduit les erreurs serveur sans exposer de détail technique', () => {
    expect(toFrench({ code: '42501', message: 'permission denied' })).toBe(
      "Vous n'avez pas la permission d'effectuer cette action.",
    )
    expect(toFrench({ code: '22023', message: 'Impossible de retirer le dernier super administrateur.' })).toBe(
      'Impossible de retirer le dernier super administrateur.',
    )
    expect(toFrench({ code: 'XX000', message: 'internal' })).toBe(
      'Une erreur est survenue. Vérifiez votre connexion et réessayez.',
    )
  })
})
