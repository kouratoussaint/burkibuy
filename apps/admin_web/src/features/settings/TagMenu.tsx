import { useEffect, useRef, useState } from 'react'
import { type EmailTag, TAG_FAMILIES } from './adminEmailApi'

/**
 * « Insérer une information » (maquette ME-W-Modeles) : familles en onglets, puis les informations avec leur valeur
 * dans l'exemple de l'aperçu. Un clic insère la balise {{famille.champ}} à l'endroit du curseur.
 */
export function TagMenu({
  tags,
  values,
  onPick,
  label = 'Insérer une information',
  compact,
}: {
  tags: EmailTag[]
  values?: Record<string, string> | null
  onPick: (tag: string) => void
  label?: string
  compact?: boolean
}) {
  const families = Object.keys(TAG_FAMILIES).filter((f) => tags.some((t) => t.family === f))
  const [open, setOpen] = useState(false)
  const [family, setFamily] = useState(families[0] ?? '')
  const box = useRef<HTMLDivElement>(null)
  const current = families.includes(family) ? family : (families[0] ?? '')

  useEffect(() => {
    if (!open) return
    const close = (e: MouseEvent) => {
      if (box.current && !box.current.contains(e.target as Node)) setOpen(false)
    }
    const esc = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpen(false)
    }
    document.addEventListener('mousedown', close)
    document.addEventListener('keydown', esc)
    return () => {
      document.removeEventListener('mousedown', close)
      document.removeEventListener('keydown', esc)
    }
  }, [open])

  if (!families.length) return null
  return (
    <div className="tag-menu" ref={box}>
      <button
        type="button"
        className={compact ? 'tag-menu__open tag-menu__open--compact' : 'tag-menu__open'}
        aria-expanded={open}
        aria-haspopup="dialog"
        onClick={() => setOpen(!open)}
      >
        + {label}
      </button>
      {open && (
        <div className="tag-menu__pop" role="dialog" aria-label={label}>
          {families.length > 1 && (
            <div className="tag-menu__families" role="tablist" aria-label="Familles d’informations">
              {families.map((f) => (
                <button
                  key={f}
                  type="button"
                  role="tab"
                  aria-selected={f === current}
                  className={f === current ? 'is-on' : ''}
                  onClick={() => setFamily(f)}
                >
                  {TAG_FAMILIES[f]}
                </button>
              ))}
            </div>
          )}
          <ul className="tag-menu__list">
            {tags
              .filter((t) => t.family === current)
              .map((t) => (
                <li key={t.tag}>
                  <button
                    type="button"
                    title={`{{${t.tag}}}`}
                    onClick={() => {
                      onPick(`{{${t.tag}}}`)
                      setOpen(false)
                    }}
                  >
                    <span>{t.label}</span>
                    <span className="tag-menu__value">
                      {t.tag === 'commande.articles' ? 'tableau' : (values?.[t.tag] ?? '')}
                    </span>
                  </button>
                </li>
              ))}
          </ul>
        </div>
      )}
    </div>
  )
}
