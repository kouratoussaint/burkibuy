import { useState } from 'react'
import { Link } from 'react-router'
import logoUrl from '../assets/brand/logo.png'
import { NOTICE_COLORS } from '../features/settings/newSettings'
import { useMyShop } from '../boutique/api'
import { dateTime } from '../ui/format'
import { searchPath, useMenu, useSite, whatsappUrl } from './context'
import { currentNotice } from './rules'
import { SiteIcon } from './SiteIcon'

const PATHS = { promo: searchPath({ promo: true }), newest: searchPath({ tri: 'new' }), shops: '/boutiques', help: '/aide' } as const
const KEY = 'bb.bandeau'
const seen = () => {
  try {
    return sessionStorage.getItem(KEY)
  } catch {
    return null
  }
}

/** Bandeau d'information en haut du site (lot 5) ; fermé, il revient à la visite suivante ou si le texte change. */
export function NoticeBar() {
  const { menu } = useSite()
  const [closed, setClosed] = useState(seen)
  const n = currentNotice(menu.settings)
  if (!n || closed === n.text) return null
  const c = NOTICE_COLORS[n.color] ?? NOTICE_COLORS.yellow
  const body = (
    <>
      <SiteIcon name="megaphone" size={19} />
      <span>{n.text}</span>
    </>
  )
  return (
    <div className="s-news" role="status" style={{ background: c.bg, color: c.ink }}>
      <div className="s-wrap">
        {n.link === 'none' ? <p>{body}</p> : <Link to={PATHS[n.link]}>{body}</Link>}
        <button
          type="button"
          aria-label="Fermer le message"
          onClick={() => {
            try {
              sessionStorage.setItem(KEY, n.text)
            } catch {
              /* Stockage refusé : fermé pour cette page seulement. */
            }
            setClosed(n.text)
          }}
        >
          <SiteIcon name="x" size={18} />
        </button>
      </div>
    </div>
  )
}

/** Page des clients pendant la maintenance (lot 5) ; un vendeur garde un lien vers ses commandes. */
export function MaintenancePage({ message, until }: { message: string; until: string | null }) {
  const { menu, member } = useSite()
  const query = useMenu()
  const shop = useMyShop().data
  return (
    <main className="site s-closed">
      <img src={logoUrl} alt="BurkiBuy" className="s-closed__logo" height={48} />
      <span className="s-closed__icon">
        <SiteIcon name="wrench" size={40} stroke={1.6} />
      </span>
      <h1>BurkiBuy s’améliore</h1>
      <p>{message}</p>
      {until && (
        <p className="s-closed__until">
          Retour prévu le <b>{dateTime(until)}</b>
        </p>
      )}
      <p>Votre panier et vos commandes sont gardés.</p>
      <div className="s-actions">
        <button type="button" className="s-btn" disabled={query.isFetching} onClick={() => void query.refetch()}>
          {query.isFetching ? 'Vérification…' : 'Réessayer'}
        </button>
        <a className="s-btn s-btn--line" href={whatsappUrl(menu, 'Bonjour BurkiBuy,')} target="_blank" rel="noreferrer">
          Écrire à BurkiBuy
        </a>
      </div>
      {shop ? (
        <Link to="/ma-boutique/commandes" className="s-textbtn">
          Mes commandes de boutique
        </Link>
      ) : (
        !member && (
          <Link to="/connexion" className="s-textbtn">
            Vendeur ou équipe : se connecter
          </Link>
        )
      )}
    </main>
  )
}
