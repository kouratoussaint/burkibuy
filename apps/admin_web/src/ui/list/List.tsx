import { type ReactNode, useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { Link } from 'react-router'
import { exportExcel, exportPdf, type ExportSpec } from '../../lib/exporter'
import { Icon, type IconName } from '../Icon'
import { copySpec, type Group, printSpec } from './spec'
import type { Selection } from './useSelection'
import './list.css'

/**
 * Listes de la console (lot 2, maquettes L2-1 à L2-10 validées le 30/12/2026) : même barre (chercher, regrouper, trier,
 * filtrer), mêmes cases à cocher, même barre d'actions, une icône par action.
 */

/** Une action, une icône, une couleur, partout. */
const ACTIONS = {
  view: { icon: 'eye', label: 'Voir', tone: 'green' },
  edit: { icon: 'edit', label: 'Modifier', tone: 'green' },
  duplicate: { icon: 'copy', label: 'Dupliquer', tone: 'ink' },
  archive: { icon: 'archive', label: 'Archiver', tone: 'amber' },
  restore: { icon: 'refresh', label: 'Restaurer', tone: 'green' },
  remove: { icon: 'trash', label: 'Supprimer', tone: 'red' },
  print: { icon: 'print', label: 'Imprimer', tone: 'ink' },
  publish: { icon: 'switch', label: 'En ligne', tone: 'green' },
  draft: { icon: 'doc', label: 'Brouillon', tone: 'ink' },
  hide: { icon: 'eyeOff', label: 'Masquer', tone: 'amber' },
  chat: { icon: 'chat', label: 'Écrire', tone: 'green' },
  category: { icon: 'tag', label: 'Catégorie', tone: 'ink' },
  confirm: { icon: 'check', label: 'Confirmer', tone: 'green' },
  courier: { icon: 'truck', label: 'Livreur', tone: 'ink' },
  copy: { icon: 'copy', label: 'Copier', tone: 'ink' },
  reply: { icon: 'msg', label: 'Répondre', tone: 'green' },
} as const satisfies Record<string, { icon: IconName; label: string; tone: 'green' | 'ink' | 'amber' | 'red' }>
export type ActionKind = keyof typeof ACTIONS

export function IconAction({
  kind,
  name,
  label,
  onClick,
  to,
  href,
  disabled,
}: {
  kind: ActionKind
  /** Sur quoi porte l'action, lu par les lecteurs d'écran (« Modifier Robe »). */
  name?: string
  label?: string
  onClick?: () => void
  to?: string
  href?: string
  disabled?: boolean
}) {
  const a = ACTIONS[kind]
  const text = label ?? a.label
  const props = { className: `ls-act ls-act--${a.tone}`, title: text, 'aria-label': name ? `${text} ${name}` : text }
  const icon = <Icon name={a.icon} size={18} />
  if (to)
    return (
      <Link to={to} {...props}>
        {icon}
      </Link>
    )
  if (href)
    return (
      <a href={href} target="_blank" rel="noreferrer" {...props}>
        {icon}
      </a>
    )
  return (
    <button type="button" {...props} disabled={disabled} onClick={onClick}>
      {icon}
    </button>
  )
}

export function Check({ checked, mixed = false, label, onChange }: { checked: boolean; mixed?: boolean; label: string; onChange: () => void }) {
  const ref = useRef<HTMLInputElement>(null)
  useEffect(() => {
    if (ref.current) ref.current.indeterminate = mixed && !checked
  }, [mixed, checked])
  return (
    <label className="ls-check">
      <input ref={ref} type="checkbox" aria-label={label} checked={checked} onChange={onChange} />
    </label>
  )
}

export interface Choice {
  id: string
  label: string
}

/** « Trier : Plus récentes » : une vraie liste de choix, présentée comme un bouton. */
function Pick({ icon, label, value, options, onChange, on }: { icon: IconName; label: string; value: string; options: readonly Choice[]; onChange: (id: string) => void; on?: boolean }) {
  return (
    <label className={`ls-pick${on ? ' is-on' : ''}`}>
      <Icon name={icon} size={18} />
      <span>{label}</span>
      <select aria-label={label} value={value} onChange={(e) => onChange(e.target.value)}>
        {options.map((o) => (
          <option key={o.id} value={o.id}>
            {o.label}
          </option>
        ))}
      </select>
      <Icon name="down" size={15} />
    </label>
  )
}

export interface FilterSection {
  id: string
  label: string
  options: { id: string; label: string; count?: number }[]
  /** Un seul choix à la fois (le serveur ne filtre que sur une valeur). */
  single?: boolean
}
export type FilterValue = Record<string, string[]>
export interface DateRange {
  from: string
  to: string
}

const isOn = (range?: DateRange) => Boolean(range?.from || range?.to)
const shortDate = (d: string) => d.split('-').reverse().join('/')
const rangeLabel = (r: DateRange) =>
  r.from && r.to ? `Du ${shortDate(r.from)} au ${shortDate(r.to)}` : r.from ? `Depuis le ${shortDate(r.from)}` : `Jusqu’au ${shortDate(r.to)}`

export interface ListFilters {
  sections: FilterSection[]
  value: FilterValue
  onChange: (v: FilterValue) => void
  range?: DateRange
  onRange?: (r: DateRange) => void
}

export function ListBar({
  search,
  group,
  sort,
  filters,
  total,
  result,
  onSelectAll,
}: {
  search?: { placeholder: string; label?: string; value: string; onChange: (v: string) => void }
  group?: { value: string; options: readonly Choice[]; onChange: (id: string) => void }
  sort?: { value: string; options: readonly Choice[]; onChange: (id: string) => void }
  filters?: ListFilters
  /** « 9 commandes, 128 400 F ». */
  total?: ReactNode
  /** Bouton du panneau : « Voir 5 commandes ». */
  result?: string
  onSelectAll?: () => void
}) {
  const [open, setOpen] = useState(false)
  const chosen = filters ? filters.sections.filter((s) => (filters.value[s.id]?.length ?? 0) > 0) : []
  const count = chosen.length + (isOn(filters?.range) ? 1 : 0)
  const clear = () => {
    filters?.onChange({})
    filters?.onRange?.({ from: '', to: '' })
  }
  return (
    <div className="ls-bar is-pinned">
      <div className="ls-bar__row">
        {search && (
          <label className="v3-input ls-bar__search">
            <Icon name="search" />
            <input
              type="search"
              aria-label={search.label ?? 'Rechercher'}
              placeholder={search.placeholder}
              value={search.value}
              onChange={(e) => search.onChange(e.target.value)}
            />
          </label>
        )}
        {group && <Pick icon="group" label="Regrouper" {...group} on={group.value !== 'none'} />}
        {sort && <Pick icon="sort" label="Trier" {...sort} />}
        {filters && (
          <button type="button" className={`ls-pick${count ? ' is-on' : ''}`} aria-haspopup="dialog" onClick={() => setOpen(true)}>
            <Icon name="filter" size={18} />
            <span>Filtres</span>
            <b>{count || 'Aucun'}</b>
          </button>
        )}
      </div>
      {(count > 0 || total || onSelectAll) && (
        <div className="ls-bar__row ls-bar__state">
          {onSelectAll && (
            <button type="button" className="ls-act ls-act--green" title="Tout sélectionner" aria-label="Tout sélectionner" onClick={onSelectAll}>
              <Icon name="checks" size={18} />
            </button>
          )}
          {isOn(filters?.range) && <Tag label={rangeLabel(filters!.range!)} onRemove={() => filters!.onRange!({ from: '', to: '' })} />}
          {chosen.map((s) => {
            const ids = filters!.value[s.id]!
            const first = s.options.find((o) => o.id === ids[0])?.label ?? s.label
            return (
              <Tag
                key={s.id}
                label={ids.length > 1 ? `${first} et ${ids.length - 1} autre${ids.length > 2 ? 's' : ''}` : first}
                onRemove={() => filters!.onChange({ ...filters!.value, [s.id]: [] })}
              />
            )
          })}
          {count > 0 && (
            <button type="button" className="v3-link" onClick={clear}>
              Tout effacer
            </button>
          )}
          <span className="v3-grow" />
          {total && <span className="mm-muted">{total}</span>}
        </div>
      )}
      {open && filters && <FilterPanel filters={filters} result={result ?? 'Voir la liste'} onClear={clear} onClose={() => setOpen(false)} />}
    </div>
  )
}

function Tag({ label, onRemove }: { label: string; onRemove: () => void }) {
  return (
    <span className="ls-tag">
      {label}
      <button type="button" aria-label={`Retirer le filtre ${label}`} onClick={onRemove}>
        <Icon name="x" size={14} />
      </button>
    </span>
  )
}

/** Panneau posé à droite, par-dessus la liste : filtres ou détail d'une ligne. Échap le ferme. */
export function Drawer({ title, onClose, children, foot, wide = false }: { title: string; onClose: () => void; children: ReactNode; foot?: ReactNode; wide?: boolean }) {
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
  return createPortal(
    <div className="ls-drawer-back" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <section ref={box} role="dialog" aria-modal="true" aria-label={title} tabIndex={-1} className={`ls-drawer${wide ? ' ls-drawer--wide' : ''}`}>
        <header>
          <h2>{title}</h2>
          <button type="button" className="v3-iconbtn" onClick={onClose}>
            <Icon name="x" label="Fermer" />
          </button>
        </header>
        <div className="ls-drawer__body">{children}</div>
        {foot && <footer>{foot}</footer>}
      </section>
    </div>,
    document.body,
  )
}

function FilterPanel({ filters, result, onClear, onClose }: { filters: ListFilters; result: string; onClear: () => void; onClose: () => void }) {
  const { range, onRange, sections, value, onChange } = filters
  return (
    <Drawer
      title="Filtres"
      onClose={onClose}
      foot={
        <>
          <button type="button" className="v3-btn" onClick={onClear}>
            Effacer
          </button>
          <button type="button" className="v3-btn v3-btn--primary v3-grow" onClick={onClose}>
            {result}
          </button>
        </>
      }
    >
      {range && onRange && (
        <fieldset className="ls-filter">
          <legend>Date</legend>
          <div className="ls-dates">
            <label>
              Du
              <input type="date" className="mm-input" max={range.to || undefined} value={range.from} onChange={(e) => onRange({ ...range, from: e.target.value })} />
            </label>
            <label>
              Au
              <input type="date" className="mm-input" min={range.from || undefined} value={range.to} onChange={(e) => onRange({ ...range, to: e.target.value })} />
            </label>
          </div>
        </fieldset>
      )}
      {sections.map((s) => {
        const on = value[s.id] ?? []
        return (
          <fieldset key={s.id} className="ls-filter">
            <legend>{s.label}</legend>
            {s.options.length === 0 && <small className="mm-muted">Rien à choisir.</small>}
            {s.options.map((o) => (
              <label key={o.id} className="ls-option">
                <input
                  type="checkbox"
                  checked={on.includes(o.id)}
                  onChange={() => onChange({ ...value, [s.id]: on.includes(o.id) ? on.filter((x) => x !== o.id) : s.single ? [o.id] : [...on, o.id] })}
                />
                <span>{o.label}</span>
                {o.count != null && <small>{o.count}</small>}
              </label>
            ))}
          </fieldset>
        )
      })}
    </Drawer>
  )
}

// ---------------------------------------------------------------------------- Lignes
export interface Column<T> {
  id: string
  head: string
  /** Largeur de la colonne (piste CSS). */
  width: string
  cell: (row: T) => ReactNode
  num?: boolean
}

export function DataList<T>({
  label,
  groups,
  grouped,
  columns,
  idOf,
  nameOf,
  selection,
  actions,
  actionsWidth = '136px',
  onOpen,
  currentId,
  groupInfo,
  expandAll = false,
  extra,
}: {
  label: string
  groups: Group<T>[]
  grouped: boolean
  columns: Column<T>[]
  idOf: (row: T) => string
  nameOf: (row: T) => string
  selection?: Selection<T>
  actions?: (row: T) => ReactNode
  actionsWidth?: string
  /** Cliquer n'importe où sur la ligne. */
  onOpen?: (row: T) => void
  currentId?: string | null
  /** À droite du nom du groupe : nombre, pastilles, total. */
  groupInfo?: (g: Group<T>) => { count: string; badge?: ReactNode; total?: ReactNode; avatar?: ReactNode }
  /** Recherche ou filtre en cours : tous les groupes s'ouvrent. */
  expandAll?: boolean
  /** Détail affiché sous une ligne ouverte. */
  extra?: (row: T) => ReactNode
}) {
  // Les deux premiers groupes sont ouverts ; ensuite, le choix de la personne l'emporte.
  const [choice, setChoice] = useState<Record<string, boolean>>({})
  const cols = [selection && '40px', ...columns.map((c) => c.width), actions && actionsWidth].filter(Boolean).join(' ')
  const line = (row: T) => {
    const id = idOf(row)
    const on = selection?.has(id) ?? false
    const [first, ...rest] = columns
    return (
      <li key={id} className={`ls-item${on ? ' is-checked' : ''}${id === currentId ? ' is-on' : ''}`} aria-current={id === currentId ? 'true' : undefined}>
        <div
          className={`ls-row${onOpen ? ' is-link' : ''}`}
          style={{ gridTemplateColumns: cols }}
          onClick={(e) => {
            if (onOpen && !(e.target as HTMLElement).closest('button, a, input, label, select, [role="dialog"]')) onOpen(row)
          }}
        >
          {selection && <Check checked={on} label={`Sélectionner ${nameOf(row)}`} onChange={() => selection.toggle(id)} />}
          {onOpen ? (
            <button type="button" className="ls-cell ls-cell--main ls-open" onClick={() => onOpen(row)}>
              {first!.cell(row)}
            </button>
          ) : (
            <div className="ls-cell ls-cell--main">{first!.cell(row)}</div>
          )}
          {rest.map((c) => (
            <div key={c.id} className={`ls-cell${c.num ? ' ls-num' : ''}`} data-head={c.num ? c.head : undefined}>
              {c.cell(row)}
            </div>
          ))}
          {actions && <div className="ls-actions">{actions(row)}</div>}
        </div>
        {extra?.(row)}
      </li>
    )
  }
  if (!grouped) {
    const rows = groups.flatMap((g) => g.rows)
    if (rows.length === 0) return null
    const picked = selection ? rows.filter((r) => selection.has(idOf(r))).length : 0
    return (
      <div className="ls-group">
        <div className="ls-row ls-head" style={{ gridTemplateColumns: cols }}>
          {selection && (
            <Check
              checked={picked === rows.length}
              mixed={picked > 0}
              label="Tout sélectionner"
              onChange={() => selection.set(rows.map(idOf), picked < rows.length)}
            />
          )}
          {columns.map((c) => (
            <span key={c.id} className={c.num ? 'ls-num' : undefined}>
              {c.head}
            </span>
          ))}
          {actions && <span />}
        </div>
        <ul aria-label={label}>{rows.map(line)}</ul>
      </div>
    )
  }
  return (
    <div className="ls-groups" role="group" aria-label={label}>
      {groups.map((g, i) => {
        const open = choice[g.id] ?? (expandAll || i < 2)
        const picked = selection ? g.rows.filter((r) => selection.has(idOf(r))).length : 0
        const info = groupInfo?.(g)
        return (
          <section key={g.id} className="ls-group" aria-label={g.label}>
            <div className="ls-group__head">
              {selection && (
                <Check
                  checked={picked === g.rows.length}
                  mixed={picked > 0}
                  label={`Tout sélectionner : ${g.label}`}
                  onChange={() => selection.set(g.rows.map(idOf), picked < g.rows.length)}
                />
              )}
              <button type="button" aria-expanded={open} onClick={() => setChoice({ ...choice, [g.id]: !open })}>
                {info?.avatar}
                <b>{g.label}</b>
                <span className="mm-muted">{info?.count ?? g.rows.length}</span>
                {info?.badge}
                <span className="v3-grow" />
                {info?.total && <strong>{info.total}</strong>}
                <Icon name={open ? 'up' : 'down'} size={18} />
              </button>
            </div>
            {open && <ul aria-label={`${label} : ${g.label}`}>{g.rows.map(line)}</ul>}
          </section>
        )
      })}
    </div>
  )
}

// ---------------------------------------------------------------------------- Sélection
export interface BarAction {
  kind: ActionKind
  label?: string
  onClick: () => void
  disabled?: boolean
}

/** Barre posée en bas de l'écran dès qu'une ligne est cochée. Imprimer, exporter et copier viennent avec `spec`. */
export function SelectionBar<T>({
  count,
  label,
  actions = [],
  spec,
  noPrint = false,
  onClear,
  children,
}: {
  count: number
  /** « 3 commandes, 47 900 F ». */
  label: string
  actions?: BarAction[]
  spec?: () => ExportSpec<T>
  /** La page a sa propre impression (bons de commande). */
  noPrint?: boolean
  onClear: () => void
  children?: ReactNode
}) {
  const [menu, setMenu] = useState(false)
  const [state, setState] = useState<{ ok: boolean; text: string } | null>(null)
  if (count === 0) return null
  const run = async (fn: () => Promise<unknown> | void, done: string) => {
    setMenu(false)
    setState(null)
    try {
      await fn()
      setState({ ok: true, text: done })
    } catch (e) {
      setState({ ok: false, text: e instanceof Error ? e.message : 'Impossible pour le moment.' })
    }
  }
  const last = actions.filter((a) => a.kind === 'archive' || a.kind === 'remove')
  const first = actions.filter((a) => !last.includes(a))
  return createPortal(
    <div className="ls-selbar" role="region" aria-label="Actions sur la sélection">
      <button type="button" className="ls-selbar__x" onClick={onClear} title="Tout désélectionner" aria-label="Tout désélectionner">
        <Icon name="x" size={20} />
      </button>
      <b className="ls-selbar__n" role="status">
        {label}
        {state && <small className={state.ok ? undefined : 'is-bad'}>{state.text}</small>}
      </b>
      <div className="ls-selbar__acts">
        {children}
        {first.map((a) => (
          <BarButton key={a.kind + (a.label ?? '')} {...a} />
        ))}
        {spec && (
          <>
            {!noPrint && <BarButton kind="print" onClick={() => void run(() => printSpec(spec()), '')} />}
            <span className="ls-selbar__menu">
              <button type="button" aria-haspopup="menu" aria-expanded={menu} onClick={() => setMenu(!menu)}>
                <Icon name="download" size={20} />
                Exporter
              </button>
              {menu && (
                <span role="menu">
                  <button type="button" role="menuitem" onClick={() => void run(() => exportExcel(spec()), 'Fichier Excel prêt.')}>
                    Excel (.xlsx)
                  </button>
                  <button type="button" role="menuitem" onClick={() => void run(() => exportPdf(spec()), 'Fichier PDF prêt.')}>
                    PDF
                  </button>
                </span>
              )}
            </span>
            <BarButton kind="copy" onClick={() => void run(() => copySpec(spec()), 'Copié.')} />
          </>
        )}
        {last.map((a) => (
          <BarButton key={a.kind} {...a} />
        ))}
      </div>
    </div>,
    document.body,
  )
}

function BarButton({ kind, label, onClick, disabled }: BarAction) {
  const a = ACTIONS[kind]
  return (
    <button type="button" className={`is-${a.tone}`} disabled={disabled} onClick={onClick}>
      <Icon name={a.icon} size={20} />
      {label ?? a.label}
    </button>
  )
}

/** Petite fenêtre au centre : confirmer, ou choisir avant d'agir. */
export function ConfirmDialog({
  title,
  children,
  confirm,
  danger = false,
  busy = false,
  disabled = false,
  error,
  onConfirm,
  onClose,
}: {
  title: string
  children: ReactNode
  confirm: string
  danger?: boolean
  busy?: boolean
  disabled?: boolean
  error?: Error | null
  onConfirm: () => void
  onClose: () => void
}) {
  const box = useRef<HTMLDivElement>(null)
  useEffect(() => box.current?.focus(), [])
  return createPortal(
    <div className="mm-dialog-backdrop ls-confirm-back" role="presentation" onMouseDown={(e) => e.target === e.currentTarget && !busy && onClose()}>
      <div
        ref={box}
        className="mm-dialog ls-confirm"
        role="dialog"
        aria-modal="true"
        aria-label={title}
        tabIndex={-1}
        onKeyDown={(e) => {
          if (e.key === 'Escape' && !busy) onClose()
        }}
      >
        <h2>{title}</h2>
        {children}
        {error && (
          <p className="mm-banner mm-banner--error" role="alert">
            {error.message}
          </p>
        )}
        <div className="ls-confirm__foot">
          <button type="button" className="ls-btn" disabled={busy} onClick={onClose}>
            Annuler
          </button>
          <button type="button" className={`ls-btn ${danger ? 'ls-btn--danger' : 'ls-btn--primary'}`} disabled={busy || disabled} onClick={onConfirm}>
            {danger && <Icon name="trash" size={16} />}
            {busy ? 'Patientez…' : confirm}
          </button>
        </div>
      </div>
    </div>,
    document.body,
  )
}
