import { useSearchParams } from 'react-router'
import { QuestionInbox } from '../questions/QuestionInbox'
import { fold } from '../../lib/fold'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../peek/QuickPeek'
import { useMemo, useState } from 'react'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { ConfirmDialog, DataList, type FilterValue, IconAction, ListBar, SelectionBar } from '../../ui/list/List'
import { facet, groupRows } from '../../ui/list/spec'
import { useSelection } from '../../ui/list/useSelection'
import { LoadError } from '../../ui/LoadError'
import { Chip, Pill } from '../../ui/ui'
import { useSession } from '../../app/session-context'
import { PeekLinks } from '../peek/Peek'
import { publicUrl } from '../catalog/api'
import '../../ui/list/window.css'
import { ReviewPhotos } from './ReviewPhotos'
import { getReviewStats, listReviews, replyToReview, type Review, type ReviewStatus, setReviewVisibility, stars } from './reviewsApi'
import { dateTime } from '../../ui/format'

type View = ReviewStatus | 'low' | null
const FILTERS: { value: View; label: string; count?: 'total' | 'unanswered' | 'with_photos' | 'low' | 'hidden' }[] = [
  { value: null, label: 'Tous', count: 'total' },
  { value: 'unanswered', label: 'Sans réponse', count: 'unanswered' },
  { value: 'answered', label: 'Avec réponse' },
  { value: 'photos', label: 'Avec photos', count: 'with_photos' },
  { value: 'low', label: 'Notes basses', count: 'low' },
  { value: 'hidden', label: 'Masqués', count: 'hidden' },
]

const GROUPS = [
  { id: 'shop', label: 'Boutique' },
  { id: 'product', label: 'Article' },
  { id: 'rating', label: 'Note' },
  { id: 'none', label: 'Aucun' },
] as const
const SORTS = [
  { id: 'recent', label: 'Plus récents' },
  { id: 'worst', label: 'Notes les plus basses' },
  { id: 'best', label: 'Notes les plus hautes' },
] as const
const shopOf = (r: Review) => ({ id: r.shop?.id ?? '', label: r.shop?.name ?? 'BurkiBuy' })
const GROUP_BY: Record<string, ((r: Review) => { id: string; label: string }) | null> = {
  shop: shopOf,
  product: (r) => ({ id: r.product_id, label: r.product_name }),
  rating: (r) => ({ id: String(r.rating), label: `${r.rating} sur 5` }),
  none: null,
}
const idOf = (r: Review) => r.id
const plural = (n: number) => `${n} avis`
const NONE: Review[] = []

