import { RichText, RichTextEditor } from '../../ui/RichText'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import {
  type Banner,
  type BannerInput,
  deleteBanner,
  fetchBanners,
  LINK_LABELS,
  saveBanner,
  uploadBannerImage,
} from './v2Api'
import { SearchTrendsCard } from './SearchTrendsCard'

const EMPTY: BannerInput = {
  title: '',
  subtitle: null,
  image_path: null,
  background: '#FF7A00',
  link_kind: 'promo',
  link_value: null,
  ends_at: null,
  position: 0,
  active: true,
}

/** Accueil et bannières (lot 10.8) : bannières de l'accueil de l'application. */
export function BannersPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('catalog.manage')
  const queryClient = useQueryClient()
  const [editing, setEditing] = useState<{ id?: string; input: BannerInput } | null>(null)
  const banners = useQuery({ queryKey: ['banners'], queryFn: fetchBanners, enabled: allowed })
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['banners'] })
  const save = useMutation({
    mutationFn: (v: { id?: string; input: BannerInput }) => saveBanner(v.input, v.id),
    onSuccess: () => {
      setEditing(null)
      return refresh()
    },
  })
  const remove = useMutation({ mutationFn: deleteBanner, onSuccess: refresh })
  const upload = useMutation({
    mutationFn: uploadBannerImage,
    onSuccess: (path) => editing && setEditing({ ...editing, input: { ...editing.input, image_path: path } }),
  })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Gérer le catalogue ».
      </p>
    )
  }
  const toInput = (b: Banner): BannerInput => {
    const { id: _id, ...rest } = b
    return rest
  }
  const error = banners.error ?? save.error ?? remove.error ?? upload.error
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Accueil et bannières</h1>
        <button
          type="button"
          className="mm-button"
          onClick={() => setEditing({ input: { ...EMPTY, position: (banners.data?.length ?? 0) + 1 } })}
        >
          Nouvelle bannière
        </button>
      </header>
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      {banners.data?.length === 0 && (
        <p className="mm-muted">Aucune bannière : l’accueil commence par les garanties.</p>
      )}
      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Ordre</th>
              <th>Titre</th>
              <th>Lien</th>
              <th>Fin</th>
              <th>Affichée</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            {banners.data?.map((b) => (
              <tr key={b.id}>
                <td className="mm-num">{b.position}</td>
                <td>
                  <strong>{b.title}</strong>
                  {b.subtitle && <RichText source={b.subtitle} className="mm-muted" />}
                </td>
                <td>{LINK_LABELS[b.link_kind]}</td>
                <td>{b.ends_at ? new Date(b.ends_at).toLocaleDateString('fr-FR') : '—'}</td>
                <td>
                  <input
                    type="checkbox"
                    className="mm-checkbox"
                    aria-label={`Afficher ${b.title}`}
                    checked={b.active}
                    onChange={(e) => save.mutate({ id: b.id, input: { ...toInput(b), active: e.target.checked } })}
                  />
                </td>
                <td className="mm-row">
                  <button
                    type="button"
                    className="mm-button mm-button--secondary"
                    onClick={() => setEditing({ id: b.id, input: toInput(b) })}
                  >
                    Modifier
                  </button>
                  <button type="button" className="mm-button mm-button--ghost" onClick={() => remove.mutate(b.id)}>
                    Supprimer
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {editing && (
        <div className="mm-dialog-backdrop">
          <form
            className="mm-dialog mm-stack"
            aria-label="Bannière"
            onSubmit={(e) => {
              e.preventDefault()
              save.mutate(editing)
            }}
          >
            <h2>{editing.id ? 'Modifier la bannière' : 'Nouvelle bannière'}</h2>
            <label className="mm-field">
              Titre
              <input
                className="mm-input"
                required
                maxLength={60}
                value={editing.input.title}
                onChange={(e) => setEditing({ ...editing, input: { ...editing.input, title: e.target.value } })}
              />
            </label>
            <RichTextEditor
              label="Sous-titre"
              maxLength={120}
              rows={2}
              value={editing.input.subtitle ?? ''}
              onChange={(v) => setEditing({ ...editing, input: { ...editing.input, subtitle: v || null } })}
            />
            <label className="mm-field">
              Lien
              <select
                className="mm-select"
                value={editing.input.link_kind}
                onChange={(e) =>
                  setEditing({
                    ...editing,
                    input: {
                      ...editing.input,
                      link_kind: e.target.value as BannerInput['link_kind'],
                      link_value: null,
                    },
                  })
                }
              >
                {Object.entries(LINK_LABELS).map(([k, l]) => (
                  <option key={k} value={k}>
                    {l}
                  </option>
                ))}
              </select>
            </label>
            {(editing.input.link_kind === 'category' || editing.input.link_kind === 'product') && (
              <label className="mm-field">
                Identifiant de la {editing.input.link_kind === 'category' ? 'catégorie' : 'fiche article'}
                <input
                  className="mm-input"
                  required
                  value={editing.input.link_value ?? ''}
                  onChange={(e) =>
                    setEditing({ ...editing, input: { ...editing.input, link_value: e.target.value || null } })
                  }
                />
              </label>
            )}
            <label className="mm-field">
              Image (facultative)
              <input
                type="file"
                accept="image/png,image/jpeg"
                onChange={(e) => e.target.files?.[0] && upload.mutate(e.target.files[0])}
              />
            </label>
            {editing.input.image_path && <span className="mm-muted">Image : {editing.input.image_path}</span>}
            <div className="mm-row">
              <button type="submit" className="mm-button" disabled={save.isPending || upload.isPending}>
                Enregistrer
              </button>
              <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(null)}>
                Annuler
              </button>
            </div>
          </form>
        </div>
      )}
      <SearchTrendsCard />
    </section>
  )
}
