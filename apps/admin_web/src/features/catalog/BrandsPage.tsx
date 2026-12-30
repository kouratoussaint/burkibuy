import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { type ReactNode, useState } from 'react'
import { useSession } from '../../app/session-context'
import { dateTime } from '../../ui/format'
import { Card, CardTitle, Pill } from '../../ui/ui'
import { type Brand, type BrandInput, decideBrand, deleteBrand, listBrands, publicUrl, saveBrand, uploadCatalogImage } from './api'
import { closeNames, slugify } from './helpers'
import { ImageField } from './ImageField'

type Ask = { kind: 'edit'; brand: Brand | null } | { kind: 'merge' | 'refuse' | 'delete'; brand: Brand }
const articles = (n: number) => `${n} article${n > 1 ? 's' : ''}`

/** Marques : celles que les vendeurs proposent, puis la liste où ils choisissent. Permission catalog.manage. */
export function BrandsPage() {
  const allowed = useSession().permissions.has('catalog.manage')
  const queryClient = useQueryClient()
  const brands = useQuery({ queryKey: ['catalog', 'brands'], queryFn: listBrands, enabled: allowed, refetchInterval: 60_000 })
  const [ask, setAsk] = useState<Ask | null>(null)
  const [search, setSearch] = useState('')
  const [names, setNames] = useState<Record<string, string>>({})
  const refresh = async () => {
    setAsk(null)
    await queryClient.invalidateQueries({ queryKey: ['catalog', 'brands'] })
    await queryClient.invalidateQueries({ queryKey: ['console_header'] })
  }
  const act = useMutation({ mutationFn: (run: () => Promise<void>) => run(), onSuccess: refresh })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Gérer le catalogue ».
      </p>
    )
  }
  const all = brands.data ?? []
  const pending = all.filter((b) => b.pending)
  const list = all.filter((b) => !b.pending && slugify(b.name).includes(slugify(search)))
  const known = all.filter((b) => !b.pending)
  const error = brands.error ?? (ask ? null : act.error)
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Marques</h1>
        <button type="button" className="mm-button" onClick={() => setAsk({ kind: 'edit', brand: null })}>
          + Ajouter une marque
        </button>
      </header>
      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}
      {pending.length > 0 && (
        <Card accent>
          <CardTitle icon="tag" right={<Pill tone="warn">{pending.length}</Pill>}>
            À vérifier
          </CardTitle>
          <p className="mm-muted">Les articles sont déjà en vente ; la marque s’affiche une fois acceptée.</p>
          <div className="mm-table-wrap">
            <table className="mm-table">
              <thead>
                <tr>
                  <th>Marque proposée</th>
                  <th>Boutique</th>
                  <th>Articles</th>
                  <th>Reçue</th>
                  <th aria-label="Actions" />
                </tr>
              </thead>
              <tbody>
                {pending.map((b) => {
                  const near = closeNames(b.name, known)
                  const name = names[b.id] ?? b.name
                  return (
                    <tr key={b.id}>
                      <td>
                        <input className="mm-input" maxLength={60} aria-label={`Nom de ${b.name}`} value={name} onChange={(e) => setNames({ ...names, [b.id]: e.target.value })} />
                        {near.length > 0 && <span className="mm-muted mm-block">Proche de {near.map((n) => n.name).join(', ')}</span>}
                      </td>
                      <td>{b.shop ?? '—'}</td>
                      <td className="mm-num">{b.products}</td>
                      <td>{dateTime(b.created_at)}</td>
                      <td className="mm-actions">
                        <button type="button" className="mm-button" disabled={act.isPending || !name.trim()} aria-label={`Accepter ${b.name}`} onClick={() => act.mutate(() => decideBrand(b.id, 'accept', { name: name.trim() }))}>
                          Accepter
                        </button>
                        <button type="button" className="mm-button mm-button--secondary" aria-label={`Réunir ${b.name}`} onClick={() => setAsk({ kind: 'merge', brand: b })}>
                          Réunir…
                        </button>
                        <button type="button" className="mm-button mm-button--ghost" aria-label={`Refuser ${b.name}`} onClick={() => setAsk({ kind: 'refuse', brand: b })}>
                          Refuser
                        </button>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        </Card>
      )}
      <div className="mm-tile mm-toolbar is-pinned">
        <input type="search" className="mm-input" aria-label="Chercher une marque" placeholder="Chercher une marque" value={search} onChange={(e) => setSearch(e.target.value)} />
        <span className="mm-spacer" />
        <p className="mm-muted">Une marque sans article n’apparaît pas sur le site.</p>
      </div>
      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Marque</th>
              <th>Articles</th>
              <th>Ordre</th>
              <th>Sur le site</th>
              <th aria-label="Actions" />
            </tr>
          </thead>
          <tbody>
            {brands.isSuccess && list.length === 0 && (
              <tr>
                <td colSpan={5}>{search ? 'Aucune marque trouvée.' : 'Aucune marque pour le moment.'}</td>
              </tr>
            )}
            {list.map((b) => (
              <tr key={b.id}>
                <td>
                  <span className="mm-row">
                    {b.logo_path && <img src={publicUrl(b.logo_path)} alt="" width={40} height={40} style={{ objectFit: 'contain' }} />}
                    <strong>{b.name}</strong>
                  </span>
                </td>
                <td className="mm-num">{b.products}</td>
                <td className="mm-num">{b.position}</td>
                <td>
                  <label className="mm-switch">
                    <input
                      type="checkbox"
                      role="switch"
                      checked={b.status === 'published'}
                      disabled={act.isPending}
                      aria-label={`Afficher ${b.name}`}
                      onChange={() => act.mutate(() => saveBrand({ ...input(b), status: b.status === 'published' ? 'draft' : 'published' }))}
                    />
                    <span className="mm-switch__track" aria-hidden="true" />
                    <span className="mm-switch__label">{b.status === 'published' ? 'Visible' : 'Cachée'}</span>
                  </label>
                </td>
                <td className="mm-actions">
                  <button type="button" className="mm-button mm-button--secondary" aria-label={`Modifier ${b.name}`} onClick={() => setAsk({ kind: 'edit', brand: b })}>
                    Modifier
                  </button>
                  <button type="button" className="mm-button mm-button--ghost" aria-label={`Réunir ${b.name}`} onClick={() => setAsk({ kind: 'merge', brand: b })}>
                    Réunir…
                  </button>
                  <button type="button" className="mm-button mm-button--ghost" aria-label={`Supprimer ${b.name}`} onClick={() => setAsk({ kind: 'delete', brand: b })}>
                    Supprimer
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {ask?.kind === 'edit' && <EditDialog brand={ask.brand} busy={act.isPending} error={act.error} onClose={() => setAsk(null)} onSave={(v) => act.mutate(() => saveBrand(v))} />}
      {ask?.kind === 'merge' && (
        <MergeDialog
          brand={ask.brand}
          others={known.filter((b) => b.id !== ask.brand.id)}
          busy={act.isPending}
          error={act.error}
          onClose={() => setAsk(null)}
          onSave={(into) => act.mutate(() => decideBrand(ask.brand.id, 'merge', { into }))}
        />
      )}
      {ask?.kind === 'refuse' && (
        <RefuseDialog brand={ask.brand} busy={act.isPending} error={act.error} onClose={() => setAsk(null)} onSave={(reason) => act.mutate(() => decideBrand(ask.brand.id, 'refuse', { reason }))} />
      )}
      {ask?.kind === 'delete' && (
        <Dialog title={`Supprimer ${ask.brand.name} ?`} action="Supprimer" busy={act.isPending} error={act.error} onClose={() => setAsk(null)} onSubmit={() => act.mutate(() => deleteBrand(ask.brand.id))}>
          <p>{ask.brand.products > 0 ? `${articles(ask.brand.products)} n’auront plus de marque. Pour les garder, réunissez-la avec une autre.` : 'Aucun article ne l’utilise.'}</p>
        </Dialog>
      )}
    </section>
  )
}
const input = (b: Brand): BrandInput => ({ id: b.id, name: b.name, slug: b.slug, logo_path: b.logo_path, position: b.position, status: b.status })

function Dialog({ title, action, busy, error, onSubmit, onClose, children }: { title: string; action: string; busy: boolean; error: Error | null; onSubmit: () => void; onClose: () => void; children: ReactNode }) {
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-label={title}
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          onSubmit()
        }}
      >
        <h2>{title}</h2>
        {children}
        {error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={busy}>
            {busy ? 'Un instant…' : action}
          </button>
        </div>
      </form>
    </div>
  )
}

function EditDialog({ brand, busy, error, onSave, onClose }: { brand: Brand | null; busy: boolean; error: Error | null; onSave: (b: BrandInput) => void; onClose: () => void }) {
  const [name, setName] = useState(brand?.name ?? '')
  const [logo, setLogo] = useState(brand?.logo_path ?? null)
  const [position, setPosition] = useState(brand?.position ?? 0)
  const upload = useMutation({ mutationFn: (f: File) => uploadCatalogImage('marques', f, 400), onSuccess: setLogo })
  return (
    <Dialog
      title={brand ? 'Modifier la marque' : 'Nouvelle marque'}
      action="Enregistrer"
      busy={busy || upload.isPending}
      error={upload.error ?? error}
      onClose={onClose}
      onSubmit={() =>
        onSave({
          ...(brand ? { id: brand.id } : {}),
          name: name.trim(),
          slug: brand?.slug ?? (slugify(name) || `marque-${crypto.randomUUID().slice(0, 6)}`),
          logo_path: logo,
          position,
          status: brand?.status ?? 'published',
        })
      }
    >
      <label className="mm-field">
        <span>Nom</span>
        <input required maxLength={60} value={name} onChange={(e) => setName(e.target.value)} />
      </label>
      <ImageField label="Logo (facultatif)" path={logo} busy={upload.isPending} onPick={(f) => upload.mutate(f)} onRemove={() => setLogo(null)} />
      <label className="mm-field">
        <span>Ordre d’affichage</span>
        <input type="number" value={position} onChange={(e) => setPosition(Number(e.target.value) || 0)} />
      </label>
      <p className="mm-muted">Même ordre : la marque qui a le plus d’articles passe devant.</p>
    </Dialog>
  )
}

function MergeDialog({ brand, others, busy, error, onSave, onClose }: { brand: Brand; others: Brand[]; busy: boolean; error: Error | null; onSave: (into: string) => void; onClose: () => void }) {
  const near = closeNames(brand.name, others)
  const [into, setInto] = useState(near[0]?.id ?? '')
  return (
    <Dialog title={`Réunir ${brand.name}`} action="Réunir" busy={busy} error={error} onClose={onClose} onSubmit={() => onSave(into)}>
      <p>
        {brand.products > 0 ? `${articles(brand.products)} ${brand.products > 1 ? 'passent' : 'passe'} à la marque choisie` : 'La marque choisie reste'}, et « {brand.name} » disparaît.
      </p>
      <label className="mm-field">
        <span>Marque à garder</span>
        <select required className="mm-input" value={into} onChange={(e) => setInto(e.target.value)}>
          <option value="">Choisir…</option>
          {others.map((b) => (
            <option key={b.id} value={b.id}>
              {b.name}
            </option>
          ))}
        </select>
      </label>
    </Dialog>
  )
}

function RefuseDialog({ brand, busy, error, onSave, onClose }: { brand: Brand; busy: boolean; error: Error | null; onSave: (reason: string) => void; onClose: () => void }) {
  const [reason, setReason] = useState('')
  return (
    <Dialog title={`Refuser ${brand.name} ?`} action="Refuser" busy={busy} error={error} onClose={onClose} onSubmit={() => onSave(reason.trim())}>
      <p>Le vendeur reçoit ce motif. Ses articles restent en vente, sans marque.</p>
      <label className="mm-field">
        <span>Motif</span>
        <textarea required rows={3} maxLength={300} placeholder="Ex. Ce n’est pas une marque." value={reason} onChange={(e) => setReason(e.target.value)} />
      </label>
    </Dialog>
  )
}
