import { Icon } from '../../ui/Icon'
import { SettingRow, Toggle, UnitInput } from '../../ui/SettingRow'
import { RichTextEditor } from '../../ui/RichText'
import { type ReactNode, useState } from 'react'
import receiptLogoUrl from '../../assets/brand/logo-fond-blanc.png'
import {
  type CancelRule,
  DEFAULT_APP_URL,
  exampleNumber,
  GUARANTEE_ICONS,
  type Guarantee,
  type GuaranteeIcon,
  type MobileMoneyCode,
  sharePreview,
  type ShopSettings,
  ussdPreview,
} from './settingsApi'

/** Sections des Paramètres ajoutées au lot F2 (maquettes F2-W). Chaque section modifie le brouillon commun. */
type Props = { form: ShopSettings; set: (patch: Partial<ShopSettings>) => void }

const at = <T,>(list: T[], i: number, value: T) => list.map((x, j) => (j === i ? value : x))
const without = <T,>(list: T[], i: number) => list.filter((_, j) => j !== i)
const moved = <T,>(list: T[], i: number, by: -1 | 1) => {
  const j = i + by
  if (j < 0 || j >= list.length) return list
  const next = [...list]
  ;[next[i], next[j]] = [next[j] as T, next[i] as T]
  return next
}

function RowTools({
  label,
  onUp,
  onDown,
  onRemove,
}: {
  label: string
  onUp: () => void
  onDown: () => void
  onRemove: () => void
}) {
  return (
    <span className="st-row-tools">
      <button type="button" className="mm-button mm-button--ghost" aria-label={`Monter ${label}`} onClick={onUp}>
        ↑
      </button>
      <button type="button" className="mm-button mm-button--ghost" aria-label={`Descendre ${label}`} onClick={onDown}>
        ↓
      </button>
      <button type="button" className="mm-button mm-button--ghost" aria-label={`Retirer ${label}`} onClick={onRemove}>
        Retirer
      </button>
    </span>
  )
}

/** Carte de réglages : un titre, puis un réglage par ligne (lot 3, maquette L3-2). */
export function SettingGroup({ title, hint, children }: { title: string; hint?: ReactNode; children: ReactNode }) {
  return (
    <section className="set-card" aria-label={title}>
      <div className="set-card__head">
        <h2>{title}</h2>
      </div>
      {hint && <p className="set-note">{hint}</p>}
      {children}
    </section>
  )
}

/** Une valeur par ville : la ville à gauche, sa valeur à droite. */
function CityRows({
  rows,
  cities,
  unit,
  cityLabel,
  valueLabel,
  removeLabel,
  onChange,
}: {
  rows: { city: string; value: string }[]
  cities: string[]
  unit: string
  cityLabel: string
  valueLabel: string
  removeLabel: (city: string) => string
  onChange: (rows: { city: string; value: string }[]) => void
}) {
  const used = new Set(rows.map((r) => r.city))
  return rows.map((r, i) => (
    <SettingRow
      key={i}
      label={
        <select className="mm-input set-city" aria-label={cityLabel} value={r.city} onChange={(e) => onChange(at(rows, i, { ...r, city: e.target.value }))}>
          <option value="">Choisir une ville…</option>
          {cities
            .filter((c) => c === r.city || !used.has(c))
            .map((c) => (
              <option key={c} value={c}>
                {c}
              </option>
            ))}
        </select>
      }
    >
      <UnitInput label={valueLabel} unit={unit} value={r.value} onChange={(value) => onChange(at(rows, i, { ...r, value }))} />
      <button type="button" className="ls-act ls-act--red" title="Retirer" aria-label={removeLabel(r.city || 'cette ville')} onClick={() => onChange(without(rows, i))}>
        <Icon name="trash" size={18} />
      </button>
    </SettingRow>
  ))
}

// ------------------------------------------------------------------ Commandes et livraison
const CANCEL_LABELS: Record<CancelRule, [string, string]> = {
  none: ['Jamais', 'Le client contacte la boutique'],
  received: ['Avant confirmation', 'Tant que la commande est « Reçue »'],
  approved: ['Avant préparation', 'Jusqu’à « Confirmée », avant la préparation'],
}

