import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import type { ReactNode } from 'react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { BadgesPage } from './BadgesPage'
import { MarketSettingsTab, SiteHomeSettings } from './MarketSettings'
import { useMarketForm } from './useMarketForm'
import { ReportsPage } from './ReportsPage'
import { type BadgeRequest, commissionLabel, groupReports, parseRate, type Report, type Shop, type ShopSheet } from './shopsApi'
import { ShopsPage } from './ShopsPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const catalog = vi.hoisted(() => ({ listProducts: vi.fn() }))
vi.mock('../catalog/api', () => ({ publicUrl: (p: string) => `https://exemple.test/${p}`, ...catalog }))
const api = vi.hoisted(() => ({
  fetchShops: vi.fn(),
  setShopSuspended: vi.fn(),
  removeShopBanner: vi.fn(),
  setCommission: vi.fn(),
  setShopCarrier: vi.fn(),
  fetchShopProducts: vi.fn(),
  withdrawProduct: vi.fn(),
  fetchReports: vi.fn(),
  handleReport: vi.fn(),
  fetchBadgeRequests: vi.fn(),
  decideBadge: vi.fn(),
  openShopDocument: vi.fn(),
  getMarketSettings: vi.fn(),
  saveMarketSettings: vi.fn(),
  fetchShopSheet: vi.fn(),
  fetchStatement: vi.fn(),
}))
vi.mock('./shopsApi', async (orig) => ({ ...(await orig<typeof import('./shopsApi')>()), ...api }))

function wrap(node: ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter>{node}</MemoryRouter>
    </QueryClientProvider>,
  )
}

const shop: Shop = {
  id: 's1',
  name: 'Awa Mode',
  seller_type: 'individual',
  city: 'Bobo-Dioulasso',
  district: 'Belleville',
  status: 'open',
  is_platform: false,
  pickup_enabled: true,
  banner_path: null,
  cod_enabled: true,
  created_at: new Date(2026, 11, 25, 10, 15).toISOString(),
  verified: false,
  badge_pending: true,
  owner_name: 'Ouédraogo Awa',
  whatsapp: '+22670000001',
  own_rate: null,
  carrier: null,
  suspended_reason: null,
  debt_blocked: false,
  debt_fcfa: 0,
  products_online: 1,
  open_reports: 0,
}
const list = {
  counts: { all: 2, open: 2, badge_pending: 1, suspended: 0, closed: 0 },
  general_rate: 8,
  items: [{ ...shop, id: 's0', name: 'BurkiBuy', is_platform: true, badge_pending: false, verified: true }, shop],
}
const report: Report = {
  id: 'r1',
  reason: 'forbidden',
  details: 'Produit à la nicotine',
  status: 'open',
  created_at: new Date(2026, 11, 25, 10, 40).toISOString(),
  handled_at: null,
  shop_id: 's1',
  shop_name: 'Shop Tech',
  shop_status: 'open',
  shop_verified: false,
  shop_is_platform: false,
  product_id: 'p1',
  product_name: 'Cigarette électronique',
  product_price: 9000,
  product_status: 'published',
  product_thumb: null,
}
const badge: BadgeRequest = {
  id: 'b1',
  shop_id: 's1',
  shop_name: 'Awa Mode',
  city: 'Bobo-Dioulasso',
  seller_type: 'individual',
  legal_name: null,
  rccm: null,
  ifu: null,
  created_at: new Date(2026, 11, 25, 10, 22).toISOString(),
  owner_name: 'Ouédraogo Awa',
  whatsapp: '+22670000001',
  documents: [{ id: 'd1', kind: 'id_front' }],
}

const sheet: ShopSheet = {
  owner: { name: 'Ouédraogo Awa', email: 'awa@test.bf', phone: '+22670000001', incomplete: false },
  figures: { sales_fcfa: 245000, orders: 18, commission_fcfa: 9800, rating: 4.6, reviews: 12, cancelled: 1, orders_total: 19, returns: 0 },
  stockouts: [{ id: 'p1', name: 'Robe pagne' }],
  statements: [
    { month: '2026-12-01', complete: false, sales_fcfa: 0 },
    { month: '2026-11-01', complete: true, sales_fcfa: 86500 },
  ],
  history: [
    { at: '2026-12-20T10:00:00Z', kind: 'commission', data: { commission_rate: 4 }, by: 'Kaboré Moussa' },
    { at: '2026-12-02T10:00:00Z', kind: 'opened', data: null, by: 'Ouédraogo Awa' },
  ],
}

