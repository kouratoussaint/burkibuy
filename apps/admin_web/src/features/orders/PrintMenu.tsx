import { useState } from 'react'
import { Icon } from '../../ui/Icon'
import { PrintDialog } from './PrintDialog'
import type { PrintKind } from './printDocs'

const ITEMS: { kind: PrintKind; icon: 'doc' | 'tag' | 'print'; label: string; hint: string }[] = [
  { kind: 'slips', icon: 'doc', label: 'Bon de préparation', hint: 'PDF A4, demi-page' },
  { kind: 'labels', icon: 'tag', label: 'Étiquette de livraison', hint: 'PDF A4, un quart de page' },
  { kind: 'both', icon: 'print', label: 'Les deux', hint: 'Bon puis étiquette' },
]

/** Fiche commande › « Imprimer ▾ » (maquette P2C-W-Fiche) : bon, étiquette ou les deux. */
export function PrintMenu({ orderId }: { orderId: string }) {
  const [open, setOpen] = useState(false)
  const [kind, setKind] = useState<PrintKind | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  return (
    <span className="pr-menu">
      <button
        type="button"
        className="v3-btn v3-btn--sm"
        aria-haspopup="menu"
        aria-expanded={open}
        onClick={() => setOpen(!open)}
      >
        <Icon name="print" size={16} /> Imprimer ▾
      </button>
      {open && (
        <span className="pr-menu__list" role="menu">
          {ITEMS.map((i) => (
            <button
              key={i.kind}
              type="button"
              role="menuitem"
              onClick={() => {
                setOpen(false)
                setKind(i.kind)
              }}
            >
              <Icon name={i.icon} size={18} />
              <span>
                <b>{i.label}</b>
                <small>{i.hint}</small>
              </span>
            </button>
          ))}
        </span>
      )}
      {message && (
        <span className="pr-menu__msg" role="status">
          {message}
        </span>
      )}
      {kind && <PrintDialog ids={[orderId]} initial={kind} onClose={() => setKind(null)} onDone={setMessage} />}
    </span>
  )
}