export function OrderSettings({ form, set }: Props) {
  return (
    <>
      <SettingGroup title="Délais de livraison">
        <CityRows
          rows={form.leadHours.map((l) => ({ city: l.city, value: l.hours }))}
          cities={form.cities}
          unit="heures"
          cityLabel="Ville du délai"
          valueLabel="Délai (heures)"
          removeLabel={(c) => `Retirer le délai de ${c}`}
          onChange={(rows) => set({ leadHours: rows.map((r) => ({ city: r.city, hours: r.value })) })}
        />
        <SettingRow label="Livraison dans les autres villes" hint="Affiché au client avant de commander">
          <UnitInput label="Autres villes (heures)" unit="heures" value={form.defaultLeadHours} onChange={(v) => set({ defaultLeadHours: v })} />
        </SettingRow>
        <button type="button" className="v3-btn v3-btn--sm" onClick={() => set({ leadHours: [...form.leadHours, { city: '', hours: '24' }] })}>
          <Icon name="plus" size={16} /> Ajouter un délai
        </button>
      </SettingGroup>

      <SettingGroup title="Frais de livraison">
        <CityRows
          rows={form.cityFees.map((f) => ({ city: f.city, value: f.fee }))}
          cities={form.cities}
          unit="F"
          cityLabel="Ville"
          valueLabel="Frais (FCFA)"
          removeLabel={(c) => `Retirer ${c}`}
          onChange={(rows) => set({ cityFees: rows.map((r) => ({ city: r.city, fee: r.value })) })}
        />
        <SettingRow label="Frais dans les autres villes" hint="Vide : pas de livraison hors des villes de la liste">
          <UnitInput label="Frais par défaut" unit="F" value={form.defaultFee} onChange={(v) => set({ defaultFee: v })} />
        </SettingRow>
        <button type="button" className="v3-btn v3-btn--sm" onClick={() => set({ cityFees: [...form.cityFees, { city: '', fee: '' }] })}>
          <Icon name="plus" size={16} /> Ajouter une ville
        </button>
      </SettingGroup>

      <SettingGroup title="Remise des commandes">
        <SettingRow label="Livraison proposée">
          <Toggle label="Livraison proposée" checked={form.deliveryEnabled} onChange={(v) => set({ deliveryEnabled: v })} />
        </SettingRow>
        <SettingRow label="Retrait en boutique" hint="Le client vient chercher sa commande">
          <Toggle label="Retrait en boutique" checked={form.pickupEnabled} onChange={(v) => set({ pickupEnabled: v })} />
        </SettingRow>
        <SettingRow label="Lieu de retrait" hint="Montré au client" wide>
          <input
            className="mm-input"
            aria-label="Lieu de retrait"
            value={form.pickupPlace}
            maxLength={200}
            placeholder="Ex. Boutique BurkiBuy, Gounghin, près du marché"
            onChange={(e) => set({ pickupPlace: e.target.value })}
          />
        </SettingRow>
      </SettingGroup>

      <SettingGroup title="Annulation">
        <SettingRow label="Le client peut annuler seul" hint={CANCEL_LABELS[form.cancel][1]}>
          <Segmented name="cancel" label="Annulation par le client" value={form.cancel} options={(Object.keys(CANCEL_LABELS) as CancelRule[]).map((k) => [k, CANCEL_LABELS[k][0]])} onChange={(cancel) => set({ cancel })} />
        </SettingRow>
      </SettingGroup>

      <SettingGroup title="Retours et échanges">
        <SettingRow label="Retours acceptés">
          <Toggle label="Retours acceptés" checked={form.returnsEnabled} onChange={(v) => set({ returnsEnabled: v })} />
        </SettingRow>
        <SettingRow label="Délai de retour" hint="Après la réception, 1 jour au moins ; mis à jour partout">
          <UnitInput label="Délai de retour (jours)" unit="jours" value={form.returnDays} onChange={(v) => set({ returnDays: v })} />
        </SettingRow>
        <SettingRow label="Conditions montrées au client" wide>
          <textarea className="mm-input" aria-label="Conditions montrées au client" rows={4} maxLength={200} value={form.returnConditions} onChange={(e) => set({ returnConditions: e.target.value })} />
        </SettingRow>
      </SettingGroup>

      <SettingGroup title="Contact et numéro de commande">
        <SettingRow label="Numéro WhatsApp" hint="Bouton « Contacter la boutique »" wide>
          <input className="mm-input" aria-label="Numéro WhatsApp" value={form.whatsapp} placeholder="+22670000000" onChange={(e) => set({ whatsapp: e.target.value })} />
        </SettingRow>
        <SettingRow label="Préfixe des numéros" hint={`Exemple : ${exampleNumber(form.prefix, form.digits)}. Les numéros déjà attribués ne changent pas.`}>
          <input className="mm-input set-short" aria-label="Préfixe" value={form.prefix} maxLength={8} onChange={(e) => set({ prefix: e.target.value.toUpperCase() })} />
        </SettingRow>
        <SettingRow label="Nombre de chiffres" hint="De 4 à 10">
          <UnitInput label="Chiffres" value={String(form.digits)} onChange={(v) => set({ digits: Number(v.replace(/\D/g, '')) })} />
        </SettingRow>
      </SettingGroup>
    </>
  )
}