describe('Market place (lot V1, maquettes validées le 25/12/2026)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.fetchShops.mockResolvedValue(list)
    catalog.listProducts.mockResolvedValue({
      total: 1,
      counts: { all: 1, published: 1 },
      shops: [],
      items: [{ id: 'p1', name: 'Robe', slug: 'robe', status: 'published', price_fcfa: 18000, available: 3, withdrawn: false, thumb: null }],
    })
    api.fetchShopSheet.mockResolvedValue(sheet)
    for (const f of ['setShopSuspended', 'setShopCarrier', 'setCommission', 'withdrawProduct', 'handleReport', 'decideBadge', 'saveMarketSettings'] as const)
      api[f].mockResolvedValue(undefined)
  })

  it('taux : virgule, vide et valeurs refusées', () => {
    expect(parseRate('7,5 %')).toBe(7.5)
    expect(parseRate(' ')).toBeNull()
    expect(parseRate('101')).toBeNaN()
    expect(parseRate('5,123')).toBeNaN()
    expect(commissionLabel({ is_platform: true, own_rate: null }, 8)).toBe('Sans commission')
    expect(commissionLabel({ is_platform: false, own_rate: 5.5 }, 8)).toBe('Taux propre, 5,5 %')
    expect(commissionLabel({ is_platform: false, own_rate: null }, null)).toBe('Taux général, à régler')
  })

  it('vendeurs : page fermée sans le droit', () => {
    wrap(<ShopsPage />)
    expect(screen.getByRole('status').textContent).toContain('Consulter les boutiques')
    expect(api.fetchShops).not.toHaveBeenCalled()
  })

  it('vendeurs : un rôle de lecture ne suspend pas et ne change pas la commission', async () => {
    permissions.add('shops.read')
    wrap(<ShopsPage />)
    expect(await screen.findByText('Ouédraogo Awa', { exact: false })).toBeTruthy()
    expect(screen.queryByRole('button', { name: 'Suspendre' })).toBeNull()
    expect(screen.queryByLabelText('Taux propre en pourcentage')).toBeNull()
    expect(screen.queryByText(/documents à contrôler/)).toBeNull()
  })

  it('fiche (lot C3) : chiffres, ruptures, relevés, historique ; propriétaire sans nom', async () => {
    permissions.add('shops.read')
    wrap(<ShopsPage />)
    expect(api.fetchShopSheet).not.toHaveBeenCalled()
    fireEvent.click(await screen.findByRole('button', { name: 'Voir Awa Mode' }))
    expect(await screen.findByText('Robe pagne')).toBeTruthy()
    expect(screen.getByText(/^245.000.F$/)).toBeTruthy()
    expect(screen.getByText('4,6 sur 5')).toBeTruthy()
    fireEvent.click(screen.getByRole('tab', { name: 'Historique' }))
    expect(screen.getByText('Commission propre : 4 %')).toBeTruthy()
    fireEvent.click(screen.getByRole('tab', { name: 'Argent' }))
    expect(screen.getByRole('button', { name: 'Télécharger le relevé de novembre 2026' })).toBeTruthy()
    expect(screen.getByText('En cours')).toBeTruthy()
    fireEvent.click(screen.getByRole('tab', { name: 'Résumé' }))
    fireEvent.click(screen.getByRole('button', { name: 'Mois dernier' }))
    await waitFor(() => expect(api.fetchShopSheet).toHaveBeenCalledWith('s1', 'last_month'))
    api.fetchShopSheet.mockResolvedValue({ ...sheet, owner: { name: null, email: 'awa@test.bf', phone: '+22670000001', incomplete: true } })
    fireEvent.click(screen.getByRole('button', { name: 'Cette année' }))
    expect(await screen.findByText('Propriétaire : nom pas encore donné')).toBeTruthy()
    expect(screen.getByText('awa@test.bf, +22670000001')).toBeTruthy()
  })

  it('vendeurs : suspension avec motif, taux propre, article retiré', async () => {
    for (const p of ['shops.read', 'shops.manage', 'shops.commission', 'shops.verify']) permissions.add(p)
    wrap(<ShopsPage />)
    fireEvent.click(await screen.findByRole('button', { name: 'Voir Awa Mode' }))
    fireEvent.click(await screen.findByRole('tab', { name: 'Réglages' }))
    fireEvent.click(await screen.findByRole('button', { name: 'Suspendre' }))
    const confirm = screen.getByRole('button', { name: 'Suspendre la boutique' }) as HTMLButtonElement
    expect(confirm.disabled).toBe(true)
    fireEvent.change(screen.getByLabelText(/Motif de la suspension/), { target: { value: 'Fraude' } })
    fireEvent.click(confirm)
    await waitFor(() => expect(api.setShopSuspended).toHaveBeenCalledWith('s1', true, 'Fraude'))

    fireEvent.click(screen.getByLabelText('Taux propre à cette boutique'))
    fireEvent.change(screen.getByLabelText('Taux propre en pourcentage'), { target: { value: '5,5' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer la commission' }))
    await waitFor(() => expect(api.setCommission).toHaveBeenCalledWith(5.5, 's1'))

    fireEvent.click(screen.getByRole('tab', { name: /^Articles/ }))
    fireEvent.click(await screen.findByRole('button', { name: 'Retirer Robe' }))
    expect(catalog.listProducts).toHaveBeenCalledWith(expect.objectContaining({ shops: ['s1'] }))
    fireEvent.change(screen.getByLabelText(/Motif du retrait/), { target: { value: 'Contrefaçon' } })
    fireEvent.click(screen.getByRole('button', { name: 'Retirer l’article' }))
    await waitFor(() => expect(api.withdrawProduct).toHaveBeenCalledWith('p1', 'Contrefaçon'))
  })

  it('signalements : regroupés par article, motif obligatoire pour retirer', async () => {
    permissions.add('shops.read').add('shops.manage')
    const second = { ...report, id: 'r2', details: null }
    expect(groupReports([report, second, { ...report, id: 'r3', product_id: null }])).toHaveLength(2)
    api.fetchReports.mockResolvedValue([report, second])
    wrap(<ReportsPage />)
    expect(await screen.findByText(/2 signalements/)).toBeTruthy()
    expect(screen.getByText('Produit à la nicotine')).toBeTruthy()
    const apply = screen.getByRole('button', { name: 'Appliquer' }) as HTMLButtonElement
    expect(apply.disabled).toBe(true)
    fireEvent.change(screen.getByLabelText('Motif envoyé au vendeur'), { target: { value: 'Interdit' } })
    fireEvent.click(apply)
    await waitFor(() => expect(api.handleReport).toHaveBeenCalledWith('r1', 'remove_product', 'Interdit'))
    expect(await screen.findByText(/est retiré ; le vendeur est prévenu/)).toBeTruthy()
  })

  it('signalements : classer sans suite traite tous les signalements de l’article', async () => {
    permissions.add('shops.read').add('shops.manage')
    api.fetchReports.mockResolvedValue([report, { ...report, id: 'r2' }])
    wrap(<ReportsPage />)
    fireEvent.click(await screen.findByLabelText('Classer sans suite'))
    fireEvent.click(screen.getByRole('button', { name: 'Appliquer' }))
    await waitFor(() => expect(api.handleReport).toHaveBeenCalledTimes(2))
    expect(api.handleReport).toHaveBeenLastCalledWith('r2', 'dismiss', null)
  })

  it('badges : pièce ouverte à la demande, badge après les contrôles, refus avec motif', async () => {
    permissions.add('shops.verify')
    api.fetchBadgeRequests.mockResolvedValue([badge])
    api.openShopDocument.mockResolvedValue('https://exemple.test/recto.jpg')
    wrap(<BadgesPage />)
    const open = await screen.findByRole('button', { name: 'Ouvrir' })
    expect(api.openShopDocument).not.toHaveBeenCalled()
    fireEvent.click(open)
    expect(await screen.findByAltText('Pièce d’identité, recto')).toBeTruthy()
    const give = screen.getByRole('button', { name: 'Donner le badge' }) as HTMLButtonElement
    expect(give.disabled).toBe(true)
    for (const c of screen.getAllByRole('checkbox')) fireEvent.click(c)
    fireEvent.change(screen.getByLabelText(/Motif, si vous refusez/), { target: { value: 'Photo floue' } })
    fireEvent.click(screen.getByRole('button', { name: 'Refuser' }))
    await waitFor(() => expect(api.decideBadge).toHaveBeenCalledWith('b1', false, 'Photo floue'))
    fireEvent.click(await screen.findByRole('button', { name: 'Donner le badge' }))
    await waitFor(() => expect(api.decideBadge).toHaveBeenCalledTimes(1))
  })

  it('fiche vendeur : qui livre cette boutique', async () => {
    permissions.add('shops.read').add('shops.manage')
    wrap(<ShopsPage />)
    fireEvent.click((await screen.findAllByText('Awa Mode'))[0]!)
    fireEvent.click(await screen.findByRole('tab', { name: 'Réglages' }))
    fireEvent.click(await screen.findByLabelText('BurkiBuy livre ses commandes'))
    await waitFor(() => expect(api.setShopCarrier).toHaveBeenCalledWith('s1', 'platform'))
  })

  it('réglages : options, mots refusés et commission générale', async () => {
    permissions.add('settings.manage').add('shops.commission')
    api.getMarketSettings.mockResolvedValue({
      openEnabled: true,
      badgeEnabled: true,
      pickupEnabled: true,
      reportsEnabled: true,
      staffEdits: false,
      returnDaysMax: '90',
      reportsDailyMax: '10',
      documentMinutes: '10',
      maxProducts: '0',
      maxPhotos: '10',
      brandProposals: true,
      reviewReplies: true,
      questions: true,
      position: true,
      voice: true,
      brandAuto: false,
      bannersEnabled: true,
      bannersVerifiedOnly: false,
      brandPendingMax: '10',
      invitationDays: '7',
      invitationEmail: true,
      invitationMessage: '',
      defaultCarrier: 'seller',
      cityCarriers: [],
      cities: ['Banfora', 'Koudougou'],
      remindHours: '2',
      alertHours: '6',
      autoCancel: false,
      payoutMin: '5000',
      payoutHours: '24',
      payoutIdentity: true,
      debtLimit: '10000',
      debtWarn: '80',
      debtBlock: true,
      debtReopen: true,
      returnHours: '48',
      returnRemind: '12',
      contestDays: '3',
      returnClientPays: true,
      siteSections: [
        { id: 'flash', on: true },
        { id: 'shops', on: true },
        { id: 'brands', on: false },
      ],
      appSections: [
        { id: 'order', on: true },
        { id: 'best', on: false },
      ],
      siteHero: '3',
      siteFlashDays: '7',
      siteBudget: '5000',
      siteBlocks: '3',
      sitePage: '20',
      siteEmptyTypes: true,
      siteApp: false,
      blockedWords: [],
      rate: '',
    })
    function Market() {
      const m = useMarketForm()
      return (
        <>
          <MarketSettingsTab market={m} />
          <button onClick={() => m.save.mutate()}>Enregistrer</button>
          <output>{m.changes}</output>
        </>
      )
    }
    wrap(<Market />)
    fireEvent.click(await screen.findByLabelText('Ouverture de nouvelles boutiques'))
    fireEvent.change(screen.getByLabelText('Nouveau mot refusé'), { target: { value: 'tabac' } })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter' }))
    fireEvent.change(screen.getByLabelText('Taux appliqué par défaut'), { target: { value: '7,5' } })
    fireEvent.change(screen.getByLabelText('Ajouter une ville'), { target: { value: 'Koudougou' } })
    fireEvent.click(screen.getByLabelText('Annuler automatiquement'))
    fireEvent.change(screen.getByLabelText('Limite avant blocage'), { target: { value: '15000' } })
    fireEvent.click(screen.getByLabelText('Bloquer automatiquement'))
    fireEvent.change(screen.getByLabelText('Contester un refus'), { target: { value: '5' } })
    fireEvent.click(screen.getByLabelText('Transport payé par le client'))
    expect(screen.getByRole('status').textContent).toBe('9')
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() =>
      expect(api.saveMarketSettings).toHaveBeenCalledWith(
        expect.objectContaining({
          openEnabled: false,
          blockedWords: ['tabac'],
          cityCarriers: [{ city: 'Koudougou', carrier: 'platform' }],
          autoCancel: true,
          debtLimit: '15000',
          debtBlock: false,
          contestDays: '5',
          returnClientPays: false,
        }),
      ),
    )
    expect(api.setCommission).toHaveBeenCalledWith(7.5, null)
    // Lot C2 : une page avec sommaire ; les accueils sont rangés dans « Site et application ».
    const toc = screen.getByRole('navigation', { name: 'Sections de la market place' })
    expect([...toc.querySelectorAll('button')].map((b) => b.textContent)).toEqual([
      'Boutiques',
      'Commission',
      'Options des vendeurs',
      'Bannières des boutiques',
      'Paiement',
      'Argent des vendeurs',
      'Livraison des vendeurs',
      'Retours',
      'Articles des vendeurs',
      'Signalements et pièces',
      'Équipe',
    ])
    expect(screen.queryByText('Application Android')).toBeNull()
  })

  it('Site et application : ordre des accueils enregistré avec les réglages de la market place (lot C2)', async () => {
    permissions.add('settings.manage')
    api.getMarketSettings.mockResolvedValue({
      openEnabled: true,
      badgeEnabled: true,
      pickupEnabled: true,
      reportsEnabled: true,
      staffEdits: false,
      returnDaysMax: '90',
      reportsDailyMax: '10',
      documentMinutes: '10',
      maxProducts: '0',
      maxPhotos: '10',
      brandProposals: true,
      reviewReplies: true,
      questions: true,
      position: true,
      voice: true,
      brandAuto: false,
      bannersEnabled: true,
      bannersVerifiedOnly: false,
      brandPendingMax: '10',
      invitationDays: '7',
      invitationEmail: true,
      invitationMessage: '',
      defaultCarrier: 'seller',
      cityCarriers: [],
      cities: ['Banfora', 'Koudougou'],
      remindHours: '2',
      alertHours: '6',
      autoCancel: false,
      payoutMin: '5000',
      payoutHours: '24',
      payoutIdentity: true,
      debtLimit: '10000',
      debtWarn: '80',
      debtBlock: true,
      debtReopen: true,
      returnHours: '48',
      returnRemind: '12',
      contestDays: '3',
      returnClientPays: true,
      siteSections: [
        { id: 'flash', on: true },
        { id: 'shops', on: true },
        { id: 'brands', on: false },
      ],
      appSections: [
        { id: 'order', on: true },
        { id: 'best', on: false },
      ],
      siteHero: '3',
      siteFlashDays: '7',
      siteBudget: '5000',
      siteBlocks: '3',
      sitePage: '20',
      siteEmptyTypes: true,
      siteApp: false,
      blockedWords: [],
      rate: '',
    })
    function Harness() {
      const m = useMarketForm()
      if (!m.form) return null
      return (
        <>
          <SiteHomeSettings form={m.form} set={m.set} />
          <button type="button" onClick={() => m.save.mutate()}>
            Enregistrer
          </button>
        </>
      )
    }
    wrap(<Harness />)
    fireEvent.click(await screen.findByRole('button', { name: 'Monter Boutiques à découvrir' }))
    fireEvent.click(screen.getByLabelText('Afficher Promo'))
    fireEvent.click(screen.getByLabelText('Afficher Meilleures ventes (application)'))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() =>
      expect(api.saveMarketSettings).toHaveBeenCalledWith(
        expect.objectContaining({
          appSections: [
            { id: 'order', on: true },
            { id: 'best', on: true },
          ],
          siteSections: [
            { id: 'shops', on: true },
            { id: 'flash', on: false },
            { id: 'brands', on: false },
          ],
        }),
      ),
    )
  })

  it('bannière : retirée avec un motif envoyé au vendeur', async () => {
    permissions.add('shops.read').add('shops.manage')
    api.fetchShops.mockResolvedValue({ ...list, items: [{ ...shop, banner_path: 'boutiques/s1/a.jpg' }] })
    api.removeShopBanner.mockResolvedValue(undefined)
    wrap(<ShopsPage />)
    if (!screen.queryByAltText('Bannière de Awa Mode')) fireEvent.click((await screen.findAllByText('Awa Mode'))[0]!)
    fireEvent.click(await screen.findByRole('tab', { name: 'Réglages' }))
    fireEvent.click(await screen.findByRole('button', { name: 'Retirer la bannière' }))
    expect(screen.getByRole('button', { name: 'Retirer et prévenir le vendeur' })).toBeDisabled()
    fireEvent.click(screen.getByLabelText('Image choquante ou interdite'))
    fireEvent.click(screen.getByRole('button', { name: 'Retirer et prévenir le vendeur' }))
    await waitFor(() => expect(api.removeShopBanner).toHaveBeenCalledWith('s1', 'Image choquante ou interdite'))
  })
})
