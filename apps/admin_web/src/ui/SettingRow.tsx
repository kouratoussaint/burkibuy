import type { ReactNode } from 'react'

/** Ligne de réglage (D105) : libellé et aide à gauche, valeur à droite, alignés d'une ligne à l'autre. */
export function SettingRow({
  label,
  hint,
  children,
  disabled,
  strong,
  wide,
}: {
  label: ReactNode
  hint?: ReactNode
  children: ReactNode
  disabled?: boolean
  strong?: boolean
  /** Texte à saisir : le champ passe sous le libellé et prend toute la largeur. */
  wide?: boolean
}) {
  return (
    <div className={`set-row${disabled ? ' set-row--off' : ''}${strong ? ' set-row--strong' : ''}${wide ? ' set-row--wide' : ''}`}>
      <div className="set-row__label">
        <span>{label}</span>
        {hint && <small>{hint}</small>}
      </div>
      <div className="set-row__ctl">{children}</div>
    </div>
  )
}

/** Champ numérique compact avec son unité, aligné à droite. */
export function UnitInput({
  value,
  onChange,
  label,
  unit,
  width = 120,
  disabled,
}: {
  value: string
  onChange: (v: string) => void
  label: string
  unit?: string
  width?: number
  disabled?: boolean
}) {
  return (
    <span className="set-num" style={{ width }}>
      <input
        inputMode="numeric"
        aria-label={label}
        value={value}
        disabled={disabled}
        onChange={(e) => onChange(e.target.value)}
      />
      {unit && <span className="set-num__unit">{unit}</span>}
    </span>
  )
}

/** Interrupteur accessible (rôle switch), sans libellé visible : celui de la ligne. */
export function Toggle({
  checked,
  onChange,
  label,
}: {
  checked: boolean
  onChange: (v: boolean) => void
  label: string
}) {
  return (
    <label className="mm-switch">
      <input
        type="checkbox"
        role="switch"
        aria-label={label}
        checked={checked}
        onChange={(e) => onChange(e.target.checked)}
      />
      <span className="mm-switch__track" aria-hidden="true" />
    </label>
  )
}
