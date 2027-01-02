import { OffersSettings } from '../offers/OffersSettings'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { Icon, type IconName } from '../../ui/Icon'
import '../../ui/list/list.css'
import '../../ui/list/window.css'
import { MarketSettingsTab, SiteHomeSettings } from '../shops/MarketSettings'
import { useMarketForm } from '../shops/useMarketForm'
import { AdminEmailSettingsTab } from './AdminEmailSettings'
import { ClientEmailSettingsTab } from './ClientEmailSettings'
import { countChanges } from './countChanges'
import { LoyaltySettings } from './LoyaltySettings'
import { TasteSettings } from '../taste/TasteSettings'
import { DailySettings } from '../daily/DailySettings'
import { DeliveryRules, GuideSettings, NoticeSettings, TeamAlertSettings } from './NewSettings'
import { getSettings, saveSettings, type ShopSettings } from './settingsApi'
import { findSettings } from './settingsIndex'
import { CatalogClientSettings, IdentitySettings, OrderSettings, PaymentSettings, ShopDisplaySettings, TextSettings } from './SettingsSections'

type Tab = 'marche' | 'commandes' | 'paiements' | 'boutique' | 'catalogue' | 'textes' | 'alertes' | 'fidelite' | 'emails' | 'identite'
type Tone = 'ok' | 'wait' | 'info' | 'mute'

/** Paramètres en liste (lot C2, maquette C2-3-W-Parametres), dans le même ordre que l'application. */
const SECTIONS: { id: Tab; label: string; hint: string; icon: IconName; tone: Tone }[] = [
  {
    id: 'marche',
    label: 'Market place',
    hint: 'Boutiques, paiement à la livraison, argent des vendeurs, livraison des vendeurs, retours, articles',
    icon: 'shop',
    tone: 'ok',
  },
  { id: 'commandes', label: 'Commandes et livraison', hint: 'Livraison offerte, délais, frais, heures de service', icon: 'box', tone: 'info' },
  { id: 'paiements', label: 'Paiements', hint: 'Orange Money, Moov Money, captures', icon: 'wallet', tone: 'ok' },
  { id: 'boutique', label: 'Site et application', hint: 'Bandeau, maintenance, accueil, promo', icon: 'eye', tone: 'info' },
  { id: 'catalogue', label: 'Catalogue et clients', hint: 'Teintes, clients, rapport', icon: 'bag', tone: 'info' },
  { id: 'textes', label: 'Textes et messages', hint: 'Messages rapides, garanties, fiche', icon: 'chat', tone: 'mute' },
  { id: 'alertes', label: 'Alertes de l’équipe', hint: 'Qui reçoit quoi, résumé du soir', icon: 'bell', tone: 'info' },
  { id: 'fidelite', label: 'Fidélité', hint: 'Points, bons, parrainage, panier oublié', icon: 'star', tone: 'wait' },
  { id: 'emails', label: 'E-mails', hint: 'À l’administrateur et aux clients, quota Brevo', icon: 'msg', tone: 'mute' },
  { id: 'identite', label: 'Identité de BurkiBuy', hint: 'Nom, adresse, RCCM, IFU, reçus, WhatsApp', icon: 'doc', tone: 'mute' },
]


/** Amène le réglage trouvé par la recherche à l'écran et le montre un instant. */
function reveal(label: string) {
  const nodes = document.querySelectorAll('.set-main h2, .set-main .set-row__label > span, .set-main .mm-field > span')
  const hit = [...nodes].find((n) => n.textContent?.trim().startsWith(label))
  const box = hit?.closest('.set-row, .mm-field, .set-card, .mm-tile')
  if (!box) return false
  box.scrollIntoView({ behavior: 'smooth', block: 'center' })
  box.classList.add('is-found')
  setTimeout(() => box.classList.remove('is-found'), 2400)
  return true
}

