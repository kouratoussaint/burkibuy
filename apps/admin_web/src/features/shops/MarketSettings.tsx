import { useState } from 'react'
import { SettingRow, Toggle, UnitInput } from '../../ui/SettingRow'
import { Icon, type IconName } from '../../ui/Icon'
import { APP_SECTIONS, type Carrier, type MarketSettings, SITE_SECTIONS } from './shopsApi'
import type { MarketForm } from './useMarketForm'

/** Sommaire de la page Market place (lot C2, maquette C2-4-W-PlaceDeMarche) : id, icône, titre. */
const MARKET_SECTIONS: [string, IconName, string][] = [
  ['boutiques', 'shop', 'Boutiques'],
  ['commission', 'wallet', 'Commission'],
  ['options', 'gear', 'Options des vendeurs'],
  ['bannieres', 'img', 'Bannières des boutiques'],
  ['paiement', 'wallet', 'Paiement'],
  ['argent', 'send', 'Argent des vendeurs'],
  ['livraison', 'truck', 'Livraison des vendeurs'],
  ['retours', 'ret', 'Retours'],
  ['articles', 'bag', 'Articles des vendeurs'],
  ['signalements', 'flag', 'Signalements et pièces'],
  ['equipe', 'users', 'Équipe'],
]

/**
 * Paramètres › Market place (B21 ; une page avec sommaire au lot C2) : boutiques, paiement, argent et livraison
 * des vendeurs, retours, articles, signalements et pièces, équipe. Enregistrés par la barre du bas de la page.
 */
