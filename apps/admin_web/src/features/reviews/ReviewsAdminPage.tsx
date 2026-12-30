import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../peek/QuickPeek'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { Icon } from '../../ui/Icon'
import { PeekLinks } from '../peek/Peek'
import { ReviewPhotos } from './ReviewPhotos'
import { listReviews, replyToReview, type Review, type ReviewStatus, setReviewVisibility, stars } from './reviewsApi'
import { dateTime } from '../../ui/format'

const FILTERS: { value: ReviewStatus | null; label: string }[] = [
  { value: null, label: 'Tous' },
  { value: 'unanswered', label: 'Sans réponse' },
  { value: 'answered', label: 'Avec réponse' },
  { value: 'photos', label: 'Avec photos' },
  { value: 'visible', label: 'En ligne' },
  { value: 'hidden', label: 'Masqués' },
]

/** Modération des avis clients (lot 7.3). */
export function ReviewsAdminPage() {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const allowed = permissions.has('catalog.manage')
  const [status, setStatus] = useState<ReviewStatus | null>(null)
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
  const reviews = useQuery({ queryKey: ['reviews', status], queryFn: () => listReviews(status), enabled: allowed })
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

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        La modération des avis demande la permission « Gérer le catalogue ».
      </p>
    )
  }
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Avis clients</h1>
      </header>
      <p className="mm-muted">
        Les clients notent un article après l’avoir reçu. La boutique peut répondre publiquement (une réponse par avis).
        Un avis masqué disparaît de la boutique avec sa réponse et ses photos ; une photo peut aussi être masquée seule. Le
        motif est communiqué au client.
      </p>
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
      <div className="mm-row" role="group" aria-label="Filtrer les avis">
        {FILTERS.map((f) => (
          <button
            key={f.label}
            type="button"
            className={status === f.value ? 'mm-button' : 'mm-button mm-button--secondary'}
            aria-pressed={status === f.value}
            onClick={() => setStatus(f.value)}
          >
            {f.label}
          </button>
        ))}
      </div>
      {reviews.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {reviews.error.message}
        </p>
      )}
      {reviews.data?.length === 0 && <p className="mm-tile">Aucun avis.</p>}
      {reviews.data?.map((r) => (
        <article key={r.id} className="mm-tile mm-stack" aria-label={`Avis sur ${r.product_name}`}>
          <h2>
            <QuickPeek kind="product" id={r.product_id} label={r.product_name} />
          </h2>
          <p>
            <span aria-label={`${r.rating} sur 5`}>{stars(r.rating)}</span>{' '}
            <span className="mm-muted">
              {dateTime(r.created_at)}
              {r.anonymous && ', avis anonyme pour les clients'}
            </span>
          </p>
          <p>
            <PeekLinks
              customerName={r.author}
              customerId={r.customer?.id}
              orderId={r.order?.id}
              orderNumber={r.order_number}
            />
          </p>
          {r.comment && <p>{r.comment}</p>}
          <ReviewPhotos review={r} onDone={setMessage} />
          {r.status === 'hidden' && <p className="mm-muted">Masqué : {r.hidden_reason}</p>}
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
                  rows={3}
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
          {hiding === r.id ? (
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
          ) : (
            <div className="mm-row">
              {r.status === 'hidden' ? (
                <button
                  type="button"
                  className="mm-button mm-button--secondary"
                  disabled={visibility.isPending}
                  onClick={() => visibility.mutate({ review: r, visible: true })}
                >
                  Remettre en ligne
                </button>
              ) : (
                <>
                  {!r.reply && replying?.id !== r.id && (
                    <button type="button" className="mm-button" onClick={() => setReplying({ id: r.id, text: '' })}>
                      <Icon name="msg" size={16} /> Répondre
                    </button>
                  )}
                  <button type="button" className="mm-button mm-button--secondary" onClick={() => setHiding(r.id)}>
                    Masquer
                  </button>
                </>
              )}
            </div>
          )}
        </article>
      ))}
    </section>
  )
}
