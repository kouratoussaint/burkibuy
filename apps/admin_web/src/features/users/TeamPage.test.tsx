import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { AdminUser } from './api'
import { TeamPage } from './TeamPage'
import { canGrant, otherRights, type TeamRoles } from './teamApi'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: { user: { id: 'u1' } }, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({ listUsers: vi.fn(), setUserRoles: vi.fn(), setProfileStatus: vi.fn() }))
vi.mock('./api', async (orig) => ({ ...(await orig<typeof import('./api')>()), ...api }))
const team = vi.hoisted(() => ({
  fetchTeamRoles: vi.fn(),
  fetchInvitations: vi.fn(),
  inviteMember: vi.fn(),
  cancelInvitation: vi.fn(),
  saveRole: vi.fn(),
  saveRights: vi.fn(),
}))
vi.mock('./teamApi', async (orig) => ({ ...(await orig<typeof import('./teamApi')>()), ...team }))

const role = (code: string, name: string, rights: string[], locked = false) => ({
  code,
  name,
  description: null,
  active: true,
  locked,
  members: 1,
  permissions: rights,
})
const data: TeamRoles = {
  can_edit: true,
  is_admin: false,
  invitation_days: 7,
  permissions: [
    { code: 'shops.read', description: 'x', mine: true },
    { code: 'shops.manage', description: 'x', mine: true },
    { code: 'settings.manage', description: 'x', mine: false },
    { code: 'exports.run', description: 'Lancer des exports', mine: true },
  ],
  roles: [
    role('super_admin', 'Administrateur', ['shops.read', 'shops.manage', 'settings.manage', 'exports.run'], true),
    role('moderateur', 'Modérateur', ['shops.read']),
    role('technique', 'Technique', ['settings.manage']),
  ],
}
const user = (id: string, last: string, roles: string[]): AdminUser => ({
  user_id: id,
  email: `${last.toLowerCase()}@exemple.bf`,
  first_name: 'Fatou',
  last_name: last,
  whatsapp_e164: null,
  status: 'active',
  roles,
  created_at: '2026-12-25T10:00:00Z',
  total_count: 2,
})

function open(url = '/utilisateurs') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[url]}>
        <TeamPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Équipe et rôles (V1-W-Equipe, V1-W-Droits)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    permissions.clear()
    for (const p of ['users.manage', 'roles.manage', 'customers.manage']) permissions.add(p)
    api.listUsers.mockResolvedValue({ rows: [user('u1', 'Koura', ['super_admin']), user('u2', 'Sawadogo', ['moderateur'])], total: 2 })
    team.fetchTeamRoles.mockResolvedValue(data)
    team.fetchInvitations.mockResolvedValue([
      { id: 'i1', email: 'aline@exemple.bf', roles: ['moderateur'], created_at: '2026-12-25T10:00:00Z', expired: false, email_status: 'sent' },
      { id: 'i2', email: 'issa@exemple.bf', roles: ['moderateur'], created_at: '2026-12-01T10:00:00Z', expired: true },
    ])
    for (const f of [api.setUserRoles, team.inviteMember, team.cancelInvitation, team.saveRights]) f.mockResolvedValue(undefined)
    team.saveRole.mockResolvedValue('comptable')
  })

  it('refuse la page sans droit', () => {
    permissions.clear()
    open()
    expect(screen.getByRole('status')).toHaveTextContent('Cette page demande le droit')
  })

  it('montre les membres et les invitations, annule et renvoie', async () => {
    open()
    expect(await screen.findByText('Sawadogo Fatou')).toBeInTheDocument()
    expect(await screen.findByText('Invitation envoyée')).toBeInTheDocument()
    expect(screen.getByText('E-mail envoyé')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Annuler l’invitation de aline@exemple.bf' }))
    await waitFor(() => expect(team.cancelInvitation).toHaveBeenCalledWith('i1'))
    fireEvent.click(screen.getByRole('button', { name: 'Renvoyer' }))
    await waitFor(() => expect(team.inviteMember).toHaveBeenCalledWith('issa@exemple.bf', ['moderateur']))
  })

  it('invite avec un rôle dont on a tous les droits seulement', async () => {
    open()
    const send = await screen.findByRole('button', { name: 'Envoyer l’invitation' })
    expect(send).toBeDisabled()
    expect(screen.getByRole('checkbox', { name: 'Technique' })).toBeDisabled()
    expect(screen.getByRole('checkbox', { name: 'Administrateur' })).toBeDisabled()
    fireEvent.change(screen.getByLabelText('Adresse e-mail'), { target: { value: 'awa@exemple.bf' } })
    fireEvent.click(screen.getByRole('checkbox', { name: 'Modérateur' }))
    fireEvent.click(send)
    await waitFor(() => expect(team.inviteMember).toHaveBeenCalledWith('awa@exemple.bf', ['moderateur']))
    expect(await screen.findByText(/Invitation enregistrée pour awa@exemple.bf/)).toBeInTheDocument()
  })

  it('retire une personne de l’équipe en décochant ses rôles ; pas de suspension de soi-même', async () => {
    open()
    fireEvent.click(await screen.findByRole('button', { name: 'Modifier Sawadogo Fatou' }))
    const dialog = screen.getByRole('dialog')
    fireEvent.click(within(dialog).getByRole('checkbox', { name: 'Modérateur' }))
    expect(within(dialog).getByText(/cette personne quitte l’équipe/)).toBeInTheDocument()
    fireEvent.click(within(dialog).getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(api.setUserRoles).toHaveBeenCalledWith('u2', []))
    fireEvent.click(screen.getByRole('button', { name: 'Modifier Koura Fatou' }))
    expect(screen.queryByRole('button', { name: 'Suspendre le compte' })).toBeNull()
  })

  it('droits : enregistre les cases changées, bloque ceux que l’on n’a pas', async () => {
    open('/utilisateurs?onglet=droits')
    const save = await screen.findByRole('button', { name: 'Enregistrer les droits' })
    expect(save).toBeDisabled()
    expect(screen.getByRole('checkbox', { name: 'Paramètres' })).toBeDisabled()
    fireEvent.click(screen.getByRole('checkbox', { name: 'Retirer un article, suspendre une boutique' }))
    expect(screen.getByText('Modifié')).toBeInTheDocument()
    fireEvent.click(save)
    await waitFor(() => expect(team.saveRights).toHaveBeenCalledWith('moderateur', ['shops.manage', 'shops.read']))
    fireEvent.click(screen.getByRole('button', { name: /Administrateur/ }))
    expect(screen.getByRole('checkbox', { name: 'Paramètres' })).toBeChecked()
    expect(screen.queryByRole('button', { name: 'Enregistrer les droits' })).toBeNull()
  })

  it('crée un rôle', async () => {
    open('/utilisateurs?onglet=droits')
    fireEvent.click(await screen.findByRole('button', { name: 'Nouveau rôle' }))
    fireEvent.change(screen.getByLabelText('Nom'), { target: { value: 'Comptable' } })
    fireEvent.click(screen.getByRole('button', { name: 'Créer le rôle' }))
    await waitFor(() =>
      expect(team.saveRole).toHaveBeenCalledWith({ code: null, name: 'Comptable', description: '', active: true }),
    )
  })

  it('règles : rôle donnable, droits hors maquette toujours montrés', () => {
    expect(canGrant(data, data.roles[1]!)).toBe(true)
    expect(canGrant(data, data.roles[0]!)).toBe(false)
    expect(canGrant({ ...data, is_admin: true }, data.roles[0]!)).toBe(true)
    expect(otherRights(data)).toEqual([['exports.run', 'Lancer des exports']])
  })
})
