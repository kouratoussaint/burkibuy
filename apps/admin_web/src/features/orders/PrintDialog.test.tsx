import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { PrintDialog } from './PrintDialog'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({ useSession: () => ({ permissions }) }))
const docs = vi.hoisted(() => ({
  getPrintOrders: vi.fn(),
  getOrdersToPrepare: vi.fn(),
  buildPrintPdf: vi.fn(),
  markPreparing: vi.fn(),
  openPdf: vi.fn(),
}))
vi.mock('./printDocs', async (orig) => ({ ...(await orig<typeof import('./printDocs')>()), ...docs }))

const o = { id: 'o1', number: 'BB-000131', items: [{ product: 'T', color: null, size: 'M', quantity: 1 }] }
const wrap = (ui: React.ReactNode) => render(<QueryClientProvider client={new QueryClient()}>{ui}</QueryClientProvider>)

describe('Impression (P2-C)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    docs.getPrintOrders.mockResolvedValue([o, { ...o, id: 'o2', number: 'BB-000130' }])
    docs.getOrdersToPrepare.mockResolvedValue(['o1', 'o2'])
    docs.buildPrintPdf.mockResolvedValue(new Blob(['%PDF-']))
    docs.markPreparing.mockResolvedValue(2)
  })

  it('commandes choisies : étiquettes, notes de l’équipe, PDF ouvert', async () => {
    permissions.add('orders.read')
    const done = vi.fn()
    wrap(<PrintDialog ids={['o1', 'o2']} onClose={() => {}} onDone={done} />)
    expect(screen.getByText('Imprimer 2 commandes')).toBeTruthy()
    expect(screen.queryByText(/Passer les commandes/)).toBeNull()
    fireEvent.click(screen.getByLabelText(/Étiquettes de livraison/))
    fireEvent.click(screen.getByRole('button', { name: /Créer le PDF/ }))
    await waitFor(() => expect(docs.buildPrintPdf).toHaveBeenCalledWith(expect.any(Array), 'labels'))
    expect(docs.getPrintOrders).toHaveBeenCalledWith(['o1', 'o2'], true)
    expect(docs.openPdf).toHaveBeenCalled()
    expect(docs.markPreparing).not.toHaveBeenCalled()
    await waitFor(() => expect(done).toHaveBeenCalledWith('PDF prêt : 2 commandes, 1 page A4.'))
  })

  it('« toutes les commandes à préparer » puis passage à « En préparation »', async () => {
    permissions.add('orders.read')
    permissions.add('orders.manage')
    const done = vi.fn()
    wrap(<PrintDialog ids={null} onClose={() => {}} onDone={done} />)
    fireEvent.click(screen.getByLabelText(/Passer les commandes/))
    fireEvent.click(screen.getByRole('button', { name: /Créer le PDF/ }))
    await waitFor(() => expect(docs.markPreparing).toHaveBeenCalledWith(['o1', 'o2']))
    expect(docs.buildPrintPdf).toHaveBeenCalledWith(expect.any(Array), 'slips')
    await waitFor(() => expect(done).toHaveBeenCalledWith(expect.stringContaining('2 passées à « En préparation »')))
  })
})
