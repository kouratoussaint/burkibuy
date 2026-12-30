import { useEffect, useRef, useState } from 'react'
import { exportExcel, exportPdf, type ExportSpec } from '../lib/exporter'
import { Icon } from './Icon'

/**
 * Bouton « Exporter » : Excel (.xlsx) ou PDF. `load` fournit les lignes au moment de l'export (toutes les pages,
 * pas seulement celle affichée).
 */
export interface ExportItem {
  /** Étiquette courte du format (XLS, PDF, CSV). */
  tag: string
  label: string
  hint?: string
  run: () => Promise<unknown>
}

export function ExportMenu<T>({
  load,
  label = 'Exporter',
  compact = false,
  extra,
  items,
}: {
  load?: () => Promise<ExportSpec<T>> | ExportSpec<T>
  label?: string
  /** Icône seule (lot 2) : le nom s'affiche au survol. */
  compact?: boolean
  /** Formats en plus (ex. CSV), affichés après Excel et PDF. */
  extra?: { label: string; run: () => Promise<unknown> }[]
  /** Menu complet à la place d'Excel et PDF (statistiques : classeur, rapport, détail). */
  items?: ExportItem[]
}) {
  const [open, setOpen] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [done, setDone] = useState<string | null>(null)
  const box = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (!open) return
    const close = (e: MouseEvent) => {
      if (!box.current?.contains(e.target as Node)) setOpen(false)
    }
    document.addEventListener('mousedown', close)
    return () => document.removeEventListener('mousedown', close)
  }, [open])

  async function run(kind: string, fn: () => Promise<unknown>) {
    setOpen(false)
    setBusy(true)
    setError(null)
    setDone(null)
    try {
      await fn()
      setDone(kind)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Export impossible.')
    } finally {
      setBusy(false)
    }
  }
  const entries: ExportItem[] = items ?? [
    { tag: 'XLS', label: 'Excel (.xlsx)', run: async () => load && exportExcel(await load()) },
    { tag: 'PDF', label: 'PDF', run: async () => load && exportPdf(await load()) },
    ...(extra ?? []).map((x) => ({ tag: x.label, label: x.label, run: x.run })),
  ]

  return (
    <div className="v3-export" ref={box}>
      <button
        type="button"
        className={compact ? 'ls-act ls-act--ink ls-act--big' : 'v3-btn v3-btn--sm'}
        title={compact ? label : undefined}
        aria-label={compact ? label : undefined}
        aria-haspopup="menu"
        aria-expanded={open}
        disabled={busy}
        onClick={() => setOpen((o) => !o)}
      >
        {compact ? (
          <Icon name="download" size={19} />
        ) : (
          <>
            <Icon name="doc" size={16} />
            {busy ? 'Export…' : label}
            <Icon name="down" size={14} />
          </>
        )}
      </button>
      {open && (
        <ul className="v3-export__menu" role="menu">
          {entries.map((x) => (
            <li role="none" key={x.label}>
              <button type="button" role="menuitem" onClick={() => void run(x.tag === 'XLS' ? 'Excel' : x.tag, x.run)}>
                <span className={`v3-export__tag v3-export__tag--${x.tag.toLowerCase()}`}>{x.tag}</span>
                <span className="v3-export__label">
                  {x.label}
                  {x.hint && <small>{x.hint}</small>}
                </span>
              </button>
            </li>
          ))}
        </ul>
      )}
      {error && (
        <span className="v3-export__msg v3-export__msg--err" role="alert">
          {error}
        </span>
      )}
      {done && !error && (
        <span className="v3-export__msg" role="status">
          Fichier {done} prêt.
        </span>
      )}
    </div>
  )
}
