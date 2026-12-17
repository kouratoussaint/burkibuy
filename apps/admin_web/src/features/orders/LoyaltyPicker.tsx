import { Icon } from '../../ui/Icon'
import { money } from '../../ui/format'
import {
  defaultReward,
  type LoyaltyConfig,
  maxPointsFor,
  minPointsFor,
  type Reward,
  rewardDiscount,
} from '../settings/loyalty'

export interface RewardLine {
  variantId: string
  name: string
  detail: string
  unit: number | null
}

/**
 * « Utiliser les points du client » (FI-2, maquette FI2-W-Commande) : commande saisie ou modifiée par l'équipe.
 * `available` = solde du client + points déjà pris par cette commande (modification).
 */
export function LoyaltyPicker({
  config: c,
  available,
  customer,
  lines,
  value,
  onChange,
}: {
  config: LoyaltyConfig
  available: number
  customer: string
  lines: RewardLine[]
  value: Reward | null
  onChange: (r: Reward | null) => void
}) {
  const priced = lines.filter((l): l is RewardLine & { unit: number } => l.unit !== null && l.unit > 0)
  const min = minPointsFor(c)
  const selected = value ? priced.find((l) => l.variantId === value.variantId) : undefined
  const on = value !== null && selected !== undefined
  const blocked =
    available < min
      ? `${customer} a ${available} point${available > 1 ? 's' : ''} : utilisables à partir de ${min}.`
      : null
  const pick = (l: (typeof priced)[number], patch?: Partial<Reward>) => {
    const base = defaultReward(c, l.unit, l.variantId, available)
    if (!base) return onChange(null)
    const r = { ...base, ...patch }
    if (c.mode !== 'tiers') r.points = Math.max(min, Math.min(r.points, available, maxPointsFor(c, l.unit)))
    onChange(r)
  }
  const toggle = (v: boolean) => {
    if (!v) return onChange(null)
    const best = [...priced].sort((a, b) => b.unit - a.unit)[0]
    if (best) pick(best)
  }
  const step = c.point_value >= 100 ? 1 : 10
  const offered = selected ? maxPointsFor(c, selected.unit) : 0
  const maxHere = selected ? Math.min(available, offered) : 0

  return (
    <div className={`mm-tile mm-stack lp${on ? ' lp--on' : ''}`} aria-label="Utiliser les points du client">
      <div className="lp-head">
        <Icon name="star" size={18} />
        <h2>Utiliser les points du client</h2>
        <label className="mm-switch">
          <input
            type="checkbox"
            role="switch"
            aria-label="Utiliser les points du client"
            checked={on}
            disabled={blocked !== null || priced.length === 0}
            onChange={(e) => toggle(e.target.checked)}
          />
          <span className="mm-switch__track" aria-hidden="true" />
        </label>
      </div>
      {blocked ? (
        <p className="mm-muted lp-small">{blocked}</p>
      ) : (
        <p className="mm-muted lp-small">
          {customer} a <b>{available} points</b>
          {c.mode === 'value' ? ` (${money(available * c.point_value)})` : ''}.{on ? ' Article réduit :' : ''}
        </p>
      )}
      {on && (
        <>
          <ul className="lp-lines">
            {priced.map((l) => (
              <li key={l.variantId}>
                <label>
                  <input
                    type="radio"
                    name="lp-line"
                    checked={l.variantId === selected?.variantId}
                    onChange={() => pick(l, value?.tier ? { tier: value.tier } : undefined)}
                  />
                  <span className="lp-lines__name">
                    {l.name}
                    <span className="mm-muted">
                      {[l.detail, `${money(l.unit)} l’unité`].filter(Boolean).join(' · ')}
                    </span>
                  </span>
                  {c.mode === 'value' && (
                    <span className="mm-muted lp-small">jusqu’à {maxPointsFor(c, l.unit)} points</span>
                  )}
                </label>
              </li>
            ))}
          </ul>
          {c.mode === 'value' && selected ? (
            <>
              <div className="lp-row">
                <b>Points utilisés</b>
                <span className="lp-step">
                  <button
                    type="button"
                    aria-label="Moins de points"
                    disabled={value.points - step < min}
                    onClick={() => onChange({ ...value, points: Math.max(min, value.points - step) })}
                  >
                    −
                  </button>
                  <input
                    aria-label="Points utilisés"
                    inputMode="numeric"
                    value={value.points}
                    onChange={(e) => {
                      const n = Number(e.target.value.replace(/\D/g, '')) || 0
                      onChange({ ...value, points: Math.min(n, maxHere) })
                    }}
                    onBlur={() => onChange({ ...value, points: Math.max(min, Math.min(value.points, maxHere)) })}
                  />
                  <button
                    type="button"
                    aria-label="Plus de points"
                    disabled={value.points >= maxHere}
                    onClick={() => onChange({ ...value, points: Math.min(maxHere, value.points + step) })}
                  >
                    +
                  </button>
                </span>
              </div>
              <div className="lp-bar">
                <i style={{ width: `${Math.min(100, (value.points / Math.max(offered, 1)) * 100)}%` }} />
              </div>
              <div className="lp-row lp-small mm-muted">
                <span>−{money(rewardDiscount(c, selected.unit, value))} sur cet article</span>
                <span>{c.max_pct >= 100 ? `offert à ${offered} points` : `au plus ${offered} points`}</span>
              </div>
            </>
          ) : (
            selected && (
              <div className="lp-tiers" role="radiogroup" aria-label="Palier">
                {c.tiers.map((t, i) => (
                  <button
                    key={i}
                    type="button"
                    role="radio"
                    aria-checked={value.tier === i + 1}
                    className={value.tier === i + 1 ? 'is-on' : ''}
                    disabled={t.points > available}
                    onClick={() => onChange({ variantId: selected.variantId, points: t.points, tier: i + 1 })}
                  >
                    {t.points} pts · {t.pct >= 100 ? 'offert' : `−${t.pct} %`}
                  </button>
                ))}
              </div>
            )
          )}
          <p className="mm-muted lp-small">
            Une réduction par commande, sur une unité d’un article ; points rendus si la commande est annulée.
          </p>
        </>
      )}
    </div>
  )
}
