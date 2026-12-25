import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { render, screen } from '@testing-library/react'
import type { ReactNode } from 'react'
import { MemoryRouter } from 'react-router'
import { describe, expect, it, vi } from 'vitest'
import { LEGAL_DOCS } from './legalDocs'
import { legalDate, parseLegal } from './legalMarkdown'
import { LegalPage } from './LegalPage'

vi.mock('./legalApi', () => ({
  getPublishedLegal: vi.fn(async (id: string) => ({
    id,
    title: id === 'confidentialite' ? 'Politique de confidentialité' : 'Texte',
    version: '2026-12-17.2',
    blocks: parseLegal('## Nouveau\n\nTexte **publié** en base.\n\n| A | B |\n| --- | --- |\n| 1 | 2 |'),
  })),
}))

const wrap = (node: ReactNode) => (
  <QueryClientProvider client={new QueryClient()}>
    <MemoryRouter>{node}</MemoryRouter>
  </QueryClientProvider>
)

describe('Pages publiques des textes juridiques (lot 9.3, P2-D)', () => {
  it('copies intégrées au 25/12/2026, FasoSoft seulement comme développeur (B26)', () => {
    expect(LEGAL_DOCS.confidentialite!.version).toBe('2026-12-25.2')
    expect(LEGAL_DOCS.cgu!.version).toBe('2026-12-25.3')
    const all = JSON.stringify(LEGAL_DOCS)
    expect(all.match(/fasosoft/gi)).toEqual(['FasoSoft'])
    expect(all).toContain('contact@burkibuy.com')
  })

  it('montre la copie intégrée puis le texte publié en base', async () => {
    render(wrap(<LegalPage id="confidentialite" />))
    expect(screen.getByRole('heading', { level: 1, name: 'Politique de confidentialité' })).toBeTruthy()
    expect(screen.getByText(/ARCOD\)/)).toBeTruthy()
    expect(screen.getByText(/Développé par FasoSoft/).textContent).toContain('Ouagadougou · +226 65 25 82 01')
    expect(await screen.findByText('Version du 17/12/2026 (2)')).toBeTruthy()
    expect(screen.getByRole('heading', { level: 2, name: 'Nouveau' })).toBeTruthy()
    expect(screen.getAllByRole('table').length).toBe(1)
    expect(screen.getAllByRole('link', { name: 'Suppression de compte' })[0]!.getAttribute('href')).toBe(
      '/suppression-compte',
    )
  })

  it('lecture du texte : intertitres, listes et sous-listes, tableau ; dates de version', () => {
    const b = parseLegal(
      '# Titre\n\n## Un\n\nLigne 1\nligne 2\n\n- a\n  - a1\n- b\n\n1. x\n2. y\n\n| H | I |\n| -- | -- |\n| c | d |',
    )
    expect(b.map((x) => x.type)).toEqual(['h2', 'p', 'ul', 'ol', 'table'])
    expect(b[1]).toEqual({ type: 'p', text: 'Ligne 1 ligne 2' })
    expect(b[2]).toEqual({ type: 'ul', items: [{ text: 'a', children: ['a1'] }, { text: 'b' }] })
    expect(b[4]).toEqual({ type: 'table', header: ['H', 'I'], rows: [['c', 'd']] })
    expect(legalDate('2026-12-17')).toBe('17/12/2026')
  })

  it('la lecture donne le même résultat que le générateur des copies intégrées', async () => {
    const raw = (await import('../../../../../docs/legal/cgu.md?raw')).default as string
    const body = raw.replace(/^---\n[\s\S]*?\n---\n/, '')
    expect(parseLegal(body)).toEqual(LEGAL_DOCS.cgu!.blocks)
  })
})
