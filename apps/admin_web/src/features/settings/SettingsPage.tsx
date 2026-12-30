import { LoyaltySettings } from './LoyaltySettings'
import { AdminEmailSettingsTab } from './AdminEmailSettings'
import { ClientEmailSettingsTab } from './ClientEmailSettings'
import { MarketSettingsTab, SiteHomeSettings } from '../shops/MarketSettings'
import { useMarketForm } from '../shops/useMarketForm'
import { useSearchParams } from 'react-router'
import { Icon, type IconName } from '../../ui/Icon'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import {
  type CancelRule,
  DEFAULT_APP_URL,
  exampleNumber,
  getSettings,
  saveSettings,
  sharePreview,
  type ShopSettings,
} from './settingsApi'
import {
  CatalogClientSettings,
  DeliveryAndReturns,
  IdentitySettings,
  PaymentSettings,
  TextSettings,
} from './SettingsSections'

type Tab = 'marche' | 'commandes' | 'paiements' | 'boutique' | 'catalogue' | 'textes' | 'fidelite' | 'emails' | 'identite'
type Tone = 'ok' | 'wait' | 'info' | 'mute'

/** Paramètres en liste (lot C2, maquette C2-3-W-Parametres), dans le même ordre que l'application. */
const SECTIONS: { id: Tab; label: string; hint: string; icon: IconName; tone: Tone }[] = [
  {
    id: 'marche',
    label: 'Place de marché',
    hint: 'Boutiques, paiement à la livraison, argent des vendeurs, livraison des vendeurs, retours, articles',
    icon: 'shop',
    tone: 'ok',
  },
  { id: 'commandes', label: 'Commandes et livraison', hint: 'Délais, frais de livraison, retrait, annulation', icon: 'box', tone: 'info' },
  { id: 'paiements', label: 'Paiements', hint: 'Orange Money, Moov Money, captures', icon: 'wallet', tone: 'ok' },
  { id: 'boutique', label: 'Site et application', hint: 'Accueil, rayons, promo, application Android', icon: 'eye', tone: 'info' },
  { id: 'catalogue', label: 'Catalogue et clients', hint: 'Teintes, clients, rapport', icon: 'bag', tone: 'info' },
  { id: 'textes', label: 'Textes et messages', hint: 'Messages rapides, garanties, fiche', icon: 'chat', tone: 'mute' },
  { id: 'fidelite', label: 'Fidélité', hint: 'Points gagnés, réductions, expiration', icon: 'star', tone: 'wait' },
  { id: 'emails', label: 'E-mails', hint: 'À l’administrateur et aux clients, quota Brevo', icon: 'msg', tone: 'mute' },
  { id: 'identite', label: 'Identité de BurkiBuy', hint: 'Nom, adresse, RCCM, IFU, reçus, WhatsApp', icon: 'doc', tone: 'mute' },
]

const CANCEL_LABELS: Record<CancelRule, string> = {
  none: 'Jamais (le client contacte la boutique)',
  received: 'Tant que la commande est « Reçue »',
  approved: 'Jusqu’à « Confirmée » (avant la préparation)',
}

