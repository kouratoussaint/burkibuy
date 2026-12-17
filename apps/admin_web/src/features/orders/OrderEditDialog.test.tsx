import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import { DEFAULT_LOYALTY } from '../settings/loyalty'
import { detail } from './fixtures'
import { OrderEditDialog } from './OrderEditDialog'

const api = vi.hoisted(() => ({ updateOrder: vi.fn() }))
vi.mock('./ordersApi', async (orig) => ({ ...(await orig<typeof import('./ordersApi')>()), ...api }))

const order = {
  ...detail,
  can_edit: true,
  items_total_fcfa: 14000,
  discount_fcfa: 4200,
  loyalty_points_used: 320,
  loyalty_discount_fcfa: 3200,
  loyalty_reward: { variant_id: 'v2', points: 320 },
  loyalty_balance: 280,
  loyalty_config: DEFAULT_LOYALTY,
  loyalty_units: { v1: 4000, v2: 6000 },
  edit_lines: [
    {
      product_id: 'p1',
      product_name: 'T-shirt Burkina Fière',
      variant_id: 'v1',
      color: 'Noir',
      size: 'M',
      quantity: 2,
    },
    { product_id: 'p2', product_name: 'T-shirt Ouaga Vibes', variant_id: 'v2', color: 'Blanc', size: 'L', quantity: 1 },
  ],
}

function renderDialog() {
  render(
    <QueryClientProvider client={new QueryClient()}>
      <OrderEditDialog order={order} onClose={vi.fn()} onSaved={vi.fn()} />
    </QueryClientProvider>,
  )
}

describe('Modifier la commande : points du client (FI-2)', () => {
  it('remise de la boutique à part ; changer le nombre de points', async () => {
    api.updateOrder.mockResolvedValue({ total_fcfa: 12000 })
    renderDialog()
    expect((screen.getByLabelText('Remise de la boutique (FCFA)') as HTMLInputElement).value).toBe('1000')
    expect((screen.getByLabelText('Points utilisés') as HTMLInputElement).value).toBe('320')
    expect(screen.getByRole('switch', { name: 'Utiliser les points du client' }).closest('.lp')?.textContent).toContain(
      'Le client a 600 points (6 000 F)',
    )
    fireEvent.change(screen.getByLabelText('Points utilisés'), { target: { value: '200' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() =>
      expect(api.updateOrder).toHaveBeenCalledWith(order.id, {
        lines: null,
        deliveryFee: null,
        discount: null,
        reason: '',
        loyalty: { variantId: 'v2', points: 200, tier: null },
      }),
    )
  })

  it('retirer les points', async () => {
    api.updateOrder.mockClear().mockResolvedValue({ total_fcfa: 13000 })
    renderDialog()
    fireEvent.click(screen.getByRole('switch', { name: 'Utiliser les points du client' }))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(api.updateOrder.mock.calls[0]?.[1].loyalty).toBeNull())
  })
})
