import { useQuery } from '@tanstack/react-query'
import type { ReactNode } from 'react'
import { supabase } from '../lib/supabase'
import { initialsOf } from '../ui/format'
import { Stars } from './parts'

/** Photo du client, lien signé ; ses initiales s'il n'en a pas ou si l'avis est anonyme (B88). */
function ReviewAvatar({ path, initials }: { path: string | null; initials: string }) {
  const url = useQuery({
    queryKey: ['site', 'review-avatar', path],
    enabled: !!path,
    staleTime: 50 * 60_000,
    retry: false,
    queryFn: async () => {
      const { data, error } = await supabase.storage.from('avatars').createSignedUrl(path!, 3600)
      return error ? null : data.signedUrl
    },
  })
  return (
    <span className="s-review__pic" aria-hidden="true">
      {url.data ? <img src={url.data} alt="" loading="lazy" /> : initials}
    </span>
  )
}

interface Shown {
  rating: number
  comment: string | null
  author: string
  initials?: string | null
  avatar?: string | null
  reply: string | null
  reply_by: string | null
}

/** Un avis : photo, nom et étoiles sur deux lignes ; [meta] : date, variante ou article. */
export function ReviewItem({ r, meta }: { r: Shown; meta: ReactNode }) {
  return (
    <article className="s-review">
      <div>
        <ReviewAvatar path={r.avatar ?? null} initials={r.initials || initialsOf(r.author)} />
        <span>
          <b>{r.author}</b>
          <Stars value={r.rating} />
        </span>
      </div>
      {r.comment && <p>{r.comment}</p>}
      <small>{meta}</small>
      {r.reply && (
        <div className="s-review__reply">
          <b>Réponse de {r.reply_by && r.reply_by !== 'BurkiBuy' ? `la boutique ${r.reply_by}` : 'BurkiBuy'}</b>
          <p>{r.reply}</p>
        </div>
      )}
    </article>
  )
}