export function MarketSettingsTab({ market }: { market: MarketForm }) {
  const { q, form, set } = market
  const [word, setWord] = useState('')
  if (q.isError) {
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {q.error.message}
      </p>
    )
  }
  if (!form) return <p>Chargement…</p>
  const addWord = () => {
    const w = word.trim()
    if (w && !form.blockedWords.some((x) => x.toLowerCase() === w.toLowerCase())) set({ blockedWords: [...form.blockedWords, w] })
    setWord('')
  }
  return (
    <div className="mm-stack">
      <div className="pm-layout">
        <nav className="mm-tile pm-toc" aria-label="Sections de la market place">
          {MARKET_SECTIONS.map(([id, icon, title]) => (
            <button
              key={id}
              type="button"
              className="pm-toc__item"
              onClick={() => document.getElementById(`pm-${id}`)?.scrollIntoView({ behavior: 'smooth', block: 'start' })}
            >
              <Icon name={icon} size={18} />
              {title}
            </button>
          ))}
        </nav>
        <div className="pm-sections">
        <section className="mm-tile pm-sec" id="pm-boutiques" aria-labelledby="pm-boutiques-t">
          <h2 className="pm-sec__title" id="pm-boutiques-t">
            <span className="pm-ib pm-ib--ok">
              <Icon name="shop" size={18} />
            </span>
            Boutiques
          </h2>
          <SettingRow label="Ouverture de nouvelles boutiques" hint="Coupée : les boutiques déjà ouvertes continuent">
            <Toggle label="Ouverture de nouvelles boutiques" checked={form.openEnabled} onChange={(v) => set({ openEnabled: v })} />
          </SettingRow>
          <SettingRow label="Demandes de vérification">
            <Toggle label="Demandes de vérification" checked={form.badgeEnabled} onChange={(v) => set({ badgeEnabled: v })} />
          </SettingRow>
          <SettingRow label="Retrait chez le vendeur" hint="Le vendeur choisit de le proposer ou non">
            <Toggle label="Retrait chez le vendeur" checked={form.pickupEnabled} onChange={(v) => set({ pickupEnabled: v })} />
          </SettingRow>
          <SettingRow label="Délai de retour le plus long" hint="Le plus court se règle dans Commandes et livraison">
            <UnitInput label="Délai de retour le plus long" unit="jours" value={form.returnDaysMax} onChange={(v) => set({ returnDaysMax: v })} />
          </SettingRow>
        </section>
        <CommissionCards market={market} />
        <section className="mm-tile pm-sec" id="pm-options" aria-labelledby="pm-options-t">
          <h2 className="pm-sec__title" id="pm-options-t">
            <span className="pm-ib pm-ib--ok">
              <Icon name="gear" size={18} />
            </span>
            Options des vendeurs
          </h2>
          <SettingRow label="Promotions sur plusieurs articles">
            <Toggle label="Promotions sur plusieurs articles" checked={form.sellerPromos} onChange={(v) => set({ sellerPromos: v })} />
          </SettingRow>
          <SettingRow label="Codes de réduction des vendeurs" hint="La réduction est à la charge du vendeur, la commission porte sur le prix réduit">
            <Toggle label="Codes de réduction des vendeurs" checked={form.sellerCodes} onChange={(v) => set({ sellerCodes: v })} />
          </SettingRow>
          <SettingRow label="Message de remerciement" hint="Écrit par le vendeur, envoyé une fois la commande remise">
            <Toggle label="Message de remerciement" checked={form.thanks} onChange={(v) => set({ thanks: v })} />
          </SettingRow>
          <SettingRow label="Mise en pause d’une boutique" hint="Les articles restent visibles, sans commande possible">
            <Toggle label="Mise en pause d’une boutique" checked={form.pause} onChange={(v) => set({ pause: v })} />
          </SettingRow>
          {form.pause && (
            <SettingRow label="Pause la plus longue">
              <UnitInput label="Pause la plus longue" unit="jours" value={form.pauseMaxDays} onChange={(v) => set({ pauseMaxDays: v })} />
            </SettingRow>
          )}
        </section>
        <section className="mm-tile pm-sec" id="pm-bannieres" aria-labelledby="pm-bannieres-t">
          <h2 className="pm-sec__title" id="pm-bannieres-t">
            <span className="pm-ib pm-ib--ok">
              <Icon name="img" size={18} />
            </span>
            Bannières des boutiques
          </h2>
          <SettingRow label="Afficher les bannières" hint="Coupé : elles sont gardées, mais plus visibles">
            <Toggle label="Afficher les bannières" checked={form.bannersEnabled} onChange={(v) => set({ bannersEnabled: v })} />
          </SettingRow>
          {form.bannersEnabled && (
            <SettingRow label="Qui peut en ajouter une" hint={form.bannersVerifiedOnly ? 'Celles des autres boutiques sont gardées, mais plus visibles' : undefined}>
              <select
                className="mm-input"
                aria-label="Qui peut ajouter une bannière"
                value={form.bannersVerifiedOnly ? 'verified' : 'all'}
                onChange={(e) => set({ bannersVerifiedOnly: e.target.value === 'verified' })}
              >
                <option value="all">Toutes les boutiques</option>
                <option value="verified">Boutiques vérifiées</option>
              </select>
            </SettingRow>
          )}
        </section>
        <section className="mm-tile pm-sec" id="pm-paiement" aria-labelledby="pm-paiement-t">
          <h2 className="pm-sec__title" id="pm-paiement-t">
            <span className="pm-ib pm-ib--ok">
              <Icon name="wallet" size={18} />
            </span>
            Paiement
          </h2>
          <SettingRow
            label="Paiement à la livraison pour les nouvelles boutiques"
            hint="Chaque boutique se règle dans sa fiche. Les boutiques déjà ouvertes ne changent pas"
          >
            <Toggle
              label="Paiement à la livraison pour les nouvelles boutiques"
              checked={form.codDefault}
              onChange={(v) => set({ codDefault: v })}
            />
          </SettingRow>
        </section>
        <section className="mm-tile pm-sec" id="pm-argent" aria-labelledby="pm-argent-t">
          <h2 className="pm-sec__title" id="pm-argent-t">
            <span className="pm-ib pm-ib--ok">
              <Icon name="send" size={18} />
            </span>
            Argent des vendeurs
          </h2>
          <SettingRow label="Montant minimum d’un retrait">
            <UnitInput label="Montant minimum d’un retrait" unit="F" value={form.payoutMin} onChange={(v) => set({ payoutMin: v })} />
          </SettingRow>
          <SettingRow label="Retrait envoyé en" hint="Au plus, après la demande">
            <UnitInput label="Retrait envoyé en" unit="h" value={form.payoutHours} onChange={(v) => set({ payoutHours: v })} />
          </SettingRow>
          <SettingRow label="Pièce d’identité au premier retrait">
            <Toggle
              label="Pièce d’identité au premier retrait"
              checked={form.payoutIdentity}
              onChange={(v) => set({ payoutIdentity: v })}
            />
          </SettingRow>
          <SettingRow
            label="Argent disponible dès la confirmation du client"
            hint="Après « Livrée » et « J’ai bien reçu ». Sans confirmation : après le délai de retour"
          >
            <Toggle
              label="Argent disponible dès la confirmation du client"
              checked={form.releaseOnConfirm}
              onChange={(v) => set({ releaseOnConfirm: v })}
            />
          </SettingRow>
          <div className="pm-group">
            <h3>
              <Icon name="bell" size={18} />
              Rappels « J’ai bien reçu »
            </h3>
            <SettingRow label="Rappeler au client" hint="Commande remise, pas encore confirmée">
              <Toggle label="Rappeler au client de confirmer la réception" checked={form.receiptReminder} onChange={(v) => set({ receiptReminder: v })} />
            </SettingRow>
            <SettingRow label="Premier rappel après" disabled={!form.receiptReminder}>
              <UnitInput label="Premier rappel après" unit="h" value={form.receiptHours} disabled={!form.receiptReminder} onChange={(v) => set({ receiptHours: v })} />
            </SettingRow>
            <SettingRow label="Second rappel après" hint="0 : un seul rappel" disabled={!form.receiptReminder}>
              <UnitInput label="Second rappel après" unit="h" value={form.receiptAgainHours} disabled={!form.receiptReminder} onChange={(v) => set({ receiptAgainHours: v })} />
            </SettingRow>
          </div>
          <SettingRow label="Sans délai de retour (tests)" hint="L’argent est disponible dès la livraison, et les retours sont fermés">
            <Toggle label="Sans délai de retour (tests)" checked={form.noDelay} onChange={(v) => set({ noDelay: v })} />
          </SettingRow>
          {form.noDelay && (
            <p className="mm-banner mm-banner--warning" role="status" data-testid="no-delay-alert">
              Délai de retour désactivé : à réserver aux tests des demandes de retrait.
            </p>
          )}
          <h3>Sommes dues à BurkiBuy</h3>
          <SettingRow label="Limite avant blocage">
            <UnitInput label="Limite avant blocage" unit="F" value={form.debtLimit} onChange={(v) => set({ debtLimit: v })} />
          </SettingRow>
          <SettingRow label="Prévenir le vendeur à" hint="De la limite">
            <UnitInput label="Prévenir le vendeur à" unit="%" value={form.debtWarn} onChange={(v) => set({ debtWarn: v })} />
          </SettingRow>
          <SettingRow label="Bloquer automatiquement" hint="Articles cachés, plus de nouvelles commandes ; celles en cours continuent">
            <Toggle label="Bloquer automatiquement" checked={form.debtBlock} onChange={(v) => set({ debtBlock: v })} />
          </SettingRow>
          <SettingRow label="Rouvrir dès le paiement vérifié">
            <Toggle label="Rouvrir dès le paiement vérifié" checked={form.debtReopen} onChange={(v) => set({ debtReopen: v })} />
          </SettingRow>
        </section>
        <section className="mm-tile pm-sec" id="pm-livraison" aria-labelledby="pm-livraison-t">
          <h2 className="pm-sec__title" id="pm-livraison-t">
            <span className="pm-ib pm-ib--info">
              <Icon name="truck" size={18} />
            </span>
            Livraison des vendeurs
          </h2>
          <fieldset className="sh-commission">
            <legend>Qui livre</legend>
            {(
              [
                ['seller', 'Chaque vendeur livre ses commandes'],
                ['platform', 'BurkiBuy livre tout'],
              ] as const
            ).map(([value, label]) => (
              <label key={value} className="mm-checkbox">
                <input
                  type="radio"
                  name="default-carrier"
                  checked={form.defaultCarrier === value}
                  onChange={() => set({ defaultCarrier: value })}
                />
                <span>{label}</span>
              </label>
            ))}
          </fieldset>
          <h3>Exceptions par ville</h3>
          {form.cityCarriers.map(({ city, carrier }) => (
            <SettingRow key={city} label={city}>
              <span className="v3-row">
                <select
                  className="mm-input"
                  aria-label={`Qui livre à ${city}`}
                  value={carrier}
                  onChange={(e) =>
                    set({
                      cityCarriers: form.cityCarriers.map((c) =>
                        c.city === city ? { city, carrier: e.target.value as Carrier } : c,
                      ),
                    })
                  }
                >
                  <option value="seller">Le vendeur</option>
                  <option value="platform">BurkiBuy</option>
                </select>
                <button
                  type="button"
                  className="v3-link"
                  aria-label={`Retirer ${city}`}
                  onClick={() => set({ cityCarriers: form.cityCarriers.filter((c) => c.city !== city) })}
                >
                  Retirer
                </button>
              </span>
            </SettingRow>
          ))}
          <select
            className="mm-input"
            aria-label="Ajouter une ville"
            value=""
            onChange={(e) =>
              e.target.value &&
              set({
                cityCarriers: [
                  ...form.cityCarriers,
                  { city: e.target.value, carrier: form.defaultCarrier === 'seller' ? 'platform' : 'seller' },
                ],
              })
            }
          >
            <option value="">Ajouter une ville…</option>
            {form.cities
              .filter((c) => !form.cityCarriers.some((x) => x.city.toLowerCase() === c.toLowerCase()))
              .map((c) => (
                <option key={c} value={c}>
                  {c}
                </option>
              ))}
          </select>
          <p className="mm-muted">
            Pour un seul vendeur, réglez-le dans Boutiques. Les frais par ville et les délais annoncés se règlent dans
            « Commandes et livraison » ; les frais sont comptés une fois par vendeur.
          </p>
          <p className="mm-muted">
            Les frais de livraison se paient en espèces au livreur, à la réception. Ils ne comptent ni dans les ventes, ni
            dans l’argent des boutiques, ni dans la commission.
          </p>
          <h3>Commandes sans réponse</h3>
          <SettingRow label="Rappel au vendeur après">
            <UnitInput label="Rappel au vendeur après" unit="h" value={form.remindHours} onChange={(v) => set({ remindHours: v })} />
          </SettingRow>
          <SettingRow label="Alerte à BurkiBuy après">
            <UnitInput label="Alerte à BurkiBuy après" unit="h" value={form.alertHours} onChange={(v) => set({ alertHours: v })} />
          </SettingRow>
          <SettingRow label="Annuler automatiquement" hint="Au moment de l’alerte">
            <Toggle label="Annuler automatiquement" checked={form.autoCancel} onChange={(v) => set({ autoCancel: v })} />
          </SettingRow>
        </section>
        <section className="mm-tile pm-sec" id="pm-retours" aria-labelledby="pm-retours-t">
          <h2 className="pm-sec__title" id="pm-retours-t">
            <span className="pm-ib pm-ib--wait">
              <Icon name="ret" size={18} />
            </span>
            Retours
          </h2>
          <SettingRow label="Le vendeur répond en" hint="Sans réponse, BurkiBuy décide">
            <UnitInput label="Le vendeur répond en" unit="h" value={form.returnHours} onChange={(v) => set({ returnHours: v })} />
          </SettingRow>
          <SettingRow label="Rappel au vendeur" hint="Avant la fin du délai">
            <UnitInput label="Rappel au vendeur" unit="h" value={form.returnRemind} onChange={(v) => set({ returnRemind: v })} />
          </SettingRow>
          <SettingRow label="Contester un refus" hint="L’argent de la vente reste bloqué pendant ce temps ; 0 = jamais">
            <UnitInput label="Contester un refus" unit="jours" value={form.contestDays} onChange={(v) => set({ contestDays: v })} />
          </SettingRow>
          <SettingRow label="Transport payé par le client" hint="Affiché au client et au vendeur">
            <Toggle label="Transport payé par le client" checked={form.returnClientPays} onChange={(v) => set({ returnClientPays: v })} />
          </SettingRow>
        </section>
        <section className="mm-tile pm-sec" id="pm-articles" aria-labelledby="pm-articles-t">
          <h2 className="pm-sec__title" id="pm-articles-t">
            <span className="pm-ib pm-ib--info">
              <Icon name="bag" size={18} />
            </span>
            Articles des vendeurs
          </h2>
          <SettingRow label="Articles par boutique" hint="0 = sans limite ; les articles archivés ne comptent pas">
            <UnitInput label="Articles par boutique" value={form.maxProducts} onChange={(v) => set({ maxProducts: v })} />
          </SettingRow>
          <SettingRow label="Photos par article">
            <UnitInput label="Photos par article" unit="photos" value={form.maxPhotos} onChange={(v) => set({ maxPhotos: v })} />
          </SettingRow>
          <SettingRow label="Les vendeurs répondent aux avis de leurs articles" hint="Coupé : seule l’équipe BurkiBuy répond">
            <Toggle label="Les vendeurs répondent aux avis de leurs articles" checked={form.reviewReplies} onChange={(v) => set({ reviewReplies: v })} />
          </SettingRow>
          <SettingRow label="Questions sur les articles" hint="Le vendeur répond, tout le monde voit la réponse">
            <Toggle label="Questions sur les articles" checked={form.questions} onChange={(v) => set({ questions: v })} />
          </SettingRow>
          <SettingRow label="Position sur la carte" hint="Le client peut placer sa porte ; le livreur a l’itinéraire">
            <Toggle label="Position sur la carte" checked={form.position} onChange={(v) => set({ position: v })} />
          </SettingRow>
          <SettingRow label="Repère vocal" hint="Le client explique le chemin, 30 secondes au plus">
            <Toggle label="Repère vocal" checked={form.voice} onChange={(v) => set({ voice: v })} />
          </SettingRow>
          <SettingRow label="Les vendeurs peuvent proposer une marque" hint="Coupé : ils choisissent dans la liste">
            <Toggle label="Les vendeurs peuvent proposer une marque" checked={form.brandProposals} onChange={(v) => set({ brandProposals: v })} />
          </SettingRow>
          {form.brandProposals && (
            <>
              <SettingRow label="Accepter les marques sans les vérifier">
                <Toggle label="Accepter les marques sans les vérifier" checked={form.brandAuto} onChange={(v) => set({ brandAuto: v })} />
              </SettingRow>
              <SettingRow label="Marques en attente par boutique" hint="Au-delà, le vendeur attend votre réponse">
                <UnitInput label="Marques en attente par boutique" unit="marques" value={form.brandPendingMax} onChange={(v) => set({ brandPendingMax: v })} />
              </SettingRow>
            </>
          )}
          <SettingRow
            label="L’équipe peut modifier les articles des vendeurs"
            hint="Coupé : elle peut seulement les retirer"
          >
            <Toggle
              label="L’équipe peut modifier les articles des vendeurs"
              checked={form.staffEdits}
              onChange={(v) => set({ staffEdits: v })}
            />
          </SettingRow>
          <div>
            <h3>Mots refusés</h3>
            <p className="mm-muted">
              Un article dont le nom ou la description contient un de ces mots ne peut pas être mis en vente. Majuscules et
              accents ne comptent pas.
            </p>
            <ul className="sh-words">
              {form.blockedWords.map((w) => (
                <li key={w}>
                  {w}
                  <button
                    type="button"
                    aria-label={`Retirer « ${w} »`}
                    onClick={() => set({ blockedWords: form.blockedWords.filter((x) => x !== w) })}
                  >
                    ×
                  </button>
                </li>
              ))}
            </ul>
            <div className="v3-row">
              <input
                className="mm-input v3-grow"
                aria-label="Nouveau mot refusé"
                maxLength={100}
                value={word}
                onChange={(e) => setWord(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') {
                    e.preventDefault()
                    addWord()
                  }
                }}
              />
              <button type="button" className="mm-button mm-button--secondary" onClick={addWord}>
                Ajouter
              </button>
            </div>
          </div>
        </section>
        <section className="mm-tile pm-sec" id="pm-signalements" aria-labelledby="pm-signalements-t">
          <h2 className="pm-sec__title" id="pm-signalements-t">
            <span className="pm-ib pm-ib--bad">
              <Icon name="flag" size={18} />
            </span>
            Signalements et pièces
          </h2>
          <SettingRow label="Signalements par les clients">
            <Toggle label="Signalements par les clients" checked={form.reportsEnabled} onChange={(v) => set({ reportsEnabled: v })} />
          </SettingRow>
          <SettingRow label="Signalements par client et par jour" disabled={!form.reportsEnabled}>
            <UnitInput
              label="Signalements par client et par jour"
              value={form.reportsDailyMax}
              disabled={!form.reportsEnabled}
              onChange={(v) => set({ reportsDailyMax: v })}
            />
          </SettingRow>
          <SettingRow label="Lecture d’une pièce après ouverture" hint="Ensuite, il faut la rouvrir (inscrit au journal)">
            <UnitInput label="Lecture d’une pièce après ouverture" unit="min" value={form.documentMinutes} onChange={(v) => set({ documentMinutes: v })} />
          </SettingRow>
        </section>
        <section className="mm-tile pm-sec" id="pm-equipe" aria-labelledby="pm-equipe-t">
          <h2 className="pm-sec__title" id="pm-equipe-t">
            <span className="pm-ib pm-ib--mute">
              <Icon name="users" size={18} />
            </span>
            Équipe
          </h2>
          <SettingRow label="Durée d’une invitation dans l’équipe">
            <UnitInput label="Durée d’une invitation dans l’équipe" unit="jours" value={form.invitationDays} onChange={(v) => set({ invitationDays: v })} />
          </SettingRow>
          <SettingRow label="Envoyer l’invitation par e-mail à la personne" hint="Coupé : à prévenir par WhatsApp ou en copiant le message">
            <Toggle label="Envoyer l’invitation par e-mail à la personne" checked={form.invitationEmail} onChange={(v) => set({ invitationEmail: v })} />
          </SettingRow>
          <label className="mm-field">
            <span>Message à la personne invitée</span>
            <textarea
              className="mm-input"
              rows={4}
              maxLength={500}
              value={form.invitationMessage}
              placeholder="Vide : le texte de départ"
              onChange={(e) => set({ invitationMessage: e.target.value })}
            />
            <small className="mm-muted">
              {'{{roles}}, {{email}} et {{date}} sont remplacés par ses rôles, son adresse et la date limite.'}
            </small>
          </label>
        </section>
        </div>
      </div>
    </div>
  )
}

