import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { listProductOptions } from '../catalog/api'
import { slugify, STATUS_LABELS } from '../catalog/helpers'
import {
  deleteCollection,
  deleteTemplate,
  listCollections,
  listTemplates,
  orderButtons,
  publishTemplate,
  saveCollection,
  saveTemplate,
  setTemplateStatus,
  type Collection,
  type Template,
  type TemplateStatus,
} from './templatesApi'

/**
 * Modèles prédéfinis (lot 4.6) : collections (« Nos collections »), modèles et réglage D12,
 * publication de versions immuables. Le dessin se conçoit dans l'atelier Android.
 */
export function TemplatesSection() {
  const { permissions } = useSession()
  const canPublish = permissions.has('templates.publish')
  const queryClient = useQueryClient()
  const collections = useQuery({ queryKey: ['template-collections'], queryFn: listCollections })
  const templates = useQuery({ queryKey: ['templates'], queryFn: listTemplates })
  const [editingCollection, setEditingCollection] = useState<Collection | 'new' | null>(null)
  const [editingTemplate, setEditingTemplate] = useState<Template | 'new' | null>(null)
  const [notice, setNotice] = useState<string | null>(null)
  const invalidate = () =>
    Promise.all([
      queryClient.invalidateQueries({ queryKey: ['templates'] }),
      queryClient.invalidateQueries({ queryKey: ['template-collections'] }),
    ])

  const publish = useMutation({
    mutationFn: (t: Template) => publishTemplate(t.id),
    onSuccess: async (n, t) => {
      setNotice(`Version ${n} de « ${t.name} » publiée.`)
      await invalidate()
    },
  })
  const status = useMutation({
    mutationFn: ({ id, s }: { id: string; s: TemplateStatus }) => setTemplateStatus(id, s),
    onSuccess: invalidate,
  })
  const remove = useMutation({
    mutationFn: async (t: Template) => {
      if (!(await deleteTemplate(t.id))) throw new Error('Un modèle déjà publié s’archive.')
    },
    onSuccess: invalidate,
  })
  const removeCollection = useMutation({ mutationFn: (c: Collection) => deleteCollection(c.id), onSuccess: invalidate })
  const error = collections.error ?? templates.error ?? publish.error ?? status.error ?? remove.error ?? removeCollection.error
  const collectionName = (id: string | null) => collections.data?.find((c) => c.id === id)?.name ?? '—'

  return (
    <>
      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}
      {notice && (
        <p role="status" className="mm-banner mm-banner--success">
          {notice}
        </p>
      )}

      <div className="mm-tile mm-stack">
        <div className="mm-row">
          <h2 className="mm-tile__title">Collections</h2>
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditingCollection('new')}>
            + Nouvelle collection
          </button>
        </div>
        <p className="mm-muted">Seules les collections publiées apparaissent dans « Nos collections » de l’application.</p>
        <div className="mm-wrap">
          {collections.data?.length === 0 && <span className="mm-muted">Aucune collection.</span>}
          {collections.data?.map((c) => (
            <span key={c.id} className="mm-badge mm-badge--inline">
              <button type="button" className="mm-link" onClick={() => setEditingCollection(c)}>
                {c.name}
              </button>{' '}
              · {STATUS_LABELS[c.status]}
            </span>
          ))}
        </div>
      </div>

      <div className="mm-row">
        <p className="mm-muted">
          Le dessin (textes, formes, éléments figés pour le client) se conçoit dans l’atelier de l’application Android :
          Administration → Personnalisation → Modèles prédéfinis.
        </p>
        <span className="mm-spacer" />
        <button type="button" className="mm-button" onClick={() => setEditingTemplate('new')}>
          + Nouveau modèle
        </button>
      </div>
      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Modèle</th>
              <th>Produit</th>
              <th>Collection</th>
              <th>Boutons client (D12)</th>
              <th>Statut</th>
              <th aria-label="Actions" />
            </tr>
          </thead>
          <tbody>
            {templates.data?.length === 0 && (
              <tr>
                <td colSpan={6}>Aucun modèle.</td>
              </tr>
            )}
            {templates.data?.map((t) => (
              <tr key={t.id}>
                <td>
                  <strong>{t.name}</strong>
                  <span className="mm-muted mm-block">
                    {t.code}
                    {t.has_draft ? '' : ' · pas encore dessiné'}
                  </span>
                </td>
                <td>{t.products?.name ?? '—'}</td>
                <td>{collectionName(t.collection_id)}</td>
                <td>{orderButtons(t.customizable)}</td>
                <td>
                  <span className={`mm-badge mm-badge--${t.status}`}>{STATUS_LABELS[t.status]}</span>
                  {t.current && <span className="mm-muted mm-block">version {t.current.version_no}</span>}
                </td>
                <td className="mm-actions">
                  <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditingTemplate(t)}>
                    Modifier
                  </button>
                  {canPublish && t.has_draft && (
                    <button
                      type="button"
                      className="mm-button mm-button--ghost"
                      disabled={publish.isPending}
                      onClick={() => {
                        if (window.confirm(`Publier une nouvelle version de « ${t.name} » ? Les créations déjà faites gardent leur version.`))
                          publish.mutate(t)
                      }}
                    >
                      Publier le brouillon
                    </button>
                  )}
                  {t.status === 'published' && (
                    <button type="button" className="mm-button mm-button--ghost" onClick={() => status.mutate({ id: t.id, s: 'archived' })}>
                      Archiver
                    </button>
                  )}
                  {t.status === 'archived' && t.current && canPublish && (
                    <button type="button" className="mm-button mm-button--ghost" onClick={() => status.mutate({ id: t.id, s: 'published' })}>
                      Publier à nouveau
                    </button>
                  )}
                  {!t.current && (
                    <button
                      type="button"
                      className="mm-button mm-button--ghost"
                      onClick={() => {
                        if (window.confirm(`Supprimer le modèle « ${t.name} » ?`)) remove.mutate(t)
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

      {editingCollection && (
        <CollectionDialog
          collection={editingCollection === 'new' ? null : editingCollection}
          onDelete={(c) => {
            if (window.confirm(`Supprimer la collection « ${c.name} » ? Ses modèles restent, sans collection.`)) {
              removeCollection.mutate(c)
              setEditingCollection(null)
            }
          }}
          onClose={() => setEditingCollection(null)}
        />
      )}
      {editingTemplate && (
        <TemplateDialog
          template={editingTemplate === 'new' ? null : editingTemplate}
          collections={collections.data ?? []}
          onClose={() => setEditingTemplate(null)}
        />
      )}
    </>
  )
}

function CollectionDialog(props: { collection: Collection | null; onClose: () => void; onDelete: (c: Collection) => void }) {
  const { collection, onClose } = props
  const queryClient = useQueryClient()
  const [name, setName] = useState(collection?.name ?? '')
  const [description, setDescription] = useState(collection?.description ?? '')
  const [status, setStatus] = useState<TemplateStatus>(collection?.status ?? 'draft')
  const save = useMutation({
    mutationFn: () =>
      saveCollection({
        id: collection?.id,
        name: name.trim(),
        description: description.trim() || null,
        status,
        position: collection?.position ?? 0,
      }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['template-collections'] })
      onClose()
    },
  })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="collection-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          if (name.trim()) save.mutate()
        }}
      >
        <h2 id="collection-title">{collection ? 'Collection' : 'Nouvelle collection'}</h2>
        <label className="mm-field">
          <span>Nom</span>
          <input required maxLength={60} placeholder="Ex. Africa Style" value={name} onChange={(e) => setName(e.target.value)} />
        </label>
        <label className="mm-field">
          <span>Description (facultatif)</span>
          <textarea maxLength={300} rows={2} value={description} onChange={(e) => setDescription(e.target.value)} />
        </label>
        <label className="mm-field">
          <span>Statut</span>
          <select className="mm-input" value={status} onChange={(e) => setStatus(e.target.value as TemplateStatus)}>
            {(['draft', 'published', 'archived'] as const).map((s) => (
              <option key={s} value={s}>
                {STATUS_LABELS[s]}
              </option>
            ))}
          </select>
        </label>
        {save.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {save.error.message}
          </p>
        )}
        <div className="mm-row">
          {collection && (
            <button type="button" className="mm-button mm-button--ghost" onClick={() => props.onDelete(collection)}>
              Supprimer
            </button>
          )}
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--secondary" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={save.isPending}>
            Enregistrer
          </button>
        </div>
      </form>
    </div>
  )
}

