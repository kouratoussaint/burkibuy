import { Icon } from '../../ui/Icon'
import { SettingRow, Toggle } from '../../ui/SettingRow'
import { RichTextEditor } from '../../ui/RichText'
import { useState } from 'react'
import receiptLogoUrl from '../../assets/brand/logo-fond-blanc.png'
import {
  GUARANTEE_ICONS,
  type Guarantee,
  type GuaranteeIcon,
  type MobileMoneyCode,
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

// ------------------------------------------------------------------ Commandes et livraison (ajouts F2)
export function DeliveryAndReturns({ form, set }: Props) {
  const used = new Set(form.leadHours.map((l) => l.city))
  return (
    <div className="st-settings-grid">
      <div className="mm-tile mm-stack">
        <h2>Délais de livraison</h2>
        <p className="mm-muted">
          Affichés au client : fiche article, date estimée selon sa ville, bandeau d’arrivée du suivi.
        </p>
        {form.leadHours.map((l, i) => (
          <div key={i} className="mm-row">
            <label className="mm-field">
              <span>Ville du délai</span>
              <select
                className="mm-input"
                value={l.city}
                onChange={(e) => set({ leadHours: at(form.leadHours, i, { ...l, city: e.target.value }) })}
              >
                <option value="">Choisir…</option>
                {form.cities
                  .filter((c) => c === l.city || !used.has(c))
                  .map((c) => (
                    <option key={c} value={c}>
                      {c}
                    </option>
                  ))}
              </select>
            </label>
            <label className="mm-field">
              <span>Délai (heures)</span>
              <input
                className="mm-input"
                inputMode="numeric"
                value={l.hours}
                onChange={(e) => set({ leadHours: at(form.leadHours, i, { ...l, hours: e.target.value }) })}
              />
            </label>
            <button
              type="button"
              className="mm-button mm-button--ghost"
              aria-label={`Retirer le délai de ${l.city || 'cette ville'}`}
              onClick={() => set({ leadHours: without(form.leadHours, i) })}
            >
              Retirer
            </button>
          </div>
        ))}
        <label className="mm-field">
          <span>Autres villes (heures)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.defaultLeadHours}
            onChange={(e) => set({ defaultLeadHours: e.target.value })}
          />
        </label>
        <div>
          <button
            type="button"
            className="mm-button mm-button--secondary"
            onClick={() => set({ leadHours: [...form.leadHours, { city: '', hours: '24' }] })}
          >
            + Ajouter un délai
          </button>
        </div>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Retours et échanges</h2>
        <label className="mm-checkbox">
          <input
            type="checkbox"
            checked={form.returnsEnabled}
            onChange={(e) => set({ returnsEnabled: e.target.checked })}
          />
          <span>Retours acceptés</span>
        </label>
        <label className="mm-field">
          <span>Délai de retour (jours après la réception)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.returnDays}
            onChange={(e) => set({ returnDays: e.target.value })}
          />
        </label>
        <label className="mm-field">
          <span>Conditions montrées au client</span>
          <textarea
            className="mm-input"
            rows={2}
            maxLength={200}
            value={form.returnConditions}
            onChange={(e) => set({ returnConditions: e.target.value })}
          />
        </label>
        <p className="mm-muted">
          Le nombre de jours se met à jour partout (accueil, fiche, commande) ; une demande hors délai est refusée.
        </p>
      </div>
    </div>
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
  const [size, setSize] = useState('')
  const [hex, setHex] = useState('#306E35')
  const addSize = () => {
    const v = size.trim().toUpperCase()
    if (v && v.length <= 20 && !form.sizes.includes(v)) set({ sizes: [...form.sizes, v] })
    setSize('')
  }
  return (
    <div className="st-settings-grid">
      <div className="mm-tile mm-stack">
        <h2>Tailles proposées</h2>
        <p className="mm-muted">Fiche article de la console. Les articles gardent leurs tailles déjà enregistrées.</p>
        <div className="st-chips">
          {form.sizes.map((s, i) => (
            <span key={s} className="st-chip">
              <button
                type="button"
                className="st-chip__move"
                aria-label={`Avancer ${s}`}
                onClick={() => set({ sizes: moved(form.sizes, i, -1) })}
              >
                ‹
              </button>
              {s}
              <button
                type="button"
                className="st-chip__x"
                aria-label={`Retirer la taille ${s}`}
                onClick={() => set({ sizes: without(form.sizes, i) })}
              >
                ×
              </button>
            </span>
          ))}
        </div>
        <div className="st-list-row">
          <input
            className="mm-input"
            aria-label="Nouvelle taille"
            placeholder="Nouvelle taille (ex. 38)"
            maxLength={20}
            value={size}
            onChange={(e) => setSize(e.target.value)}
            onKeyDown={(e) => e.key === 'Enter' && addSize()}
          />
          <button type="button" className="mm-button mm-button--secondary" onClick={addSize}>
            Ajouter
          </button>
        </div>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Teintes proposées pour les couleurs</h2>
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
        <p className="mm-muted">Raccourcis du choix de teinte ; toute autre teinte reste possible.</p>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Clients</h2>
        <label className="mm-field">
          <span>« Fidèle » à partir de (commandes)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.loyalMin}
            onChange={(e) => set({ loyalMin: e.target.value })}
          />
        </label>
        <label className="mm-field">
          <span>« À relancer » après (jours sans commande)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.relaunchDays}
            onChange={(e) => set({ relaunchDays: e.target.value })}
          />
        </label>
        <p className="mm-muted">Fiche client, liste des clients, statistiques et rapport de la boutique.</p>
        <label className="mm-field">
          <span>Annonces aux clients par semaine (au plus)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.announcementsWeekly}
            onChange={(e) => set({ announcementsWeekly: e.target.value })}
          />
        </label>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Rapport de la boutique</h2>
        <label className="mm-field">
          <span>Article en forte hausse à partir de (%)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.growthThreshold}
            onChange={(e) => set({ growthThreshold: e.target.value })}
          />
        </label>
        <label className="mm-field">
          <span>Annulations à surveiller à partir de (%)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.cancelThreshold}
            onChange={(e) => set({ cancelThreshold: e.target.value })}
          />
        </label>
        <label className="mm-field">
          <span>Baisse de marge brute à surveiller à partir de (points)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.marginDrop}
            onChange={(e) => set({ marginDrop: e.target.value })}
          />
        </label>
        <p className="mm-muted">
          Règles des « points forts » et « points à surveiller », identiques sur le Web et Android.
        </p>
      </div>
    </div>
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
            rows={2}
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