/** Accueils de l'application et du site (rangés dans « Site et application » au lot C2). */
export function SiteHomeSettings({ form, set }: { form: MarketSettings; set: (patch: Partial<MarketSettings>) => void }) {
  return (
    <>
      <div className="mm-tile">
        <h2>Application Android</h2>
        <h3>Accueil, dans l’ordre</h3>
        <Sections names={APP_SECTIONS} value={form.appSections} onChange={(appSections) => set({ appSections })} suffix=" (application)" />
      </div>
      <div className="mm-tile">
        <h2>Site des clients</h2>
        <h3>Accueil, dans l’ordre</h3>
        <Sections names={SITE_SECTIONS} value={form.siteSections} onChange={(siteSections) => set({ siteSections })} />
        <h3>Contenu</h3>
        <SettingRow label="Bannières dans le grand cadre" hint="Les suivantes passent en petites bannières">
          <UnitInput label="Bannières dans le grand cadre" value={form.siteHero} onChange={(v) => set({ siteHero: v })} />
        </SettingRow>
        <SettingRow label="Compte à rebours des promos" hint="Affiché quand la promotion finit dans ce délai, ou avant">
          <UnitInput label="Compte à rebours des promos" unit="jours" value={form.siteFlashDays} onChange={(v) => set({ siteFlashDays: v })} />
        </SettingRow>
        <SettingRow label="Raccourci « Moins de »">
          <UnitInput label="Raccourci « Moins de »" unit="F" value={form.siteBudget} onChange={(v) => set({ siteBudget: v })} />
        </SettingRow>
        <SettingRow label="Produits détaillés" hint="Ceux qui ont le plus d’articles">
          <UnitInput label="Produits détaillés" value={form.siteBlocks} onChange={(v) => set({ siteBlocks: v })} />
        </SettingRow>
        <SettingRow label="Articles par page">
          <UnitInput label="Articles par page" value={form.sitePage} onChange={(v) => set({ sitePage: v })} />
        </SettingRow>
        <SettingRow label="Montrer les types de produits sans article">
          <Toggle label="Montrer les types de produits sans article" checked={form.siteEmptyTypes} onChange={(v) => set({ siteEmptyTypes: v })} />
        </SettingRow>
        <SettingRow label="Lien vers l’application Android" hint="À activer quand elle est sur Google Play">
          <Toggle label="Lien vers l’application Android" checked={form.siteApp} onChange={(v) => set({ siteApp: v })} />
        </SettingRow>
      </div>
    </>
  )
}

