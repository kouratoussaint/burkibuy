import { useEffect, useMemo, useRef, useState } from 'react'
import { useNavigate } from 'react-router'
import type { NavItem } from './navigation'
import { Icon, type IconName } from '../ui/Icon'
import { Kbd } from '../ui/ui'

interface Action {
  id: string
  icon: IconName
  label: string
  hint: string
  to: string
}

/** Normalise pour comparer sans accents ni majuscules. */
const fold = (s: string) =>
  s
    .normalize('NFD')
    .replace(/\p{Diacritic}/gu, '')
    .toLowerCase()

/**
 * Recherche globale (Ctrl K) : aller à une page du menu, ou chercher le texte saisi dans les commandes, les clients
 * ou les articles (selon les pages permises). La recherche elle-même est faite par la page ouverte, côté serveur.
 */
export function CommandPalette({ items, onClose }: { items: readonly NavItem[]; onClose: () => void }) {
  const navigate = useNavigate()
  const [text, setText] = useState('')
  const [index, setIndex] = useState(0)
  const input = useRef<HTMLInputElement>(null)

  useEffect(() => input.current?.focus(), [])

  const actions = useMemo<Action[]>(() => {
    const q = text.trim()
    const has = (path: string) => items.some((i) => i.path === path)
    const searches: Action[] = []
    if (q) {
      const enc = encodeURIComponent(q)
      if (has('/commandes'))
        searches.push({
          id: 's-orders',
          icon: 'box',
          label: `Chercher « ${q} » dans les commandes`,
          hint: 'Numéro, client, téléphone',
          to: `/commandes?q=${enc}`,
        })
      if (has('/clients'))
        searches.push({
          id: 's-customers',
          icon: 'users',
          label: `Chercher « ${q} » dans les clients`,
          hint: 'Nom, téléphone',
          to: `/clients?q=${enc}`,
        })
      if (has('/catalogue'))
        searches.push({
          id: 's-products',
          icon: 'shirt',
          label: `Chercher « ${q} » dans les articles`,
          hint: 'Nom, SKU',
          to: `/catalogue?q=${enc}`,
        })
    }
    const f = fold(q)
    const pages: Action[] = items
      .filter((i) => !f || fold(i.label).includes(f) || fold(i.group).includes(f))
      .map((i) => ({ id: i.path, icon: i.icon, label: i.label, hint: i.group, to: i.path }))
    // Un texte qui nomme une page (« équipe ») ouvre d'abord la page ; sinon il est cherché dans les données.
    return f && pages.length > 0 ? [...pages, ...searches] : [...searches, ...pages]
  }, [items, text])

  const safeIndex = Math.min(index, Math.max(actions.length - 1, 0))

  function go(action: Action | undefined) {
    if (!action) return
    onClose()
    void navigate(action.to)
  }

  return (
    <div className="v3-palette" role="presentation" onMouseDown={onClose}>
      <div
        className="v3-palette__box"
        role="dialog"
        aria-modal="true"
        aria-label="Recherche globale"
        onMouseDown={(e) => e.stopPropagation()}
      >
        <label className="v3-palette__input">
          <Icon name="search" size={20} />
          <input
            ref={input}
            value={text}
            placeholder="Commande, client, téléphone, article, page…"
            aria-label="Rechercher"
            onChange={(e) => {
              setText(e.target.value)
              setIndex(0)
            }}
            onKeyDown={(e) => {
              if (e.key === 'Escape') onClose()
              else if (e.key === 'ArrowDown') {
                e.preventDefault()
                setIndex((i) => Math.min(i + 1, actions.length - 1))
              } else if (e.key === 'ArrowUp') {
                e.preventDefault()
                setIndex((i) => Math.max(i - 1, 0))
              } else if (e.key === 'Enter') {
                e.preventDefault()
                go(actions[safeIndex])
              }
            }}
          />
          <Kbd>Échap</Kbd>
        </label>
        <ul className="v3-palette__list" role="listbox" aria-label="Résultats">
          {actions.map((a, i) => (
            <li key={a.id} role="option" aria-selected={i === safeIndex}>
              <button
                type="button"
                className={i === safeIndex ? 'is-active' : ''}
                onMouseEnter={() => setIndex(i)}
                onClick={() => go(a)}
              >
                <Icon name={a.icon} />
                <span className="v3-palette__label">{a.label}</span>
                <span className="v3-palette__hint">{a.hint}</span>
              </button>
            </li>
          ))}
          {actions.length === 0 && <li className="v3-palette__empty">Aucune page ne correspond.</li>}
        </ul>
        <div className="v3-palette__foot">
          <Kbd>↑</Kbd>
          <Kbd>↓</Kbd> pour choisir · <Kbd>Entrée</Kbd> pour ouvrir
        </div>
      </div>
    </div>
  )
}
