import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { exportExcel, exportName, exportPdf } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { Icon } from '../../ui/Icon'
import { ImageViewer } from '../../ui/ImageViewer'
import { Avatar, Card, CardTitle, Chip } from '../../ui/ui'
import { iso } from '../dashboard/dashboardApi'
import { fcfa } from '../stats/statsApi'
import {
  financeDocUrl,
  listPurchases,
  listSuppliers,
  saveSupplier,
  type Purchase,
  type Supplier,
  type SupplierInput,
} from './purchasesApi'

const PERIODS = { q: '3 derniers mois', y: 'Cette année', all: 'Tout' } as const
type PeriodKey = keyof typeof PERIODS
const shortDate = (s: string) => new Date(s).toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit' })

function periodFrom(p: PeriodKey): string | null {
  const t = new Date()
  if (p === 'q') return iso(new Date(t.getFullYear(), t.getMonth() - 3, t.getDate()))
  if (p === 'y') return iso(new Date(t.getFullYear(), 0, 1))
  return null
}

/** Catalogue › Fournisseurs et historique des achats (P2-B, C10 ; maquette P2B-W-Fournisseurs). Permission « Stock ». */
export function SuppliersPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('stock.read')
  const [params, setParams] = useSearchParams()
  const [search, setSearch] = useState('')
  const [period, setPeriod] = useState<PeriodKey>('q')
  const [editing, setEditing] = useState<SupplierInput | null>(null)
  const list = useQuery({
    queryKey: ['suppliers', search],
    queryFn: () => listSuppliers(search, true),
    enabled: allowed,
  })
  const articleId = params.get('article')
  const selectedId = params.get('id') ?? (articleId ? null : (list.data?.items[0]?.id ?? null))
  const selected = list.data?.items.find((s) => s.id === selectedId) ?? null
  const purchases = useQuery({
    queryKey: ['purchases', selectedId, articleId, period],
    queryFn: () => listPurchases({ supplierId: selectedId, productId: articleId, from: periodFrom(period) }),
    enabled: allowed && (!!selectedId || !!articleId),
  })

  if (!allowed)
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Stock ».
      </p>
    )

  const select = (id: string) => setParams(articleId ? { id, article: articleId } : { id })
  const canManage = list.data?.can_manage ?? false
  const p = purchases.data
  const exportRows = p?.items ?? []
  return (
    <section className="v3-page sp-page">
      <div className="v3-toolbar">
        <h1 className="v3-sr">Fournisseurs</h1>
        <span className="v3-grow" />
        {p && (
          <ExportMenu
            items={[
              {
                tag: 'XLS',
                label: 'Excel (.xlsx)',
                hint: 'Historique des achats affiché',
                run: () => exportExcel(purchasesSpec(exportRows, selected?.name ?? 'tous', p.can_finance)),
              },
              {
                tag: 'PDF',
                label: 'PDF',
                hint: 'Historique des achats affiché',
                run: () => exportPdf(purchasesSpec(exportRows, selected?.name ?? 'tous', p.can_finance)),
              },
            ]}
          />
        )}
        {canManage && (
          <button type="button" className="v3-btn v3-btn--primary" onClick={() => setEditing({ name: '' })}>
            <Icon name="plus" size={16} /> Nouveau fournisseur
          </button>
        )}
      </div>
      {list.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {list.error.message}
        </p>
      )}
      <div className="sp-grid">
        <Card>
          <label className="v3-search sp-search">
            <Icon name="search" size={16} />
            <input
              placeholder="Rechercher un fournisseur"
              aria-label="Rechercher un fournisseur"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </label>
          {list.data?.items.length === 0 && (
            <p className="v3-hint">
              Aucun fournisseur. {canManage ? 'Ajoutez-en un ici ou à la prochaine réception.' : ''}
            </p>
          )}
          <ul className="sp-list">
            {list.data?.items.map((s) => (
              <li key={s.id}>
                <button
                  type="button"
                  className={`sp-row${s.id === selectedId ? ' is-on' : ''}${s.active ? '' : ' is-off'}`}
                  onClick={() => select(s.id)}
                >
                  <Avatar name={s.name} size={34} />
                  <span className="v3-grow">
                    <b>{s.name}</b>
                    <small>
                      {[s.city, `${s.receipts} réception${s.receipts > 1 ? 's' : ''}`].filter(Boolean).join(' · ')}
                      {s.last_at && ` · dernière le ${shortDate(s.last_at)}`}
                      {!s.active && ' · archivé'}
                    </small>
                  </span>
                  {s.total_fcfa != null && <b className="sp-total">{fcfa(s.total_fcfa)}</b>}
                </button>
              </li>
            ))}
          </ul>
        </Card>
        <div className="sp-detail">
          {selected && <SupplierHead s={selected} canManage={canManage} onEdit={() => setEditing(selected)} />}
          {articleId && (
            <p className="mm-banner mm-banner--info sp-filter" role="status">
              Achats d’un article : {p?.items[0]?.product_name ?? '…'}
              <button
                type="button"
                className="rc-link"
                onClick={() => setParams(selectedId && params.get('id') ? { id: selectedId } : {})}
              >
                Retirer le filtre
              </button>
            </p>
          )}
          {p && (
            <div className="sp-kpis">
              {p.can_finance && (
                <div className="v3-card sp-kpi">
                  <small>Acheté sur la période</small>
                  <b>{fcfa(p.total_fcfa)}</b>
                </div>
              )}
              <div className="v3-card sp-kpi">
                <small>Pièces reçues</small>
                <b>{p.pieces}</b>
              </div>
              {p.can_finance && (
                <div className="v3-card sp-kpi">
                  <small>Coût moyen par pièce</small>
                  <b>{fcfa(p.avg_cost_fcfa)}</b>
                </div>
              )}
            </div>
          )}
          {(selectedId || articleId) && (
            <Card>
              <CardTitle
                icon="clock"
                right={
                  <span className="sp-chips">
                    {(Object.keys(PERIODS) as PeriodKey[]).map((k) => (
                      <Chip key={k} active={k === period} onClick={() => setPeriod(k)}>
                        {PERIODS[k]}
                      </Chip>
                    ))}
                  </span>
                }
              >
                Historique des achats
              </CardTitle>
              {purchases.error && (
                <p className="mm-banner mm-banner--error" role="alert">
                  {purchases.error.message}
                </p>
              )}
              {p && p.items.length === 0 && <p className="v3-hint">Aucune réception sur la période.</p>}
              {p && p.items.length > 0 && (
                <table className="st-table sp-table">
                  <thead>
                    <tr>
                      <th>Date</th>
                      <th>{articleId ? 'Fournisseur' : 'Article'}</th>
                      <th>Qté</th>
                      {p.can_finance && <th>Coût unit.</th>}
                      {p.can_finance && <th>Total</th>}
                      <th>Facture</th>
                    </tr>
                  </thead>
                  <tbody>
                    {p.items.map((r) => (
                      <tr key={r.id}>
                        <td>{shortDate(r.created_at)}</td>
                        <td>{articleId ? (r.supplier_name ?? '—') : r.product_name}</td>
                        <td>{r.quantity}</td>
                        {p.can_finance && <td>{fcfa(r.unit_cost_fcfa)}</td>}
                        {p.can_finance && (
                          <td>
                            <b>{fcfa(r.total_fcfa)}</b>
                          </td>
                        )}
                        <td>
                          {r.invoice_ref ?? (r.invoice_path ? '' : '—')}{' '}
                          {r.invoice_path && <InvoiceLink path={r.invoice_path} />}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              )}
              {p && p.can_finance && p.items.length > 0 && (
                <div className="sp-sum">
                  <span>Total</span>
                  <b>{fcfa(p.total_fcfa)}</b>
                </div>
              )}
            </Card>
          )}
        </div>
      </div>
      {editing && <SupplierDialog value={editing} onClose={() => setEditing(null)} onSaved={(id) => select(id)} />}
    </section>
  )
}

function SupplierHead({ s, canManage, onEdit }: { s: Supplier; canManage: boolean; onEdit: () => void }) {
  const wa = s.phone?.replace(/[^\d]/g, '')
  return (
    <Card>
      <div className="sp-head">
        <Avatar name={s.name} size={52} />
        <div className="v3-grow">
          <h2>{s.name}</h2>
          <small className="v3-hint">{[s.phone, s.city].filter(Boolean).join(' · ') || 'Sans coordonnées'}</small>
        </div>
        {canManage && (
          <button type="button" className="v3-btn v3-btn--sm" onClick={onEdit}>
            <Icon name="edit" size={15} /> Modifier
          </button>
        )}
        {wa && (
          <a
            className="v3-btn v3-btn--primary v3-btn--sm"
            href={`https://wa.me/${wa}`}
            target="_blank"
            rel="noreferrer"
          >
            <Icon name="chat" size={15} /> WhatsApp
          </a>
        )}
      </div>
      {s.note && (
        <p className="sp-note">
          <b>Note</b> · {s.note}
        </p>
      )}
    </Card>
  )
}

function InvoiceLink({ path }: { path: string }) {
  const [err, setErr] = useState(false)
  const [src, setSrc] = useState<string | null>(null)
  return (
    <>
      <button
        type="button"
        className="v3-iconbtn sp-invoice"
        aria-label="Voir la photo de la facture"
        title={err ? 'Photo introuvable' : 'Voir la photo de la facture'}
        onClick={async () => {
          try {
            setSrc(await financeDocUrl(path))
          } catch {
            setErr(true)
          }
        }}
      >
        <Icon name="img" size={15} />
      </button>
      {src && <ImageViewer src={src} alt="Photo de la facture" onClose={() => setSrc(null)} />}
    </>
  )
}

function SupplierDialog({
  value,
  onClose,
  onSaved,
}: {
  value: SupplierInput
  onClose: () => void
  onSaved: (id: string) => void
}) {
  const queryClient = useQueryClient()
  const [f, setF] = useState<SupplierInput>({
    id: value.id,
    name: value.name,
    phone: value.phone ?? '',
    city: value.city ?? '',
    note: value.note ?? '',
    active: value.active ?? true,
  })
  const save = useMutation({
    mutationFn: () => saveSupplier(f),
    onSuccess: async (id) => {
      await queryClient.invalidateQueries({ queryKey: ['suppliers'] })
      onSaved(id)
      onClose()
    },
  })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="supplier-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          if (f.name.trim()) save.mutate()
        }}
      >
        <h2 id="supplier-title">{f.id ? 'Modifier le fournisseur' : 'Nouveau fournisseur'}</h2>
        <label className="mm-field">
          <span>Nom</span>
          <input
            required
            autoFocus
            maxLength={80}
            value={f.name}
            onChange={(e) => setF({ ...f, name: e.target.value })}
          />
        </label>
        <label className="mm-field">
          <span>Téléphone ou WhatsApp</span>
          <input maxLength={30} value={f.phone ?? ''} onChange={(e) => setF({ ...f, phone: e.target.value })} />
        </label>
        <label className="mm-field">
          <span>Ville</span>
          <input maxLength={60} value={f.city ?? ''} onChange={(e) => setF({ ...f, city: e.target.value })} />
        </label>
        <label className="mm-field">
          <span>Note</span>
          <textarea
            rows={3}
            maxLength={500}
            value={f.note ?? ''}
            onChange={(e) => setF({ ...f, note: e.target.value })}
          />
        </label>
        {f.id && (
          <label className="mm-checkbox">
            <input type="checkbox" checked={!f.active} onChange={(e) => setF({ ...f, active: !e.target.checked })} />
            Archiver (n’est plus proposé à la réception)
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
          <button type="submit" className="mm-button" disabled={!f.name.trim() || save.isPending}>
            {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
          </button>
        </div>
      </form>
    </div>
  )
}

function purchasesSpec(rows: Purchase[], who: string, finance: boolean) {
  return {
    title: 'Historique des achats',
    subtitle: `Fournisseur : ${who}`,
    filename: exportName('achats'),
    columns: [
      { header: 'Date', value: (r: Purchase) => new Date(r.created_at).toLocaleDateString('fr-FR') },
      { header: 'Fournisseur', value: (r: Purchase) => r.supplier_name ?? '', width: 24 },
      { header: 'Article', value: (r: Purchase) => r.product_name, width: 30 },
      { header: 'Quantité', value: (r: Purchase) => r.quantity },
      ...(finance
        ? [
            { header: 'Coût unitaire', value: (r: Purchase) => r.unit_cost_fcfa, money: true },
            { header: 'Total', value: (r: Purchase) => r.total_fcfa, money: true },
          ]
        : []),
      { header: 'Facture', value: (r: Purchase) => r.invoice_ref ?? '' },
    ],
    rows,
    totals: finance,
  }
}