/** Paramètres de la boutique (lot 8.1). */
export function SettingsPage() {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const allowed = permissions.has('settings.manage')
  const query = useQuery({
    queryKey: ['settings'],
    queryFn: getSettings,
    enabled: allowed,
  })
  // Brouillon modifié ; sinon les valeurs enregistrées.
  const [draft, setDraft] = useState<ShopSettings | null>(null)
  const form = draft ?? query.data ?? null
  const [saved, setSaved] = useState(false)
  const [params, setParams] = useSearchParams()
  const tab = SECTIONS.find((x) => x.id === params.get('section'))?.id ?? null
  const market = useMarketForm(allowed && tab === 'boutique')
  const save = useMutation({
    mutationFn: () => saveSettings(form!),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['settings'] })
      setDraft(null)
      setSaved(true)
    },
  })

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
  const used = new Set(form.cityFees.map((f) => f.city))

  const open = (id: Tab | null) => {
    setSaved(false)
    setParams(id ? { section: id } : {})
  }
  const section = SECTIONS.find((x) => x.id === tab)

  if (!section) {
    return (
      <section className="mm-stack">
        <header className="mm-page-header">
          <h1>Paramètres</h1>
        </header>
        <nav className="mm-tile set-list" aria-label="Sections des paramètres">
          {SECTIONS.map((x) => (
            <button key={x.id} type="button" className="set-list__row" onClick={() => open(x.id)}>
              <span className={`pm-ib pm-ib--${x.tone}`}>
                <Icon name={x.icon} size={20} />
              </span>
              <span className="set-list__text">
                <b>{x.label}</b>
                <small>{x.hint}</small>
              </span>
              <Icon name="chev" size={18} />
            </button>
          ))}
        </nav>
      </section>
    )
  }

  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <button type="button" className="v3-link set-back" onClick={() => open(null)}>
          <Icon name="back" size={16} />
          Paramètres
        </button>
        <h1>{section.label}</h1>
      </header>
      {/* Le titre de page de la console reste « Paramètres » : la section est nommée ici. */}
      <h2 className="set-title">
        <span className={`pm-ib pm-ib--${section.tone}`}>
          <Icon name={section.icon} size={20} />
        </span>
        {section.label}
      </h2>
      {saved && (
        <p className="mm-banner mm-banner--success" role="status">
          Paramètres enregistrés.
        </p>
      )}
      {save.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      {tab === 'boutique' && market.save.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {market.save.error.message}
        </p>
      )}

      {tab === 'boutique' && (
        <>
          <ShopDisplaySettings form={form} set={set} />
          {market.form && (
            <div className="st-settings-grid">
              <SiteHomeSettings form={market.form} set={market.set} />
            </div>
          )}
        </>
      )}
      {tab === 'paiements' && <PaymentSettings form={form} set={set} />}
      {tab === 'textes' && <TextSettings form={form} set={set} />}
      {tab === 'catalogue' && <CatalogClientSettings form={form} set={set} />}
      {tab === 'identite' && <IdentitySettings form={form} set={set} />}
      {tab === 'fidelite' && <LoyaltySettings value={form.loyalty} set={(loyalty) => set({ loyalty })} />}

      {tab === 'commandes' && (
        <>
          <DeliveryAndReturns form={form} set={set} />
          <div className="mm-tile mm-stack">
            <h2>Remise des commandes</h2>
            <label className="mm-checkbox">
              <input
                type="checkbox"
                checked={form.deliveryEnabled}
                onChange={(e) => set({ deliveryEnabled: e.target.checked })}
              />
              <span>Livraison proposée</span>
            </label>
            <label className="mm-checkbox">
              <input
                type="checkbox"
                checked={form.pickupEnabled}
                onChange={(e) => set({ pickupEnabled: e.target.checked })}
              />
              <span>Retrait à la boutique proposé</span>
            </label>
            <label className="mm-field">
              <span>Lieu de retrait (montré au client)</span>
              <input
                className="mm-input"
                value={form.pickupPlace}
                maxLength={200}
                placeholder="Ex. Boutique BurkiBuy, Gounghin, près du marché"
                onChange={(e) => set({ pickupPlace: e.target.value })}
              />
            </label>
          </div>

          <div className="mm-tile mm-stack">
            <h2>Frais de livraison</h2>
            <p className="mm-muted">
              Une ville listée prend ses frais ; les autres villes prennent les frais par défaut. Sans frais par défaut,
              la livraison n’est proposée que dans les villes listées.
            </p>
            <label className="mm-field">
              <span>Frais par défaut (FCFA, vide = pas de livraison hors des villes listées)</span>
              <input
                className="mm-input"
                inputMode="numeric"
                value={form.defaultFee}
                onChange={(e) => set({ defaultFee: e.target.value })}
              />
            </label>
            {form.cityFees.map((f, i) => (
              <div key={i} className="mm-row">
                <label className="mm-field">
                  <span>Ville</span>
                  <select
                    className="mm-input"
                    value={f.city}
                    onChange={(e) =>
                      set({
                        cityFees: form.cityFees.map((x, j) => (j === i ? { ...x, city: e.target.value } : x)),
                      })
                    }
                  >
                    <option value="">Choisir…</option>
                    {form.cities
                      .filter((c) => c === f.city || !used.has(c))
                      .map((c) => (
                        <option key={c} value={c}>
                          {c}
                        </option>
                      ))}
                  </select>
                </label>
                <label className="mm-field">
                  <span>Frais (FCFA)</span>
                  <input
                    className="mm-input"
                    inputMode="numeric"
                    value={f.fee}
                    onChange={(e) =>
                      set({
                        cityFees: form.cityFees.map((x, j) => (j === i ? { ...x, fee: e.target.value } : x)),
                      })
                    }
                  />
                </label>
                <button
                  type="button"
                  className="mm-button mm-button--ghost"
                  aria-label={`Retirer ${f.city || 'cette ville'}`}
                  onClick={() => set({ cityFees: form.cityFees.filter((_, j) => j !== i) })}
                >
                  Retirer
                </button>
              </div>
            ))}
            <div>
              <button
                type="button"
                className="mm-button mm-button--secondary"
                onClick={() => set({ cityFees: [...form.cityFees, { city: '', fee: '' }] })}
              >
                + Ajouter une ville
              </button>
            </div>
          </div>

          <div className="mm-tile mm-stack">
            <h2>Contact</h2>
            <label className="mm-field">
              <span>Numéro WhatsApp de la boutique (bouton « Contacter la boutique »)</span>
              <input
                className="mm-input"
                value={form.whatsapp}
                placeholder="+22670000000"
                onChange={(e) => set({ whatsapp: e.target.value })}
              />
            </label>
          </div>

          <div className="mm-tile mm-stack">
            <h2>Annulation par le client</h2>
            {(Object.keys(CANCEL_LABELS) as CancelRule[]).map((k) => (
              <label key={k} className="mm-checkbox">
                <input type="radio" name="cancel" checked={form.cancel === k} onChange={() => set({ cancel: k })} />
                <span>{CANCEL_LABELS[k]}</span>
              </label>
            ))}
          </div>

          <div className="mm-tile mm-stack">
            <h2>Numéro de commande</h2>
            <div className="mm-row">
              <label className="mm-field">
                <span>Préfixe</span>
                <input
                  className="mm-input"
                  value={form.prefix}
                  maxLength={8}
                  onChange={(e) => set({ prefix: e.target.value.toUpperCase() })}
                />
              </label>
              <label className="mm-field">
                <span>Chiffres</span>
                <input
                  className="mm-input"
                  type="number"
                  min={4}
                  max={10}
                  value={form.digits}
                  onChange={(e) => set({ digits: Number(e.target.value) })}
                />
              </label>
            </div>
            <p className="mm-muted">
              Exemple : {exampleNumber(form.prefix, form.digits)} (les numéros déjà attribués ne changent pas).
            </p>
          </div>
        </>
      )}

      {tab === 'marche' && <MarketSettingsTab />}
      {tab === 'emails' && (
        <>
          <h2 className="set-sub">À l’administrateur</h2>
          <AdminEmailSettingsTab />
          <h2 className="set-sub">Aux clients</h2>
          <ClientEmailSettingsTab />
        </>
      )}

      {tab !== 'marche' && tab !== 'emails' && (
        <div>
          <button
            type="button"
            className="mm-button"
            disabled={save.isPending || market.save.isPending}
            onClick={() => {
              save.mutate()
              // Site et application : les accueils de l'application et du site partent avec le reste.
              if (tab === 'boutique' && market.dirty) market.save.mutate()
            }}
          >
            {save.isPending ? 'Enregistrement…' : 'Enregistrer les paramètres'}
          </button>
        </div>
      )}
    </section>
  )
}

