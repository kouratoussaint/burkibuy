import { ExportMenu } from '../../ui/ExportMenu'
import { exportName } from '../../lib/exporter'
import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useMemo, useState } from 'react'
import { useSession } from '../../app/session-context'
import {
  ALERT_LABELS,
  MOVEMENT_LABELS,
  signed,
  stockCount,
  stockHistory,
  stockOverview,
  stockReceive,
  stockApplyMany,
  stockSetThreshold,
  type StockRow,
} from './stockApi'
import { Icon } from '../../ui/Icon'
import { Chip, Pill, StatTile, type Tone } from '../../ui/ui'

type Action = 'receive' | 'count' | 'threshold' | 'history'

/** Pire état d'un groupe de variantes, pour la pastille du produit. */
function worst(rows: StockRow[]): StockRow['alert'] {
  for (const a of ['shortage', 'out', 'reorder'] as const) if (rows.some((r) => r.alert === a)) return a
  return 'ok'
}
const TONE: Record<StockRow['alert'], Tone> = { shortage: 'bad', out: 'bad', reorder: 'warn', ok: 'ok' }
const SHORT: Record<StockRow['alert'], string> = {
  shortage: 'À commander',
  out: 'Épuisé',
  reorder: 'Stock bas',
  ok: 'OK',
}

type Filter = 'all' | 'low' | 'out'

/**
 * Stock (maquette W3-Stock) : groupé par produit, variantes dépliables ; réglage pour toutes les variantes d'un coup
 * (ajouter ou fixer à) ou une par une. En stock, réservé, disponible (négatif = à commander), seuil d'alerte.
 */
