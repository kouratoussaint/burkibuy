import { ExportMenu } from '../../ui/ExportMenu'
import { exportName } from '../../lib/exporter'
import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { Link, Navigate, useNavigate, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import {
  deleteCategory,
  deleteDraftProduct,
  listAllVariants,
  listCategories,
  listProducts,
  PRODUCTS_PAGE_SIZE,
  publicUrl,
  saveCategory,
  setProductStatus,
  setVariantAvailability,
  type Category,
  type ProductRow,
} from './api'
import { slugify, STATUS_LABELS, type PublicationStatus } from './helpers'
import { stockByProduct } from './stockApi'

const TABS = [
  { id: 'produits', label: 'Produits' },
  { id: 'categories', label: 'Catégories' },
  { id: 'variantes', label: 'Variantes' },
] as const
type TabId = (typeof TABS)[number]['id']

/** Écran « Catalogue – Produits » (maquette 09 de l'administration Web). Permission catalog.manage. */
export function CatalogPage() {
  const { permissions } = useSession()
  const [params, setParams] = useSearchParams()
  const canManage = permissions.has('catalog.manage')
  const canStock = permissions.has('stock.read')
  // Console v3 : le stock a sa propre entrée du menu (/stock) ; l'ancien onglet y mène.
  const tab = (TABS.find((t) => t.id === params.get('onglet'))?.id ?? 'produits') as TabId
  const products = useQuery({
    queryKey: ['catalog', 'count', 'products'],
    queryFn: () => listProducts({ search: '', status: 'all', page: 0 }),
    enabled: canManage,
  })
  const categories = useQuery({ queryKey: ['catalog', 'categories'], queryFn: listCategories, enabled: canManage })

  if (params.get('onglet') === 'stocks' || (!canManage && canStock)) return <Navigate to="/stock" replace />
  if (!canManage) {
    return (
      <section className="mm-stack">
        <header className="mm-page-header">
          <h1>Catalogue</h1>
        </header>
        <div className="mm-tile">
          <p>Ce module nécessite la permission « Gérer le catalogue » ou « Consulter le stock ».</p>
        </div>
      </section>
    )
  }

  const counts: Partial<Record<TabId, number | undefined>> = {
    produits: products.data?.total,
    categories: categories.data?.length,
  }

  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Catalogue – {TABS.find((t) => t.id === tab)?.label}</h1>
      </header>
      <nav className="mm-tabs" role="tablist" aria-label="Sections du catalogue">
        {TABS.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            aria-selected={tab === t.id}
            className={tab === t.id ? 'mm-tab mm-tab--active' : 'mm-tab'}
            onClick={() => setParams({ onglet: t.id })}
          >
            {t.label}
            {counts[t.id] !== undefined && ` (${counts[t.id]})`}
          </button>
        ))}
      </nav>
      {tab === 'produits' && <ProductsTab />}
      {tab === 'categories' && <CategoriesTab />}
      {tab === 'variantes' && <VariantsTab />}
    </section>
  )
}

// -----------------------------------------------------------------------------
function useDebounced(value: string, ms = 350) {
  const [debounced, setDebounced] = useState(value)
  useEffect(() => {
    const t = setTimeout(() => setDebounced(value.trim()), ms)
    return () => clearTimeout(t)
  }, [value, ms])
  return debounced
}

