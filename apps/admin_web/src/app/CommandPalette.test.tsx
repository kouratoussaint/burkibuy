import { fireEvent, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes, useLocation } from 'react-router'
import { vi } from 'vitest'
import { CommandPalette } from './CommandPalette'
import { NAV_ITEMS } from './navigation'

function Where() {
  const l = useLocation()
  return <p data-testid="where">{l.pathname + l.search}</p>
}

function renderPalette(paths: string[]) {
  const onClose = vi.fn()
  render(
    <MemoryRouter>
      <CommandPalette items={NAV_ITEMS.filter((i) => paths.includes(i.path))} onClose={onClose} />
      <Routes>
        <Route path="*" element={<Where />} />
      </Routes>
    </MemoryRouter>,
  )
  return onClose
}

describe('Recherche globale (Ctrl K)', () => {
  it('cherche le texte dans les commandes en premier, Entrée ouvre', () => {
    const onClose = renderPalette(['/commandes', '/clients'])
    fireEvent.change(screen.getByLabelText('Rechercher'), { target: { value: 'BB-0001' } })
    expect(screen.getByText('Chercher « BB-0001 » dans les commandes')).toBeInTheDocument()
    expect(screen.getByText('Chercher « BB-0001 » dans les clients')).toBeInTheDocument()
    expect(screen.queryByText(/dans les articles/)).not.toBeInTheDocument()
    fireEvent.keyDown(screen.getByLabelText('Rechercher'), { key: 'Enter' })
    expect(onClose).toHaveBeenCalled()
    expect(screen.getByTestId('where')).toHaveTextContent('/commandes?q=BB-0001')
  })

  it('trouve une page sans tenir compte des accents', () => {
    renderPalette(['/commandes', '/utilisateurs', '/parametres'])
    fireEvent.change(screen.getByLabelText('Rechercher'), { target: { value: 'equipe' } })
    fireEvent.keyDown(screen.getByLabelText('Rechercher'), { key: 'ArrowDown' })
    fireEvent.keyDown(screen.getByLabelText('Rechercher'), { key: 'ArrowUp' })
    expect(screen.getByText('Équipe et rôles')).toBeInTheDocument()
    fireEvent.keyDown(screen.getByLabelText('Rechercher'), { key: 'Enter' })
    expect(screen.getByTestId('where').textContent).toBe('/utilisateurs')
  })

  it('Échap ferme', () => {
    const onClose = renderPalette(['/commandes'])
    fireEvent.keyDown(screen.getByLabelText('Rechercher'), { key: 'Escape' })
    expect(onClose).toHaveBeenCalled()
  })
})
