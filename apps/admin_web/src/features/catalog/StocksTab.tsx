import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { useSession } from '../../app/session-context'
import {
  ALERT_LABELS,
  MOVEMENT_LABELS,
  signed,
  stockCount,
  stockHistory,
  stockOverview,
  stockReceive,
  stockSetThreshold,
  type StockRow,
} from './stockApi'

type Action = 'receive' | 'count' | 'threshold' | 'history'

/**
 * Onglet « Stocks » du catalogue (lot 3.4, règles S1 à S5). Stock des articles vierges
 * par variante : en stock, réservé, disponible (négatif = articles à commander), seuil d'alerte.
 */
export function StocksTab() {
  const { permissions } = useSession()
  const canManage = permissions.has('stock.manage')
  const [searchInput, setSearchInput] = useState('')
  const [search, setSearch] = useState('')
  const [alertOnly, setAlertOnly] = useState(false)
  const [action, setAction] = useState<{ row: StockRow; kind: Action } | null>(null)
  useEffect(() => {
    const t = setTimeout(() => setSearch(searchInput.trim()), 350)
    return () => clearTimeout(t)
  }, [searchInput])

  const stock = useQuery({
    queryKey: ['stock', search, alertOnly],
    queryFn: () => stockOverview(search, alertOnly),
    placeholderData: keepPreviousData,
  })
  const alerts = (stock.data ?? []).filter((r) => r.alert !== 'ok').length

  return (
    <>
      <div className="mm-tile mm-toolbar">
        <input
          type="search"
          className="mm-input"
          placeholder="Rechercher un produit ou un SKU…"
          aria-label="Rechercher dans le stock"
          value={searchInput}
          onChange={(e) => setSearchInput(e.target.value)}
        />
        <label className="mm-checkbox">
          <input type="checkbox" checked={alertOnly} onChange={(e) => setAlertOnly(e.target.checked)} />À
          réapprovisionner uniquement
        </label>
        <span className="mm-spacer" />
        {!alertOnly && alerts > 0 && (
          <span className="mm-badge mm-badge--error" role="status">
            {alerts} alerte{alerts > 1 ? 's' : ''}
          </span>
        )}
      </div>
      <p className="mm-muted">
        Disponible = en stock − réservé. Un disponible négatif indique des commandes acceptées en attente d'articles
        (règle S3) : la boutique doit réapprovisionner.
      </p>
      {stock.isError && (
        <p role="alert" className="mm-banner mm-banner--error">
          {stock.error.message}
        </p>
      )}
      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Produit / variante</th>
              <th className="mm-num">En stock</th>
              <th className="mm-num">Réservé</th>
              <th className="mm-num">Disponible</th>
              <th className="mm-num">Seuil</th>
              <th>État</th>
              <th aria-label="Actions" />
            </tr>
          </thead>
          <tbody>
            {stock.isPending && (
              <tr>
                <td colSpan={7}>Chargement…</td>
              </tr>
            )}
            {stock.data?.length === 0 && (
              <tr>
                <td colSpan={7}>{alertOnly ? 'Aucune alerte.' : 'Aucune variante. Créez des variantes dans la fiche produit.'}</td>
              </tr>
            )}
            {stock.data?.map((r) => (
              <tr key={r.variant_id}>
                <td>
                  <strong>{r.product_name}</strong>
                  <span className="mm-muted mm-block">
                    {r.color_hex && <span className="mm-swatch" style={{ background: r.color_hex }} aria-hidden="true" />}
                    {[r.size, r.color_name].filter(Boolean).join(' · ') || '—'} · <code>{r.sku}</code>
                  </span>
                </td>
                <td className="mm-num">{r.on_hand}</td>
                <td className="mm-num">{r.reserved}</td>
                <td className={`mm-num ${r.available < 0 ? 'mm-error-text' : ''}`}>
                  <strong>{r.available}</strong>
                </td>
                <td className="mm-num">{r.reorder_threshold}</td>
                <td>
                  <span className={`mm-badge mm-badge--stock-${r.alert}`}>{ALERT_LABELS[r.alert]}</span>
                </td>
                <td className="mm-actions">
                  {canManage && (
                    <>
                      <button type="button" className="mm-button mm-button--secondary" onClick={() => setAction({ row: r, kind: 'receive' })}>
                        + Entrée
                      </button>
                      <button type="button" className="mm-button mm-button--ghost" onClick={() => setAction({ row: r, kind: 'count' })}>
                        Inventaire
                      </button>
                      <button type="button" className="mm-button mm-button--ghost" onClick={() => setAction({ row: r, kind: 'threshold' })}>
                        Seuil
                      </button>
                    </>
                  )}
                  <button type="button" className="mm-button mm-button--ghost" onClick={() => setAction({ row: r, kind: 'history' })}>
                    Historique
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {action && action.kind === 'history' && <HistoryDialog row={action.row} onClose={() => setAction(null)} />}
      {action && action.kind !== 'history' && (
        <StockDialog row={action.row} kind={action.kind} onClose={() => setAction(null)} />
      )}
    </>
  )
}

const DIALOG_TEXT = {
  receive: { title: 'Entrée de stock', label: 'Quantité reçue', action: 'Enregistrer l’entrée' },
  count: { title: 'Inventaire', label: 'Quantité comptée en stock', action: 'Enregistrer l’inventaire' },
  threshold: { title: 'Seuil d’alerte', label: 'Alerter quand le disponible est inférieur ou égal à', action: 'Enregistrer le seuil' },
} as const

function StockDialog({ row, kind, onClose }: { row: StockRow; kind: Exclude<Action, 'history'>; onClose: () => void }) {
  const queryClient = useQueryClient()
  const initial = kind === 'count' ? row.on_hand : kind === 'threshold' ? row.reorder_threshold : 0
  const [value, setValue] = useState(initial ? String(initial) : '')
  const [note, setNote] = useState('')
  const n = Number(value)
  const valid = value.trim() !== '' && Number.isInteger(n) && (kind === 'receive' ? n > 0 : n >= 0)
  const text = DIALOG_TEXT[kind]

  const save = useMutation({
    mutationFn: () =>
      kind === 'receive'
        ? stockReceive(row.variant_id, n, note)
        : kind === 'count'
          ? stockCount(row.variant_id, n, note)
          : stockSetThreshold(row.variant_id, n),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['stock'] })
      await queryClient.invalidateQueries({ queryKey: ['catalog'] })
      onClose()
    },
  })

  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="stock-dialog-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          if (valid) save.mutate()
        }}
      >
        <h2 id="stock-dialog-title">{text.title}</h2>
        <p className="mm-muted">
          {row.product_name} · {[row.size, row.color_name].filter(Boolean).join(' · ')} · <code>{row.sku}</code>
          <br />
          En stock : {row.on_hand} · Réservé : {row.reserved} · Disponible : {row.available}
        </p>
        <label className="mm-field">
          <span>{text.label}</span>
          <input type="number" inputMode="numeric" min={kind === 'receive' ? 1 : 0} step={1} required autoFocus value={value} onChange={(e) => setValue(e.target.value)} />
        </label>
        {kind === 'count' && valid && n !== row.on_hand && (
          <p className="mm-muted" role="status">
            Écart enregistré : {signed(n - row.on_hand)}
          </p>
        )}
        {kind !== 'threshold' && (
          <label className="mm-field">
            <span>Note (facultatif)</span>
            <input maxLength={300} placeholder={kind === 'receive' ? 'Ex. fournisseur, bon de livraison' : 'Ex. inventaire mensuel'} value={note} onChange={(e) => setNote(e.target.value)} />
          </label>
        )}
        {save.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {save.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={!valid || save.isPending}>
            {save.isPending ? 'Enregistrement…' : text.action}
          </button>
        </div>
      </form>
    </div>
  )
}