/** Paramètres (lot 3, maquette L3-2) : rubriques à gauche, un réglage par ligne, une seule barre pour enregistrer. */
export function SettingsPage() {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const allowed = permissions.has('settings.manage')
  const query = useQuery({ queryKey: ['settings'], queryFn: getSettings, enabled: allowed })
  // Brouillon modifié, gardé d'une rubrique à l'autre ; sinon les valeurs enregistrées.
  const [draft, setDraft] = useState<ShopSettings | null>(null)
  const form = draft ?? query.data ?? null
  const [saved, setSaved] = useState(false)
  const [params, setParams] = useSearchParams()
  const [search, setSearch] = useState('')
  const [target, setTarget] = useState<string | null>(null)
  const chosen = SECTIONS.find((x) => x.id === params.get('section')) ?? null
  // Grand écran : la première rubrique est ouverte ; petit écran : la liste d'abord (CSS).
  const section = chosen ?? SECTIONS[0]!
  const tab = section.id
  const market = useMarketForm(allowed)
  const changes = countChanges(query.data, draft)
  const total = changes + market.changes
  const save = useMutation({
    mutationFn: async () => {
      if (changes > 0) {
        await saveSettings(form!)
        await queryClient.invalidateQueries({ queryKey: ['settings'] })
        setDraft(null)
      }
      if (market.changes > 0) await market.save.mutateAsync()
    },
    onSuccess: () => setSaved(true),
  })
  // La rubrique demandée s'affiche d'abord, parfois après un chargement : on cherche la ligne quelques fois.
  useEffect(() => {
    if (!target) return
    let tries = 0
    const t = setInterval(() => {
      if (reveal(target) || ++tries > 20) {
        clearInterval(t)
        setTarget(null)
      }
    }, 100)
    return () => clearInterval(t)
  }, [target, tab])

  useEffect(() => {
    if (!saved) return
    const t = setTimeout(() => setSaved(false), 4000)
    return () => clearTimeout(t)
  }, [saved])

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Modifier les paramètres de la plateforme ».
      </p>
    )
  }
  if (query.isError) {
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {query.error.message}
      </p>
    )
  }
  if (!form) return <p>Chargement…</p>
  const set = (patch: Partial<ShopSettings>) => {
    setSaved(false)
    setDraft({ ...form, ...patch })
  }
  const open = (id: Tab | null, label?: string) => {
    setSaved(false)
    setSearch('')
    setTarget(label ?? null)
    setParams(id ? { section: id } : {})
  }
  const found = findSettings(search)

  return (
    <section className={`set-page${chosen ? '' : ' is-root'}`}>
      <h1 className="v3-sr">Paramètres</h1>
      <div className="set-side">
        <label className="v3-input">
          <Icon name="search" />
          <input type="search" aria-label="Chercher un réglage" placeholder="Chercher un réglage" value={search} onChange={(e) => setSearch(e.target.value)} />
        </label>
        {search.trim() ? (
          <ul className="set-found" aria-label="Réglages trouvés">
            {found.map((f) => (
              <li key={`${f.section}-${f.label}`}>
                <button type="button" onClick={() => open(f.section, f.label)}>
                  <b>{f.label}</b>
                  <small>{SECTIONS.find((x) => x.id === f.section)?.label}</small>
                </button>
              </li>
            ))}
            {found.length === 0 && <li className="mm-muted">Aucun réglage ne correspond.</li>}
          </ul>
        ) : (
          <nav className="set-nav" aria-label="Sections des paramètres">
            {SECTIONS.map((x) => (
              <button key={x.id} type="button" aria-current={x.id === tab ? 'page' : undefined} onClick={() => open(x.id)}>
                <span className={`pm-ib pm-ib--${x.tone}`}>
                  <Icon name={x.icon} size={18} />
                </span>
                <span>
                  <b>{x.label}</b>
                  <small>{x.hint}</small>
                </span>
              </button>
            ))}
          </nav>
        )}
      </div>
      <div className="set-main">
        <button type="button" className="v3-link set-back" onClick={() => open(null)}>
          <Icon name="back" size={16} />
          Paramètres
        </button>
        <h2 className="v3-sr">{section.label}</h2>
        {save.isError && (
          <p className="mm-banner mm-banner--error" role="alert">
            {save.error.message}
          </p>
        )}
        {tab === 'marche' && <MarketSettingsTab market={market} />}
        {tab === 'commandes' && (
          <>
            <DeliveryRules form={form} set={set} />
            <OrderSettings form={form} set={set} />
          </>
        )}
        {tab === 'alertes' && <TeamAlertSettings form={form} set={set} />}
        {tab === 'paiements' && <PaymentSettings form={form} set={set} />}
        {tab === 'boutique' && (
          <>
            <NoticeSettings form={form} set={set} closed={query.data?.maintenance.on ?? false} />
            <TasteSettings form={form} set={set} />
            <DailySettings form={form} set={set} />
            <GuideSettings form={form} set={set} />
            <ShopDisplaySettings form={form} set={set} />
            {market.form && <SiteHomeSettings form={market.form} set={market.set} />}
          </>
        )}
        {tab === 'catalogue' && <CatalogClientSettings form={form} set={set} />}
        {tab === 'textes' && <TextSettings form={form} set={set} />}
        {tab === 'fidelite' && (
          <>
            <LoyaltySettings value={form.loyalty} set={(loyalty) => set({ loyalty })} />
            <h2 className="set-sub">Offres aux clients</h2>
            <OffersSettings form={form} set={set} />
          </>
        )}
        {tab === 'identite' && <IdentitySettings form={form} set={set} />}
        {tab === 'emails' && (
          <>
            <h2 className="set-sub">À l’administrateur</h2>
            <AdminEmailSettingsTab />
            <h2 className="set-sub">Aux clients</h2>
            <ClientEmailSettingsTab />
          </>
        )}
      </div>
      {saved && total === 0 && (
        <div className="set-bar" role="status">
          <Icon name="check" size={20} />
          <b>Paramètres enregistrés.</b>
        </div>
      )}
      {total > 0 && (
        <div className="set-bar" role="region" aria-label="Modifications">
          <b role="status">
            {total} réglage{total > 1 ? 's' : ''} modifié{total > 1 ? 's' : ''}
          </b>
          <button
            type="button"
            className="set-bar__cancel"
            disabled={save.isPending}
            onClick={() => {
              save.reset()
              setDraft(null)
              market.reset()
            }}
          >
            Annuler
          </button>
          <button type="button" className="v3-btn v3-btn--primary" disabled={save.isPending} onClick={() => save.mutate()}>
            {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
          </button>
        </div>
      )}
    </section>
  )
}
