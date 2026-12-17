import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { bodyHtml, emailHtml, emailText, title } from '../../../../../supabase/functions/admin-mailer/render'
import { AdminEmailSettingsTab } from './AdminEmailSettings'

const api = vi.hoisted(() => ({
  getAdminEmail: vi.fn(),
  getTemplates: vi.fn(),
  previewTemplate: vi.fn(),
  saveTemplate: vi.fn(),
  resetTemplate: vi.fn(),
  saveFooter: vi.fn(),
  testTemplate: vi.fn(),
}))
vi.mock('./adminEmailApi', async (orig) => ({ ...(await orig<typeof import('./adminEmailApi')>()), ...api }))

const M = (v: string) => `\uE000${v}\uE001`
const tags = [
  { tag: 'client.prenom', family: 'client', label: 'Prénom' },
  { tag: 'client.nom_complet', family: 'client', label: 'Nom complet' },
  { tag: 'commande.numero', family: 'commande', label: 'Numéro' },
  { tag: 'boutique.nom', family: 'boutique', label: 'Nom' },
]
const template = (event: string, label: string, modified = false) => ({
  event,
  label,
  group: 'Commandes',
  subject: '{{boutique.nom}} · Nouvelle commande {{commande.numero}}',
  body: 'Client : {{client.nom_complet}}',
  show_button: true,
  modified,
  default_subject: '{{boutique.nom}} · Nouvelle commande {{commande.numero}}',
  default_body: 'Client : {{client.nom_complet}}',
  tags,
})

function renderModels() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  render(
    <QueryClientProvider client={client}>
      <AdminEmailSettingsTab />
    </QueryClientProvider>,
  )
  fireEvent.click(screen.getByRole('tab', { name: 'Modèles' }))
}

describe('Mise en page des e-mails (partagée avec l’expéditeur)', () => {
  it('mise en forme, tableau des articles, valeurs gardées telles quelles', () => {
    const html = bodyHtml(`Bonjour **${M('Awa')}**\n\n[[articles]]\n\n- ${M('**x** [a](https://evil.bf)')}`, [
      { article: 'T-shirt', variante: 'Noir · M', quantite: 2, prix: '10 000 FCFA' },
    ])
    expect(html).toContain('<strong>Awa</strong>')
    expect(html).toContain('<td style="')
    expect(html).toContain('Noir · M')
    expect(html).toContain('**x** [a](https://evil.bf)')
    expect(html).not.toContain('href="https://evil.bf"')
  })

  it('lien avec une balise, HTML échappé, titre sans le nom de la boutique', () => {
    expect(bodyHtml(`[Voir](${M('https://console.bf/c/1')}) <b>`)).toContain('href="https://console.bf/c/1"')
    expect(bodyHtml('<script>')).toContain('&lt;script&gt;')
    expect(title('MON MOOD. · Paiement', 'MON MOOD.')).toBe('Paiement')
    const page = emailHtml({
      subject: 'S',
      body: 'B',
      logo: 'https://x.bf/email/logo.png',
      link: 'https://x.bf',
      footer: 'P',
    })
    expect(page).toContain('src="https://x.bf/email/logo.png"')
    expect(page).toContain('Ouvrir dans la console')
    expect(
      emailText({
        subject: 'S',
        body: `**${M('A')}**\n\n[[articles]]`,
        articles: [{ article: 'T', quantite: 1, prix: '5 FCFA' }],
      }),
    ).toBe('A\n\n- T × 1 : 5 FCFA')
  })
})

describe('Modèles d’e-mails (ME2)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.getAdminEmail.mockResolvedValue({
      recipients: ['patron@fasosoft.com'],
      sender: 'n@fasosoft.com',
      configured: true,
      events: [],
      sent_7d: 0,
      pending: 0,
      failed_7d: 0,
      last_sent_at: null,
      last_error: null,
    })
    api.getTemplates.mockResolvedValue({
      footer: '{{boutique.nom}}',
      templates: [
        template('order.new', 'Nouvelle commande d’un client', true),
        template('order.staff', 'Commande saisie'),
      ],
    })
    api.previewTemplate.mockResolvedValue({
      subject: 'MON MOOD. · Nouvelle commande MM-000131',
      body: `Client : ${M('Ouédraogo Awa')}`,
      footer: 'MON MOOD.',
      articles: [],
      values: { 'client.prenom': 'Awa', 'client.nom_complet': 'Ouédraogo Awa', 'commande.numero': 'MM-000131' },
    })
    api.saveTemplate.mockResolvedValue(undefined)
    api.resetTemplate.mockResolvedValue(undefined)
    api.testTemplate.mockResolvedValue(undefined)
    api.saveFooter.mockResolvedValue(undefined)
  })

  it('liste : modifié ou par défaut ; aperçu avec la commande d’exemple', async () => {
    renderModels()
    expect(await screen.findByText('Modifié')).toBeTruthy()
    expect(screen.getByText('Par défaut')).toBeTruthy()
    expect(await screen.findByText('avec la commande MM-000131')).toBeTruthy()
    expect(screen.getByTitle('Aperçu de l’e-mail')).toBeTruthy()
  })

  it('insérer une information au curseur puis enregistrer', async () => {
    renderModels()
    const body = (await screen.findByLabelText('Texte')) as HTMLTextAreaElement
    fireEvent.change(body, { target: { value: 'Bonjour ' } })
    body.setSelectionRange(8, 8)
    fireEvent.click(screen.getByRole('button', { name: '+ Insérer une information' }))
    fireEvent.click(await screen.findByRole('button', { name: /Prénom/ }))
    expect(body.value).toBe('Bonjour {{client.prenom}}')
    fireEvent.click(screen.getByRole('switch'))
    fireEvent.click(screen.getByRole('button', { name: /Enregistrer le modèle/ }))
    await waitFor(() =>
      expect(api.saveTemplate).toHaveBeenCalledWith(
        'order.new',
        '{{boutique.nom}} · Nouvelle commande {{commande.numero}}',
        'Bonjour {{client.prenom}}',
        false,
      ),
    )
  })

  it('test et retour au texte d’origine', async () => {
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    renderModels()
    fireEvent.click(await screen.findByRole('button', { name: /Envoyer ce modèle en test/ }))
    await waitFor(() => expect(api.testTemplate).toHaveBeenCalledWith('order.new'))
    fireEvent.click(screen.getByRole('button', { name: 'Revenir au texte d’origine' }))
    await waitFor(() => expect(api.resetTemplate).toHaveBeenCalledWith('order.new'))
  })
})
