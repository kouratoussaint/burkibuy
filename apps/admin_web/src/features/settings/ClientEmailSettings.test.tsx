import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { emailHtml, emailText } from '../../../../../supabase/functions/admin-mailer/render'
import { CustomerEmails } from '../customers/CustomerEmails'
import { UnsubscribePage } from '../emails/UnsubscribePage'
import { ClientEmailSettingsTab } from './ClientEmailSettings'
import { emailStatus } from './clientEmailApi'

const api = vi.hoisted(() => ({
  getClientEmail: vi.fn(),
  saveClientEmail: vi.fn(),
  getClientTemplates: vi.fn(),
  previewClientTemplate: vi.fn(),
  setClientEvent: vi.fn(),
  getCustomerEmails: vi.fn(),
  setCustomerEmail: vi.fn(),
}))
vi.mock('./clientEmailApi', async (orig) => ({ ...(await orig<typeof import('./clientEmailApi')>()), ...api }))
const rpc = vi.hoisted(() => vi.fn())
vi.mock('../../lib/supabase', () => ({ supabase: { rpc } }))

const wrap = (ui: React.ReactNode) => {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={client}>{ui}</QueryClientProvider>)
}

const settings = {
  enabled: false,
  sender: 'notifications@burkibuy.com',
  reply_to: null,
  attach_receipt: true,
  button_url: 'https://exemple.bf/burkibuy.apk',
  button_label: 'Télécharger l’application',
  daily_limit: 300,
  usage: { limit: 300, team: 0, orders: 61, promotions: 25, account: 26 },
  account_smtp: false,
  configured: true,
  events: [
    { code: 'order.received', label: 'Commande reçue', group: 'orders', enabled: true },
    { code: 'payment.received', label: 'Paiement reçu', group: 'orders', enabled: true },
    { code: 'promo.announcement', label: 'Annonces de la boutique', group: 'promotions', enabled: false },
  ],
  pending: 0,
  failed_7d: 0,
  last_error: null,
}

