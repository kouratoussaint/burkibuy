import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { QuestionInbox } from './QuestionInbox'

const rpc = vi.hoisted(() => vi.fn())
vi.mock('../../site/api', () => ({ rpc }))
vi.mock('../catalog/api', () => ({ publicUrl: (p: string) => p }))

const item = { id: 'q1', question: 'Le tissu est-il doublé ?', author: 'Issa K.', created_at: '2027-01-02T03:54:00Z', answer: null, answered_at: null, answer_by: null, product_id: 'p1', product: 'Robe en pagne', thumb: null, status: 'visible', hidden_reason: null, reported_at: null, shop: 'FS SHOP' }

beforeEach(() => {
  rpc.mockReset()
  rpc.mockImplementation((name: string) => Promise.resolve(/questions$/.test(name) ? { enabled: true, counts: { todo: 1, answered: 0, reported: 0, hidden: 0, all: 1 }, items: [item] } : null))
})
const show = (team: boolean) =>
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <QuestionInbox team={team} />
    </QueryClientProvider>,
  )

describe('Questions des clients', () => {
  it('le vendeur répond et signale, sans voir les outils de l’équipe', async () => {
    show(false)
    fireEvent.click(await screen.findByRole('button', { name: 'Répondre' }))
    expect(screen.queryByRole('button', { name: /Signalées/ })).toBeNull()
    fireEvent.change(screen.getByRole('textbox'), { target: { value: ' Oui. ' } })
    fireEvent.click(screen.getByRole('button', { name: 'Publier la réponse' }))
    await waitFor(() => expect(rpc).toHaveBeenCalledWith('answer_question', { p_id: 'q1', p_answer: 'Oui.' }))
    expect(await screen.findByRole('status')).toHaveTextContent('Réponse en ligne.')
    fireEvent.click(screen.getByRole('button', { name: 'Signaler' }))
    fireEvent.click(screen.getByRole('button', { name: 'Signaler la question' }))
    await waitFor(() => expect(rpc).toHaveBeenCalledWith('report_question', { p_id: 'q1' }))
  })

  it('l’équipe masque avec un motif', async () => {
    show(true)
    fireEvent.click(await screen.findByRole('button', { name: 'Masquer' }))
    expect(screen.getByRole('button', { name: 'Masquer la question' })).toBeDisabled()
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'Propos déplacés' } })
    fireEvent.click(screen.getByRole('button', { name: 'Masquer la question' }))
    await waitFor(() => expect(rpc).toHaveBeenCalledWith('admin_set_question_visibility', { p_id: 'q1', p_visible: false, p_reason: 'Propos déplacés' }))
  })
})
