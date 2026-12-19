import { useQuery } from '@tanstack/react-query'
import { Fragment, useState } from 'react'
import { Icon } from '../../ui/Icon'
import { SettingRow, Toggle, UnitInput } from '../../ui/SettingRow'
import { fcfa as formatFcfa } from '../orders/ordersApi'
import { getLoyaltyOverview, type LoyaltyDraft, pointsFor, parseLoyalty, fromLoyaltyDraft } from './loyalty'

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

  const amountOff = !d.amount_on
  const ordersOff = !d.orders_on
  const n = (v: number) => v.toLocaleString('fr-FR')
  return (
    <div className="mm-stack">
      <section className={`set-card set-status${d.enabled ? ' set-status--on' : ''}`} aria-label="État du programme">
        <SettingRow
          strong
          label="Programme de fidélité"
          hint={
            d.enabled
              ? 'Actif : les clients voient et utilisent leurs points dans l’application.'
              : 'En pause : l’application ne montre pas les points.'
          }
        >
          <Toggle
            checked={d.enabled}
            onChange={(v) => up({ enabled: v })}
            label="Programme actif (visible dans l’application)"
          />
        </SettingRow>
      </section>

      <div className="fi2-grid">
        <div className="fi2-main">
          <section className="set-card" aria-label="Gagner des points">
            <div className="set-card__head">
              <span className="set-card__icon">
                <Icon name="star" size={16} />
              </span>
              <h2>Gagner des points</h2>
              <span className="mm-muted fi-small">les deux critères s’additionnent</span>
            </div>
            <SettingRow strong label="Selon le montant payé">
              <Toggle checked={d.amount_on} onChange={(v) => up({ amount_on: v })} label="Selon le montant" />
            </SettingRow>
            <SettingRow label="Points gagnés" disabled={amountOff}>
              <UnitInput
                label="Points par tranche"
                unit="pts"
                width={110}
                value={d.amount_points}
                onChange={(v) => up({ amount_points: v })}
              />
            </SettingRow>
            <SettingRow label="Par tranche de" hint="d’articles payés" disabled={amountOff}>
              <UnitInput
                label="Tranche en FCFA"
                unit="FCFA"
                width={150}
                value={d.amount_per}
                onChange={(v) => up({ amount_per: v })}
              />
            </SettingRow>
            <SettingRow label="Commande minimum" hint="0 : dès la première commande" disabled={amountOff}>
              <UnitInput
                label="Montant minimum"
                unit="FCFA"
                width={150}
                value={d.amount_min}
                onChange={(v) => up({ amount_min: v })}
              />
            </SettingRow>
            <div className="set-group">
              <SettingRow strong label="Selon le nombre de commandes">
                <Toggle
                  checked={d.orders_on}
                  onChange={(v) => up({ orders_on: v })}
                  label="Selon le nombre de commandes"
                />
              </SettingRow>
            </div>
            <SettingRow label="Par commande terminée" disabled={ordersOff}>
              <UnitInput
                label="Points par commande"
                unit="pts"
                width={110}
                value={d.order_points}
                onChange={(v) => up({ order_points: v })}
              />
            </SettingRow>
            <SettingRow label="Bonus" hint="0 : pas de bonus" disabled={ordersOff}>
              <UnitInput
                label="Bonus"
                unit="pts"
                width={110}
                value={d.bonus_points}
                onChange={(v) => up({ bonus_points: v })}
              />
            </SettingRow>
            <SettingRow label="Bonus toutes les" disabled={ordersOff}>
              <UnitInput
                label="Rythme du bonus"
                unit="commandes"
                width={150}
                value={d.bonus_every}
                onChange={(v) => up({ bonus_every: v })}
              />
            </SettingRow>
            <p className="set-note">
              Montant pris en compte : articles réellement payés, hors livraison, après remise et points utilisés. Les
              points arrivent quand la commande est « Livrée » ou « Retirée » et entièrement payée.
            </p>
            <div className="set-group">
              <SettingRow strong label="Premier avis d’une commande">
                <Toggle
                  checked={d.review_on}
                  onChange={(v) => up({ review_on: v })}
                  label="Premier avis d’une commande"
                />
              </SettingRow>
            </div>
            <SettingRow label="Points pour le premier avis" hint="une fois par commande" disabled={!d.review_on}>
              <UnitInput
                label="Points pour le premier avis"
                unit="pts"
                width={110}
                value={d.review_points}
                onChange={(v) => up({ review_points: v })}
              />
            </SettingRow>
            <p className="set-note">
              Le premier avis publié sur une commande rapporte ces points ; un autre avis sur la même commande ne
              rapporte rien. Avis retiré ou masqué : les points sont repris.
            </p>
          </section>

          <section className="set-card" aria-label="Utiliser les points">
            <div className="set-card__head">
              <span className="set-card__icon">
                <Icon name="bag" size={16} />
              </span>
              <h2>Utiliser les points</h2>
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
                <SettingRow label="Valeur d’un point">
                  <UnitInput
                    label="Valeur du point"
                    unit="FCFA"
                    width={130}
                    value={d.point_value}
                    onChange={(v) => up({ point_value: v })}
                  />
                </SettingRow>
                <SettingRow label="Réduction maximale" hint="sur le prix d’un article">
                  <UnitInput
                    label="Réduction maximale"
                    unit="%"
                    width={110}
                    value={d.max_pct}
                    onChange={(v) => up({ max_pct: v })}
                  />
                </SettingRow>
                <SettingRow label="Utilisation minimale">
                  <UnitInput
                    label="Utilisation minimale"
                    unit="pts"
                    width={110}
                    value={d.min_points}
                    onChange={(v) => up({ min_points: v })}
                  />
                </SettingRow>
              </>
            ) : (
              <>
                <div className="fi2-tiers">
                  <small>Points</small>
                  <small>Réduction sur un article</small>
                  <small>Plafond (facultatif)</small>
                  <span />
                  {tiers.map((t, i) => (
                    <Fragment key={i}>
                      <UnitInput
                        label={`Palier ${i + 1} : points`}
                        unit="pts"
                        value={t.points}
                        onChange={(v) => setTier(i, { points: v })}
                      />
                      <UnitInput
                        label={`Palier ${i + 1} : réduction`}
                        unit="%"
                        value={t.pct}
                        onChange={(v) => setTier(i, { pct: v })}
                      />
                      <UnitInput
                        label={`Palier ${i + 1} : plafond`}
                        unit="FCFA"
                        value={t.cap}
                        onChange={(v) => setTier(i, { cap: v })}
                      />
                      <button
                        type="button"
                        className="v3-iconbtn"
                        aria-label={`Retirer le palier ${i + 1}`}
                        onClick={() => up({ tiers: tiers.filter((_, j) => j !== i) })}
                      >
                        <Icon name="x" size={14} />
                      </button>
                    </Fragment>
                  ))}
                </div>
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
                <p className="set-note">Plafond vide : sans plafond. 100 % = article offert.</p>
              </>
            )}
            <p className="set-note">
              Une seule réduction par commande, sur un seul article ; la livraison n’est jamais couverte.
            </p>
          </section>

          <section className="set-card" aria-label="Expiration et cumul">
            <div className="set-card__head">
              <span className="set-card__icon">
                <Icon name="clock" size={16} />
              </span>
              <h2>Expiration et cumul</h2>
            </div>
            <SettingRow label="Validité des points" hint="après avoir été gagnés · 0 : n’expirent jamais">
              <UnitInput
                label="Expiration"
                unit="mois"
                width={120}
                value={d.expiry_months}
                onChange={(v) => up({ expiry_months: v })}
              />
            </SettingRow>
            <SettingRow label="Prévenir le client" hint="avant l’expiration">
              <UnitInput
                label="Prévenir le client"
                unit="jours"
                width={120}
                value={d.notice_days}
                onChange={(v) => up({ notice_days: v })}
              />
            </SettingRow>
            <SettingRow label="Cumulable avec un code promo">
              <Toggle
                checked={d.with_promo}
                onChange={(v) => up({ with_promo: v })}
                label="Cumulable avec un code promo"
              />
            </SettingRow>
            <p className="set-note">
              Commandes passées avant l’ouverture du programme : pas de points (décision du 17/12).
            </p>
          </section>
        </div>

        <div className="fi2-side">
          <section className="set-card" aria-label="Simulateur">
            <div className="set-card__head">
              <span className="set-card__icon">
                <Icon name="doc" size={16} />
              </span>
              <h2>Simulateur</h2>
            </div>
            <SettingRow label="Articles payés">
              <span className="set-num" style={{ width: 150 }}>
                <input
                  inputMode="numeric"
                  aria-label="Articles payés"
                  value={simAmount}
                  onChange={(e) => setSimAmount(e.target.value)}
                />
                <span className="set-num__unit">FCFA</span>
              </span>
            </SettingRow>
            <SettingRow label="Commande n°">
              <UnitInput label="Commande n°" width={90} value={simNth} onChange={setSimNth} />
            </SettingRow>
            {sim ? (
              <div className="fi2-sim" data-testid="loyalty-sim">
                <div>
                  <span>Selon le montant</span>
                  <span>{sim.p.amount} pts</span>
                </div>
                <div>
                  <span>Commande terminée</span>
                  <span>{sim.p.order} pts</span>
                </div>
                {sim.p.bonus > 0 && (
                  <div>
                    <span>Bonus</span>
                    <span>{sim.p.bonus} pts</span>
                  </div>
                )}
                <div className="fi2-sim__total">
                  <span>Total</span>
                  <span>= {sim.p.total} points</span>
                </div>
                {sim.c.mode === 'value' && (
                  <small>soit {formatFcfa(sim.p.total * sim.c.point_value)} de réduction plus tard</small>
                )}
              </div>
            ) : (
              <p className="set-note">Complétez les réglages pour voir la simulation.</p>
            )}
            {sim && sim.c.mode === 'value' && sim.p.total > 0 && (
              <p className="set-note">
                Pour offrir un T-shirt à 5 000 FCFA : {tshirtPoints} points ≈ {Math.round(tshirtPoints / sim.p.total)}{' '}
                commandes de ce montant.
              </p>
            )}
          </section>

          <section className="set-card" aria-label="Points en circulation">
            <div className="set-card__head">
              <span className="set-card__icon">
                <Icon name="chart" size={16} />
              </span>
              <h2>Points en circulation</h2>
            </div>
            {overview.data ? (
              <>
                <div className="fi2-kpis">
                  <div>
                    <strong>{n(overview.data.points_held)}</strong>
                    <span>points détenus</span>
                  </div>
                  <div>
                    <strong>{n(overview.data.value_fcfa)} F</strong>
                    <span>réductions possibles</span>
                  </div>
                  <div>
                    <strong>{n(overview.data.expiring_soon)}</strong>
                    <span>expirent sous {overview.data.notice_days} j</span>
                  </div>
                </div>
                <p className="set-note">
                  30 derniers jours : {n(overview.data.earned_30d)} points gagnés, {n(overview.data.used_30d)} utilisés
                  ({formatFcfa(overview.data.discount_30d)} de réductions).
                </p>
              </>
            ) : overview.isError ? (
              <p className="set-note">{overview.error.message}</p>
            ) : (
              <p className="set-note">Chargement…</p>
            )}
          </section>
        </div>
      </div>
    </div>
  )
}