function ProductsTab() {
  const canStockExport = useSession().permissions.has('stock.read')
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  // Recherche globale (Ctrl K) : /catalogue?q=…
  const [searchInput, setSearchInput] = useState(() => new URLSearchParams(window.location.search).get('q') ?? '')
  const search = useDebounced(searchInput)
  const [statusFilter, setStatusFilter] = useState<PublicationStatus | 'all'>('all')
  // La page revient à 1 dès que la recherche ou le filtre change (sans effet de bord).
  const filterKey = `${search}|${statusFilter}`
  const [paging, setPaging] = useState({ key: filterKey, page: 0 })
  const page = paging.key === filterKey ? paging.page : 0
  const setPage = (n: number) => setPaging({ key: filterKey, page: n })

  const products = useQuery({
    queryKey: ['catalog', 'products', search, statusFilter, page],
    queryFn: () => listProducts({ search, status: statusFilter, page }),
    placeholderData: keepPreviousData,
  })
  const pages = Math.max(1, Math.ceil((products.data?.total ?? 0) / PRODUCTS_PAGE_SIZE))
  const { permissions } = useSession()
  const stock = useQuery({
    queryKey: ['stock', 'by-product'],
    queryFn: stockByProduct,
    enabled: permissions.has('stock.read'),
  })

  const changeStatus = useMutation({
    mutationFn: ({ id, next }: { id: string; next: PublicationStatus }) => setProductStatus(id, next),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['catalog'] }),
  })
  const remove = useMutation({
    mutationFn: async (p: ProductRow) => {
      if (!(await deleteDraftProduct(p.id))) throw new Error('Seuls les brouillons se suppriment. Archivez ce produit.')
    },
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['catalog'] }),
  })
  const error = products.error ?? changeStatus.error ?? remove.error

  return (
    <>
      <div className="mm-tile mm-toolbar">
        <input
          type="search"
          className="mm-input"
          placeholder="Rechercher un produit…"
          aria-label="Rechercher un produit"
          value={searchInput}
          onChange={(e) => setSearchInput(e.target.value)}
        />
        <select
          className="mm-input mm-select"
          aria-label="Filtrer par statut"
          value={statusFilter}
          onChange={(e) => setStatusFilter(e.target.value as PublicationStatus | 'all')}
        >
          <option value="all">Tous les produits</option>
          <option value="published">Publiés</option>
          <option value="draft">Brouillons</option>
          <option value="archived">Archivés</option>
        </select>
        <span className="mm-spacer" />
        <ExportMenu
          load={async () => {
            const all: ProductRow[] = []
            for (let pg = 0; pg < 40; pg++) {
              const part = await listProducts({ search, status: statusFilter, page: pg })
              all.push(...part.rows)
              if (all.length >= part.total || part.rows.length === 0) break
            }
            const stockMap = canStockExport ? await stockByProduct() : null
            return {
              title: 'Articles',
              subtitle: `${all.length} articles`,
              filename: exportName('articles'),
              rows: all,
              columns: [
                { header: 'Article', value: (p) => p.name, width: 30 },
                { header: 'Catégorie', value: (p) => p.categories?.name ?? '', width: 16 },
                { header: 'Statut', value: (p) => STATUS_LABELS[p.status], width: 12 },
                { header: 'Variantes', value: (p) => p.product_variants[0]?.count ?? 0, width: 10 },
                ...(stockMap
                  ? [{ header: 'Disponible', value: (p: ProductRow) => stockMap.get(p.id)?.available ?? 0, width: 11 }]
                  : []),
                { header: 'Modifié le', value: (p) => new Date(p.updated_at).toLocaleDateString('fr-FR'), width: 12 },
              ],
            }
          }}
        />
        <button type="button" className="mm-button" onClick={() => void navigate('/catalogue/produits/nouveau')}>
          + Ajouter un produit
        </button>
      </div>

      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}

      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Produit</th>
              <th>Catégorie</th>
              <th>Prix de base</th>
              <th>Stock</th>
              <th>Statut</th>
              <th aria-label="Actions" />
            </tr>
          </thead>
          <tbody>
            {products.isPending && (
              <tr>
                <td colSpan={6}>Chargement…</td>
              </tr>
            )}
            {products.data?.rows.length === 0 && (
              <tr>
                <td colSpan={6}>Aucun produit. Commencez par « Ajouter un produit ».</td>
              </tr>
            )}
            {products.data?.rows.map((p) => {
              const thumb = p.product_media[0]?.path
              const variants = p.product_variants[0]?.count ?? 0
              return (
                <tr key={p.id}>
                  <td>
                    <Link to={`/catalogue/produits/${p.id}`} className="mm-product-cell">
                      {thumb ? (
                        <img src={publicUrl(thumb)} alt="" className="mm-thumb" loading="lazy" />
                      ) : (
                        <span className="mm-thumb mm-thumb--empty" aria-hidden="true" />
                      )}
                      <span>
                        <strong>{p.name}</strong>
                        <span className="mm-muted mm-block">
                          {variants} variante{variants > 1 ? 's' : ''}
                        </span>
                      </span>
                    </Link>
                  </td>
                  <td>{p.categories?.name ?? <span className="mm-muted">—</span>}</td>
                  <td>
                    <span className="mm-muted" title="Défini dans la Tarification (jalon 6)">
                      Tarification
                    </span>
                  </td>
                  <td>
                    {(() => {
                      const st = stock.data?.get(p.id)
                      if (!st) return <span className="mm-muted">—</span>
                      return (
                        <span
                          title="Disponible = en stock − réservé"
                          className={st.available < 0 ? 'mm-error-text' : undefined}
                        >
                          {st.available}
                          {st.alerts > 0 && (
                            <span className="mm-badge mm-badge--stock-reorder mm-badge--inline">
                              {st.alerts} alerte{st.alerts > 1 ? 's' : ''}
                            </span>
                          )}
                        </span>
                      )
                    })()}
                  </td>
                  <td>
                    {p.status === 'archived' ? (
                      <span className="mm-badge">Archivé</span>
                    ) : (
                      <label
                        className="mm-switch"
                        title={p.status === 'published' ? 'Publié : visible des clients' : 'Brouillon : masqué'}
                      >
                        <input
                          type="checkbox"
                          role="switch"
                          checked={p.status === 'published'}
                          disabled={changeStatus.isPending}
                          onChange={(e) =>
                            changeStatus.mutate({ id: p.id, next: e.target.checked ? 'published' : 'draft' })
                          }
                          aria-label={`Publier ${p.name}`}
                        />
                        <span className="mm-switch__track" aria-hidden="true" />
                        <span className="mm-switch__label">{STATUS_LABELS[p.status]}</span>
                      </label>
                    )}
                  </td>
                  <td className="mm-actions">
                    <Link to={`/catalogue/produits/${p.id}`} className="mm-button mm-button--secondary">
                      Modifier
                    </Link>
                    {p.status === 'archived' ? (
                      <button
                        type="button"
                        className="mm-button mm-button--ghost"
                        onClick={() => changeStatus.mutate({ id: p.id, next: 'draft' })}
                      >
                        Restaurer
                      </button>
                    ) : p.status === 'draft' ? (
                      <button
                        type="button"
                        className="mm-button mm-button--ghost"
                        onClick={() => {
                          if (window.confirm(`Supprimer définitivement le brouillon « ${p.name} » ?`)) remove.mutate(p)
                        }}
                      >
                        Supprimer
                      </button>
                    ) : (
                      <button
                        type="button"
                        className="mm-button mm-button--ghost"
                        onClick={() => {
                          if (window.confirm(`Archiver « ${p.name} » ? Il ne sera plus visible des clients.`))
                            changeStatus.mutate({ id: p.id, next: 'archived' })
                        }}
                      >
                        Archiver
                      </button>
                    )}
                  </td>
                </tr>
              )
            })}
          </tbody>
        </table>
      </div>

      <nav className="mm-pagination" aria-label="Pagination">
        <button
          type="button"
          className="mm-button mm-button--ghost"
          disabled={page === 0}
          onClick={() => setPage(page - 1)}
        >
          Précédent
        </button>
        <span>
          Page {page + 1} / {pages}
        </span>
        <button
          type="button"
          className="mm-button mm-button--ghost"
          disabled={page + 1 >= pages}
          onClick={() => setPage(page + 1)}
        >
          Suivant
        </button>
      </nav>
    </>
  )
}

