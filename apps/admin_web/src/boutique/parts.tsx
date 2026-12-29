import { type ReactNode, useId, useRef } from 'react'
import { Link } from 'react-router'
import { imageUrl } from '../site/api'
import { Dialog, Photo } from '../site/parts'
import { SiteIcon, type SiteIconName } from '../site/SiteIcon'
import type { Tone } from '../site/format'

/** Briques de « Ma boutique » (maquettes WEB-V-…). */

export const Pill = ({ tone, children }: { tone: Tone; children: ReactNode }) => <span className={`b-pill b-pill--${tone}`}>{children}</span>

export function Head({ title, sub, back, children }: { title: string; sub?: ReactNode; back?: { to: string; label: string }; children?: ReactNode }) {
  return (
    <div className="b-head">
      <div>
        {back && (
          <Link to={back.to} className="b-back">
            <SiteIcon name="back" size={16} />
            {back.label}
          </Link>
        )}
        <h1>{title}</h1>
        {sub && <p className="s-muted">{sub}</p>}
      </div>
      {children}
    </div>
  )
}
export function Box({ title, icon, more, children, className }: { title?: string; icon?: SiteIconName; more?: { to: string; label: string } | ReactNode; children: ReactNode; className?: string }) {
  const link = more && typeof more === 'object' && 'to' in more && 'label' in more ? more : null
  return (
    <section className={`b-box${className ? ` ${className}` : ''}`}>
      {(title || more) && (
        <div className="b-box__head">
          {icon && <SiteIcon name={icon} size={22} />}
          {title && <h2>{title}</h2>}
          {link ? (
            <Link to={link.to} className="b-more">
              {link.label}
              <SiteIcon name="chev" size={16} />
            </Link>
          ) : (
            (more as ReactNode)
          )}
        </div>
      )}
      {children}
    </section>
  )
}
export const Two = ({ main, side }: { main: ReactNode; side: ReactNode }) => (
  <div className="b-two">
    <div>{main}</div>
    <div>{side}</div>
  </div>
)
export const Line = ({ label, value, strong }: { label: ReactNode; value: ReactNode; strong?: boolean }) => (
  <div className={strong ? 'b-line b-line--strong' : 'b-line'}>
    <span>{label}</span>
    <b>{value}</b>
  </div>
)
export function Field({ label, hint, wide, suffix, children }: { label: string; hint?: ReactNode; wide?: boolean; suffix?: string; children: (id: string) => ReactNode }) {
  const id = useId()
  return (
    <div className={wide ? 'b-field b-field--wide' : 'b-field'}>
      <label htmlFor={id}>{label}</label>
      <span className={suffix ? 'b-suffix' : undefined} data-suffix={suffix}>
        {children(id)}
      </span>
      {hint && <small>{hint}</small>}
    </div>
  )
}
export function Switch({ label, hint, checked, onChange }: { label: string; hint?: string; checked: boolean; onChange: (on: boolean) => void }) {
  return (
    <label className="b-switch">
      <span>
        <b>{label}</b>
        {hint && <small>{hint}</small>}
      </span>
      <input type="checkbox" role="switch" checked={checked} onChange={(e) => onChange(e.target.checked)} />
      <i aria-hidden="true" />
    </label>
  )
}
export function Choices<T extends string>({ legend, name, value, options, onChange }: { legend: string; name: string; value: T | null; options: { value: T; label: string; hint?: string; icon?: ReactNode }[]; onChange: (v: T) => void }) {
  return (
    <fieldset className="b-choices">
      <legend>{legend}</legend>
      {options.map((o) => (
        <label key={o.value} className={o.value === value ? 'is-on' : undefined}>
          <input type="radio" name={name} checked={o.value === value} onChange={() => onChange(o.value)} />
          {o.icon}
          <span>
            <b>{o.label}</b>
            {o.hint && <small>{o.hint}</small>}
          </span>
        </label>
      ))}
    </fieldset>
  )
}
export function Tabs<T extends string>({ label, value, tabs, onChange }: { label: string; value: T; tabs: { id: T; label: string; count?: number }[]; onChange: (v: T) => void }) {
  return (
    <div className="b-tabs" role="group" aria-label={label}>
      {tabs.map((t) => (
        <button key={t.id} type="button" aria-pressed={t.id === value} onClick={() => onChange(t.id)}>
          {t.label}
          {t.count != null && <b>{t.count}</b>}
        </button>
      ))}
    </div>
  )
}
export const Thumb = ({ path, size = 56 }: { path: string | null; size?: number }) => (
  <span className="b-thumb" style={{ width: size, height: size }}>
    <Photo path={path} />
  </span>
)

/** Bouton qui ouvre le choix d'une image. [children] est le contenu du bouton. */
export function PickImage({ onPick, multiple, className, disabled, children, label }: { onPick: (files: File[]) => void; multiple?: boolean; className?: string; disabled?: boolean; children: ReactNode; label?: string }) {
  const ref = useRef<HTMLInputElement>(null)
  return (
    <>
      <button type="button" className={className} disabled={disabled} aria-label={label} onClick={() => ref.current?.click()}>
        {children}
      </button>
      <input
        ref={ref}
        type="file"
        accept="image/jpeg,image/png,image/webp"
        multiple={multiple}
        hidden
        data-testid={label}
        onChange={(e) => {
          const files = [...(e.target.files ?? [])]
          e.target.value = ''
          if (files.length) onPick(files)
        }}
      />
    </>
  )
}
/** Emplacement d'un document : pièce d'identité, RCCM, IFU, capture. */
export function DocSlot({ label, file, onPick }: { label: string; file: File | null; onPick: (f: File) => void }) {
  return (
    <div
      className={file ? 'b-doc is-done' : 'b-doc'}
      onDragOver={(e) => e.preventDefault()}
      onDrop={(e) => {
        e.preventDefault()
        const f = e.dataTransfer.files[0]
        if (f) onPick(f)
      }}
    >
      <SiteIcon name={file ? 'check' : 'img'} size={30} />
      <b>{label}</b>
      <small>{file ? 'Photo ajoutée' : 'Glissez une photo ou choisissez un fichier'}</small>
      <PickImage className="s-btn s-btn--soft" label={file ? `Refaire : ${label}` : `Choisir : ${label}`} onPick={(l) => onPick(l[0]!)}>
        {file ? 'Refaire' : 'Choisir'}
      </PickImage>
    </div>
  )
}
export function Logo({ path, name, size }: { path: string | null; name: string; size: number }) {
  if (path) return <img src={imageUrl(path)} alt="" width={size} height={size} className="b-logo" />
  const w = name.trim().split(/\s+/)
  return (
    <span className="b-logo" aria-hidden="true" style={{ width: size, height: size, fontSize: size * 0.36 }}>
      {((w[0]?.[0] ?? '') + (w[1]?.[0] ?? w[0]?.[1] ?? '')).toUpperCase()}
    </span>
  )
}

/** Question avant une action qui engage le vendeur. */
export function Confirm({ title, text, action, danger, busy, onYes, onClose, children }: { title: string; text?: string; action: string; danger?: boolean; busy?: boolean; onYes: () => void; onClose: () => void; children?: ReactNode }) {
  return (
    <Dialog title={title} onClose={onClose}>
      {text && <p>{text}</p>}
      {children}
      <div className="s-actions">
        <button type="button" className="s-btn s-btn--soft" onClick={onClose}>
          Retour
        </button>
        <button type="button" className={danger ? 's-btn s-btn--danger' : 's-btn'} disabled={busy} onClick={onYes}>
          {busy ? 'Un instant…' : action}
        </button>
      </div>
    </Dialog>
  )
}
