import { Pill } from '../../ui/ui'
import { TemplateDialog } from './TemplateDialog'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Navigate, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import {
  deleteCategory,
  listCategories,
  listProducts,
  saveCategory,
  uploadCatalogImage,
  type Category,
} from './api'
import { CategoryOptions } from './CategoryOptions'
import { ImageField } from './ImageField'
import { ProductsTab } from './ProductsTab'
import { slugify, treeOrder, type PublicationStatus } from './helpers'

const TABS = [
  { id: 'produits', label: 'Articles' },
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
    queryFn: () => listProducts({ limit: 1 }),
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
        <h1>Articles</h1>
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
                    <Pill tone="mute">Archivée</Pill>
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
