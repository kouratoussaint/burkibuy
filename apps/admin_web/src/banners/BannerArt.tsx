import { type CSSProperties, type ReactNode, useEffect, useState } from 'react'
import { imageUrl } from '../site/api'
import { decimal, money } from '../site/format'
import { SiteIcon, type SiteIconName } from '../site/SiteIcon'
import { type BannerProduct, COLORS, type Design, heading, leftParts, OCCASIONS } from './design'
import './banners.css'

/** Dessine une bannière : toutes les tailles suivent la largeur du cadre. Décorative pour un lecteur d'écran, qui lit le titre. */
export function BannerArt({ design: d, tall }: { design: Design; tall?: boolean }) {
  const c = COLORS[d.color]
  const p = d.products ?? []
  const icon = (name: SiteIconName, size = 22) => (
    <span className="bn-icon" style={{ width: `calc(${size} * var(--u))` }}>
      <SiteIcon name={name} size={24} stroke={1.5} />
    </span>
  )
  const text = d.text && <span className="bn-text">{d.text}</span>
  const button = d.button && <span className="bn-btn">{d.button}</span>
  const title = (t: ReactNode, size: number) => (
    <strong className="bn-title" style={{ fontSize: `calc(${size} * var(--u))` }}>
      {t}
    </strong>
  )
  const words = (...x: ReactNode[]) => <span className="bn-words">{x.map((n, i) => n && <Keep key={i}>{n}</Keep>)}</span>
  const trio = (
    <span className="bn-trio">
      {p.slice(0, 3).map((x) => (
        <Pic key={x.id} p={x} />
      ))}
    </span>
  )
  const art = () => {
    switch (d.template) {
      case 'promo':
        return [words(<strong className="bn-title bn-title--xl">{heading(d)}</strong>, text, d.ends_at && <Left until={d.ends_at} />), p.length ? <Pic p={p[0]!} big /> : icon('percent', 20)]
      case 'new':
        return [words(title(heading(d), 5.2), button), p.length ? trio : icon('spark')]
      case 'star':
        return [
          words(<span className="bn-text">{d.text || 'Article vedette'}</span>, title(d.title || p[0]?.name || 'Choisissez un article', 5), p[0]?.price != null && <strong className="bn-title bn-price">{money(p[0].price)}</strong>),
          <span className="bn-half" key="half">{p[0]?.thumb ? <img src={imageUrl(p[0].thumb)} alt="" /> : icon('img', 12)}</span>,
        ]
      case 'holiday':
        return [words(title(d.title, 6), text, button), p.length ? <Pic p={p[0]!} big /> : icon(OCCASIONS[d.occasion ?? 'year_end']?.icon ?? 'gift')]
      case 'delivery':
        return [words(title(d.title, 5.4), text, button), icon('truck', 24)]
      case 'shop':
        return [
          words(
            <span className="bn-shop">
              {d.shop?.logo_path && <img src={imageUrl(d.shop.logo_path)} alt="" />}
              {title(d.shop?.name ?? 'Choisissez une boutique', 5)}
            </span>,
            (d.shop?.reviews ?? 0) > 0 && d.shop?.rating != null && <span className="bn-text">{`${decimal(d.shop.rating)} sur 5, ${d.shop.reviews} avis`}</span>,
            button,
          ),
          p.length ? trio : icon('shop'),
        ]
      case 'category':
        return [words(title(d.title, 6), text, button), p.length ? <Pic p={p[0]!} big /> : icon('grid')]
      default:
        return [words(title(d.title, 5.6), text), icon('megaphone', 13)]
    }
  }
  const [left, right] = art()
  return (
    <span className={`bn bn--${d.template}${tall ? ' bn--tall' : ''}${d.color === 'white' ? ' bn--white' : ''}`} style={{ '--bn-bg': c.bg, '--bn-ink': c.ink, '--bn-ac': c.accent, '--bn-bi': c.btn } as CSSProperties} role="img" aria-label={[heading(d), d.text].filter(Boolean).join('. ')}>
      <span className="bn-in" aria-hidden="true">
        {left}
        {right}
      </span>
      {(d.template === 'holiday' || d.template === 'shop') && <span className="bn-danfani" aria-hidden="true" />}
    </span>
  )
}
const Keep = ({ children }: { children: ReactNode }) => children
const Pic = ({ p, big }: { p: BannerProduct; big?: boolean }) => (
  <span className={big ? 'bn-pic bn-pic--big' : 'bn-pic'}>{p.thumb ? <img src={imageUrl(p.thumb)} alt="" /> : <SiteIcon name="img" size={24} />}</span>
)
function Left({ until }: { until: string }) {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), 30_000)
    return () => clearInterval(t)
  }, [])
  const left = leftParts(until, now)
  if (!left) return null
  return (
    <span className="bn-left">
      {Object.entries(left).map(([unit, n]) => (
        <span key={unit}>
          <b>{n}</b>
          {unit}
        </span>
      ))}
    </span>
  )
}
