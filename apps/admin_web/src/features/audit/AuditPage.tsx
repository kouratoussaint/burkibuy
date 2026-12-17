import { useInfiniteQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { ACTION_LABELS, type AuditFilter, type AuditItem, auditLog, auditValue, NO_FILTER } from './auditApi'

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

/** Administration › Journal des opérations (lot C7). */
export function AuditPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('audit.read')
  const [draft, setDraft] = useState<AuditFilter>(NO_FILTER)
  const [filter, setFilter] = useState<AuditFilter>(NO_FILTER)
  const [open, setOpen] = useState<number | null>(null)
  const pages = useInfiniteQuery({
    queryKey: ['audit', filter],
    queryFn: ({ pageParam }) => auditLog(filter, pageParam),
    initialPageParam: null as number | null,
    getNextPageParam: (last) => last.next_before,
    enabled: allowed,
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Consulter le journal ».
      </p>
    )
  }
  const first = pages.data?.pages[0]
  const items = pages.data?.pages.flatMap((p) => p.items) ?? []
  const set = (patch: Partial<AuditFilter>) => setDraft((d) => ({ ...d, ...patch }))

  return (
    <section className="v3-page no-page">
      <h1 className="no-title">Journal des opérations</h1>
      <form
        className="mm-tile audit-filters"
        onSubmit={(e) => {
          e.preventDefault()
          setFilter(draft)
        }}
      >
        <label className="mm-field">
          <span>Domaine</span>
          <select className="mm-input" value={draft.entity} onChange={(e) => set({ entity: e.target.value })}>
            <option value="">Tous</option>
            {(first?.entities ?? []).map((e) => (
              <option key={e.entity} value={e.entity}>
                {e.label}
              </option>
            ))}
          </select>
        </label>
        <label className="mm-field">
          <span>Membre</span>
          <select className="mm-input" value={draft.actor} onChange={(e) => set({ actor: e.target.value })}>
            <option value="">Tous</option>
            {(first?.actors ?? []).map((a) => (
              <option key={a.id} value={a.id}>
                {a.name ?? a.id}
              </option>
            ))}
          </select>
        </label>
        <label className="mm-field">
          <span>Du</span>
          <input className="mm-input" type="date" value={draft.from} onChange={(e) => set({ from: e.target.value })} />
        </label>
        <label className="mm-field">
          <span>Au</span>
          <input className="mm-input" type="date" value={draft.to} onChange={(e) => set({ to: e.target.value })} />
        </label>
        <label className="mm-field audit-search">
          <span>Recherche</span>
          <input
            className="mm-input"
            placeholder="N° de commande, article, code…"
            value={draft.search}
            onChange={(e) => set({ search: e.target.value })}
          />
        </label>
        <button type="submit" className="mm-button">
          Filtrer
        </button>
        <ExportMenu
          load={() => ({
            title: 'Journal des opérations',
            subtitle: `${items.length} opérations`,
            filename: exportName('journal'),
            rows: items,
            columns: [
              { header: 'Date', value: (i) => at(i.at), width: 18 },
              { header: 'Membre', value: (i) => i.actor ?? '', width: 20 },
              { header: 'Domaine', value: (i) => i.entity_label, width: 18 },
              { header: 'Action', value: (i) => ACTION_LABELS[i.action] ?? i.action, width: 14 },
              { header: 'Détail', value: (i) => summary(i), width: 40 },
            ],
          })}
        />
      </form>
      {pages.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {pages.error.message}
        </p>
      )}
      <div className="mm-tile">
        <ul className="pr-list audit-list">
          {items.map((i) => (
            <li key={i.id}>
              <button
                type="button"
                className="audit-row"
                aria-expanded={open === i.id}
                onClick={() => setOpen(open === i.id ? null : i.id)}
              >
                <span className="audit-when">{at(i.at)}</span>
                <span className="v3-grow">
                  <b>
                    {ACTION_LABELS[i.action] ?? i.action} · {i.entity_label}
                  </b>
                  <small>
                    {i.actor ?? 'Système'}
                    {summary(i) ? ` · ${summary(i)}` : ''}
                  </small>
                </span>
              </button>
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
            </li>
          ))}
          {!pages.isPending && items.length === 0 && <li className="mm-muted">Aucune opération pour ces filtres.</li>}
        </ul>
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
      </div>
    </section>
  )
}
