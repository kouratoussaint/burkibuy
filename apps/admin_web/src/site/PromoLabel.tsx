import { setting, useSite } from './context'
import { SiteIcon } from './SiteIcon'

/** « Promo » et son éclair ; clignote selon le réglage de la console, jamais si les animations sont réduites (B98). */
export function PromoLabel({ size }: { size: number }) {
  const { menu } = useSite()
  return (
    <span className={setting(menu, 'promo.blink', true) ? 's-promo s-blink' : 's-promo'}>
      <SiteIcon name="bolt" size={size} stroke={2.2} />
      Promo
    </span>
  )
}