function HistoryDialog({ row, onClose }: { row: StockRow; onClose: () => void }) {
  const history = useQuery({ queryKey: ['stock', 'history', row.variant_id], queryFn: () => stockHistory(row.variant_id) })
  const fmt = new Intl.DateTimeFormat('fr-FR', { dateStyle: 'short', timeStyle: 'short' })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <div className="mm-dialog mm-dialog--wide mm-stack" role="dialog" aria-modal="true" aria-labelledby="history-title" onClick={(e) => e.stopPropagation()}>
        <h2 id="history-title">Historique · {row.sku}</h2>
        {history.isError && (
          <p role="alert" className="mm-banner mm-banner--error">
            {history.error.message}
          </p>
        )}
        {history.data?.length === 0 && <p className="mm-muted">Aucun mouvement.</p>}
        {history.data && history.data.length > 0 && (
          <div className="mm-table-wrap">
            <table className="mm-table">
              <thead>
                <tr>
                  <th>Date</th>
                  <th>Mouvement</th>
                  <th className="mm-num">Quantité</th>
                  <th className="mm-num">Stock après</th>
                  <th className="mm-num">Réservé après</th>
                  <th>Par</th>
                  <th>Note</th>
                </tr>
              </thead>
              <tbody>
                {history.data.map((m) => (
                  <tr key={m.id}>
                    <td>{fmt.format(new Date(m.created_at))}</td>
                    <td>{MOVEMENT_LABELS[m.kind]}</td>
                    <td className="mm-num">{signed(m.quantity)}</td>
                    <td className="mm-num">{m.on_hand_after}</td>
                    <td className="mm-num">{m.reserved_after}</td>
                    <td>{m.actor_name ?? '—'}</td>
                    <td>{m.note ?? ''}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button" onClick={onClose}>
            Fermer
          </button>
        </div>
      </div>
    </div>
  )
}