/** Boutique en ligne (lot F1, maquette FP-W-Reglages) : remise, ventes, partage, quantité. */
function ShopDisplaySettings({ form, set }: { form: ShopSettings; set: (patch: Partial<ShopSettings>) => void }) {
  const example = (label: string) => (
    <span className="st-off-example">
      <b className="st-off-chip">{label}</b> T-shirt Burkina Fière
    </span>
  )
  return (
    <div className="st-settings-grid">
      <div className="mm-tile mm-stack">
        <h2>Affichage des promotions</h2>
        <label className="mm-checkbox">
          <input
            type="radio"
            name="discount"
            checked={form.discountAsAmount}
            onChange={() => set({ discountAsAmount: true })}
          />
          <span>Montant de la réduction (ce que le client économise) {example('−1 000 F')}</span>
        </label>
        <label className="mm-checkbox">
          <input
            type="radio"
            name="discount"
            checked={!form.discountAsAmount}
            onChange={() => set({ discountAsAmount: false })}
          />
          <span>Pourcentage {example('−20 %')}</span>
        </label>
        <p className="mm-muted">S’applique partout : cartes de l’accueil (avant le nom), fiche article, recherche.</p>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Nombre de ventes</h2>
        <label className="mm-field">
          <span>Afficher « N vendus » à partir de (ventes)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.salesMin}
            onChange={(e) => set({ salesMin: e.target.value })}
          />
        </label>
        <label className="mm-checkbox">
          <input
            type="checkbox"
            checked={form.salesOnProduct}
            onChange={(e) => set({ salesOnProduct: e.target.checked })}
          />
          <span>Sur la fiche article</span>
        </label>
        <label className="mm-checkbox">
          <input
            type="checkbox"
            checked={form.salesOnCards}
            onChange={(e) => set({ salesOnCards: e.target.checked })}
          />
          <span>Sur les cartes</span>
        </label>
        <p className="mm-muted">
          Compté sur les commandes réelles non annulées. 0 : toujours affiché. En dessous du seuil, rien n’est affiché.
        </p>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Partage d’un article</h2>
        <label className="mm-field">
          <span>
            Message (repères : {'{nom}'}, {'{prix}'}, {'{ancien_prix}'}, {'{lien}'})
          </span>
          <input
            className="mm-input"
            maxLength={200}
            value={form.shareMessage}
            onChange={(e) => set({ shareMessage: e.target.value })}
          />
        </label>
        <label className="mm-field">
          <span>Lien de l’application (vide = message sans lien)</span>
          <input
            className="mm-input"
            maxLength={200}
            value={form.appUrl}
            placeholder={DEFAULT_APP_URL}
            onChange={(e) => set({ appUrl: e.target.value })}
          />
        </label>
        <p className="mm-muted" data-testid="share-preview">
          Aperçu : {sharePreview(form.shareMessage, form.appUrl)}
        </p>
        <p className="mm-muted">La photo de la couleur choisie part avec le message.</p>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Quantité</h2>
        <label className="mm-checkbox">
          <input
            type="checkbox"
            checked={form.limitToStock}
            onChange={(e) => set({ limitToStock: e.target.checked })}
          />
          <span>Limiter la quantité au stock disponible</span>
        </label>
        <label className="mm-field">
          <span>Maximum par commande et par article (0 = sans maximum)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.maxQty}
            onChange={(e) => set({ maxQty: e.target.value })}
          />
        </label>
        <label className="mm-checkbox">
          <input
            type="checkbox"
            checked={form.lowStockNote}
            onChange={(e) => set({ lowStockNote: e.target.checked })}
          />
          <span>Indiquer « Plus que N en stock » sous le seuil d’alerte de l’article</span>
        </label>
        <label className="mm-checkbox">
          <input type="checkbox" checked={form.promoBlink} onChange={(e) => set({ promoBlink: e.target.checked })} />
          <span>Faire clignoter « Promo »</span>
        </label>
        <label className="mm-checkbox">
          <input type="checkbox" checked={form.imageDownload} onChange={(e) => set({ imageDownload: e.target.checked })} />
          <span>Téléchargement des images d’un article, avec le nom BurkiBuy et celui de la boutique</span>
        </label>
      </div>
    </div>
  )
}
