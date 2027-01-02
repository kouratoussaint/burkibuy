import { useQuery } from '@tanstack/react-query'
import { Link, useSearchParams } from 'react-router'
import { type Card, rpc, search } from '../api'
import { useSite } from '../context'
import { discountPercent, money } from '../format'
import { Cards, Countdown, Empty, Failed, Loading, Photo, Section } from '../parts'
import { usePageTitle } from '../usePageTitle'

/** « L'offre du jour » (maquette MK-2) : le compte à rebours est celui de la vraie fin de la promotion. */
export function DailyOfferPage() {
  usePageTitle('L’offre du jour')
  const { city } = useSite()
  // Article annoncé par la notification, tant qu'il est en promotion.
  const article = useSearchParams()[0].get('article')
  const q = useQuery({ queryKey: ['site', 'daily', article], queryFn: () => rpc<{ product_id: string | null; card?: Card; ends_at?: string | null }>('daily_offer', article ? { p_article: article } : {}), staleTime: 60_000 })
  const more = useQuery({ queryKey: ['site', 'daily', 'others', city], queryFn: () => search({ promo: 'true', stock: 'true', city, size: 24 }), staleTime: 60_000 })
  if (q.isPending) return <Loading cards={4} />
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  const best = q.data.card
  const others = (more.data?.items ?? []).filter((c) => c.id !== best?.id)
  if (!best && others.length === 0 && !more.isPending) {
    return (
      <Empty icon="tag" title="Pas de promo aujourd’hui" text="Revenez demain, ou regardez ce qui vient d’arriver.">
        <Link to="/recherche?tri=new" className="s-btn">
          Voir les nouveautés
        </Link>
      </Empty>
    )
  }
  return (
    <>
      <h1 className="s-title">L’offre du jour</h1>
      {best && (
        <section className="s-box s-daily">
          <Link to={`/article/${best.slug}`} aria-label={best.name}>
            <Photo path={best.thumb} alt={best.name} eager />
          </Link>
          <div>
            <p className="s-daily__tag">{q.data.ends_at ? <Countdown until={q.data.ends_at} /> : 'Promo du jour'}</p>
            <h2>{best.name}</h2>
            <small className="s-muted">{best.shop}</small>
            <p className="s-daily__price">
              <b>{money(best.price)}</b> <s>{money(best.regular)}</s> <i>-{discountPercent(best.price, best.regular)} %</i>
            </p>
            <Link to={`/article/${best.slug}`} className="s-btn">
              Voir l’article
            </Link>
          </div>
        </section>
      )}
      {others.length > 0 && (
        <Section title="Aussi en promo aujourd’hui">
          <Cards items={others} />
        </Section>
      )}
    </>
  )
}
