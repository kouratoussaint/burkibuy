import { useEffect, useRef, useState } from 'react'
import { exportExcel, exportPdf, type ExportSpec } from '../lib/exporter'
import { Icon } from './Icon'

/**
 * Bouton « Exporter » : Excel (.xlsx) ou PDF. `load` fournit les lignes au moment de l'export (toutes les pages,
 * pas seulement celle affichée).
 */
export function ExportMenu<T>({
  load,
  label = 'Exporter',
  extra,
}: {
  load: () => Promise<ExportSpec<T>> | ExportSpec<T>
  label?: string
  /** Formats en plus (ex. CSV), affichés après Excel et PDF. */
  extra?: { label: string; run: () => Promise<unknown> }[]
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
  const excel = () => run('Excel', async () => exportExcel(await load()))
  const pdf = () => run('PDF', async () => exportPdf(await load()))

  return (
    <div className="v3-export" ref={box}>
      <button
        type="button"
        className="v3-btn v3-btn--sm"
        aria-haspopup="menu"
        aria-expanded={open}
        disabled={busy}
        onClick={() => setOpen((o) => !o)}
      >
        <Icon name="doc" size={16} />
        {busy ? 'Export…' : label}
        <Icon name="down" size={14} />
      </button>
      {open && (
        <ul className="v3-export__menu" role="menu">
          <li role="none">
            <button type="button" role="menuitem" onClick={() => void excel()}>
              <span className="v3-export__tag v3-export__tag--xls">XLS</span>
              Excel (.xlsx)
            </button>
          </li>
          <li role="none">
            <button type="button" role="menuitem" onClick={() => void pdf()}>
              <span className="v3-export__tag v3-export__tag--pdf">PDF</span>
              PDF
            </button>
          </li>
          {extra?.map((x) => (
            <li role="none" key={x.label}>
              <button type="button" role="menuitem" onClick={() => void run(x.label, x.run)}>
                <span className="v3-export__tag">{x.label}</span>
                {x.label}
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
