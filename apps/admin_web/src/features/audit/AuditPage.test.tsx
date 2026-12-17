import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { AuditPage } from './AuditPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({ auditLog: vi.fn() }))
vi.mock('./auditApi', async (orig) => ({ ...(await orig<typeof import('./auditApi')>()), ...api }))

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <AuditPage />
    </QueryClientProvider>,
  )
}

describe('Journal des opérations (C7)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.auditLog.mockResolvedValue({
      items: [
        {
          id: 12,
          at: '2026-12-17T10:00:00Z',
          actor_id: 'u1',
          actor: 'Zongo Awa',
          action: 'update',
          entity: 'public.products',
          entity_label: 'Articles',
          entity_id: 'p1',
          changes: { price_fcfa: [5000, 5500] },
          record: null,
        },
      ],
      next_before: null,
      entities: [{ entity: 'public.products', label: 'Articles' }],
      actors: [{ id: 'u1', name: 'Zongo Awa' }],
    })
  })

  it('liste, détail des champs changés, filtre par domaine', async () => {
    permissions.add('audit.read')
    renderPage()
    expect(await screen.findByText('Modification · Articles')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /Modification · Articles/ }))
    expect(screen.getByText('5500')).toBeTruthy()
    fireEvent.change(screen.getByLabelText('Domaine'), { target: { value: 'public.products' } })
    fireEvent.click(screen.getByRole('button', { name: 'Filtrer' }))
    await waitFor(() =>
      expect(api.auditLog).toHaveBeenLastCalledWith(expect.objectContaining({ entity: 'public.products' }), null),
    )
  })

  it('sans audit.read : page fermée', () => {
    renderPage()
    expect(screen.getByText('Cette page demande la permission « Consulter le journal ».')).toBeTruthy()
  })
})
