import { Pill } from '../../ui/ui'
import { TemplateDialog } from './TemplateDialog'
import { BulkBar } from './BulkBar'
import { ExportMenu } from '../../ui/ExportMenu'
import { exportName } from '../../lib/exporter'
import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { Link, Navigate, useNavigate, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import {
  deleteCategory,
  deleteDraftProduct,
  listCategories,
  listProducts,
  PRODUCTS_PAGE_SIZE,
  publicUrl,
  saveCategory,
  uploadCatalogImage,
  setProductStatus,
  optionCounts,
  type Category,
  type ProductRow,
} from './api'
import { CategoryOptions } from './CategoryOptions'
import { ImageField } from './ImageField'
import { slugify, STATUS_LABELS, treeOrder, type PublicationStatus } from './helpers'
import { optionsLabel, stockByProduct } from './stockApi'

const TABS = [
  { id: 'produits', label: 'Produits' },
  { id: 'categories', label: 'Catégories' },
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
  const [statusFilter, setStatusFilter] = useState<PublicationStatus | 'all' | 'no_category'>('all')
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
  // Lot C6 : sélection pour les actions groupées (vidée quand la page ou le filtre change).
  const [checked, setChecked] = useState<{ key: string; ids: Set<string> }>({ key: '', ids: new Set() })
  const selKey = `${filterKey}|${page}`
  const selected = checked.key === selKey ? checked.ids : new Set<string>()
  const toggle = (id: string) => {
    const next = new Set(selected)
    if (next.has(id)) next.delete(id)
    else next.add(id)
    setChecked({ key: selKey, ids: next })
  }
  const rows = products.data?.rows ?? []
  const allChecked = rows.length > 0 && rows.every((p) => selected.has(p.id))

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
          onChange={(e) => setStatusFilter(e.target.value as PublicationStatus | 'all' | 'no_category')}
        >
          <option value="all">Tous les produits</option>
          <option value="published">Publiés</option>
          <option value="draft">Brouillons</option>
          <option value="archived">Archivés</option>
          <option value="no_category">Sans catégorie</option>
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
                { header: 'Couleurs et tailles', value: (p) => optionsLabel(optionCounts(p)), width: 22 },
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

      <BulkBar ids={[...selected]} onDone={() => setChecked({ key: selKey, ids: new Set() })} />

      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th className="bulk-check">
                <input
                  type="checkbox"
                  aria-label="Tout sélectionner"
                  checked={allChecked}
                  onChange={() =>
                    setChecked({ key: selKey, ids: allChecked ? new Set() : new Set(rows.map((p) => p.id)) })
                  }
                />
              </th>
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
                <td colSpan={7}>Chargement…</td>
              </tr>
            )}
            {products.data?.rows.length === 0 && (
              <tr>
                <td colSpan={7}>Aucun produit. Commencez par « Ajouter un produit ».</td>
              </tr>
            )}
            {products.data?.rows.map((p) => {
              const thumb = p.product_media[0]?.path
              return (
                <tr key={p.id}>
                  <td className="bulk-check">
                    <input
                      type="checkbox"
                      aria-label={`Sélectionner ${p.name}`}
                      checked={selected.has(p.id)}
                      onChange={() => toggle(p.id)}
                    />
                  </td>
                  <td>
                    <Link to={`/catalogue/produits/${p.id}`} className="mm-product-cell">
                      {thumb ? (
                        <img src={publicUrl(thumb)} alt="" className="mm-thumb" loading="lazy" />
                      ) : (
                        <span className="mm-thumb mm-thumb--empty" aria-hidden="true" />
                      )}
                      <span>
                        <strong>{p.name}</strong>
                        <span className="mm-muted mm-block">{optionsLabel(optionCounts(p))}</span>
                      </span>
                    </Link>
                  </td>
                  <td>
                    {p.categories?.name ??
                      (p.status === 'published' ? (
                        <Pill tone="warn" icon="warn">
                          Sans catégorie
                        </Pill>
                      ) : (
                        <span className="mm-muted">—</span>
                      ))}
                  </td>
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
                            <span className="mm-badge mm-badge--stock-reorder mm-badge--inline">stock bas</span>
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
  const [editing, setEditing] = useState<Category | { parent: Category } | 'new' | null>(null)
  const [template, setTemplate] = useState<Category | null>(null)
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
        <p className="mm-muted" style={{ flex: '1 1 300px' }}>Une catégorie en brouillon masque aux clients tous ses produits. Sans image, un type montre la photo de son article le plus vendu.</p>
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
            {treeOrder(categories.data ?? []).map(({ item: c, depth }) => (
              <tr key={c.id}>
                <td style={depth ? { paddingLeft: 16 + depth * 26 } : undefined}>
                  <strong style={depth ? { fontWeight: 500 } : undefined}>{c.name}</strong>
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
                  {depth === 0 && (
                    <button type="button" className="mm-button mm-button--ghost" onClick={() => setEditing({ parent: c })} aria-label={`Ajouter un type dans ${c.name}`}>
                      + Type
                    </button>
                  )}
                  <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(c)}>
                    Modifier
                  </button>
                  <button type="button" className="mm-button mm-button--ghost" onClick={() => setTemplate(c)} aria-label={`Choix et caractéristiques de ${c.name}`}>
                    Choix et caractéristiques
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
          category={editing === 'new' || 'parent' in editing ? null : editing}
          parent={editing !== 'new' && 'parent' in editing ? editing.parent : null}
          all={categories.data ?? []}
          onClose={() => setEditing(null)}
        />
      )}
      {template && <TemplateDialog category={template} parent={template.parent_id ? (byId.get(template.parent_id) ?? null) : null} onClose={() => setTemplate(null)} />}
    </>
  )
}

function CategoryDialog({
  category,
  parent,
  all,
  onClose,
}: {
  category: Category | null
  /** Catégorie dans laquelle on ajoute un type de produits. */
  parent: Category | null
  all: Category[]
  onClose: () => void
}) {
  const queryClient = useQueryClient()
  const [name, setName] = useState(category?.name ?? '')
  const [slug, setSlug] = useState(category?.slug ?? '')
  const [slugTouched, setSlugTouched] = useState(Boolean(category))
  const [description, setDescription] = useState(category?.description ?? '')
  const [parentId, setParentId] = useState(category?.parent_id ?? parent?.id ?? '')
  const [position, setPosition] = useState(
    category?.position ?? Math.max(0, ...all.filter((c) => c.parent_id === (parent?.id ?? null)).map((c) => c.position)) + 1,
  )
  const [status, setStatus] = useState<PublicationStatus>(category?.status ?? (parent ? 'published' : 'draft'))
  const [image, setImage] = useState(category?.image_path ?? null)
  const upload = useMutation({ mutationFn: (f: File) => uploadCatalogImage('categories', f), onSuccess: setImage })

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
        image_path: image,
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
        <h2 id="category-title">{category ? 'Modifier la catégorie' : parent ? `Nouveau type : ${parent.name}` : 'Nouvelle catégorie'}</h2>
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
            <CategoryOptions list={all} without={category?.id} />
          </select>
        </label>
        <label className="mm-field">
          <span>Description (facultatif)</span>
          <textarea maxLength={500} rows={3} value={description} onChange={(e) => setDescription(e.target.value)} />
        </label>
        <ImageField label="Image sur le site (facultatif)" path={image} busy={upload.isPending} onPick={(f) => upload.mutate(f)} onRemove={() => setImage(null)} />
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
        {(save.error ?? upload.error) && (
          <p role="alert" className="mm-banner mm-banner--error">
            {(save.error ?? upload.error)?.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={save.isPending || upload.isPending}>
            {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
          </button>
        </div>
      </form>
    </div>
  )
}