/** Sections d'un accueil : ordre et affichage. */
function Sections({
  names,
  value,
  onChange,
  suffix = '',
}: {
  names: Record<string, string>
  value: { id: string; on: boolean }[]
  onChange: (v: { id: string; on: boolean }[]) => void
  suffix?: string
}) {
  const move = (i: number, by: number) => {
    const list = [...value]
    const [s] = list.splice(i, 1)
    list.splice(i + by, 0, s!)
    onChange(list)
  }
  return value.map((s, i) => (
    <SettingRow key={s.id} label={names[s.id]!}>
      <span className="v3-row">
        <button type="button" className="v3-iconbtn" disabled={i === 0} onClick={() => move(i, -1)}>
          <Icon name="up" label={`Monter ${names[s.id]}${suffix}`} />
        </button>
        <button type="button" className="v3-iconbtn" disabled={i === value.length - 1} onClick={() => move(i, 1)}>
          <Icon name="down" label={`Descendre ${names[s.id]}${suffix}`} />
        </button>
        <Toggle
          label={`Afficher ${names[s.id]}${suffix}`}
          checked={s.on}
          onChange={(on) => onChange(value.map((x) => (x.id === s.id ? { ...x, on } : x)))}
        />
      </span>
    </SettingRow>
  ))
}

