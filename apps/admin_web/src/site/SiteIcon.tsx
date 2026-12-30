import { Icon, type IconName } from '../ui/Icon'

/** Icônes propres au site des clients (mêmes tracés que les maquettes) ; les autres viennent de la console. */
const PATHS = {
  bolt: 'M13 3L5 14h6l-1 7 8-11h-6z',
  rise: 'M4 17l6-6 4 4 6-8M15 7h5v5',
  help: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.4-1 .8-1 1.7M12 16.5v.01',
  home: 'M4 11l8-7 8 7v9h-5v-6H9v6H4z',
  heart: 'M12 20s-7.5-4.6-7.5-10A4.2 4.2 0 0 1 12 7.4 4.2 4.2 0 0 1 19.5 10c0 5.4-7.5 10-7.5 10z',
  cart: 'M3 4h2.5l2.2 11h10l2-8H6.5M9 18.5a1.2 1.2 0 1 0 0 2.4 1.2 1.2 0 0 0 0-2.4zM17 18.5a1.2 1.2 0 1 0 0 2.4 1.2 1.2 0 0 0 0-2.4z',
  shop: 'M4 10v10h16V10 M3 7.5 5 3.5h14l2 4a2.6 2.6 0 0 1-4.5 1.8 3 3 0 0 1-4.5 0 3 3 0 0 1-4.5 0A2.6 2.6 0 0 1 3 7.5z M9.5 20v-5.5h5V20',
  verified: 'M12 3l2.3 1.7 2.8-.1.8 2.7 2.3 1.7-.9 2.7.9 2.7-2.3 1.7-.8 2.7-2.8-.1L12 20.4l-2.3-1.7-2.8.1-.8-2.7-2.3-1.7.9-2.7-.9-2.7 2.3-1.7.8-2.7 2.8.1z M8.7 11.8l2.3 2.3 4.3-4.5',
  share: 'M12 15V3M8 7l4-4 4 4M5 12v8h14v-8',
  shield: 'M12 3l8 3v6c0 5-4 8-8 9-4-1-8-4-8-9V6z',
  wrench: 'M14.7 6.3a4.5 4.5 0 0 1 5.6-1.2l-3 3 .5 2.1 2.1.5 3-3a4.5 4.5 0 0 1-6.2 5.4l-7.6 7.6a2.1 2.1 0 0 1-3-3l7.6-7.6a4.5 4.5 0 0 1 1-3.8z',
  mobile: 'M7 3h10v18H7zM11 18h2',
  filter: 'M4 6h16M7 12h10M10 18h4',
  percent: 'M19 5L5 19M7 4.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5zM17 14.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z',
  ticket: 'M3 7h18v3.2a1.9 1.9 0 0 0 0 3.6V17H3v-3.2a1.9 1.9 0 0 0 0-3.6zM14 7v2M14 11v2M14 15v2',
  pause: 'M9 5v14M15 5v14',
  gift: 'M4 11h16v9H4zM3 7.5h18V11H3zM12 7.5V20M12 7.5C9 7.5 7.2 6.4 7.2 4.8c0-1.2.9-1.8 1.9-1.8 1.7 0 2.9 2 2.9 4.5zM12 7.5c3 0 4.8-1.1 4.8-2.7 0-1.2-.9-1.8-1.9-1.8-1.7 0-2.9 2-2.9 4.5z',
  moon: 'M19.5 14.5A8 8 0 0 1 9.5 4.5a8 8 0 1 0 10 10z',
  mosque: 'M5 20v-7c0-3 3.5-4.5 7-7.5 3.5 3 7 4.5 7 7.5v7zM3 20h18M12 5.5V3M10 20v-3.5a2 2 0 0 1 4 0V20',
  flower: 'M12 9.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5zM12 9.5c-2-2-2-5.5 0-6.5 2 1 2 4.5 0 6.5zM12 14.5c-2 2-2 5.5 0 6.5 2-1 2-4.5 0-6.5zM9.5 12c-2-2-5.5-2-6.5 0 1 2 4.5 2 6.5 0zM14.5 12c2-2 5.5-2 6.5 0-1 2-4.5 2-6.5 0z',
  backpack: 'M6 20V10a6 6 0 0 1 12 0v10zM9.5 5V3.5h5V5M6 14h12M10 14v2.5h4V14M9.5 9.5h5',
  megaphone: 'M4 10v4h3l8 4V6L7 10zM18 9.5a4 4 0 0 1 0 5M8 14.5l1.5 5h2.5l-1-3.7',
  mail: 'M3 5h18v14H3zM3 6l9 7 9-7',
  r_phone: 'M7 3h10v18H7zM11 18h2',
  r_dress: 'M9 3v3l-1 5-4 10h16l-4-10-1-5V3M9 6c2 1.5 4 1.5 6 0M8 11h8',
  r_jar: 'M8 3h8v3H8zM7 6h10l1 3v12H6V9zM6 12h12M6 17h12',
  r_sun: 'M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8zM12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6l1.4 1.4M17 17l1.4 1.4M5.6 18.4L7 17M17 7l1.4-1.4',
  r_baby: 'M9 9h6v10a2 2 0 0 1-2 2h-2a2 2 0 0 1-2-2zM8 9h8M10.5 9V6a1.5 1.5 0 0 1 3 0v3M9 13h2M9 16h2',
  r_moto: 'M5.5 14a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM18.5 14a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM8.5 17h5l2-6h-5l-3 3M14 7h3l1.5 7',
  r_book: 'M4 5c3-1 6-1 8 1 2-2 5-2 8-1v14c-3-1-6-1-8 1-2-2-5-2-8-1zM12 6v14',
  r_bottle: 'M10 3h4v4l2 3v11H8V10l2-3zM8 14h8',
  r_sofa: 'M5 11V8a3 3 0 0 1 3-3h8a3 3 0 0 1 3 3v3M3 12a2 2 0 0 1 4 0v3h10v-3a2 2 0 0 1 4 0v6H3zM5 18v2M19 18v2',
  r_ball: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 8l4 3-1.5 4.5h-5L8 11zM12 3v5M20.5 10L16 11M17.5 19l-3-3.5M6.5 19l3-3.5M3.5 10L8 11',
} as const

export type SiteIconName = IconName | keyof typeof PATHS

const RAYONS: Record<string, SiteIconName> = {
  'telephone-electronique': 'r_phone',
  'mode-accessoires': 'r_dress',
  'beaute-sante': 'r_bottle',
  'maison-electromenager': 'r_sofa',
  'alimentation-boisson': 'r_jar',
  'energie-solaire': 'r_sun',
  'bebe-jouets': 'r_baby',
  'sport-loisirs': 'r_ball',
  'auto-moto': 'r_moto',
  'ecole-bureau': 'r_book',
}
/** Icône au trait d'un rayon ; une étiquette pour un rayon ajouté dans la console. */
export const RayonIcon = ({ slug, size }: { slug: string; size?: number }) => <SiteIcon name={RAYONS[slug] ?? 'tag'} size={size} />

export function SiteIcon({ name, size = 20, stroke = 1.8, label }: { name: SiteIconName; size?: number; stroke?: number; label?: string }) {
  if (!(name in PATHS)) return <Icon name={name as IconName} size={size} stroke={stroke} label={label} />
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={stroke}
      strokeLinecap="round"
      strokeLinejoin="round"
      role={label ? 'img' : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
    >
      <path d={PATHS[name as keyof typeof PATHS]} />
    </svg>
  )
}
