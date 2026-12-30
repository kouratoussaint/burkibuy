import { useEffect, useRef } from 'react'

/** Rend le focus en fermant, ferme avec Échap (la fenêtre du dessus d'abord). */
export function useDialog(onClose: () => void) {
  const box = useRef<HTMLElement>(null)
  const close = useRef(onClose)
  useEffect(() => {
    close.current = onClose
  })
  useEffect(() => {
    const before = document.activeElement
    box.current?.focus()
    const key = (e: KeyboardEvent) => {
      // Une fenêtre ouverte par-dessus (photo, aperçu) se ferme d'abord.
      if (e.key === 'Escape' && !e.defaultPrevented && document.querySelectorAll('[role="dialog"]').length <= 1) close.current()
    }
    window.addEventListener('keydown', key)
    return () => {
      window.removeEventListener('keydown', key)
      if (before instanceof HTMLElement) before.focus()
    }
  }, [])
  return box
}