/** Choix court entre deux ou trois valeurs. */
export function Segmented<T extends string>({ name, label, value, options, onChange }: { name: string; label: string; value: T; options: [T, string][]; onChange: (v: T) => void }) {
  return (
    <span className="wn-seg" role="radiogroup" aria-label={label}>
      {options.map(([id, text]) => (
        <label key={id}>
          <input type="radio" name={name} checked={value === id} onChange={() => onChange(id)} />
          {text}
        </label>
      ))}
    </span>
  )
}

// ------------------------------------------------------------------ Site et application
/** Boutique en ligne (lot F1) : remise, ventes, partage, quantité, promo, images. */
export function ShopDisplaySettings({ form, set }: Props) {
  return (
    <>
      <SettingGroup title="Affichage des promotions">
        <SettingRow label="Réduction affichée" hint={`Partout, à côté du nom : ${form.discountAsAmount ? '−1 000 F' : '−20 %'}`}>
          <Segmented
            name="discount"
            label="Réduction affichée"
            value={form.discountAsAmount ? 'amount' : 'percent'}
            options={[
              ['amount', 'Montant'],
              ['percent', 'Pourcentage'],
            ]}
            onChange={(v) => set({ discountAsAmount: v === 'amount' })}
          />
        </SettingRow>
        <SettingRow label="Faire clignoter « Promo »">
          <Toggle label="Faire clignoter « Promo »" checked={form.promoBlink} onChange={(v) => set({ promoBlink: v })} />
        </SettingRow>
      </SettingGroup>
      <SettingGroup title="Nombre de ventes">
        <SettingRow label="Afficher « N vendus » à partir de" hint="Commandes réelles, non annulées. 0 : toujours affiché">
          <UnitInput label="Afficher « N vendus » à partir de" unit="ventes" value={form.salesMin} onChange={(v) => set({ salesMin: v })} />
        </SettingRow>
        <SettingRow label="Sur la fiche article">
          <Toggle label="Sur la fiche article" checked={form.salesOnProduct} onChange={(v) => set({ salesOnProduct: v })} />
        </SettingRow>
        <SettingRow label="Sur les cartes">
          <Toggle label="Sur les cartes" checked={form.salesOnCards} onChange={(v) => set({ salesOnCards: v })} />
        </SettingRow>
      </SettingGroup>
      <SettingGroup title="Fiche article">
        <SettingRow label="Limiter la quantité au stock disponible">
          <Toggle label="Limiter la quantité au stock disponible" checked={form.limitToStock} onChange={(v) => set({ limitToStock: v })} />
        </SettingRow>
        <SettingRow label="Maximum par commande et par article" hint="0 : sans maximum">
          <UnitInput label="Maximum par commande et par article" value={form.maxQty} onChange={(v) => set({ maxQty: v })} />
        </SettingRow>
        <SettingRow label="Indiquer « Plus que N en stock »" hint="Sous le seuil d’alerte de l’article">
          <Toggle label="Indiquer « Plus que N en stock »" checked={form.lowStockNote} onChange={(v) => set({ lowStockNote: v })} />
        </SettingRow>
        <SettingRow label="Téléchargement des images" hint="Avec le nom BurkiBuy et celui de la boutique">
          <Toggle label="Téléchargement des images" checked={form.imageDownload} onChange={(v) => set({ imageDownload: v })} />
        </SettingRow>
      </SettingGroup>
      <SettingGroup title="Partage d’un article">
        <SettingRow label="Message de partage" hint="Repères : {nom}, {prix}, {ancien_prix}, {lien}. La photo part avec le message." wide>
          <textarea className="mm-input" aria-label="Message de partage" rows={3} maxLength={200} value={form.shareMessage} onChange={(e) => set({ shareMessage: e.target.value })} />
        </SettingRow>
        <SettingRow label="Lien de l’application" hint="Vide : message sans lien" wide>
          <input className="mm-input" aria-label="Lien de l’application" maxLength={200} value={form.appUrl} placeholder={DEFAULT_APP_URL} onChange={(e) => set({ appUrl: e.target.value })} />
        </SettingRow>
        <p className="set-note" data-testid="share-preview">
          Aperçu : {sharePreview(form.shareMessage, form.appUrl)}
        </p>
      </SettingGroup>
    </>
  )
}

