import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { statsFixture } from './fixture'
import { StatsPage } from './StatsPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({ getStats: vi.fn() }))
vi.mock('./statsApi', async (orig) => ({ ...(await orig<typeof import('./statsApi')>()), ...api }))
const v2 = vi.hoisted(() => ({ fetchConsoleHeader: vi.fn() }))
vi.mock('../v2/v2Api', async (orig) => ({ ...(await orig<typeof import('../v2/v2Api')>()), ...v2 }))
const lapi = vi.hoisted(() => ({ getLoyaltyStats: vi.fn(), exportLoyaltyExcel: vi.fn() }))
vi.mock('./loyaltyStatsApi', async (orig) => ({ ...(await orig<typeof import('./loyaltyStatsApi')>()), ...lapi }))
const exp = vi.hoisted(() => ({ exportStatsExcel: vi.fn(), statsReportPdf: vi.fn() }))
vi.mock('./statsExport', async (orig) => ({ ...(await orig<typeof import('./statsExport')>()), ...exp }))

function renderPage(url = '/statistiques') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[url]}>
        <StatsPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Statistiques v6', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.getStats.mockResolvedValue(statsFixture)
    v2.fetchConsoleHeader.mockResolvedValue({ name: 'Koura Moussa', roles: ['Administrateur'], returns_open: null })
    exp.exportStatsExcel.mockResolvedValue(undefined)
    exp.statsReportPdf.mockResolvedValue(undefined)
  })

  it('sans permission : page fermée, aucun appel', () => {
    permissions.add('catalog.manage')
    renderPage()
    expect(screen.getByText(/Cette page demande la permission/)).toBeTruthy()
    expect(api.getStats).not.toHaveBeenCalled()
  })

  it('Ventes : chiffres, comparaison, moyens, articles, qualité, heures fortes', async () => {
    permissions.add('stats.read')
    renderPage()
    expect(await screen.findByText('Montant encaissé')).toBeTruthy()
    expect(screen.getAllByText('66 000 F').length).toBeGreaterThan(0)
    expect(screen.getAllByText('+10 %').length).toBeGreaterThan(0)
    expect(screen.getByText('Encaissé par moyen')).toBeTruthy()
    expect(screen.getByText('T-shirt Burkina Fière')).toBeTruthy()
    expect(screen.getByText('1 · Client injoignable')).toBeTruthy()
    expect(screen.getByText('Le samedi vers 18 h concentre le plus de commandes.')).toBeTruthy()
    // Regroupement par semaine : nouvel appel au serveur.
    fireEvent.click(screen.getByRole('button', { name: 'Semaine' }))
    await waitFor(() => expect(api.getStats).toHaveBeenLastCalledWith(expect.any(String), expect.any(String), 'week'))
  })

  it('Fidélité (FI-2) : chiffres, origine, clients, effet, export', async () => {
    permissions.add('stats.read')
    const period = (k: number) => ({
      earned: 4180 * k,
      used: 2650 * k,
      expired: 120,
      removed: 30,
      adjusted: 320,
      from_amount: 3240,
      from_orders: 620,
      from_bonus: 0,
      from_reviews: 6,
      from_adjust: 320,
      discount_fcfa: 26500 * k,
      orders_with_points: 11,
      orders: 124,
    })
    lapi.getLoyaltyStats.mockResolvedValue({
      from: '2026-11-18',
      to: '2026-12-17',
      enabled: true,
      point_value: 10,
      current: period(1),
      previous: { ...period(1), earned: 3426, used: 1963, discount_fcfa: 19630 },
      held: 18420,
      customers_with_points: 96,
      customers_can_spend: 41,
      expiring_soon: 1260,
      notice_days: 30,
      daily: [
        { day: '2026-12-16', earned: 120, used: 40 },
        { day: '2026-12-17', earned: 90, used: 60 },
      ],
      customers: [{ id: 'c1', name: 'Client sans nom', used: 600, balance: 320, discount_fcfa: 6000 }],
      basket_with_points: 13400,
      basket_without_points: 8900,
      returning: { earners: 50, returned: 19 },
      days_between_orders: 19,
    })
    lapi.exportLoyaltyExcel.mockResolvedValue(undefined)
    renderPage('/statistiques?onglet=fidelite')
    expect(await screen.findByText('4 180')).toBeTruthy()
    expect(screen.getByText('+22 %')).toBeTruthy()
    expect(screen.getByText('9 %')).toBeTruthy()
    expect(screen.getByText('18 420')).toBeTruthy()
    expect(screen.getByText('Client sans nom')).toBeTruthy()
    expect(screen.getByText('38 %')).toBeTruthy()
    // Points du premier avis d'une commande (correction du 19/12/2026).
    expect(screen.getByText('Premiers avis')).toBeTruthy()
    expect(api.getStats).not.toHaveBeenCalled()
    fireEvent.click(screen.getByRole('button', { name: /Exporter/ }))
    fireEvent.click(await screen.findByText('Excel (.xlsx)'))
    await waitFor(() => expect(lapi.exportLoyaltyExcel).toHaveBeenCalled())
  })

  it('Clients : réachat, à relancer avec WhatsApp, reste à payer', async () => {
    permissions.add('stats.read')
    renderPage('/statistiques?onglet=clients')
    expect(await screen.findByText('Taux de réachat')).toBeTruthy()
    expect(screen.getByText('50 %')).toBeTruthy()
    expect(screen.getByRole('link', { name: /WhatsApp/ }).getAttribute('href')).toBe('https://wa.me/22670000003')
    // Reste à payer : aperçus client et commande (lot R1) au lieu d'un lien vers la commande.
    expect(screen.getByRole('button', { name: /Kaboré Ousmane/ })).toBeTruthy()
  })

  it('Rapport : titre construit sur les chiffres, PDF téléchargeable', async () => {
    permissions.add('stats.read')
    renderPage('/statistiques?onglet=rapport')
    expect(await screen.findByText('Ce mois : l’encaissé progresse de 10 %.')).toBeTruthy()
    expect(screen.getByText('Points forts')).toBeTruthy()
    expect(screen.getByText('3 articles sous leur seuil, dont 1 épuisé.')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /Télécharger le PDF/ }))
    await waitFor(() =>
      expect(exp.statsReportPdf).toHaveBeenCalledWith(
        statsFixture,
        'Ce mois',
        'Koura Moussa',
        {
          growth: 10,
          cancel: 10,
          relaunchDays: 60,
        },
        null,
      ),
    )
  })

  it('Export : classeur Excel, et CSV seulement avec les montants', async () => {
    permissions.add('stats.read')
    renderPage()
    await screen.findByText('Montant encaissé')
    fireEvent.click(screen.getByRole('button', { name: /Exporter/ }))
    expect(screen.getByRole('menuitem', { name: /Détail des commandes/ })).toBeTruthy()
    fireEvent.click(screen.getByRole('menuitem', { name: /Excel/ }))
    await waitFor(() => expect(exp.exportStatsExcel).toHaveBeenCalledWith(statsFixture))
  })
})
