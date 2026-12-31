import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { MemoryRouter } from 'react-router'
import { newSettingsValues, parseNewSettings } from './newSettings'
import { SettingsPage } from './SettingsPage'
import { DEFAULT_SHARE_MESSAGE, exampleNumber, parseAmount, sharePreview, ussdPreview } from './settingsApi'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({
    permissions,
    session: null,
    loading: false,
    permissionsLoading: false,
    signOut: vi.fn(),
  }),
}))
const api = vi.hoisted(() => ({ getSettings: vi.fn(), saveSettings: vi.fn() }))
vi.mock('./settingsApi', async (orig) => ({
  ...(await orig<typeof import('./settingsApi')>()),
  ...api,
}))
const market = vi.hoisted(() => ({ getMarketSettings: vi.fn(), saveMarketSettings: vi.fn() }))
vi.mock('../shops/shopsApi', async (orig) => ({
  ...(await orig<typeof import('../shops/shopsApi')>()),
  ...market,
}))

/** Ouvre une rubrique du menu de gauche (lot 3). */
async function openSection(label: string) {
  const nav = await screen.findByRole('navigation', { name: 'Sections des paramètres' })
  fireEvent.click(within(nav).getByRole('button', { name: new RegExp(`^${label}`) }))
}

function renderPage(search = '') {
  const client = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[`/parametres${search}`]}>
        <SettingsPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

const base = {
  ...parseNewSettings({}),
  deliveryEnabled: true,
  pickupEnabled: true,
  pickupPlace: '',
  whatsapp: '+22667402044',
  defaultFee: '',
  cityFees: [{ city: 'Ouagadougou', fee: '1000' }],
  cancel: 'received' as const,
  prefix: 'BB-',
  digits: 6,
  cities: ['Ouagadougou', 'Bobo-Dioulasso', 'Koudougou'],
  discountAsAmount: true,
  salesMin: '10',
  salesOnCards: true,
  salesOnProduct: true,
  shareMessage: DEFAULT_SHARE_MESSAGE,
  appUrl: 'https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy',
  limitToStock: true,
  maxQty: '0',
  lowStockNote: true,
  promoBlink: true,
  imageDownload: true,
  leadHours: [{ city: 'Bobo-Dioulasso', hours: '24' }],
  defaultLeadHours: '48',
  returnsEnabled: true,
  returnDays: '7',
  returnConditions: 'Article non porté, non lavé, avec ses étiquettes.',
  mobileMoney: {
    orange_money: {
      enabled: true,
      number: '+22667402044',
      holder: 'KOURA Toussaint',
      ussd: '*144*2*1*{numero}*{montant}#',
    },
    moov_money: {
      enabled: true,
      number: '+22671222228',
      holder: 'KOURA Toussaint',
      ussd: '*555*2*1*{numero}*{montant}#',
    },
  },
  proofsEnabled: true,
  quickMessages: ['Votre commande vous attend à la boutique.'],
  faq: [{ q: 'Comment payer ma commande ?', a: 'À la réception.' }],
  sellerHelp: [{ kind: 'guide' as const, q: 'Réussir ses photos', a: 'De la lumière du jour.' }],
  guarantees: [{ icon: 'cash' as const, text: 'Paiement à la livraison', enabled: true }],
  reassurance: [{ title: 'Achat protégé', subtitle: 'Échangé ou remboursé' }],
  sizes: ['S', 'M', 'L'],
  palette: ['#111827'],
  loyalMin: '2',
  relaunchDays: '60',
  announcementsWeekly: '2',
  growthThreshold: '10',
  cancelThreshold: '10',
  identity: {
    name: 'BurkiBuy',
    address: '',
    city: 'Ouagadougou',
    phone: '',
    email: '',
    rccm: '',
    ifu: '',
    receiptFooter: '',
    showWhatsapp: true,
  },
}