export function StocksTab() {
  const { permissions } = useSession()
  const canManage = permissions.has('stock.manage')
  const [searchInput, setSearchInput] = useState('')
  const [search, setSearch] = useState('')
  const [filter, setFilter] = useState<Filter>('all')
  const [open, setOpen] = useState<string | null>(null)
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
  const groups = useMemo(() => {
    const map = new Map<string, StockRow[]>()
    for (const r of rows) map.set(r.product_id, [...(map.get(r.product_id) ?? []), r])
    return [...map.values()].map((variants) => ({
      id: variants[0]!.product_id,
      name: variants[0]!.product_name,
      variants,
      alert: worst(variants),
    }))
  }, [rows])
  const low = groups.filter((g) => g.alert === 'reorder' || g.alert === 'shortage').length
  const out = groups.filter((g) => g.alert === 'out').length
  const shown = groups.filter(
    (g) => filter === 'all' || (filter === 'out' ? g.alert === 'out' : g.alert === 'reorder' || g.alert === 'shortage'),
  )
  const pieces = rows.reduce((a, r) => a + r.on_hand, 0)
  const variantsLow = rows.filter((r) => r.alert !== 'ok').length

  return (
    <div className="v3-page">
      <div className="v3-kpis">
        <StatTile icon="grid" tone="blue" label="Pièces en stock" value={pieces} sub={`${rows.length} variantes`} />
        <StatTile
          icon="box"
          tone="amber"
          label="Variantes à surveiller"
          value={variantsLow}
          sub="au seuil ou en dessous"
        />
        <StatTile icon="x" tone="red" label="Produits épuisés" value={out} />
        <StatTile icon="shirt" tone="green" label="Produits suivis" value={groups.length} />
      </div>
      <div className="v3-toolbar">
        <Chip active={filter === 'all'} count={groups.length} onClick={() => setFilter('all')}>
          Tous
        </Chip>
        <Chip active={filter === 'low'} count={low} onClick={() => setFilter('low')}>
          Stock bas
        </Chip>
        <Chip active={filter === 'out'} count={out} onClick={() => setFilter('out')}>
          Épuisés
        </Chip>
        <span className="v3-grow" />
        <ExportMenu
          load={() => ({
            title: 'Stock',
            subtitle: search ? `recherche « ${search} »` : `${rows.length} variantes`,
            filename: exportName('stock'),
            rows: shown.flatMap((g) => g.variants),
            columns: [
              { header: 'Article', value: (r) => r.product_name, width: 26 },
              { header: 'Couleur', value: (r) => r.color_name ?? '', width: 12 },
              { header: 'Taille', value: (r) => r.size ?? '', width: 8 },
              { header: 'SKU', value: (r) => r.sku, width: 18 },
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
            placeholder="Article, SKU, taille, couleur…"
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
      {stock.isError && (
        <p role="alert" className="mm-banner mm-banner--error">
          {stock.error.message}
        </p>
      )}
      {stock.isPending && <p>Chargement…</p>}
      {stock.data && shown.length === 0 && (
        <p className="v3-hint">{search ? 'Aucune variante ne correspond.' : 'Aucun produit ici.'}</p>
      )}
      {shown.map((g) => (
        <ProductStock
          key={g.id}
          name={g.name}
          variants={g.variants}
          alert={g.alert}
          open={open === g.id}
          canManage={canManage}
          onToggle={() => setOpen(open === g.id ? null : g.id)}
          onAction={(row, kind) => setAction({ row, kind })}
          onSaved={setMessage}
        />
      ))}
      {action && action.kind === 'history' && <HistoryDialog row={action.row} onClose={() => setAction(null)} />}
      {action && action.kind !== 'history' && (
        <StockDialog row={action.row} kind={action.kind} onClose={() => setAction(null)} />
      )}
    </div>
  )
}

function ProductStock({
  name,
  variants,
  alert,
  open,
  canManage,
  onToggle,
  onAction,
  onSaved,
}: {
  name: string
  variants: StockRow[]
  alert: StockRow['alert']
  open: boolean
  canManage: boolean
  onToggle: () => void
  onAction: (row: StockRow, kind: Action) => void
  onSaved: (m: string) => void
}) {
  const queryClient = useQueryClient()
  const [draft, setDraft] = useState<Record<string, number>>({})
  const [bulkMode, setBulkMode] = useState<'add' | 'set'>('add')
  const [bulkQty, setBulkQty] = useState('')
  const total = variants.reduce((a, r) => a + r.available, 0)
  const changed = variants.filter((r) => draft[r.variant_id] !== undefined && draft[r.variant_id] !== r.on_hand)
  const apply = useMutation({
    mutationFn: (items: { variant_id: string; mode: 'add' | 'set'; quantity: number }[]) => stockApplyMany(items, null),
    onSuccess: async (n) => {
      setDraft({})
      setBulkQty('')
      onSaved(`${name} : ${n} variante${n > 1 ? 's' : ''} mise${n > 1 ? 's' : ''} à jour.`)
      await queryClient.invalidateQueries({ queryKey: ['stock'] })
      await queryClient.invalidateQueries({ queryKey: ['catalog'] })
      await queryClient.invalidateQueries({ queryKey: ['console_overview'] })
    },
  })
  const qty = Number(bulkQty)
  const bulkValid = bulkQty.trim() !== '' && Number.isInteger(qty) && (bulkMode === 'add' ? qty !== 0 : qty >= 0)
  const value = (r: StockRow) => draft[r.variant_id] ?? r.on_hand
  const bump = (r: StockRow, d: number) => setDraft((x) => ({ ...x, [r.variant_id]: Math.max(0, value(r) + d) }))

  return (
    <section className={`v3-card v3-card--flush v3-pstock${open ? ' is-open' : ''}`}>
      <button type="button" className="v3-pstock__head" aria-expanded={open} onClick={onToggle}>
        <span className="v3-grow">
          <b>{name}</b>
          <small>
            {variants.length} variante{variants.length > 1 ? 's' : ''}
          </small>
        </span>
        <Pill tone={TONE[alert]}>{SHORT[alert]}</Pill>
        <b className="v3-pstock__total" title="Disponible (en stock moins réservé)">
          {total}
        </b>
        <Icon name={open ? 'up' : 'down'} />
      </button>
      {open && (
        <div className="v3-pstock__body">
          {canManage && (
            <div className="v3-pstock__bulk">
              <b>Pour toutes les variantes</b>
              <span className="v3-grow" />
              <Chip active={bulkMode === 'add'} onClick={() => setBulkMode('add')}>
                Ajouter
              </Chip>
              <Chip active={bulkMode === 'set'} onClick={() => setBulkMode('set')}>
                Fixer à
              </Chip>
              <input
                className="v3-select v3-pstock__qty"
                inputMode="numeric"
                aria-label={
                  bulkMode === 'add' ? 'Quantité à ajouter à chaque variante' : 'Quantité pour chaque variante'
                }
                placeholder={bulkMode === 'add' ? '+ 10' : '10'}
                value={bulkQty}
                onChange={(e) => setBulkQty(e.target.value.replace(/[^\d-]/g, ''))}
              />
              <button
                type="button"
                className="v3-btn v3-btn--primary v3-btn--sm"
                disabled={!bulkValid || apply.isPending}
                onClick={() =>
                  apply.mutate(variants.map((r) => ({ variant_id: r.variant_id, mode: bulkMode, quantity: qty })))
                }
              >
                Appliquer
              </button>
            </div>
          )}
          <div className="v3-vrow v3-vrow--head" aria-hidden="true">
            <span>Variante</span>
            <span className="v3-num">Réservé</span>
            <span className="v3-num">Disponible</span>
            <span>Seuil</span>
            <span>En stock</span>
            <span />
          </div>
          {variants.map((r) => {
            const label = [r.color_name, r.size].filter(Boolean).join(' · ') || r.sku
            return (
              <div key={r.variant_id} className="v3-vrow">
                <span className="v3-vrow__name">
                  {r.color_hex && <span className="mm-swatch" style={{ background: r.color_hex }} aria-hidden="true" />}
                  <b>{label}</b>
                  <small>{r.sku}</small>
                </span>
                <span className="v3-num">{r.reserved}</span>
                <span className={`v3-num${r.available <= r.reorder_threshold ? ' v3-warntext' : ''}`}>
                  {r.available}
                </span>
                <span>
                  {canManage ? (
                    <button type="button" className="v3-link v3-link--muted" onClick={() => onAction(r, 'threshold')}>
                      Seuil {r.reorder_threshold}
                    </button>
                  ) : (
                    `Seuil ${r.reorder_threshold}`
                  )}
                </span>
                <span>
                  {canManage ? (
                    <span className="v3-stepper" role="group" aria-label={`En stock ${label}`}>
                      <button type="button" onClick={() => bump(r, -1)} aria-label={`Retirer 1 · ${label}`}>
                        <Icon name="minus" size={14} />
                      </button>
                      <input
                        inputMode="numeric"
                        aria-label={`Quantité en stock ${label}`}
                        value={value(r)}
                        onChange={(e) =>
                          setDraft((x) => ({ ...x, [r.variant_id]: Number(e.target.value.replace(/\D/g, '') || 0) }))
                        }
                      />
                      <button type="button" onClick={() => bump(r, 1)} aria-label={`Ajouter 1 · ${label}`}>
                        <Icon name="plus" size={14} />
                      </button>
                    </span>
                  ) : (
                    r.on_hand
                  )}
                </span>
                <span className="v3-vrow__end">
                  <Pill tone={TONE[r.alert]}>{ALERT_LABELS[r.alert]}</Pill>
                  <button
                    type="button"
                    className="v3-iconbtn"
                    onClick={() => onAction(r, 'history')}
                    title="Historique"
                  >
                    <Icon name="clock" label={`Historique ${r.sku}`} />
                  </button>
                </span>
              </div>
            )
          })}
          {canManage && changed.length > 0 && (
            <div className="v3-pstock__save">
              <span>
                {changed.length} variante{changed.length > 1 ? 's' : ''} modifiée{changed.length > 1 ? 's' : ''}{' '}
                (inventaire)
              </span>
              <span className="v3-grow" />
              <button type="button" className="v3-btn v3-btn--sm" onClick={() => setDraft({})}>
                Annuler
              </button>
              <button
                type="button"
                className="v3-btn v3-btn--primary v3-btn--sm"
                disabled={apply.isPending}
                onClick={() =>
                  apply.mutate(
                    changed.map((r) => ({ variant_id: r.variant_id, mode: 'set' as const, quantity: value(r) })),
                  )
                }
              >
                Enregistrer
              </button>
            </div>
          )}
          {apply.error && (
            <p role="alert" className="mm-banner mm-banner--error v3-pstock__err">
              {apply.error.message}
            </p>
          )}
        </div>
      )}
    </section>
  )
}

const DIALOG_TEXT = {
  receive: { title: 'Entrée de stock', label: 'Quantité reçue', action: 'Enregistrer l’entrée' },
  count: { title: 'Inventaire', label: 'Quantité comptée en stock', action: 'Enregistrer l’inventaire' },
  threshold: {
    title: 'Seuil d’alerte',
    label: 'Alerter quand le disponible est inférieur ou égal à',
    action: 'Enregistrer le seuil',
  },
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

function HistoryDialog({ row, onClose }: { row: StockRow; onClose: () => void }) {
  const history = useQuery({
    queryKey: ['stock', 'history', row.variant_id],
    queryFn: () => stockHistory(row.variant_id),
  })
  const fmt = new Intl.DateTimeFormat('fr-FR', { dateStyle: 'short', timeStyle: 'short' })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <div
        className="mm-dialog mm-dialog--wide mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="history-title"
        onClick={(e) => e.stopPropagation()}
      >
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
