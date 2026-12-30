import { keepPreviousData, useInfiniteQuery } from '@tanstack/react-query'
import { useMemo, useState } from 'react'
import { useSession } from '../../app/session-context'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { ACTION_LABELS, type AuditFilter, type AuditItem, auditLog, auditValue } from './auditApi'
import { DataList, type DateRange, type FilterValue, ListBar, SelectionBar } from '../../ui/list/List'
import { dayGroup, groupRows } from '../../ui/list/spec'
import { useDebounced } from '../../ui/list/useDebounced'
import { useSelection } from '../../ui/list/useSelection'

const at = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'medium' })

function summary(i: AuditItem): string {
  if (i.changes) {
    const keys = Object.keys(i.changes)
    return keys.length ? keys.join(', ') : 'aucun champ visible'
  }
  const r = i.record ?? {}
  const name = r['name'] ?? r['number'] ?? r['code'] ?? r['receipt_number'] ?? r['key'] ?? r['title']
  return name ? auditValue(name) : ''
}

const GROUPS = [
  { id: 'day', label: 'Jour' },
  { id: 'actor', label: 'Membre' },
  { id: 'entity', label: 'Domaine' },
  { id: 'none', label: 'Aucun' },
] as const
const GROUP_BY: Record<string, ((i: AuditItem) => { id: string; label: string }) | null> = {
  day: (i) => dayGroup(i.at),
  actor: (i) => ({ id: i.actor_id ?? '', label: i.actor ?? 'Système' }),
  entity: (i) => ({ id: i.entity, label: i.entity_label }),
  none: null,
}
const idOf = (i: AuditItem) => String(i.id)
const plural = (n: number) => `${n} opération${n > 1 ? 's' : ''}`
const NONE: AuditItem[] = []

/** Administration › Journal des opérations (lot C7) : par jour, filtres et sélection (lot 2). */
export function AuditPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('audit.read')
  const [input, setInput] = useState('')
  const search = useDebounced(input)
  const [group, setGroup] = useState('day')
  const [range, setRange] = useState<DateRange>({ from: '', to: '' })
  const [chosen, setChosen] = useState<FilterValue>({})
  const filter: AuditFilter = { entity: chosen['entity']?.[0] ?? '', actor: chosen['actor']?.[0] ?? '', search, ...range }
  const [open, setOpen] = useState<number | null>(null)
  const pages = useInfiniteQuery({
    queryKey: ['audit', filter],
    queryFn: ({ pageParam }) => auditLog(filter, pageParam),
    initialPageParam: null as number | null,
    getNextPageParam: (last) => last.next_before,
    enabled: allowed,
    placeholderData: keepPreviousData,
  })
  const items = useMemo(() => pages.data?.pages.flatMap((p) => p.items) ?? NONE, [pages.data])
  const groups = useMemo(() => groupRows(items, GROUP_BY[group] ?? null), [items, group])
  const sel = useSelection(items, idOf)

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Consulter le journal ».
      </p>
    )
  }
  const first = pages.data?.pages[0]
  const spec = (list: AuditItem[]): ExportSpec<AuditItem> => ({
    title: 'Journal des opérations',
    subtitle: plural(list.length),
    filename: exportName('journal'),
    rows: list,
    columns: [
      { header: 'Date', value: (i) => at(i.at), width: 18 },
      { header: 'Membre', value: (i) => i.actor ?? '', width: 20 },
      { header: 'Domaine', value: (i) => i.entity_label, width: 18 },
      { header: 'Action', value: (i) => ACTION_LABELS[i.action] ?? i.action, width: 14 },
      { header: 'Détail', value: (i) => summary(i), width: 40 },
    ],
  })

  return (
    <section className="v3-page no-page ls-page">
      <div className="ls-top">
        <h1 className="v3-sr">Journal des opérations</h1>
        <span className="v3-grow" />
        <ExportMenu compact load={() => spec(items)} />
      </div>
      <ListBar
        search={{ placeholder: 'N° de commande, article, code…', label: 'Recherche', value: input, onChange: setInput }}
        group={{ value: group, options: GROUPS, onChange: setGroup }}
        filters={{
          range,
          onRange: setRange,
          value: chosen,
          onChange: setChosen,
          sections: [
            { id: 'entity', label: 'Domaine', single: true, options: (first?.entities ?? []).map((e) => ({ id: e.entity, label: e.label })) },
            { id: 'actor', label: 'Membre', single: true, options: (first?.actors ?? []).map((x) => ({ id: x.id, label: x.name ?? x.id })) },
          ],
        }}
        total={first && `${plural(items.length)}${pages.hasNextPage ? ' affichées' : ''}`}
        result="Voir les opérations"
        onSelectAll={items.length ? sel.toggleAll : undefined}
      />
      {pages.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {pages.error.message}
        </p>
      )}
      {pages.isPending && <p className="ls-empty">Chargement…</p>}
      {!pages.isPending && !pages.error && items.length === 0 && <p className="ls-empty">Aucune opération pour ces filtres.</p>}
      <DataList
        label="Opérations"
        groups={groups}
        grouped={group !== 'none'}
        expandAll={Boolean(search)}
        idOf={idOf}
        nameOf={(i) => `${ACTION_LABELS[i.action] ?? i.action}, ${i.entity_label}, ${at(i.at)}`}
        selection={sel}
        currentId={open == null ? null : String(open)}
        onOpen={(i) => setOpen(open === i.id ? null : i.id)}
        groupInfo={(g) => ({ count: plural(g.rows.length) })}
        columns={[
          {
            id: 'what',
            head: 'Opération',
            width: 'minmax(0, 1.2fr)',
            cell: (i) => (
              <>
                <b>
                  {ACTION_LABELS[i.action] ?? i.action}, {i.entity_label}
                </b>
                <small>{at(i.at)}</small>
              </>
            ),
          },
          { id: 'who', head: 'Membre', width: 'minmax(0, 0.8fr)', cell: (i) => i.actor ?? 'Système' },
          { id: 'detail', head: 'Détail', width: 'minmax(0, 1.4fr)', cell: (i) => <span className="mm-muted">{summary(i)}</span> },
        ]}
        extra={(i) => (
          <>
              {open === i.id && (
                <dl className="audit-detail">
                  {i.changes
                    ? Object.entries(i.changes).map(([k, [a, b]]) => (
                        <div key={k}>
                          <dt>{k}</dt>
                          <dd>
                            {auditValue(a)} → <b>{auditValue(b)}</b>
                          </dd>
                        </div>
                      ))
                    : Object.entries(i.record ?? {}).map(([k, v]) => (
                        <div key={k}>
                          <dt>{k}</dt>
                          <dd>{auditValue(v)}</dd>
                        </div>
                      ))}
                </dl>
              )}
          </>
        )}
      />
      <SelectionBar count={sel.picked.length} label={plural(sel.picked.length)} onClear={sel.clear} spec={() => spec(sel.picked)} />
        {pages.hasNextPage && (
          <button
            type="button"
            className="mm-button mm-button--secondary"
            disabled={pages.isFetchingNextPage}
            onClick={() => void pages.fetchNextPage()}
          >
            Plus ancien
          </button>
        )}
    </section>
  )
}
