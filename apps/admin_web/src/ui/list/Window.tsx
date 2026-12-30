import type { ReactNode } from 'react'
import { createPortal } from 'react-dom'
import { Icon } from '../Icon'
import { useDialog } from './useDialog'
import './window.css'

/** Fenêtre centrée par-dessus la liste (lot 3, maquettes L3-3 à L3-6) : en-tête et onglets fixes, contenu qui défile. */
export function Window({ title, head, actions, top, onClose, children }: { title: string; head: ReactNode; actions?: ReactNode; top?: ReactNode; onClose: () => void; children: ReactNode }) {
  const box = useDialog(onClose)
  return createPortal(
    <div className="wn-back" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <section ref={box} role="dialog" aria-modal="true" aria-label={title} tabIndex={-1} className="wn">
        <header className="wn-head">
          {head}
          <span className="wn-acts">
            {actions}
            <button type="button" className="wn-x" title="Fermer" onClick={onClose}>
              <Icon name="x" size={20} label="Fermer" />
            </button>
          </span>
        </header>
        {top}
        <div className="wn-body">{children}</div>
      </section>
    </div>,
    document.body,
  )
}

export interface Tab<T extends string> {
  id: T
  label: string
  count?: number | null
}

/** Onglets soulignés, avec leur nombre ; flèches du clavier pour passer de l'un à l'autre. */
export function Tabs<T extends string>({ label, tabs, value, onChange }: { label: string; tabs: readonly Tab<T>[]; value: T; onChange: (id: T) => void }) {
  return (
    <div
      className="wn-tabs"
      role="tablist"
      aria-label={label}
      onKeyDown={(e) => {
        const step = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0
        if (!step) return
        const i = tabs.findIndex((t) => t.id === value)
        const next = tabs[(i + step + tabs.length) % tabs.length]!
        onChange(next.id)
        ;(e.currentTarget.children[tabs.indexOf(next)] as HTMLElement | undefined)?.focus()
      }}
    >
      {tabs.map((t) => (
        <button key={t.id} type="button" role="tab" aria-selected={t.id === value} tabIndex={t.id === value ? 0 : -1} onClick={() => onChange(t.id)}>
          {t.label}
          {t.count ? ` ${t.count}` : ''}
        </button>
      ))}
    </div>
  )
}

/** Titre d'un bloc de la fenêtre, avec un lien à droite. */
export function Block({ title, right, children }: { title: string; right?: ReactNode; children: ReactNode }) {
  return (
    <section className="wn-block">
      <h3>
        <span>{title}</span>
        {right}
      </h3>
      {children}
    </section>
  )
}

/** Coordonnée ou information : icône, valeur, précision. */
export function Info({ icon, children, hint }: { icon: Parameters<typeof Icon>[0]['name']; children: ReactNode; hint?: ReactNode }) {
  return (
    <div className="wn-info">
      <Icon name={icon} size={19} />
      <span>
        {children}
        {hint && <small>{hint}</small>}
      </span>
    </div>
  )
}
