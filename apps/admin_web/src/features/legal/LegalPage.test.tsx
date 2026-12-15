import { render, screen } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { describe, expect, it } from 'vitest'
import { LEGAL_DOCS } from './legalDocs'
import { LegalPage } from './LegalPage'

describe('Pages publiques des textes juridiques (lot 9.3)', () => {
  it('les trois textes sont publiés à la même version', () => {
    const versions = new Set(Object.values(LEGAL_DOCS).map((d) => d.version))
    expect(versions).toEqual(new Set(['2026-12-15']))
  })

  it('politique de confidentialité : titre, version, tableau et contact', () => {
    render(
      <MemoryRouter>
        <LegalPage id="confidentialite" />
      </MemoryRouter>,
    )
    expect(screen.getByRole('heading', { level: 1, name: 'Politique de confidentialité' })).toBeTruthy()
    expect(screen.getByText('Version du 15/12/2026')).toBeTruthy()
    expect(screen.getAllByRole('table').length).toBeGreaterThan(0)
    expect(screen.getByText(/ARCOD\)/)).toBeTruthy()
    expect(screen.getAllByRole('link', { name: 'Suppression de compte' })[0]!.getAttribute('href')).toBe(
      '/suppression-compte',
    )
  })

  it('suppression de compte : marche à suivre sans application', () => {
    render(
      <MemoryRouter>
        <LegalPage id="suppression-compte" />
      </MemoryRouter>,
    )
    expect(screen.getByRole('heading', { level: 2, name: "Sans l'application" })).toBeTruthy()
  })
})
