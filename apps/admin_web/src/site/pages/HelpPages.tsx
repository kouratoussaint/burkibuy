import { useMutation, useQueryClient } from '@tanstack/react-query'
import { Link, useNavigate } from 'react-router'
import { ensureSession, rpc, SiteError } from '../api'
import { identity, mobileMoney, setting, useSite, whatsappUrl } from '../context'
import { localPhone, money } from '../format'
import { Crumbs, Empty, Notice, Section } from '../parts'
import { SiteIcon } from '../SiteIcon'
import { usePageTitle } from '../usePageTitle'

/** « Suivre ma commande » : numéro et WhatsApp, sans compte (même fonction que l'application). */
export function TrackPage() {
  usePageTitle('Suivre ma commande')
  const { member } = useSite()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const find = useMutation({
    mutationFn: async (f: FormData) => {
      await ensureSession()
      const r = await rpc<{ order_id?: string; error?: string }>('find_guest_order', { p_number: String(f.get('number') ?? '').trim(), p_phone: String(f.get('phone') ?? '') })
      if (r.order_id) return r.order_id
      throw new SiteError(
        r.error === 'account'
          ? 'Cette commande est liée à un compte : connectez-vous pour la suivre.'
          : r.error === 'invalid'
            ? 'Indiquez le numéro de commande et le numéro WhatsApp utilisés.'
            : 'Aucune commande ne correspond à ce numéro et à ce WhatsApp.',
      )
    },
    onSuccess: async (id) => {
      await queryClient.invalidateQueries({ queryKey: ['site', 'orders'] })
      void navigate(`/commande/${id}`)
    },
  })
  return (
    <>
      <Crumbs items={[{ label: 'Accueil', to: '/' }, { label: 'Suivre ma commande' }]} />
      <section className="s-box s-narrow s-center">
        <h1 className="s-title">Suivre ma commande</h1>
        <form
          className="s-stack"
          onSubmit={(e) => {
            e.preventDefault()
            find.mutate(new FormData(e.currentTarget))
          }}
        >
          <label className="s-field">
            Numéro de commande
            <input name="number" placeholder="BB-000136" autoCapitalize="characters" maxLength={30} />
          </label>
          <label className="s-field">
            Numéro WhatsApp utilisé
            <input name="phone" type="tel" autoComplete="tel-national" placeholder="70 00 00 00" />
          </label>
          {find.isError && <Notice>{find.error.message}</Notice>}
          <button type="submit" className="s-btn" disabled={find.isPending}>
            {find.isPending ? 'Recherche…' : 'Voir ma commande'}
          </button>
        </form>
        <Link to={member ? '/compte/commandes' : '/connexion?suite=/compte/commandes'} className="s-textbtn">
          {member ? 'Toutes mes commandes' : 'Se connecter à mon compte'}
        </Link>
      </section>
    </>
  )
}

export function HelpPage() {
  usePageTitle('Aide')
  const { menu } = useSite()
  const who = identity(menu)
  const faq = Array.isArray(menu.settings['help.faq']) ? (menu.settings['help.faq'] as { q?: string; a?: string }[]).filter((e) => e.q && e.a) : []
  const freeCities = Array.isArray(menu.settings['delivery.free_cities']) ? (menu.settings['delivery.free_cities'] as string[]) : []
  const lead = menu.settings['delivery.lead_hours'] as Record<string, number> | undefined
  return (
    <>
      <Crumbs items={[{ label: 'Accueil', to: '/' }, { label: 'Aide' }]} />
      <h1 className="s-title">Centre d’aide</h1>
      <div className="s-two">
        <div className="s-stack">
          <Section title="Livraison et retrait" icon="truck" id="livraison">
            <ul>
              {Object.entries(lead ?? {}).map(([c, h]) => (
                <li key={c}>
                  {c} : {h} h, quand le vendeur est dans la ville
                </li>
              ))}
              <li>Autres villes : {setting(menu, 'delivery.default_lead_hours', 24)} h</li>
              {menu.delivery_from != null && <li>Frais à partir de {money(menu.delivery_from)}, comptés une fois par vendeur</li>}
              {setting(menu, 'delivery.free_enabled', false) && (
                <li>
                  Livraison offerte dès {money(setting(menu, 'delivery.free_min', 25000))} chez une même boutique
                  {freeCities.length > 0 && `, à ${freeCities.join(', ')}`}
                </li>
              )}
              <li>Retrait gratuit chez les vendeurs qui le proposent</li>
            </ul>
          </Section>
          {setting(menu, 'returns.enabled', true) && (
            <Section title="Retours et échanges" icon="ret" id="retours">
              <p>
                Vous avez au moins {setting(menu, 'returns.window_days', 7)} jours après la livraison. La demande se fait depuis la commande, dans Mon compte.
              </p>
              <p>{setting(menu, 'returns.conditions', '')}</p>
            </Section>
          )}
          <Section title="Payer" icon="wallet" id="paiement">
            <p>À la réception, en espèces ou par mobile money. Vous pouvez aussi payer d’avance à ces numéros, au nom de BurkiBuy :</p>
            <ul>
              {mobileMoney(menu).map((m) => (
                <li key={m.code}>
                  {m.label} : <b>{localPhone(m.number)}</b>
                </li>
              ))}
            </ul>
          </Section>
        </div>
        <div className="s-stack">
          {faq.length > 0 && (
            <Section title="Questions fréquentes" icon="help">
              {faq.map((e) => (
                <details key={e.q} className="s-faq">
                  <summary>{e.q}</summary>
                  <p>{e.a}</p>
                </details>
              ))}
            </Section>
          )}
          <section className="s-box">
            <h2 className="s-h3">Nous écrire</h2>
            <a className="s-btn" href={whatsappUrl(menu, 'Bonjour BurkiBuy,')} target="_blank" rel="noreferrer">
              <SiteIcon name="chat" size={18} />
              WhatsApp
            </a>
            <p>
              {localPhone(who.phone)}
              <br />
              {who.email}
              <br />
              {who.city}
            </p>
          </section>
        </div>
      </div>
    </>
  )
}

export function NotFoundPage() {
  usePageTitle('Page introuvable')
  return (
    <Empty icon="search" title="Page introuvable">
      <Link to="/" className="s-btn">
        Retour à l’accueil
      </Link>
    </Empty>
  )
}