// ------------------------------------------------------------------ Paiements
const MM_NAMES: Record<MobileMoneyCode, string> = { orange_money: 'Orange Money', moov_money: 'Moov Money' }

export function PaymentSettings({ form, set }: Props) {
  return (
    <div className="pay2">
      <div className="pay2-grid">
        {(Object.keys(MM_NAMES) as MobileMoneyCode[]).map((code) => {
          const m = form.mobileMoney[code]
          const put = (patch: Partial<typeof m>) =>
            set({ mobileMoney: { ...form.mobileMoney, [code]: { ...m, ...patch } } })
          return (
            <section key={code} className="set-card" aria-label={MM_NAMES[code]}>
              <div className="pay2-head">
                <img src={`${import.meta.env.BASE_URL}payments/${code}_icone.png`} alt="" width={40} height={40} />
                <div>
                  <b>{MM_NAMES[code]}</b>
                  <span className={`pay2-state${m.enabled ? ' pay2-state--on' : ''}`}>
                    {m.enabled ? 'Proposé aux clients' : 'Non proposé'}
                  </span>
                </div>
                <Toggle
                  checked={m.enabled}
                  onChange={(v) => put({ enabled: v })}
                  label={`${MM_NAMES[code]} proposé aux clients`}
                />
              </div>
              <div className="pay2-fields">
                <div className="mm-row">
                  <label className="mm-field">
                    <span>Numéro marchand</span>
                    <input className="mm-input" value={m.number} onChange={(e) => put({ number: e.target.value })} />
                  </label>
                  <label className="mm-field">
                    <span>Titulaire (affiché au client)</span>
                    <input className="mm-input" value={m.holder} onChange={(e) => put({ holder: e.target.value })} />
                  </label>
                </div>
                <label className="mm-field">
                  <span>Code à composer</span>
                  <input className="mm-input" value={m.ussd} onChange={(e) => put({ ussd: e.target.value })} />
                </label>
                <div className="pay2-dial">
                  <Icon name="phone" size={18} />
                  <span>
                    Le client compose, pour une commande de 12 500 F :<b>{ussdPreview(m.ussd, m.number, 12500)}</b>
                  </span>
                </div>
                <p className="set-note">
                  {'{numero}'} et {'{montant}'} sont remplacés par votre numéro et le montant de la commande.
                </p>
              </div>
            </section>
          )
        })}
      </div>
      <section className="set-card" aria-label="Captures de paiement">
        <div className="set-card__head">
          <span className="set-card__icon">
            <Icon name="img" size={16} />
          </span>
          <h2>Captures de paiement</h2>
        </div>
        <SettingRow
          label="Le client peut envoyer la capture de sa transaction"
          hint="Conservées 12 mois après vérification (engagement des textes juridiques)."
        >
          <Toggle
            checked={form.proofsEnabled}
            onChange={(v) => set({ proofsEnabled: v })}
            label="Le client peut envoyer la capture de sa transaction"
          />
        </SettingRow>
      </section>
    </div>
  )
}

// ------------------------------------------------------------------ Textes et messages
const ICON_LABELS: Record<GuaranteeIcon, string> = {
  cash: 'Billets',
  return: 'Retour',
  truck: 'Camion',
  shield: 'Bouclier',
  star: 'Étoile',
  chat: 'Message',
  gift: 'Cadeau',
  clock: 'Horloge',
}

