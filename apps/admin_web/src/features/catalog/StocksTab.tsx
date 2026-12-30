import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../peek/QuickPeek'
import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router'
import { useSession } from '../../app/session-context'
import { exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { Icon } from '../../ui/Icon'
import { Chip, Pill, StatTile, type Tone } from '../../ui/ui'
import { publicUrl } from './api'
import { ReceiveDialog } from '../purchases/ReceiveDialog'
import {
  ALERT_LABELS,
  MOVEMENT_LABELS,
  optionsLabel,
  signed,
  stockApplyMany,
  stockCount,
  stockHistory,
  stockOverview,
  stockReceive,
  stockSetThreshold,
  type StockRow,
} from './stockApi'
import { dateTime } from '../../ui/format'

type Action = 'receive' | 'count' | 'threshold' | 'history'
const TONE: Record<StockRow['alert'], Tone> = { shortage: 'bad', out: 'bad', reorder: 'warn', ok: 'ok' }
const SHORT: Record<StockRow['alert'], string> = {
  shortage: 'À commander',
  out: 'Épuisé',
  reorder: 'Stock bas',
  ok: 'OK',
}
type Filter = 'all' | 'low' | 'out'

/**
 * Stock (maquette SG-W-Stock, D73) : une ligne par article — en stock, réservé, disponible (négatif = à commander),
 * seuil d'alerte, état. Un seul stock par article, quelles que soient la couleur et la taille commandées.
 */
export function StocksTab() {
  const { permissions } = useSession()
  const canManage = permissions.has('stock.manage')
  const queryClient = useQueryClient()
  const [searchInput, setSearchInput] = useState('')
  const [search, setSearch] = useState('')
  const [filter, setFilter] = useState<Filter>('all')
  const [selected, setSelected] = useState<string | null>(null)
  const [draft, setDraft] = useState<number | null>(null)
  const [action, setAction] = useState<{ row: StockRow; kind: Action } | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  useEffect(() => {
    const t = setTimeout(() => setSearch(searchInput.trim()), 350)
    return () => clearTimeout(t)
  }, [searchInput])

  const stock = useQuery({
    queryKey: ['stock', search],
    queryFn: () => stockOverview(search, false),
    placeholderData: keepPreviousData,
  })
  const rows = useMemo(() => stock.data ?? [], [stock.data])
  const isLow = (r: StockRow) => r.alert === 'reorder' || r.alert === 'shortage'
  const low = rows.filter(isLow).length
  const out = rows.filter((r) => r.alert === 'out').length
  const shown = rows.filter((r) => filter === 'all' || (filter === 'out' ? r.alert === 'out' : isLow(r)))
  const pieces = rows.reduce((a, r) => a + r.on_hand, 0)

  const count = useMutation({
    mutationFn: (v: { row: StockRow; quantity: number }) =>
      stockApplyMany([{ product_id: v.row.product_id, mode: 'set', quantity: v.quantity }], 'Inventaire'),
    onSuccess: async (_n, v) => {
      setDraft(null)
      setMessage(`${v.row.product_name} : stock fixé à ${v.quantity}.`)
      await refresh()
    },
  })
  async function refresh() {
    await queryClient.invalidateQueries({ queryKey: ['stock'] })
    await queryClient.invalidateQueries({ queryKey: ['catalog'] })
    await queryClient.invalidateQueries({ queryKey: ['console_overview'] })
  }

  return (
    <div className="v3-page">
      <div className="v3-kpis">
        <StatTile icon="grid" tone="blue" label="Pièces en stock" value={pieces} sub={`${rows.length} articles`} />
        <StatTile icon="box" tone="amber" label="Articles en stock bas" value={low} sub="au seuil ou en dessous" />
        <StatTile icon="x" tone="red" label="Épuisés" value={out} />
        <StatTile icon="bag" tone="green" label="Articles suivis" value={rows.length} />
      </div>
      <div className="v3-toolbar">
        <Chip active={filter === 'all'} count={rows.length} onClick={() => setFilter('all')}>
          Tous
        </Chip>
        <Chip active={filter === 'low'} count={low} onClick={() => setFilter('low')}>
          Stock bas
        </Chip>
        <Chip active={filter === 'out'} count={out} onClick={() => setFilter('out')}>
          Épuisés
        </Chip>
        <span className="v3-grow" />
        <span className="v3-hint">Un stock par article · modifications enregistrées dans l’historique</span>
        <ExportMenu
          load={() => ({
            title: 'Stock',
            subtitle: search ? `recherche « ${search} »` : `${shown.length} articles`,
            filename: exportName('stock'),
            rows: shown,
            columns: [
              { header: 'Article', value: (r) => r.product_name, width: 28 },
              { header: 'Couleurs et tailles', value: (r) => optionsLabel(r), width: 22 },
              { header: 'En stock', value: (r) => r.on_hand, width: 10 },
              { header: 'Réservé', value: (r) => r.reserved, width: 10 },
              { header: 'Disponible', value: (r) => r.available, width: 11 },
              { header: 'Seuil', value: (r) => r.reorder_threshold, width: 8 },
              { header: 'État', value: (r) => ALERT_LABELS[r.alert], width: 20 },
            ],
          })}
        />
        <label className="v3-input v3-input--sm v3-search-inline">
          <Icon name="search" />
          <input
            type="search"
            aria-label="Rechercher"
            placeholder="Article…"
            value={searchInput}
            onChange={(e) => setSearchInput(e.target.value)}
          />
        </label>
      </div>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {(stock.error ?? count.error) && (
        <p role="alert" className="mm-banner mm-banner--error">
          {(stock.error ?? count.error)!.message}
        </p>
      )}
      {stock.isPending && <p>Chargement…</p>}
      {stock.data && shown.length === 0 && (
        <p className="v3-hint">{search ? 'Aucun article ne correspond.' : 'Aucun article ici.'}</p>
      )}
      {shown.length > 0 && (
        <section className="v3-card v3-card--flush sg-stock" aria-label="Stock par article">
          <div className="sg-row sg-row--head" aria-hidden="true">
            <span>Article</span>
            <span className="v3-num">En stock</span>
            <span className="v3-num">Réservé</span>
            <span className="v3-num">Disponible</span>
            <span className="v3-num">Seuil</span>
            <span>État</span>
            <span />
          </div>
          {shown.map((r) => {
            const on = selected === r.product_id
            const value = on && draft !== null ? draft : r.on_hand
            return (
              <div
                key={r.product_id}
                className={`sg-row${on ? ' is-on' : ''}`}
                onClick={() => {
                  if (!on) {
                    setSelected(r.product_id)
                    setDraft(null)
                  }
                }}
              >
                <span className="sg-row__name">
                  {r.thumb_path ? (
                    <img src={publicUrl(r.thumb_path)} alt="" className="sg-thumb" loading="lazy" />
                  ) : (
                    <span className="sg-thumb sg-thumb--empty" aria-hidden="true">
                      <Icon name="bag" size={18} />
                    </span>
                  )}
                  <span>
                    <Link to={`/catalogue/produits/${r.product_id}`} onClick={(e) => e.stopPropagation()}>
                      <b>
                        <QuickPeek kind="product" id={r.product_id} label={r.product_name} />
                      </b>
                    </Link>
                    <small>{optionsLabel(r)}</small>
                  </span>
                </span>
                <span className="v3-num">{r.on_hand}</span>
                <span className="v3-num v3-muted">{r.reserved}</span>
                <b className={`v3-num sg-avail${r.available <= r.reorder_threshold ? ' is-low' : ''}`}>{r.available}</b>
                <span className="v3-num v3-muted">
                  {canManage ? (
                    <button
                      type="button"
                      className="v3-link v3-link--muted"
                      aria-label={`Seuil d’alerte ${r.product_name} : ${r.reorder_threshold}`}
                      onClick={(e) => {
                        e.stopPropagation()
                        setAction({ row: r, kind: 'threshold' })
                      }}
                    >
                      {r.reorder_threshold}
                    </button>
                  ) : (
                    r.reorder_threshold
                  )}
                </span>
                <span>
                  <Pill tone={TONE[r.alert]}>{SHORT[r.alert]}</Pill>
                </span>
                <span className="sg-row__end">
                  {canManage && on ? (
                    <>
                      <span className="v3-stepper" role="group" aria-label={`En stock ${r.product_name}`}>
                        <button
                          type="button"
                          aria-label={`Retirer 1 · ${r.product_name}`}
                          onClick={() => setDraft(Math.max(0, value - 1))}
                        >
                          <Icon name="minus" size={14} />
                        </button>
                        <input
                          inputMode="numeric"
                          aria-label={`Quantité en stock ${r.product_name}`}
                          value={value}
                          onChange={(e) => setDraft(Number(e.target.value.replace(/\D/g, '') || 0))}
                        />
                        <button
                          type="button"
                          aria-label={`Ajouter 1 · ${r.product_name}`}
                          onClick={() => setDraft(value + 1)}
                        >
                          <Icon name="plus" size={14} />
                        </button>
                      </span>
                      {draft !== null && draft !== r.on_hand && (
                        <button
                          type="button"
                          className="v3-btn v3-btn--primary v3-btn--sm"
                          disabled={count.isPending}
                          onClick={() => count.mutate({ row: r, quantity: draft })}
                        >
                          Enregistrer
                        </button>
                      )}
                    </>
                  ) : canManage ? (
                    <button
                      type="button"
                      className="v3-btn v3-btn--sm"
                      onClick={(e) => {
                        e.stopPropagation()
                        setAction({ row: r, kind: 'receive' })
                      }}
                    >
                      <Icon name="plus" size={14} />
                      Réception
                    </button>
                  ) : null}
                  <button
                    type="button"
                    className="v3-iconbtn"
                    title="Historique"
                    onClick={(e) => {
                      e.stopPropagation()
                      setAction({ row: r, kind: 'history' })
                    }}
                  >
                    <Icon name="clock" label={`Historique ${r.product_name}`} />
                  </button>
                </span>
              </div>
            )
          })}
        </section>
      )}
      {action && action.kind === 'history' && <HistoryDialog row={action.row} onClose={() => setAction(null)} />}
      {action && action.kind !== 'history' && (
        <StockDialog
          row={action.row}
          kind={action.kind}
          onClose={() => setAction(null)}
          onSaved={(m) => {
            setMessage(m)
            void refresh()
          }}
        />
      )}
    </div>
  )
}

const DIALOG_TEXT = {
  receive: { title: 'Réception', label: 'Quantité reçue', action: 'Ajouter au stock' },
  count: { title: 'Inventaire', label: 'Quantité comptée en stock', action: 'Enregistrer l’inventaire' },
  threshold: {
    title: 'Seuil d’alerte',
    label: 'Alerter quand le disponible est inférieur ou égal à',
    action: 'Enregistrer le seuil',
  },
} as const

type StockDialogProps = {
  row: Pick<StockRow, 'product_id' | 'product_name' | 'on_hand' | 'reserved' | 'available' | 'reorder_threshold'>
  kind: Exclude<Action, 'history'>
  onClose: () => void
  onSaved?: (message: string) => void
}

/** Réception (fournisseur, coût, facture : P2-B), inventaire ou seuil d'un article ; aussi utilisé par la fiche article. */
export function StockDialog(props: StockDialogProps) {
  return props.kind === 'receive' ? <ReceiveDialog {...props} /> : <CountDialog {...props} />
}

function CountDialog({ row, kind, onClose, onSaved }: StockDialogProps) {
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
        ? stockReceive(row.product_id, n, note)
        : kind === 'count'
          ? stockCount(row.product_id, n, note)
          : stockSetThreshold(row.product_id, n),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['stock'] })
      await queryClient.invalidateQueries({ queryKey: ['catalog'] })
      onSaved?.(
        kind === 'receive'
          ? `${row.product_name} : ${n} pièce${n > 1 ? 's' : ''} ajoutée${n > 1 ? 's' : ''}.`
          : kind === 'count'
            ? `${row.product_name} : stock fixé à ${n}.`
            : `${row.product_name} : seuil d’alerte à ${n}.`,
      )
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
          {row.product_name}
          <br />
          En stock : {row.on_hand} · Réservé : {row.reserved} · Disponible : {row.available}
        </p>
        <label className="mm-field">
          <span>{text.label}</span>
          <input
            type="number"
            inputMode="numeric"
            min={kind === 'receive' ? 1 : 0}
            step={1}
            required
            autoFocus
            value={value}
            onChange={(e) => setValue(e.target.value)}
          />
        </label>
        {kind === 'count' && valid && n !== row.on_hand && (
          <p className="mm-muted" role="status">
            Écart enregistré : {signed(n - row.on_hand)}
          </p>
        )}
        {kind !== 'threshold' && (
          <label className="mm-field">
            <span>Note (facultatif)</span>
            <input
              maxLength={300}
              placeholder={kind === 'receive' ? 'Ex. fournisseur, bon de livraison' : 'Ex. inventaire mensuel'}
              value={note}
              onChange={(e) => setNote(e.target.value)}
            />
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

export function HistoryDialog({
  row,
  onClose,
}: {
  row: Pick<StockRow, 'product_id' | 'product_name'>
  onClose: () => void
}) {
  const history = useQuery({
    queryKey: ['stock', 'history', row.product_id],
    queryFn: () => stockHistory(row.product_id),
  })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <div
        className="mm-dialog mm-dialog--wide mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="history-title"
        onClick={(e) => e.stopPropagation()}
      >
        <h2 id="history-title">Historique · {row.product_name}</h2>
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
                    <td>{dateTime(m.created_at)}</td>
                    <td>
                      {MOVEMENT_LABELS[m.kind]}
                      {m.order_number && <small className="mm-muted"> · {m.order_number}</small>}
                      {m.variant_label && <small className="mm-muted"> · {m.variant_label}</small>}
                    </td>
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
