import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { ImageViewer } from '../../ui/ImageViewer'
import { type Review, reviewPhotoUrls, setPhotoVisibility } from './reviewsApi'

/**
 * Photos d'un avis dans la console Web (R2, maquette R2-W) : agrandir dans le lecteur interne, masquer une seule
 * photo avec un motif (communiqué au client) ou la remettre en ligne.
 */
export function ReviewPhotos({ review, onDone }: { review: Review; onDone: (message: string) => void }) {
  const queryClient = useQueryClient()
  const photos = review.photos ?? []
  const urls = useQuery({
    queryKey: ['review-photo-urls', review.id, photos.map((p) => p.path).join(',')],
    queryFn: () => reviewPhotoUrls(photos.map((p) => p.path)),
    enabled: photos.length > 0,
    staleTime: 50 * 60 * 1000,
  })
  const [open, setOpen] = useState<number | null>(null)
  const [hiding, setHiding] = useState<string | null>(null)
  const [reason, setReason] = useState('')
  const toggle = useMutation({
    mutationFn: (v: { id: string; visible: boolean; reason?: string }) => setPhotoVisibility(v.id, v.visible, v.reason),
    onSuccess: (_, v) => {
      setHiding(null)
      setReason('')
      onDone(v.visible ? 'Photo remise en ligne.' : 'Photo masquée ; le client est prévenu.')
      return queryClient.invalidateQueries({ queryKey: ['reviews'] })
    },
  })
  if (photos.length === 0) return null
  const hidingIndex = photos.findIndex((p) => p.id === hiding)
  const viewed = open == null ? null : photos[open]
  const viewedUrl = viewed ? urls.data?.[viewed.path] : undefined
  return (
    <div className="rv-photos">
      <div className="rv-photos__grid">
        {photos.map((p, i) => (
          <figure key={p.id} className="rv-photo">
            <button
              type="button"
              className={`rv-photo__img${p.status === 'hidden' ? ' is-hidden' : ''}${hiding === p.id ? ' is-target' : ''}`}
              aria-label={`Agrandir la photo ${i + 1}`}
              onClick={() => setOpen(i)}
            >
              {urls.data?.[p.path] && <img src={urls.data[p.path]} alt="" loading="lazy" />}
              {p.status === 'hidden' && <span className="rv-photo__badge">Masquée</span>}
            </button>
            {p.status === 'hidden' ? (
              <button
                type="button"
                className="mm-button mm-button--secondary rv-photo__action"
                disabled={toggle.isPending}
                onClick={() => toggle.mutate({ id: p.id, visible: true })}
              >
                Remettre en ligne
              </button>
            ) : (
              <button
                type="button"
                className="mm-button mm-button--secondary rv-photo__action"
                disabled={toggle.isPending}
                onClick={() => {
                  setReason('')
                  setHiding(p.id)
                }}
              >
                Masquer la photo
              </button>
            )}
          </figure>
        ))}
      </div>
      {photos.map(
        (p, i) =>
          p.status === 'hidden' && (
            <p key={`r-${p.id}`} className="mm-muted">
              Photo {i + 1} masquée : {p.hidden_reason}
            </p>
          ),
      )}
      {hiding && hidingIndex >= 0 && (
        <div className="rv-photos__hide">
          <label className="mm-field">
            <span>Masquer la photo {hidingIndex + 1} : motif (envoyé au client)</span>
            <input
              className="mm-input"
              maxLength={300}
              value={reason}
              onChange={(e) => setReason(e.target.value)}
            />
          </label>
          <div className="mm-row">
            <button
              type="button"
              className="mm-button mm-button--danger"
              disabled={!reason.trim() || toggle.isPending}
              onClick={() => toggle.mutate({ id: hiding, visible: false, reason: reason.trim() })}
            >
              Masquer la photo
            </button>
            <button type="button" className="mm-button mm-button--ghost" onClick={() => setHiding(null)}>
              Annuler
            </button>
          </div>
        </div>
      )}
      {toggle.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {toggle.error.message}
        </p>
      )}
      {viewed && viewedUrl && (
        <ImageViewer src={viewedUrl} alt={`Photo ${(open ?? 0) + 1} de l’avis`} onClose={() => setOpen(null)} />
      )}
    </div>
  )
}
