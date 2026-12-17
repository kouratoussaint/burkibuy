import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { Icon } from '../../ui/Icon'
import { fcfa as formatFcfa } from '../orders/ordersApi'
import { getLoyaltyOverview, type LoyaltyDraft, pointsFor, parseLoyalty, fromLoyaltyDraft } from './loyalty'

function Num({
  value,
  onChange,
  label,
  wide,
}: {
  value: string
  onChange: (v: string) => void
  label: string
  wide?: boolean
}) {
  return (
    <input
      className={wide ? 'mm-input fi-num fi-num--wide' : 'mm-input fi-num'}
      inputMode="numeric"
      aria-label={label}
      value={value}
      onChange={(e) => onChange(e.target.value)}
    />
  )
}

function Switch({ checked, onChange, label }: { checked: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <label className="mm-switch fi-switch">
      <input type="checkbox" role="switch" checked={checked} onChange={(e) => onChange(e.target.checked)} />
      <span className="mm-switch__track" aria-hidden="true" />
      <span className="fi-switch__label">{label}</span>
    </label>
  )
}

/** Simulation sur le brouillon (sans erreur si un champ est en cours de saisie). */
function simulate(d: LoyaltyDraft, amount: number, nth: number) {
  try {
    const c = fromLoyaltyDraft(d)
    return { c, p: pointsFor(c, amount, nth) }
  } catch {
    return null
  }
}