/** Modération des avis clients (lot 7.3) : par boutique, tris, filtres et sélection (lot 2). */
export function ReviewsAdminPage() {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const [params, setParams] = useSearchParams()
  const questions = params.get('vue') === 'questions'
  const allowed = permissions.has('catalog.manage')
  const [status, setStatus] = useState<View>(null)
  const [hiding, setHiding] = useState<string | null>(null)
  const [reason, setReason] = useState('')
  const [message, setMessage] = useState<string | null>(null)
  const [replying, setReplying] = useState<{ id: string; text: string } | null>(null)
  const reply = useMutation({
    mutationFn: (v: { id: string; text: string }) => replyToReview(v.id, v.text),
    onSuccess: (_, v) => {
      setReplying(null)
      setMessage(v.text.trim() ? 'Réponse publiée sous l’avis.' : 'Réponse supprimée.')
      return queryClient.invalidateQueries({ queryKey: ['reviews'] })
    },
  })
  const reviews = useQuery({ queryKey: ['reviews', status], queryFn: () => listReviews(status === 'low' ? null : status), enabled: allowed })
  const stats = useQuery({ queryKey: ['reviews', 'stats'], queryFn: getReviewStats, enabled: allowed })
  const visibility = useMutation({
    mutationFn: (v: { review: Review; visible: boolean; reason?: string }) =>
      setReviewVisibility(v.review.id, v.visible, v.reason),
    onSuccess: (_, v) => {
      setHiding(null)
      setReason('')
      setMessage(v.visible ? 'Avis remis en ligne.' : 'Avis masqué.')
      return queryClient.invalidateQueries({ queryKey: ['reviews'] })
    },
  })

  const all = useMemo(() => (status === 'low' ? reviews.data?.filter((r) => r.rating <= 2) : reviews.data) ?? NONE, [reviews.data, status])
  const [search, setSearch] = useState('')
  const [group, setGroup] = useState('shop')
  const [sort, setSort] = useState('recent')
  const [chosen, setChosen] = useState<FilterValue>({})
  const [hidingMany, setHidingMany] = useState(false)
  const rows = useMemo(() => {
    const text = fold(search.trim())
    const list = all.filter(
      (r) =>
        (!text || fold(`${r.product_name} ${r.author} ${r.order_number} ${r.comment ?? ''}`).includes(text)) &&
        (!chosen['shop']?.length || chosen['shop'].includes(shopOf(r).id)) &&
        (!chosen['rating']?.length || chosen['rating'].includes(String(r.rating))),
    )
    if (sort === 'worst') list.sort((a, b) => a.rating - b.rating)
    if (sort === 'best') list.sort((a, b) => b.rating - a.rating)
    return list
  }, [all, search, chosen, sort])
  const groups = useMemo(() => groupRows(rows, GROUP_BY[group] ?? null), [rows, group])
  const sel = useSelection(rows, idOf)
  const hidden = sel.picked.filter((r) => r.status === 'hidden')
  const online = sel.picked.filter((r) => r.status === 'visible')
  const bulk = useMutation({
    mutationFn: async (v: { list: Review[]; visible: boolean }) => {
      for (const r of v.list) await setReviewVisibility(r.id, v.visible, v.visible ? undefined : reason.trim())
      return v.list.length
    },
    onSuccess: (n, v) => {
      setHidingMany(false)
      setReason('')
      sel.clear()
      setMessage(v.visible ? `${n} avis remis en ligne.` : `${n} avis masqué${n > 1 ? 's' : ''}.`)
    },
    // Même interrompue, une partie a pu être faite : la liste se relit.
    onSettled: () => queryClient.invalidateQueries({ queryKey: ['reviews'] }),
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        La modération des avis demande la permission « Gérer le catalogue ».
      </p>
    )
  }
  const tabs = (
    <div className="qa-tabs" role="group" aria-label="Avis ou questions">
      <button type="button" aria-pressed={!questions} onClick={() => setParams({})}>
        Avis
      </button>
      <button type="button" aria-pressed={questions} onClick={() => setParams({ vue: 'questions' })}>
        Questions
      </button>
    </div>
  )
  if (questions) {
    return (
      <section className="v3-page ls-page">
        <h1 className="v3-sr">Questions des clients</h1>
        {tabs}
        <QuestionInbox team />
      </section>
    )
  }
  const bulkError = bulk.error
  const spec = (list: Review[]): ExportSpec<Review> => ({
    title: 'Avis clients',
    subtitle: plural(list.length),
    filename: exportName('avis'),
    rows: list,
    columns: [
      { header: 'Date', value: (r) => dateTime(r.created_at), width: 16 },
      { header: 'Boutique', value: (r) => shopOf(r).label, width: 18 },
      { header: 'Article', value: (r) => r.product_name, width: 26 },
      { header: 'Note sur 5', value: (r) => r.rating, width: 10 },
      { header: 'Client', value: (r) => (r.anonymous ? `${r.author} (anonyme sur le site)` : r.author), width: 22 },
      { header: 'Avis', value: (r) => r.comment ?? '', width: 40 },
      { header: 'Réponse', value: (r) => r.reply ?? '', width: 30 },
      { header: 'État', value: (r) => (r.status === 'hidden' ? `Masqué : ${r.hidden_reason ?? ''}` : 'En ligne'), width: 14 },
    ],
  })
  return (
    <section className="v3-page ls-page">
      <h1 className="v3-sr">Avis clients</h1>
      {tabs}
      {stats.data && stats.data.total > 0 && (
        <section className="v3-card rv-top" aria-label="Résumé des avis">
          <div className="rv-top__avg">
            <b>{(stats.data.average ?? 0).toLocaleString('fr-FR')}</b>
            <span className="ls-stars" aria-hidden="true">
              {stars(Math.round(stats.data.average ?? 0))}
            </span>
            <br />
            {stats.data.total} avis
          </div>
          <div className="rv-bars">
            {[5, 4, 3, 2, 1].map((n) => {
              const c = stats.data.by_rating[n] ?? 0
              return (
                <div key={n} role="img" aria-label={`${n} sur 5 : ${c} avis`}>
                  <span>{n}</span>
                  <i>
                    <span style={{ width: `${(100 * c) / Math.max(1, ...Object.values(stats.data.by_rating))}%` }} />
                  </i>
                  <span>{c}</span>
                </div>
              )
            })}
          </div>
          <span className="v3-grow" />
          {(
            [
              ['unanswered', 'sans réponse'],
              ['low', stats.data.low > 1 ? 'notes basses' : 'note basse'],
              ['hidden', stats.data.hidden > 1 ? 'masqués' : 'masqué'],
            ] as const
          ).map(([k, l]) => (
            <div key={k} className="rv-top__n">
              <b>{stats.data[k]}</b>
              {l}
            </div>
          ))}
        </section>
      )}
      <div className="ls-top" role="group" aria-label="Filtrer les avis">
        {FILTERS.map((f) => (
          <Chip
            key={f.label}
            active={status === f.value}
            count={f.count && stats.data?.[f.count]}
            onClick={() => {
              setStatus(f.value)
              sel.clear()
            }}
          >
            {f.label}
          </Chip>
        ))}
        <span className="v3-grow" />
        <ExportMenu compact load={() => spec(rows)} />
      </div>
      <ListBar
        search={{ placeholder: 'Article, client, commande ou mot de l’avis', value: search, onChange: setSearch }}
        group={{ value: group, options: GROUPS, onChange: setGroup }}
        sort={{ value: sort, options: SORTS, onChange: setSort }}
        filters={{
          value: chosen,
          onChange: setChosen,
          sections: [
            { id: 'shop', label: 'Boutique', options: facet(all, shopOf) },
            { id: 'rating', label: 'Note', options: [5, 4, 3, 2, 1].map((n) => ({ id: String(n), label: `${n} sur 5`, count: all.filter((r) => r.rating === n).length })) },
          ],
        }}
        total={reviews.data && plural(rows.length)}
        result={`Voir ${plural(rows.length)}`}
        onSelectAll={rows.length ? sel.toggleAll : undefined}
      />
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {(visibility.error ?? reply.error) && (
        <p className="mm-banner mm-banner--error" role="alert">
          {(visibility.error ?? reply.error)!.message}
        </p>
      )}
      {reviews.isError && <LoadError error={reviews.error} retry={() => void reviews.refetch()} what="les avis" />}
      {reviews.isPending && <p className="ls-empty">Chargement…</p>}
      {reviews.data && rows.length === 0 && <p className="ls-empty">Aucun avis.</p>}
      <DataList
        label="Avis"
        groups={groups}
        grouped={group !== 'none'}
        expandAll={Boolean(search.trim())}
        idOf={idOf}
        nameOf={(r) => `l’avis de ${r.author} sur ${r.product_name}`}
        selection={sel}
        groupInfo={(g) => ({
          count: plural(g.rows.length),
          total: `${(g.rows.reduce((a, r) => a + r.rating, 0) / g.rows.length).toLocaleString('fr-FR', { maximumFractionDigits: 1 })} sur 5`,
        })}
        columns={[
          {
            id: 'review',
            head: 'Avis',
            width: 'minmax(0, 1fr)',
            cell: (r) => (
              <span className="ls-thumbed rv-row">
                {r.thumb ? <img className="ls-thumb" src={publicUrl(r.thumb)} alt="" loading="lazy" /> : <span className="ls-thumb" aria-hidden="true" />}
                <span>
                  <span className="ls-stars" role="img" aria-label={`${r.rating} sur 5`}>
                    {stars(r.rating)}
                  </span>{' '}
                  <b>
                    <QuickPeek kind="product" id={r.product_id} label={r.product_name} />
                  </b>{' '}
                  {r.status === 'hidden' && <Pill tone="mute">Masqué</Pill>}
                  <span className="rv-text">{r.comment ?? <span className="mm-muted">Sans commentaire</span>}</span>
                  {r.status === 'hidden' && <small>Motif : {r.hidden_reason}</small>}
                  <small>
                    <PeekLinks customerName={r.author} customerId={r.customer?.id} orderId={r.order?.id} orderNumber={r.order_number} />
                    {r.anonymous && ' (anonyme pour les clients)'}, {dateTime(r.created_at)}
                  </small>
                </span>
              </span>
            ),
          },
        ]}
        actionsWidth="92px"
        actions={(r) => (
          <>
            {!r.reply && r.status === 'visible' && replying?.id !== r.id && (
              <IconAction kind="reply" name={`à ${r.author}`} onClick={() => setReplying({ id: r.id, text: '' })} />
            )}
            {r.status === 'hidden' ? (
              <IconAction
                kind="publish"
                label="Remettre en ligne"
                name={`l’avis de ${r.author}`}
                disabled={visibility.isPending}
                onClick={() => visibility.mutate({ review: r, visible: true })}
              />
            ) : (
              <IconAction kind="hide" name={`l’avis de ${r.author}`} onClick={() => setHiding(r.id)} />
            )}
          </>
        )}
        extra={(r) =>
          (r.photos?.length || r.reply || replying?.id === r.id || hiding === r.id) && (
            <div className="ls-extra mm-stack">
              <ReviewPhotos review={r} onDone={setMessage} />
          {r.reply && replying?.id !== r.id && (
            <div className="rv-reply">
              <div className="rv-reply__head">
                <b>Réponse de {r.reply_by && r.reply_by !== 'BurkiBuy' ? `la boutique ${r.reply_by}` : 'BurkiBuy'}</b>
                {r.replied_at && <span className="mm-muted">le {dateTime(r.replied_at)}</span>}
                <span className="cn-actions">
                  <button
                    type="button"
                    className="me-link"
                    onClick={() => setReplying({ id: r.id, text: r.reply ?? '' })}
                  >
                    Modifier
                  </button>
                  <button
                    type="button"
                    className="me-link cn-danger"
                    disabled={reply.isPending}
                    onClick={() => {
                      if (window.confirm('Supprimer cette réponse ?')) reply.mutate({ id: r.id, text: '' })
                    }}
                  >
                    Supprimer
                  </button>
                </span>
              </div>
              <p className="cn-text">{r.reply}</p>
            </div>
          )}
          {replying?.id === r.id && (
            <div className="rv-reply__edit mm-stack">
              <label className="mm-field">
                <span>Répondre publiquement</span>
                <textarea
                  className="mm-input"
                  rows={4}
                  maxLength={500}
                  value={replying.text}
                  onChange={(e) => setReplying({ id: r.id, text: e.target.value })}
                />
              </label>
              <div className="cn-foot">
                <span className="mm-muted">
                  {replying.text.length} / 500
                  {r.reply ? '' : ' · le client est prévenu (notification, et e-mail selon ses choix)'}
                </span>
                <span className="mm-row">
                  <button type="button" className="mm-button mm-button--secondary" onClick={() => setReplying(null)}>
                    Annuler
                  </button>
                  <button
                    type="button"
                    className="mm-button"
                    disabled={!replying.text.trim() || reply.isPending}
                    onClick={() => reply.mutate(replying)}
                  >
                    Publier la réponse
                  </button>
                </span>
              </div>
            </div>
          )}
              {hiding === r.id && (
            <div className="mm-stack">
              <label className="mm-field">
                <span>Motif (communiqué au client)</span>
                <input value={reason} onChange={(e) => setReason(e.target.value)} />
              </label>
              <div className="mm-row">
                <button
                  type="button"
                  className="mm-button mm-button--danger"
                  disabled={!reason.trim() || visibility.isPending}
                  onClick={() => visibility.mutate({ review: r, visible: false, reason: reason.trim() })}
                >
                  Confirmer le masquage
                </button>
                <button type="button" className="mm-button mm-button--ghost" onClick={() => setHiding(null)}>
                  Retour
                </button>
              </div>
            </div>
              )}
            </div>
          )
        }
      />
      <SelectionBar
        count={sel.picked.length}
        label={plural(sel.picked.length)}
        onClear={sel.clear}
        spec={() => spec(sel.picked)}
        actions={[
          ...(hidden.length ? [{ kind: 'publish' as const, disabled: bulk.isPending, onClick: () => bulk.mutate({ list: hidden, visible: true }) }] : []),
          ...(online.length ? [{ kind: 'hide' as const, onClick: () => setHidingMany(true) }] : []),
        ]}
      />
      {hidingMany && (
        <ConfirmDialog
          title={`Masquer ${plural(online.length)} ?`}
          confirm="Masquer"
          busy={bulk.isPending}
          disabled={!reason.trim()}
          error={bulkError}
          onConfirm={() => bulk.mutate({ list: online, visible: false })}
          onClose={() => {
            setHidingMany(false)
            setReason('')
          }}
        >
          <p>Ils disparaissent du site avec leurs réponses et leurs photos.</p>
          <label className="mm-field">
            <span>Motif (communiqué aux clients)</span>
            <textarea className="mm-input" rows={4} value={reason} onChange={(e) => setReason(e.target.value)} />
          </label>
        </ConfirmDialog>
      )}
    </section>
  )
}
