import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router'
import { dismissToast, playSound, setFxPrefs, showFx, useFxPrefs, useFxToasts, type FxToast } from '../lib/fx'
import { Icon } from './Icon'

/** Icône animée du bandeau : cloche qui sonne, pièce qui rebondit, coche qui se dessine. */
function ToastIcon({ kind }: { kind: FxToast['kind'] }) {
  if (kind === 'ok') {
    return (
      <svg className="fx-ico fx-ico--ok" viewBox="0 0 24 24" aria-hidden="true">
        <circle cx="12" cy="12" r="10" />
        <path d="M7 12.5l3.2 3.2L17 9" />
      </svg>
    )
  }
  return (
    <span className={`fx-ico fx-ico--${kind}`} aria-hidden="true">
      <Icon name={kind === 'order' ? 'bell' : kind === 'cash' ? 'cash' : 'spark'} />
    </span>
  )
}

/** Bandeaux de la console (nouvelle commande, encaissement, validation), en haut à droite. */
export function FxToasts() {
  const toasts = useFxToasts()
  return (
    <div className="fx-toasts" aria-live="polite">
      {toasts.map((t) => (
        <div key={t.id} className={`fx-toast fx-toast--${t.kind}`} role="status">
          <ToastIcon kind={t.kind} />
          <span className="fx-toast__text">
            <b>{t.title}</b>
            {t.body && <span>{t.body}</span>}
          </span>
          {t.to && (
            <Link to={t.to} className="fx-toast__open" onClick={() => dismissToast(t.id)}>
              Ouvrir
            </Link>
          )}
          <button type="button" className="fx-toast__close" onClick={() => dismissToast(t.id)}>
            <Icon name="x" label="Fermer" />
          </button>
        </div>
      ))}
    </div>
  )
}

/** Réglage « Animations et sons » de ce navigateur (bouton du bas du menu). */
export function FxSettingsButton() {
  const prefs = useFxPrefs()
  const [open, setOpen] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (!open) return
    const close = (e: MouseEvent) => {
      if (box.current && !box.current.contains(e.target as Node)) setOpen(false)
    }
    const esc = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false)
    document.addEventListener('mousedown', close)
    document.addEventListener('keydown', esc)
    return () => {
      document.removeEventListener('mousedown', close)
      document.removeEventListener('keydown', esc)
    }
  }, [open])
  return (
    <div className="fx-settings" ref={box}>
      <button
        type="button"
        className="v3-iconbtn v3-iconbtn--dark"
        title="Animations et sons"
        aria-expanded={open}
        onClick={() => setOpen((o) => !o)}
      >
        <Icon name="spark" label="Animations et sons" />
      </button>
      {open && (
        <div className="fx-settings__panel" role="dialog" aria-label="Animations et sons">
          <b>Animations et sons</b>
          <small>Pour ce navigateur seulement.</small>
          <label className="fx-switch">
            <input
              type="checkbox"
              checked={prefs.animations}
              onChange={(e) => setFxPrefs({ animations: e.target.checked })}
            />
            <span>
              Animations
              <small>Suivent aussi « Réduire les animations » de l’ordinateur.</small>
            </span>
          </label>
          <label className="fx-switch">
            <input
              type="checkbox"
              checked={prefs.sounds}
              onChange={(e) => {
                setFxPrefs({ sounds: e.target.checked })
                if (e.target.checked) playSound('ok')
              }}
            />
            <span>
              Sons
              <small>Nouvelle commande, encaissement, validation, erreur.</small>
            </span>
          </label>
          <button
            type="button"
            className="mm-button mm-button--secondary"
            onClick={() =>
              showFx(
                { kind: 'order', title: 'Essai : nouvelle commande', body: 'Voici le carillon et le bandeau.' },
                'order',
              )
            }
          >
            Essayer
          </button>
        </div>
      )}
    </div>
  )
}