/** Commission générale, par catégorie, et l'ordre des taux (lot 5, maquette L5-4). */
function CommissionCards({ market }: { market: MarketForm }) {
  const { form, set, canRate, cats, rateOf, setRate } = market
  if (!form) return null
  const own = (cats.data?.categories ?? []).filter((c) => rateOf(c.id) !== null).length
  const percent = (label: string, value: string, onChange: (v: string) => void) => (
    <span className="set-num" style={{ width: 112 }}>
      <input inputMode="decimal" aria-label={label} placeholder="À régler" value={value} disabled={!canRate} onChange={(e) => onChange(e.target.value)} />
      <span className="set-num__unit">%</span>
    </span>
  )
  return (
    <>
      <section className="mm-tile pm-sec" id="pm-commission" aria-labelledby="pm-commission-t">
        <h2 className="pm-sec__title" id="pm-commission-t">
          <span className="pm-ib pm-ib--ok">
            <Icon name="wallet" size={18} />
          </span>
          Commission générale
        </h2>
        <SettingRow label="Taux appliqué par défaut" hint={canRate ? 'Sur le prix des articles, sans la livraison' : 'Demande le droit « Régler la commission »'}>
          {percent('Taux appliqué par défaut', form.rate, (rate) => set({ rate }))}
        </SettingRow>
      </section>
      <section className="mm-tile pm-sec" aria-labelledby="pm-cat-t">
        <h2 className="pm-sec__title" id="pm-cat-t">
          Commission par catégorie
          {own > 0 && <small className="pm-sec__count">{own > 1 ? `${own} taux propres` : '1 taux propre'}</small>}
        </h2>
        {cats.isError && (
          <p className="mm-banner mm-banner--error" role="alert">
            {cats.error.message}
          </p>
        )}
        {cats.data?.categories.map((c) => {
          const rate = rateOf(c.id)
          return (
            <SettingRow key={c.id} label={c.name} hint={`${c.products} article${c.products > 1 ? 's' : ''} en ligne`}>
              {rate === null ? (
                <>
                  <span className="pm-general">Taux général, {form.rate || '—'} %</span>
                  <button type="button" className="v3-btn v3-btn--sm" disabled={!canRate} aria-label={`Taux propre pour ${c.name}`} onClick={() => setRate(c.id, '')}>
                    Taux propre
                  </button>
                </>
              ) : (
                <>
                  {percent(`Commission, ${c.name}`, rate, (v) => setRate(c.id, v))}
                  <button type="button" className="ls-act" title="Reprendre le taux général" aria-label={`Taux général pour ${c.name}`} disabled={!canRate} onClick={() => setRate(c.id, null)}>
                    <Icon name="x" size={18} />
                  </button>
                </>
              )}
            </SettingRow>
          )
        })}
      </section>
      <section className="mm-tile pm-sec" aria-labelledby="pm-ordre-t">
        <h2 className="pm-sec__title" id="pm-ordre-t">
          Quel taux s’applique ?
        </h2>
        <ol className="pm-order">
          <li>
            <b>1. La boutique</b>
            si elle a son taux
          </li>
          <li>
            <b>2. La catégorie</b>
            si elle a son taux
          </li>
          <li>
            <b>3. Le taux général</b>
            sinon
          </li>
        </ol>
        <p className="set-note">Un changement vaut pour les prochaines commandes.</p>
      </section>
    </>
  )
}