// -----------------------------------------------------------------------------
function CategoriesTab() {
  const queryClient = useQueryClient()
  const categories = useQuery({ queryKey: ['catalog', 'categories'], queryFn: listCategories })
  const [editing, setEditing] = useState<Category | 'new' | null>(null)
  const changeStatus = useMutation({
    mutationFn: (c: Category) => saveCategory({ ...c, status: c.status === 'published' ? 'draft' : 'published' }),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['catalog'] }),
  })
  const remove = useMutation({
    mutationFn: (c: Category) => deleteCategory(c.id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['catalog'] }),
  })
  const byId = new Map((categories.data ?? []).map((c) => [c.id, c]))
  const error = categories.error ?? changeStatus.error ?? remove.error

  return (
    <>
      <div className="mm-tile mm-toolbar">
        <p className="mm-muted">Une catégorie en brouillon masque aux clients tous ses produits.</p>
        <span className="mm-spacer" />
        <button type="button" className="mm-button" onClick={() => setEditing('new')}>
          + Ajouter une catégorie
        </button>
      </div>
      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}
      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Catégorie</th>
              <th>Catégorie parente</th>
              <th>Ordre</th>
              <th>Statut</th>
              <th aria-label="Actions" />
            </tr>
          </thead>
          <tbody>
            {categories.data?.length === 0 && (
              <tr>
                <td colSpan={5}>Aucune catégorie.</td>
              </tr>
            )}
            {categories.data?.map((c) => (
              <tr key={c.id}>
                <td>
                  <strong>{c.name}</strong>
                  <span className="mm-muted mm-block">/{c.slug}</span>
                </td>
                <td>{c.parent_id ? byId.get(c.parent_id)?.name : <span className="mm-muted">—</span>}</td>
                <td>{c.position}</td>
                <td>
                  {c.status === 'archived' ? (
                    <span className="mm-badge">Archivée</span>
                  ) : (
                    <label className="mm-switch">
                      <input
                        type="checkbox"
                        role="switch"
                        checked={c.status === 'published'}
                        onChange={() => changeStatus.mutate(c)}
                        aria-label={`Publier ${c.name}`}
                      />
                      <span className="mm-switch__track" aria-hidden="true" />
                      <span className="mm-switch__label">{c.status === 'published' ? 'Publiée' : 'Brouillon'}</span>
                    </label>
                  )}
                </td>
                <td className="mm-actions">
                  <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(c)}>
                    Modifier
                  </button>
                  {c.status === 'draft' && (
                    <button
                      type="button"
                      className="mm-button mm-button--ghost"
                      onClick={() => {
                        if (window.confirm(`Supprimer la catégorie « ${c.name} » ?`)) remove.mutate(c)
                      }}
                    >
                      Supprimer
                    </button>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {editing && (
        <CategoryDialog
          category={editing === 'new' ? null : editing}
          all={categories.data ?? []}
          onClose={() => setEditing(null)}
        />
      )}
    </>
  )
}

function CategoryDialog({
  category,
  all,
  onClose,
}: {
  category: Category | null
  all: Category[]
  onClose: () => void
}) {
  const queryClient = useQueryClient()
  const [name, setName] = useState(category?.name ?? '')
  const [slug, setSlug] = useState(category?.slug ?? '')
  const [slugTouched, setSlugTouched] = useState(Boolean(category))
  const [description, setDescription] = useState(category?.description ?? '')
  const [parentId, setParentId] = useState(category?.parent_id ?? '')
  const [position, setPosition] = useState(category?.position ?? 0)
  const [status, setStatus] = useState<PublicationStatus>(category?.status ?? 'draft')

  const save = useMutation({
    mutationFn: () =>
      saveCategory({
        id: category?.id,
        name: name.trim(),
        slug,
        description: description.trim() || null,
        parent_id: parentId || null,
        position,
        status,
      }),
    onSuccess: async () => {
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
        aria-labelledby="category-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          save.mutate()
        }}
      >
        <h2 id="category-title">{category ? 'Modifier la catégorie' : 'Nouvelle catégorie'}</h2>
        <label className="mm-field">
          <span>Nom</span>
          <input
            required
            maxLength={80}
            value={name}
            onChange={(e) => {
              setName(e.target.value)
              if (!slugTouched) setSlug(slugify(e.target.value))
            }}
          />
        </label>
        <label className="mm-field">
          <span>Adresse web</span>
          <input
            required
            pattern="[a-z0-9]+(-[a-z0-9]+)*"
            value={slug}
            onChange={(e) => {
              setSlugTouched(true)
              setSlug(slugify(e.target.value))
            }}
          />
        </label>
        <label className="mm-field">
          <span>Catégorie parente (facultatif)</span>
          <select className="mm-input" value={parentId} onChange={(e) => setParentId(e.target.value)}>
            <option value="">Aucune</option>
            {all
              .filter((c) => c.id !== category?.id)
              .map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
          </select>
        </label>
        <label className="mm-field">
          <span>Description (facultatif)</span>
          <textarea maxLength={500} rows={3} value={description} onChange={(e) => setDescription(e.target.value)} />
        </label>
        <div className="mm-grid-2">
          <label className="mm-field">
            <span>Ordre d'affichage</span>
            <input type="number" value={position} onChange={(e) => setPosition(Number(e.target.value) || 0)} />
          </label>
          <label className="mm-field">
            <span>Statut</span>
            <select
              className="mm-input"
              value={status}
              onChange={(e) => setStatus(e.target.value as PublicationStatus)}
            >
              <option value="draft">Brouillon</option>
              <option value="published">Publiée</option>
              <option value="archived">Archivée</option>
            </select>
          </label>
        </div>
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
          <button type="submit" className="mm-button" disabled={save.isPending}>
            {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
          </button>
        </div>
      </form>
    </div>
  )
}

// -----------------------------------------------------------------------------
function VariantsTab() {
  const queryClient = useQueryClient()
  const [searchInput, setSearchInput] = useState('')
  const search = useDebounced(searchInput)
  const variants = useQuery({
    queryKey: ['catalog', 'variants', search],
    queryFn: () => listAllVariants(search),
    placeholderData: keepPreviousData,
  })
  const toggle = useMutation({
    mutationFn: ({ id, available }: { id: string; available: boolean }) =>
      setVariantAvailability(id, available ? 'available' : 'unavailable'),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['catalog', 'variants'] }),
  })
  const error = variants.error ?? toggle.error

  return (
    <>
      <div className="mm-tile mm-toolbar">
        <input
          type="search"
          className="mm-input"
          placeholder="Rechercher une référence (SKU)…"
          aria-label="Rechercher une variante par SKU"
          value={searchInput}
          onChange={(e) => setSearchInput(e.target.value)}
        />
        <span className="mm-muted">Les variantes se créent depuis la fiche de chaque produit.</span>
      </div>
      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}
      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Référence (SKU)</th>
              <th>Produit</th>
              <th>Taille</th>
              <th>Couleur</th>
              <th>Disponibilité</th>
            </tr>
          </thead>
          <tbody>
            {variants.data?.length === 0 && (
              <tr>
                <td colSpan={5}>Aucune variante.</td>
              </tr>
            )}
            {variants.data?.map((v) => (
              <tr key={v.id}>
                <td>
                  <code>{v.sku}</code>
                </td>
                <td>
                  <Link to={`/catalogue/produits/${v.product_id}`}>{v.products.name}</Link>
                </td>
                <td>{v.size ?? '—'}</td>
                <td>
                  {v.color_hex && <span className="mm-swatch" style={{ background: v.color_hex }} aria-hidden="true" />}
                  {v.color_name ?? '—'}
                </td>
                <td>
                  <label className="mm-switch">
                    <input
                      type="checkbox"
                      role="switch"
                      checked={v.availability === 'available'}
                      onChange={(e) => toggle.mutate({ id: v.id, available: e.target.checked })}
                      aria-label={`Disponibilité de ${v.sku}`}
                    />
                    <span className="mm-switch__track" aria-hidden="true" />
                    <span className="mm-switch__label">
                      {v.availability === 'available' ? 'Disponible' : 'Indisponible'}
                    </span>
                  </label>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </>
  )
}