export function TextSettings({ form, set }: Props) {
  const [newMessage, setNewMessage] = useState('')
  return (
    <div className="st-settings-grid">
      <div className="mm-stack">
        <div className="mm-tile mm-stack">
          <h2>Messages rapides</h2>
          <p className="mm-muted">Proposés à l’équipe au changement d’étape d’une commande.</p>
          {form.quickMessages.map((m, i) => (
            <div key={i} className="st-list-row">
              <input
                className="mm-input"
                aria-label={`Message rapide ${i + 1}`}
                maxLength={200}
                value={m}
                onChange={(e) => set({ quickMessages: at(form.quickMessages, i, e.target.value) })}
              />
              <RowTools
                label={`le message ${i + 1}`}
                onUp={() => set({ quickMessages: moved(form.quickMessages, i, -1) })}
                onDown={() => set({ quickMessages: moved(form.quickMessages, i, 1) })}
                onRemove={() => set({ quickMessages: without(form.quickMessages, i) })}
              />
            </div>
          ))}
          <div className="st-list-row">
            <input
              className="mm-input"
              aria-label="Nouveau message rapide"
              placeholder="Nouveau message"
              maxLength={200}
              value={newMessage}
              onChange={(e) => setNewMessage(e.target.value)}
            />
            <button
              type="button"
              className="mm-button mm-button--secondary"
              disabled={!newMessage.trim()}
              onClick={() => {
                set({ quickMessages: [...form.quickMessages, newMessage.trim()] })
                setNewMessage('')
              }}
            >
              + Ajouter
            </button>
          </div>
        </div>

        <div className="mm-tile mm-stack">
          <h2>Garanties de l’accueil</h2>
          <p className="mm-muted">
            Bandeau sous les catégories. {'{jours_retour}'} reprend le délai de retour réglé dans Commandes et
            livraison.
          </p>
          {form.guarantees.map((g, i) => {
            const put = (patch: Partial<Guarantee>) => set({ guarantees: at(form.guarantees, i, { ...g, ...patch }) })
            return (
              <div key={i} className="st-list-row">
                <select
                  className="mm-input st-icon-select"
                  aria-label={`Icône de la garantie ${i + 1}`}
                  value={g.icon}
                  onChange={(e) => put({ icon: e.target.value as GuaranteeIcon })}
                >
                  {GUARANTEE_ICONS.map((k) => (
                    <option key={k} value={k}>
                      {ICON_LABELS[k]}
                    </option>
                  ))}
                </select>
                <input
                  className="mm-input"
                  aria-label={`Texte de la garantie ${i + 1}`}
                  maxLength={40}
                  value={g.text}
                  onChange={(e) => put({ text: e.target.value })}
                />
                <label className="mm-checkbox">
                  <input type="checkbox" checked={g.enabled} onChange={(e) => put({ enabled: e.target.checked })} />
                  <span>Affichée</span>
                </label>
              </div>
            )
          })}
        </div>
      </div>

      <div className="mm-stack">
        <div className="mm-tile mm-stack">
          <h2>Questions fréquentes (FAQ)</h2>
          {form.faq.map((f, i) => (
            <div key={i} className="st-faq">
              <input
                className="mm-input"
                aria-label={`Question ${i + 1}`}
                maxLength={200}
                value={f.q}
                onChange={(e) => set({ faq: at(form.faq, i, { ...f, q: e.target.value }) })}
              />
              <RichTextEditor
                label={`Réponse ${i + 1}`}
                rows={3}
                maxLength={1500}
                value={f.a}
                onChange={(v) => set({ faq: at(form.faq, i, { ...f, a: v }) })}
              />
              <RowTools
                label={`la question ${i + 1}`}
                onUp={() => set({ faq: moved(form.faq, i, -1) })}
                onDown={() => set({ faq: moved(form.faq, i, 1) })}
                onRemove={() => set({ faq: without(form.faq, i) })}
              />
            </div>
          ))}
          <div>
            <button
              type="button"
              className="mm-button mm-button--secondary"
              onClick={() => set({ faq: [...form.faq, { q: '', a: '' }] })}
            >
              + Ajouter une question
            </button>
          </div>
        </div>

        <div className="mm-tile mm-stack">
          <h2>Aide aux vendeurs</h2>
          {form.sellerHelp.map((h, i) => (
            <div key={i} className="st-faq">
              <select
                className="mm-select"
                aria-label={`Rubrique ${i + 1}`}
                value={h.kind}
                onChange={(e) => set({ sellerHelp: at(form.sellerHelp, i, { ...h, kind: e.target.value === 'guide' ? 'guide' : 'faq' }) })}
              >
                <option value="guide">Bien démarrer</option>
                <option value="faq">Question fréquente</option>
              </select>
              <input className="mm-input" aria-label={`Titre de l’aide ${i + 1}`} maxLength={200} value={h.q} onChange={(e) => set({ sellerHelp: at(form.sellerHelp, i, { ...h, q: e.target.value }) })} />
              <RichTextEditor label={`Texte de l’aide ${i + 1}`} rows={4} maxLength={1500} value={h.a} onChange={(v) => set({ sellerHelp: at(form.sellerHelp, i, { ...h, a: v }) })} />
              <RowTools
                label={`l’aide ${i + 1}`}
                onUp={() => set({ sellerHelp: moved(form.sellerHelp, i, -1) })}
                onDown={() => set({ sellerHelp: moved(form.sellerHelp, i, 1) })}
                onRemove={() => set({ sellerHelp: without(form.sellerHelp, i) })}
              />
            </div>
          ))}
          <div>
            <button type="button" className="mm-button mm-button--secondary" onClick={() => set({ sellerHelp: [...form.sellerHelp, { kind: 'faq', q: '', a: '' }] })}>
              + Ajouter une aide
            </button>
          </div>
        </div>

        <div className="mm-tile mm-stack">
          <h2>Rassurer sur la fiche article</h2>
          {form.reassurance.map((r, i) => (
            <div key={i} className="st-faq">
              <input
                className="mm-input"
                aria-label={`Titre ${i + 1}`}
                maxLength={80}
                value={r.title}
                onChange={(e) => set({ reassurance: at(form.reassurance, i, { ...r, title: e.target.value }) })}
              />
              <input
                className="mm-input"
                aria-label={`Détail ${i + 1}`}
                maxLength={120}
                value={r.subtitle}
                onChange={(e) => set({ reassurance: at(form.reassurance, i, { ...r, subtitle: e.target.value }) })}
              />
            </div>
          ))}
          <p className="mm-muted">Ordre : paiement, retours (lien vers les conditions), protection.</p>
        </div>
      </div>
    </div>
  )
}