describe('Paramètres (lot 8.1)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.getSettings.mockResolvedValue(base)
    api.saveSettings.mockResolvedValue(undefined)
    market.getMarketSettings.mockReturnValue(new Promise(() => {}))
  })

  it('montants et exemple de numéro', () => {
    expect(parseAmount('1 500')).toBe(1500)
    expect(parseAmount('')).toBeNull()
    expect(parseAmount('12a')).toBeNaN()
    expect(exampleNumber('CMD-', 4)).toBe('CMD-0001')
  })

  it('réservé à settings.manage', () => {
    renderPage()
    expect(screen.getByRole('status')).toHaveTextContent('paramètres')
    expect(api.getSettings).not.toHaveBeenCalled()
  })

  it('ajoute une ville, change le lieu de retrait et enregistre', async () => {
    permissions.add('settings.manage')
    renderPage()
    await openSection('Commandes et livraison')
    expect(await screen.findByDisplayValue('+22667402044')).toBeInTheDocument()
    expect(screen.getByText(/Exemple : BB-000001/)).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Lieu de retrait'), {
      target: { value: 'Gounghin' },
    })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter une ville' }))
    const selects = screen.getAllByLabelText('Ville')
    fireEvent.change(selects[1]!, { target: { value: 'Koudougou' } })
    fireEvent.change(screen.getAllByLabelText('Frais (FCFA)')[1]!, {
      target: { value: '2 000' },
    })
    fireEvent.click(screen.getByRole('radio', { name: 'Avant préparation' }))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() =>
      expect(api.saveSettings).toHaveBeenCalledWith({
        ...base,
        pickupPlace: 'Gounghin',
        cancel: 'approved',
        cityFees: [
          { city: 'Ouagadougou', fee: '1000' },
          { city: 'Koudougou', fee: '2 000' },
        ],
      }),
    )
    expect(await screen.findByText('Paramètres enregistrés.')).toBeInTheDocument()
  })

  it('liste des sections dans l’ordre de l’application (lot C2)', async () => {
    permissions.add('settings.manage')
    renderPage()
    const list = await screen.findByRole('navigation', { name: 'Sections des paramètres' })
    expect([...list.querySelectorAll('b')].map((b) => b.textContent)).toEqual([
      'Place de marché',
      'Commandes et livraison',
      'Paiements',
      'Site et application',
      'Catalogue et clients',
      'Textes et messages',
      'Alertes de l’équipe',
      'Fidélité',
      'E-mails',
      'Identité de BurkiBuy',
    ])
    expect(screen.queryByRole('button', { name: 'Enregistrer' })).toBeNull()
  })

  it('aperçu du message de partage', () => {
    expect(sharePreview(DEFAULT_SHARE_MESSAGE, 'https://x.test/app')).toBe(
      'Regarde « T-shirt Burkina Fière » sur BurkiBuy : 4 000 FCFA. https://x.test/app',
    )
    expect(sharePreview('{nom} à {prix} {lien}', '')).toBe('T-shirt Burkina Fière à 4 000 FCFA')
  })

  it('Boutique en ligne (lot F1) : remise en pourcentage, seuil des ventes, maximum par article', async () => {
    permissions.add('settings.manage')
    market.getMarketSettings.mockResolvedValue({ siteSections: [{ id: 'flash', on: true }], appSections: [] })
    renderPage('?section=boutique')
    await screen.findByRole('heading', { name: 'Affichage des promotions' })
    expect(screen.getByRole('heading', { name: 'Affichage des promotions' })).toBeInTheDocument()
    // Lot C2 : les accueils de l'application et du site sont rangés ici.
    expect(await screen.findByRole('heading', { name: 'Site des clients' })).toBeInTheDocument()
    fireEvent.click(screen.getByRole('radio', { name: /Pourcentage/ }))
    fireEvent.change(screen.getByLabelText(/Afficher « N vendus » à partir de/), { target: { value: '5' } })
    fireEvent.change(screen.getByLabelText(/Maximum par commande et par article/), { target: { value: '3' } })
    fireEvent.click(screen.getByRole('switch', { name: 'Sur les cartes' }))
    expect(screen.getByTestId('share-preview')).toHaveTextContent('com.fasosoft.burkibuy')
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(api.saveSettings).toHaveBeenCalled())
    expect(market.saveMarketSettings).not.toHaveBeenCalled()
    expect(api.saveSettings.mock.calls[0]?.[0]).toMatchObject({
      discountAsAmount: false,
      salesMin: '5',
      maxQty: '3',
      salesOnCards: false,
    })
  })

  it('aperçu du code à composer', () => {
    expect(ussdPreview('*144*2*1*{numero}*{montant}#', '+226 67 40 20 44', 12500)).toBe('*144*2*1*67402044*12500#')
  })

  it('Lot F2 : délai de retour, messages rapides, tailles gardées, identité', async () => {
    permissions.add('settings.manage')
    renderPage()
    await openSection('Commandes et livraison')
    fireEvent.change(await screen.findByLabelText(/Délai de retour/), { target: { value: '10' } })
    await openSection('Paiements')
    expect(screen.getByText('*144*2*1*67402044*12500#')).toBeInTheDocument()
    await openSection('Textes et messages')
    fireEvent.change(screen.getByLabelText('Nouveau message rapide'), { target: { value: 'Prêt demain.' } })
    fireEvent.click(screen.getByRole('button', { name: '+ Ajouter' }))
    fireEvent.click(screen.getByRole('button', { name: 'Monter le message 2' }))
    await openSection('Catalogue et clients')
    expect(screen.queryByText('Tailles proposées')).toBeNull()
    await openSection('Identité de BurkiBuy')
    fireEvent.change(screen.getByLabelText('RCCM'), { target: { value: 'BF-OUA-2026-B-1' } })
    expect(screen.getByTestId('receipt-preview')).toHaveTextContent('RCCM BF-OUA-2026-B-1')
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(api.saveSettings).toHaveBeenCalled())
    expect(api.saveSettings.mock.calls[0]?.[0]).toMatchObject({
      returnDays: '10',
      quickMessages: ['Prêt demain.', 'Votre commande vous attend à la boutique.'],
      sizes: ['S', 'M', 'L'],
      identity: { rccm: 'BF-OUA-2026-B-1' },
    })
  })

  it('lot 5 : livraison offerte, heures, bandeau et alertes', async () => {
    permissions.add('settings.manage')
    renderPage('?section=commandes')
    fireEvent.click(await screen.findByRole('switch', { name: 'Livraison offerte' }))
    fireEvent.click(screen.getByRole('checkbox', { name: 'Bobo-Dioulasso' }))
    fireEvent.click(screen.getByRole('checkbox', { name: 'Ouagadougou' }))
    fireEvent.click(screen.getByRole('radio', { name: 'La boutique' }))
    fireEvent.click(screen.getByRole('switch', { name: 'Samedi' }))
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter un jour' }))
    fireEvent.change(screen.getByLabelText('Date du jour férié'), { target: { value: '2027-01-01' } })
    fireEvent.change(screen.getByLabelText('Nom du jour férié'), { target: { value: 'Nouvel An' } })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter' }))
    expect(screen.getByText('01/01/2027')).toBeInTheDocument()
    await openSection('Alertes de l’équipe')
    fireEvent.click(screen.getByRole('checkbox', { name: 'Retrait demandé, Caissier(ère)' }))
    await openSection('Site et application')
    fireEvent.change(screen.getByLabelText('Texte'), { target: { value: 'Bonnes fêtes' } })
    fireEvent.click(screen.getByRole('radio', { name: 'Rouge' }))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(api.saveSettings).toHaveBeenCalled())
    const sent = newSettingsValues(api.saveSettings.mock.calls[0]?.[0])
    expect(sent).toMatchObject({
      'delivery.free_enabled': true,
      'delivery.free_cities': ['Ouagadougou', 'Bobo-Dioulasso'],
      'delivery.free_payer': 'shop',
      'delivery.service_hours': { 6: ['08:00', '18:00'] },
      'delivery.holidays': [{ date: '2027-01-01', name: 'Nouvel An' }],
      'team.alerts': { payout: ['caissier'] },
      'app.notice': { on: false, text: 'Bonnes fêtes', color: 'red', from: null },
    })
  })

  it('guide de démarrage : textes, partie coupée, jamais de version envoyée', async () => {
    permissions.add('settings.manage')
    const text = (n: number) => Array.from({ length: n }, (_, i) => ({ title: `T${i}`, text: `X${i}` }))
    api.getSettings.mockResolvedValueOnce({
      ...base,
      ...parseNewSettings({
        'app.guide': {
          on: true,
          version: 3,
          order: { on: true, title: 'Suivez votre commande pas à pas', items: text(4) },
          protection: { on: true, title: 'Protégé', items: text(3), warning_title: 'Payez ici', warning: 'Jamais dehors.' },
          bubbles: { on: true, items: text(4) },
        },
      }),
    })
    renderPage('?section=boutique')
    fireEvent.click(await screen.findByRole('button', { name: 'Modifier les textes : Comment se passe une commande' }))
    fireEvent.change(screen.getByLabelText('Titre de la page'), { target: { value: 'Ma commande' } })
    fireEvent.click(screen.getByRole('switch', { name: 'Bulles sur l’accueil' }))
    fireEvent.click(screen.getByRole('button', { name: 'Montrer' }))
    const box = screen.getByRole('dialog', { name: /Montrer de nouveau le guide/ })
    fireEvent.click(within(box).getByRole('button', { name: 'Annuler' }))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(api.saveSettings).toHaveBeenCalled())
    const form = api.saveSettings.mock.calls[0]?.[0]
    const guide = newSettingsValues(form)['app.guide'] as Record<string, unknown>
    expect(guide).toMatchObject({ on: true, order: { title: 'Ma commande', items: text(4) }, bubbles: { on: false } })
    expect(guide).not.toHaveProperty('version')
    form.guide.order.items[0].text = ' '
    expect(() => newSettingsValues(form)).toThrow('Comment se passe une commande')
  })

  it('lot 5 : la maintenance se confirme en tapant FERMER', async () => {
    permissions.add('settings.manage')
    renderPage('?section=boutique')
    fireEvent.click(await screen.findByRole('switch', { name: 'Mode maintenance' }))
    const box = screen.getByRole('dialog', { name: 'Passer en maintenance ?' })
    const go = within(box).getByRole('button', { name: 'Fermer aux clients' })
    fireEvent.change(within(box).getByLabelText('Tapez FERMER pour confirmer'), { target: { value: 'fermer' } })
    expect(go).toBeDisabled()
    fireEvent.change(within(box).getByLabelText('Tapez FERMER pour confirmer'), { target: { value: 'FERMER' } })
    expect(go).toBeEnabled()
    fireEvent.click(within(box).getByRole('button', { name: 'Annuler' }))
    expect(screen.queryByRole('dialog')).toBeNull()
    expect(screen.getByRole('switch', { name: 'Mode maintenance' })).not.toBeChecked()
  })

})