/** Paramètres › Fidélité (maquette FI-W-Reglages validée le 17/12/2026). */
export function LoyaltySettings({ value, set }: { value: LoyaltyDraft; set: (v: LoyaltyDraft) => void }) {
  const d = value
  const up = (patch: Partial<LoyaltyDraft>) => set({ ...d, ...patch })
  const [simAmount, setSimAmount] = useState('27 500')
  const [simNth, setSimNth] = useState('5')
  const overview = useQuery({ queryKey: ['loyalty-overview'], queryFn: getLoyaltyOverview })
  const amount = Number(simAmount.replace(/\D/g, '')) || 0
  const nth = Number(simNth.replace(/\D/g, '')) || 1
  const sim = simulate(d, amount, nth)
  const cfg = sim?.c ?? parseLoyalty({})
  const tshirtPoints = Math.ceil(5000 / Math.max(cfg.point_value, 1))
  const tiers = d.tiers.length ? d.tiers : []
  const setTier = (i: number, patch: Partial<LoyaltyDraft['tiers'][number]>) =>
    up({ tiers: tiers.map((t, j) => (j === i ? { ...t, ...patch } : t)) })

  return (
    <div className="fi-grid">
      <div className="mm-stack">
        <section className="v3-card mm-stack" aria-label="Gagner des points">
          <div className="me-head">
            <h2>
              <Icon name="star" size={16} /> Gagner des points
            </h2>
            <span className="mm-muted fi-small">les deux critères s’additionnent</span>
          </div>
          <Switch checked={d.amount_on} onChange={(v) => up({ amount_on: v })} label="Selon le montant" />
          <div className="fi-line fi-indent">
            <Num label="Points par tranche" value={d.amount_points} onChange={(v) => up({ amount_points: v })} />
            <span>point par tranche de</span>
            <Num label="Tranche en FCFA" wide value={d.amount_per} onChange={(v) => up({ amount_per: v })} />
            <span>FCFA d’articles payés</span>
          </div>
          <div className="fi-line fi-indent">
            <span>à partir de</span>
            <Num label="Montant minimum" wide value={d.amount_min} onChange={(v) => up({ amount_min: v })} />
            <span>FCFA par commande</span>
            <span className="mm-muted fi-small">(0 : dès la première)</span>
          </div>
          <hr className="fi-sep" />
          <Switch checked={d.orders_on} onChange={(v) => up({ orders_on: v })} label="Selon le nombre de commandes" />
          <div className="fi-line fi-indent">
            <Num label="Points par commande" value={d.order_points} onChange={(v) => up({ order_points: v })} />
            <span>points par commande terminée</span>
          </div>
          <div className="fi-line fi-indent">
            <span>Bonus :</span>
            <Num label="Bonus" value={d.bonus_points} onChange={(v) => up({ bonus_points: v })} />
            <span>points toutes les</span>
            <Num label="Rythme du bonus" value={d.bonus_every} onChange={(v) => up({ bonus_every: v })} />
            <span>commandes</span>
          </div>
          <p className="mm-muted fi-small fi-indent">Bonus à 0 : pas de bonus.</p>
          <p className="mm-muted fi-small">
            Montant pris en compte : articles réellement payés, hors livraison, après remise et points utilisés. Les
            points arrivent quand la commande est « Livrée » ou « Retirée » et entièrement payée.
          </p>
        </section>

        <section className="v3-card mm-stack" aria-label="Règles">
          <h2 className="fi-h">
            <Icon name="shield" size={16} /> Règles
          </h2>
          <Switch
            checked={d.enabled}
            onChange={(v) => up({ enabled: v })}
            label="Programme actif (visible dans l’application)"
          />
          <div className="fi-line">
            <span>Les points expirent</span>
            <Num label="Expiration" value={d.expiry_months} onChange={(v) => up({ expiry_months: v })} />
            <span>mois après avoir été gagnés</span>
            <span className="mm-muted fi-small">(0 : jamais)</span>
          </div>
          <div className="fi-line">
            <span>Prévenir le client</span>
            <Num label="Prévenir le client" value={d.notice_days} onChange={(v) => up({ notice_days: v })} />
            <span>jours avant</span>
          </div>
          <Switch checked={d.with_promo} onChange={(v) => up({ with_promo: v })} label="Cumulable avec un code promo" />
          <p className="mm-muted fi-small">
            Commandes passées avant l’ouverture du programme : pas de points (décision du 17/12).
          </p>
        </section>
      </div>

      <div className="mm-stack">
        <section className="v3-card mm-stack" aria-label="Utiliser les points">
          <h2 className="fi-h">
            <Icon name="bag" size={16} /> Utiliser les points
          </h2>
          <div className="fi-line">
            <span>Système</span>
            <div className="fi-seg" role="radiogroup" aria-label="Système">
              {(
                [
                  ['value', 'Valeur fixe'],
                  ['tiers', 'Paliers'],
                ] as const
              ).map(([m, label]) => (
                <button
                  key={m}
                  type="button"
                  role="radio"
                  aria-checked={d.mode === m}
                  className={d.mode === m ? 'is-on' : ''}
                  onClick={() => up({ mode: m })}
                >
                  {label}
                </button>
              ))}
            </div>
          </div>
          {d.mode === 'value' ? (
            <>
              <div className="fi-line">
                <span>1 point =</span>
                <Num label="Valeur du point" wide value={d.point_value} onChange={(v) => up({ point_value: v })} />
                <span>FCFA</span>
              </div>
              <div className="fi-line">
                <span>Réduction sur un article, jusqu’à</span>
                <Num label="Réduction maximale" value={d.max_pct} onChange={(v) => up({ max_pct: v })} />
                <span>% de son prix</span>
              </div>
              <div className="fi-line">
                <span>Utilisation minimale :</span>
                <Num label="Utilisation minimale" value={d.min_points} onChange={(v) => up({ min_points: v })} />
                <span>points</span>
              </div>
              <p className="fi-note">
                <b>Paliers</b> (si « Paliers » est choisi) : jusqu’à 5 lignes « N points → −X % sur un article, plafond
                en FCFA facultatif ». Ex. 100 → −10 %, 250 → −25 %, 500 → −50 %, 1 000 → article offert.
              </p>
            </>
          ) : (
            <div className="mm-stack fi-tiers">
              {tiers.map((t, i) => (
                <div key={i} className="fi-line">
                  <Num
                    label={`Palier ${i + 1} : points`}
                    wide
                    value={t.points}
                    onChange={(v) => setTier(i, { points: v })}
                  />
                  <span>points → −</span>
                  <Num label={`Palier ${i + 1} : réduction`} value={t.pct} onChange={(v) => setTier(i, { pct: v })} />
                  <span>% sur un article, plafond</span>
                  <Num
                    label={`Palier ${i + 1} : plafond`}
                    wide
                    value={t.cap}
                    onChange={(v) => setTier(i, { cap: v })}
                  />
                  <span>FCFA</span>
                  <button
                    type="button"
                    className="mm-button mm-button--secondary fi-x"
                    aria-label={`Retirer le palier ${i + 1}`}
                    onClick={() => up({ tiers: tiers.filter((_, j) => j !== i) })}
                  >
                    <Icon name="x" size={14} />
                  </button>
                </div>
              ))}
              {tiers.length < 5 && (
                <div>
                  <button
                    type="button"
                    className="mm-button mm-button--secondary"
                    onClick={() => up({ tiers: [...tiers, { points: '', pct: '', cap: '' }] })}
                  >
                    + Ajouter un palier
                  </button>
                </div>
              )}
              <p className="mm-muted fi-small">Plafond vide : sans plafond. 100 % = article offert.</p>
            </div>
          )}
          <p className="mm-muted fi-small">
            Une seule réduction par commande, sur un seul article ; la livraison n’est jamais couverte.
          </p>
        </section>

        <section className="v3-card mm-stack" aria-label="Simulateur">
          <h2 className="fi-h">
            <Icon name="doc" size={16} /> Simulateur
          </h2>
          <div className="fi-sim">
            <label className="mm-field">
              <span>Articles payés</span>
              <input
                className="mm-input fi-right"
                inputMode="numeric"
                value={simAmount}
                onChange={(e) => setSimAmount(e.target.value)}
                onBlur={() => setSimAmount(amount ? formatFcfa(amount) : '0 FCFA')}
                onFocus={() => setSimAmount(String(amount))}
              />
            </label>
            <label className="mm-field">
              <span>Commande n°</span>
              <input
                className="mm-input fi-right"
                inputMode="numeric"
                value={simNth}
                onChange={(e) => setSimNth(e.target.value)}
              />
            </label>
          </div>
          {sim ? (
            <div className="fi-result" data-testid="loyalty-sim">
              <div>Montant : {sim.p.amount} points</div>
              <div>Commande terminée : {sim.p.order} points</div>
              {sim.p.bonus > 0 && <div>Bonus : {sim.p.bonus} points</div>}
              <strong>
                = {sim.p.total} points
                {sim.c.mode === 'value'
                  ? `, soit ${formatFcfa(sim.p.total * sim.c.point_value)} de réduction plus tard`
                  : ''}
              </strong>
            </div>
          ) : (
            <p className="mm-muted">Complétez les réglages pour voir la simulation.</p>
          )}
          {sim && sim.c.mode === 'value' && sim.p.total > 0 && (
            <p className="mm-muted fi-small">
              Pour offrir un T-shirt à 5 000 FCFA : {tshirtPoints} points ≈ {Math.round(tshirtPoints / sim.p.total)}{' '}
              commandes de ce montant.
            </p>
          )}
        </section>

        <section className="v3-card mm-stack" aria-label="Points en circulation">
          <h2 className="fi-h">
            <Icon name="chart" size={16} /> Points en circulation
          </h2>
          {overview.data ? (
            <div className="fi-kpis">
              <div>
                <strong>{overview.data.points_held.toLocaleString('fr-FR')}</strong>
                <span>points détenus</span>
              </div>
              <div>
                <strong>{overview.data.value_fcfa.toLocaleString('fr-FR')} F</strong>
                <span>réductions possibles</span>
              </div>
              <div>
                <strong>{overview.data.expiring_soon.toLocaleString('fr-FR')}</strong>
                <span>expirent sous {overview.data.notice_days} j</span>
              </div>
            </div>
          ) : overview.isError ? (
            <p className="mm-muted">{overview.error.message}</p>
          ) : (
            <p className="mm-muted">Chargement…</p>
          )}
          {overview.data && (
            <p className="mm-muted fi-small">
              30 derniers jours : {overview.data.earned_30d.toLocaleString('fr-FR')} points gagnés,{' '}
              {overview.data.used_30d.toLocaleString('fr-FR')} utilisés ({formatFcfa(overview.data.discount_30d)} de
              réductions).
            </p>
          )}
        </section>
      </div>
    </div>
  )
}