// ------------------------------------------------------------------ Catalogue et clients
export function CatalogClientSettings({ form, set }: Props) {
  // Tailles : proposées par le type de produit depuis B72 (Catalogue › Catégories) ; réglage enregistré gardé.
  const [hex, setHex] = useState('#306E35')
  return (
    <>
      <SettingGroup title="Teintes proposées pour les couleurs" hint="Raccourcis du choix de teinte ; toute autre teinte reste possible.">
        <div className="st-chips">
          {form.palette.map((c, i) => (
            <button
              key={`${c}-${i}`}
              type="button"
              className="st-swatch"
              style={{ background: c }}
              aria-label={`Retirer la teinte ${c}`}
              title={`${c} · cliquer pour retirer`}
              onClick={() => set({ palette: without(form.palette, i) })}
            />
          ))}
        </div>
        <div className="st-list-row">
          <input
            type="color"
            aria-label="Nouvelle teinte"
            value={hex}
            onChange={(e) => setHex(e.target.value.toUpperCase())}
          />
          <button
            type="button"
            className="mm-button mm-button--secondary"
            onClick={() => !form.palette.includes(hex) && set({ palette: [...form.palette, hex] })}
          >
            + Ajouter {hex}
          </button>
        </div>
      </SettingGroup>

      <SettingGroup title="Clients">
        <SettingRow label="Client fidèle à partir de" hint="Fiche client, liste et statistiques">
          <UnitInput label="« Fidèle » à partir de (commandes)" unit="commandes" width={150} value={form.loyalMin} onChange={(v) => set({ loyalMin: v })} />
        </SettingRow>
        <SettingRow label="Client à relancer après" hint="Sans nouvelle commande">
          <UnitInput label="« À relancer » après (jours)" unit="jours" value={form.relaunchDays} onChange={(v) => set({ relaunchDays: v })} />
        </SettingRow>
        <SettingRow label="Annonces par semaine" hint="Au plus, envoyées et programmées">
          <UnitInput label="Annonces aux clients par semaine" value={form.announcementsWeekly} onChange={(v) => set({ announcementsWeekly: v })} />
        </SettingRow>
      </SettingGroup>
      <SettingGroup title="Rapport de la boutique" hint="Règles des « points forts » et des « points à surveiller ».">
        <SettingRow label="Article en forte hausse à partir de">
          <UnitInput label="Article en forte hausse à partir de" unit="%" value={form.growthThreshold} onChange={(v) => set({ growthThreshold: v })} />
        </SettingRow>
        <SettingRow label="Annulations à surveiller à partir de">
          <UnitInput label="Annulations à surveiller à partir de" unit="%" value={form.cancelThreshold} onChange={(v) => set({ cancelThreshold: v })} />
        </SettingRow>
        <SettingRow label="Baisse de marge brute à surveiller à partir de">
          <UnitInput label="Baisse de marge brute à surveiller à partir de" unit="points" value={form.marginDrop} onChange={(v) => set({ marginDrop: v })} />
        </SettingRow>
      </SettingGroup>
    </>
  )
}

