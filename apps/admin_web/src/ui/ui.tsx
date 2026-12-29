import type { ReactNode } from 'react'
import { Icon, type IconName } from './Icon'
import { PaymentLogo } from '../components/PaymentLogo'
import { initialsOf } from './format'

/** Composants de la console Web v3 (maquettes W3 validées le 16/12/2026), sur les jetons du Design System. */

export function Card({
  children,
  className = '',
  accent = false,
}: {
  children: ReactNode
  className?: string
  accent?: boolean
}) {
  return <section className={`v3-card${accent ? ' v3-card--accent' : ''} ${className}`.trim()}>{children}</section>
}

export function CardTitle({ icon, children, right }: { icon?: IconName; children: ReactNode; right?: ReactNode }) {
  return (
    <div className="v3-card__title">
      {icon && <Icon name={icon} />}
      <h2>{children}</h2>
      {right}
    </div>
  )
}

export type Tone = 'ok' | 'warn' | 'bad' | 'info' | 'mute' | 'orange'

/** Pastille d'état : un point (ou l'icône de la notion, lot C1) et un libellé, jamais la couleur seule. */
export function Pill({ tone, children, icon }: { tone: Tone; children: ReactNode; icon?: IconName }) {
  return (
    <span className={`v3-pill v3-pill--${tone}${icon ? ' v3-pill--icon' : ''}`}>
      {icon && <Icon name={icon} size={13} stroke={2.2} />}
      {children}
    </span>
  )
}

const AVATAR_TINTS = ['#E2EFE3', '#E8F0FE', '#E7F8F1', '#FCE7F3', '#EDE9FE', '#FEF3C7']

/** Pastille aux initiales ; la teinte suit le nom (même client, même couleur). */
export function Avatar({ name, size = 36, tint }: { name: string | null | undefined; size?: number; tint?: string }) {
  let hash = 0
  for (const c of name ?? '') hash = (hash * 31 + c.charCodeAt(0)) >>> 0
  const bg = tint ?? AVATAR_TINTS[hash % AVATAR_TINTS.length]
  return (
    <span
      className="v3-avatar"
      style={{
        width: size,
        height: size,
        background: bg,
        fontSize: Math.round(size * 0.38),
        // Teinte imposée : le vert BurkiBuy, texte blanc.
        ...(tint ? { color: 'var(--mm-color-on-primary)' } : null),
      }}
      aria-hidden="true"
    >
      {initialsOf(name)}
    </span>
  )
}

/** Puce de filtre ou d'onglet (noire quand active), avec compteur facultatif. */
export function Chip({
  active = false,
  count,
  onClick,
  children,
}: {
  active?: boolean
  count?: number | null
  onClick?: () => void
  children: ReactNode
}) {
  return (
    <button type="button" className={`v3-chip${active ? ' v3-chip--on' : ''}`} aria-pressed={active} onClick={onClick}>
      {children}
      {count != null && <span className="v3-chip__count">{count}</span>}
    </button>
  )
}

export function Kbd({ children }: { children: ReactNode }) {
  return <kbd className="v3-kbd">{children}</kbd>
}

/** Moyen de paiement : logo officiel (Orange Money, Moov Money) ou pictogramme espèces. */
export function PayMethod({ method, size = 26 }: { method: string | null | undefined; size?: number }) {
  if (method === 'orange_money' || method === 'moov_money') {
    return (
      <span className="v3-paylogo" style={{ width: size, height: size }}>
        <PaymentLogo method={method} size={size} />
      </span>
    )
  }
  if (method === 'cash') {
    return (
      <span className="v3-paylogo v3-paylogo--cash" style={{ width: size, height: size }} title="Espèces">
        <Icon name="cash" size={Math.round(size * 0.6)} stroke={2} label="Espèces" />
      </span>
    )
  }
  return null
}

/** Tuile « à faire » ou chiffre clé : icône teintée, valeur, libellé. */
export function StatTile({
  icon,
  tone = 'orange',
  value,
  label,
  sub,
  onClick,
  featured = false,
}: {
  icon: IconName
  tone?: 'orange' | 'amber' | 'blue' | 'red' | 'violet' | 'grey' | 'green'
  value: ReactNode
  label: ReactNode
  sub?: ReactNode
  onClick?: () => void
  /** Chiffre mis en avant (lot C1) : fond vert, montant en jaune. */
  featured?: boolean
}) {
  const body = (
    <>
      <span className={`v3-stat__icon v3-tint--${tone}`}>
        <Icon name={icon} size={20} />
      </span>
      <span className="v3-stat__text">
        <span className="v3-stat__label">{label}</span>
        <b className="v3-stat__value">{value}</b>
        {sub && <span className="v3-stat__sub">{sub}</span>}
      </span>
    </>
  )
  return onClick ? (
    <button type="button" className="v3-stat v3-stat--link" onClick={onClick}>
      {body}
    </button>
  ) : (
    <div className={featured ? 'v3-stat v3-stat--featured' : 'v3-stat'}>{body}</div>
  )
}
