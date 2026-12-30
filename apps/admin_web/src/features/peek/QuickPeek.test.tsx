import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen } from '@testing-library/react'
import type { ReactNode } from 'react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const db = vi.hoisted(() => ({ rpc: vi.fn() }))
vi.mock('../../lib/supabase', () => ({
  supabase: { rpc: db.rpc, storage: { from: () => ({ getPublicUrl: (p: string) => ({ data: { publicUrl: `/${p}` } }) }) } },
}))
import { QuickPeek } from './QuickPeek'

const show = (ui: ReactNode) =>
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter>{ui}</MemoryRouter>
    </QueryClientProvider>,
  )

describe('Aperçu à l’appui sur un nom (B88)', () => {
  beforeEach(() => db.rpc.mockReset())

  it('client : prix, disponibilité, note et lien vers la fiche', async () => {
    db.rpc.mockResolvedValue({ data: { id: 'p1', slug: 'savon', name: 'Savon noir', shop: 'Karité du Nord', price_fcfa: 2500, rating: 4.5, in_stock: true }, error: null })
    show(<QuickPeek kind="product" id="p1" side="client" label="Savon" />)
    fireEvent.click(screen.getByRole('button', { name: 'Savon' }))
    expect(await screen.findByText('Savon noir')).toBeTruthy()
    expect(db.rpc).toHaveBeenCalledWith('peek', { p_kind: 'product', p_id: 'p1', p_side: 'client' })
    expect(screen.getByText('4,5 / 5')).toBeTruthy()
    expect(screen.getByRole('link', { name: 'Voir l’article' }).getAttribute('href')).toBe('/article/savon')
  })

  it('vendeur : le client sans téléphone ni fiche', async () => {
    db.rpc.mockResolvedValue({ data: { name: 'Awa Zongo', city: 'Ouagadougou', stats: { orders_count: 2, ordered_fcfa: 9000 }, reviews_count: 1, can_open: false }, error: null })
    show(<QuickPeek kind="customer" id="o1" side="shop" label="Awa Zongo" />)
    fireEvent.click(screen.getByRole('button', { name: 'Awa Zongo' }))
    expect(await screen.findByText('Commandé')).toBeTruthy()
    expect(screen.queryByRole('link')).toBeNull()
  })

  it('rien à montrer : message clair ; sans identifiant : simple texte', async () => {
    db.rpc.mockResolvedValue({ data: null, error: null })
    show(
      <>
        <QuickPeek kind="shop" id="s1" side="client" label="Ancienne boutique" />
        <QuickPeek kind="product" id={null} label="Article supprimé" />
      </>,
    )
    expect(screen.queryByRole('button', { name: 'Article supprimé' })).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: 'Ancienne boutique' }))
    expect(await screen.findByText('Cette boutique n’est plus en ligne.')).toBeTruthy()
  })
})
