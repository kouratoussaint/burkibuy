import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { vi } from 'vitest'
import { ExportMenu } from './ExportMenu'

const lib = vi.hoisted(() => ({ exportExcel: vi.fn(), exportPdf: vi.fn() }))
vi.mock('../lib/exporter', async (orig) => ({ ...(await orig<typeof import('../lib/exporter')>()), ...lib }))

const spec = {
  title: 'Stock',
  filename: 'burkibuy-stock',
  rows: [{ a: 1 }],
  columns: [{ header: 'A', value: (r: { a: number }) => r.a }],
}

describe('Bouton Exporter', () => {
  beforeEach(() => vi.clearAllMocks())

  it('Excel puis PDF, avec les lignes chargées au moment de l’export', async () => {
    lib.exportExcel.mockResolvedValue(undefined)
    lib.exportPdf.mockResolvedValue(undefined)
    const load = vi.fn(() => spec)
    render(<ExportMenu load={load} />)
    fireEvent.click(screen.getByRole('button', { name: /Exporter/ }))
    fireEvent.click(screen.getByRole('menuitem', { name: /Excel/ }))
    await waitFor(() => expect(lib.exportExcel).toHaveBeenCalledWith(spec))
    expect(await screen.findByText('Fichier Excel prêt.')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /Exporter/ }))
    fireEvent.click(screen.getByRole('menuitem', { name: /PDF/ }))
    await waitFor(() => expect(lib.exportPdf).toHaveBeenCalledWith(spec))
    expect(load).toHaveBeenCalledTimes(2)
  })

  it('affiche l’erreur', async () => {
    lib.exportPdf.mockRejectedValue(new Error('Permission insuffisante.'))
    render(<ExportMenu load={() => spec} />)
    fireEvent.click(screen.getByRole('button', { name: /Exporter/ }))
    fireEvent.click(screen.getByRole('menuitem', { name: /PDF/ }))
    expect(await screen.findByRole('alert')).toHaveTextContent('Permission insuffisante.')
  })
})