// ------------------------------------------------------------------ Identité
export function IdentitySettings({ form, set }: Props) {
  const id = form.identity
  const put = (patch: Partial<typeof id>) => set({ identity: { ...id, ...patch } })
  const field = (key: 'name' | 'phone' | 'email' | 'address' | 'city' | 'rccm' | 'ifu', label: string) => (
    <label className="mm-field">
      <span>{label}</span>
      <input
        className="mm-input"
        maxLength={120}
        value={id[key]}
        placeholder={key === 'name' ? 'BurkiBuy' : 'à compléter'}
        onChange={(e) => put({ [key]: e.target.value })}
      />
    </label>
  )
  const line2 = [id.city, id.phone, id.email].filter((x) => x.trim()).join(' · ')
  const legal = [id.rccm && `RCCM ${id.rccm}`, id.ifu && `IFU ${id.ifu}`].filter(Boolean).join(' · ')
  return (
    <div className="st-settings-grid">
      <div className="mm-tile mm-stack">
        <h2>Identité de la boutique</h2>
        <p className="mm-muted">Reçus, page « Aide et contact » de l’application et pages publiques. Un champ vide n’y paraît pas.</p>
        <div className="mm-row">
          {field('name', 'Nom')}
          {field('phone', 'Téléphone')}
        </div>
        <div className="mm-row">
          {field('email', 'E-mail')}
          {field('city', 'Ville')}
        </div>
        <div className="mm-row">{field('address', 'Adresse')}</div>
        <div className="mm-row">
          {field('rccm', 'RCCM')}
          {field('ifu', 'IFU')}
        </div>
        <label className="mm-field">
          <span>Mention en bas des reçus</span>
          <textarea
            className="mm-input"
            rows={4}
            maxLength={200}
            value={id.receiptFooter}
            onChange={(e) => put({ receiptFooter: e.target.value })}
          />
        </label>
        <label className="mm-checkbox">
          <input type="checkbox" checked={id.showWhatsapp} onChange={(e) => put({ showWhatsapp: e.target.checked })} />
          <span>WhatsApp de la boutique repris sur les reçus</span>
        </label>
      </div>
      <div className="mm-tile mm-stack">
        <h2>Aperçu de l’en-tête du reçu</h2>
        <div className="st-receipt" data-testid="receipt-preview">
          <img src={receiptLogoUrl} alt="" height={52} />
          <div className="st-receipt__shop">
            <b>{id.name.trim() || 'BurkiBuy'}</b>
            {id.address.trim() && <div>{id.address}</div>}
            {line2 && <div>{line2}</div>}
            {legal && <div>{legal}</div>}
          </div>
          <div className="st-receipt__no">
            <b>REÇU</b>
            <div>N° R-000231</div>
          </div>
        </div>
        {id.receiptFooter.trim() && <p className="st-receipt__footer">{id.receiptFooter}</p>}
      </div>
    </div>
  )
}
