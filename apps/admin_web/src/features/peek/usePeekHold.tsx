import { type MouseEvent, useState } from 'react'
import { createPortal } from 'react-dom'
import { type PeekKind, QuickCard } from './QuickPeek'

/** Appui long sur une carte du site, sur téléphone : l'aperçu (B88) ; l'appui simple ouvre toujours la page. */
export function usePeekHold(kind: PeekKind, id: string) {
  const [open, setOpen] = useState(false)
  const onContextMenu = (e: MouseEvent) => {
    if ((e.nativeEvent as PointerEvent).pointerType !== 'touch') return
    e.preventDefault()
    setOpen(true)
  }
  const card = open
    ? createPortal(
        <div className="pk-hold" role="dialog" aria-modal="true" aria-label="Aperçu" onClick={(e) => e.target === e.currentTarget && setOpen(false)}>
          <QuickCard kind={kind} id={id} side="client" onClose={() => setOpen(false)} />
        </div>,
        document.body,
      )
    : null
  return { onContextMenu, card }
}
