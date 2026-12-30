import { useQuery } from '@tanstack/react-query'
import { useEffect } from 'react'
import { Navigate, useParams } from 'react-router'
import { supabase } from '../../lib/supabase'
import { rpc } from '../api'
import { readLocal, writeLocal } from '../context'
import { Failed, Loading } from '../parts'
import { NotFoundPage } from './HelpPages'

const VISITOR = 'bb-visiteur'
/** Appareil anonyme : sert à compter les visites d'une boutique une seule fois, jamais à reconnaître la personne. */
function visitor(): string {
  const known = readLocal(VISITOR)
  if (known) return known
  const id = crypto.randomUUID()
  writeLocal(VISITOR, id)
  return id
}
/** Rattache à la commande les visites faites avant la connexion. Sans importance si l'appel échoue. */
export function claimVisits(): void {
  const id = readLocal(VISITOR)
  if (id) void supabase.rpc('claim_shop_visits', { p_visitor: id }).then(() => undefined)
}

/** Lien court d'une boutique : burkibuy.com/app/nom-de-la-boutique (lot 4). */
export function ShortLinkPage() {
  const { slug = '' } = useParams()
  const known = /^[a-z0-9][a-z0-9-]{1,59}$/.test(slug)
  const q = useQuery({ queryKey: ['site', 'slug', slug], queryFn: () => rpc<string | null>('shop_by_slug', { p_slug: slug }), enabled: known, staleTime: 300_000 })
  const id = q.data
  useEffect(() => {
    if (id) void supabase.rpc('visit_shop_link', { p_slug: slug, p_visitor: visitor() }).then(() => undefined)
  }, [id, slug])
  if (!known) return <NotFoundPage />
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  if (q.isPending) return <Loading />
  return id ? <Navigate to={`/boutique/${id}`} replace /> : <NotFoundPage />
}