function TemplateDialog(props: { template: Template | null; collections: Collection[]; onClose: () => void }) {
  const { template, onClose } = props
  const queryClient = useQueryClient()
  const products = useQuery({ queryKey: ['catalog', 'product-options'], queryFn: listProductOptions })
  const [productId, setProductId] = useState(template?.product_id ?? '')
  const [name, setName] = useState(template?.name ?? '')
  const [code, setCode] = useState(template?.code ?? '')
  const [codeTouched, setCodeTouched] = useState(Boolean(template))
  const [collectionId, setCollectionId] = useState(template?.collection_id ?? '')
  const [description, setDescription] = useState(template?.description ?? '')
  const [customizable, setCustomizable] = useState(template?.customizable ?? true)
  const save = useMutation({
    mutationFn: () =>
      saveTemplate({
        id: template?.id,
        product_id: productId,
        code,
        name: name.trim(),
        collection_id: collectionId || null,
        description: description.trim() || null,
        customizable,
      }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['templates'] })
      onClose()
    },
  })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="template-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          if (productId && name.trim() && code) save.mutate()
        }}
      >
        <h2 id="template-title">{template ? 'Informations du modèle' : 'Nouveau modèle'}</h2>
        <label className="mm-field">
          <span>Produit</span>
          <select
            className="mm-input"
            required
            disabled={Boolean(template)}
            value={productId}
            onChange={(e) => setProductId(e.target.value)}
          >
            <option value="">Choisir un produit…</option>
            {(products.data ?? [])
              .filter((p) => p.status !== 'archived' || p.id === productId)
              .map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name}
                </option>
              ))}
          </select>
        </label>
        <div className="mm-grid-2">
          <label className="mm-field">
            <span>Nom</span>
            <input
              required
              maxLength={80}
              placeholder="Ex. Drapeau et prénom"
              value={name}
              onChange={(e) => {
                setName(e.target.value)
                if (!codeTouched) setCode(slugify(e.target.value).slice(0, 60))
              }}
            />
          </label>
          <label className="mm-field">
            <span>Code</span>
            <input
              required
              pattern="[a-z0-9][a-z0-9-]{1,59}"
              disabled={Boolean(template)}
              value={code}
              onChange={(e) => {
                setCodeTouched(true)
                setCode(e.target.value)
              }}
            />
          </label>
        </div>
        <label className="mm-field">
          <span>Collection</span>
          <select className="mm-input" value={collectionId} onChange={(e) => setCollectionId(e.target.value)}>
            <option value="">Aucune</option>
            {props.collections.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
        <label className="mm-field">
          <span>Description (facultatif)</span>
          <textarea maxLength={500} rows={2} value={description} onChange={(e) => setDescription(e.target.value)} />
        </label>
        <label className="mm-checkbox">
          <input type="checkbox" checked={customizable} onChange={(e) => setCustomizable(e.target.checked)} />
          <span>
            Personnalisable par le client — boutons proposés : {orderButtons(customizable)}
          </span>
        </label>
        {save.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {save.error.message}
          </p>
        )}
        <div className="mm-row">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--secondary" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={save.isPending}>
            Enregistrer
          </button>
        </div>
      </form>
    </div>
  )
}