describe('E-mails aux clients (D96)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.getClientEmail.mockResolvedValue(settings)
    api.saveClientEmail.mockResolvedValue(undefined)
    api.getClientTemplates.mockResolvedValue({
      footer: '{{boutique.nom}}',
      templates: [
        {
          event: 'order.received',
          label: 'Commande reçue',
          group: 'Commandes',
          enabled: true,
          subject: 'Votre commande {{commande.numero}} est bien reçue',
          body: 'Bonjour {{client.prenom}},',
          show_button: true,
          modified: false,
          default_subject: 'x',
          default_body: 'y',
          tags: [{ tag: 'client.prenom', family: 'client', label: 'Prénom' }],
        },
      ],
    })
    api.previewClientTemplate.mockResolvedValue({
      subject: 'Votre commande BB-000131 est bien reçue',
      body: 'Bonjour \uE000Awa\uE001,',
      footer: 'BurkiBuy',
      articles: null,
      values: { 'client.prenom': 'Awa' },
      link: 'https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy',
      notice: 'Vous recevez cet e-mail parce que vous avez passé une commande.',
      unsubscribe: false,
    })
    api.setClientEvent.mockResolvedValue(undefined)
  })

  it('réglages : quota du jour, envoi activé, annonces, reçu joint, enregistrement', async () => {
    wrap(<ClientEmailSettingsTab />)
    expect(await screen.findByText('112')).toBeTruthy()
    expect(screen.getByText(/Compte 26 · Commandes 61 · Promotions 25 · Équipe 0/)).toBeTruthy()
    expect(screen.getByText('Clé SMTP à ajouter')).toBeTruthy()
    expect(screen.getByText(/Paiement reçu \(reçu PDF joint\)/)).toBeTruthy()
    fireEvent.click(screen.getByRole('switch', { name: 'Envoyer des e-mails aux clients' }))
    fireEvent.change(screen.getByPlaceholderText('contact@burkibuy.com'), { target: { value: 'contact@burkibuy.com' } })
    fireEvent.click(screen.getByRole('switch', { name: 'Annonces de la boutique' }))
    fireEvent.click(screen.getByRole('button', { name: /Enregistrer/ }))
    await waitFor(() =>
      expect(api.saveClientEmail).toHaveBeenCalledWith({
        enabled: true,
        replyTo: 'contact@burkibuy.com',
        attachReceipt: true,
        buttonUrl: 'https://exemple.bf/burkibuy.apk',
        buttonLabel: 'Télécharger l’application',
        dailyLimit: '300',
        events: { 'order.received': true, 'payment.received': true, 'promo.announcement': true },
      }),
    )
  })

  it('modèles : bouton « Ouvrir l’application », interrupteur de l’e-mail', async () => {
    wrap(<ClientEmailSettingsTab />)
    fireEvent.click(await screen.findByRole('tab', { name: 'Modèles' }))
    expect(await screen.findByText('Bouton « Ouvrir l’application »')).toBeTruthy()
    fireEvent.click(screen.getByRole('switch', { name: 'E-mail envoyé aux clients' }))
    await waitFor(() => expect(api.setClientEvent).toHaveBeenCalledWith('order.received', false))
  })

  it('mise en page client : bouton, mention, lien de désabonnement', () => {
    const e = {
      subject: 'De retour en stock',
      body: 'Bonjour,',
      link: 'https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy',
      button: 'Ouvrir l’application',
      notice: 'Vous recevez cet e-mail parce que vous avez accepté les e-mails Promotions.',
      unsubscribe: 'https://burkibuy.com/app/desabonnement?t=abc',
    }
    const html = emailHtml(e)
    expect(html).toContain('>Ouvrir l’application</a>')
    expect(html).toContain('Ne plus recevoir ces e-mails</a>')
    expect(html).toContain('accepté les e-mails Promotions')
    expect(emailText(e)).toContain(
      'Ne plus recevoir ces e-mails : https://burkibuy.com/app/desabonnement?t=abc',
    )
    expect(emailHtml({ ...e, unsubscribe: 'javascript:alert(1)' })).not.toContain('Ne plus recevoir')
  })

  it('fiche client : adresse, choix du client, e-mails envoyés ou non', async () => {
    api.getCustomerEmails.mockResolvedValue({
      email: 'awa@test.bf',
      source: 'compte',
      orders: true,
      promotions: false,
      can_edit: false,
      items: [
        {
          id: 2,
          created_at: '2026-12-17T09:42:00Z',
          sent_at: '2026-12-17T09:42:00Z',
          event: 'order.received',
          label: 'Commande reçue',
          subject: 'Votre commande BB-000131 est bien reçue',
          status: 'sent',
          reason: null,
          order_id: null,
        },
        {
          id: 1,
          created_at: '2026-12-15T18:02:00Z',
          sent_at: null,
          event: 'alert.back_in_stock',
          label: 'De retour en stock',
          subject: null,
          status: 'skipped',
          reason: 'Promotions coupées par le client',
          order_id: null,
        },
      ],
    })
    wrap(<CustomerEmails userId="c1" />)
    expect(await screen.findByText('Votre commande BB-000131 est bien reçue')).toBeTruthy()
    expect(screen.getByText('Non envoyé : promotions coupées par le client')).toBeTruthy()
    expect(screen.queryByText('Modifier l’adresse')).toBeNull()
    expect(emailStatus({ status: 'failed' } as never).text).toBe('Échec')
  })

  it('désabonnement sans connexion, puis retour aux promotions', async () => {
    rpc.mockResolvedValueOnce({ data: { email: 'a•••@test.bf', promotions: false }, error: null })
    rpc.mockResolvedValueOnce({ data: { email: 'a•••@test.bf', promotions: true }, error: null })
    wrap(
      <MemoryRouter initialEntries={['/desabonnement?t=abc']}>
        <Routes>
          <Route path="/desabonnement" element={<UnsubscribePage />} />
        </Routes>
      </MemoryRouter>,
    )
    expect(await screen.findByText('C’est fait')).toBeTruthy()
    expect(rpc).toHaveBeenCalledWith('email_unsubscribe', { p_token: 'abc', p_subscribe: false })
    fireEvent.click(screen.getByRole('button', { name: 'Recevoir de nouveau les promotions' }))
    expect(await screen.findByText('C’est noté')).toBeTruthy()
  })
})
