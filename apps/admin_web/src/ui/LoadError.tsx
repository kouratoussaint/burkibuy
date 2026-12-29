import { Link } from 'react-router'
import { isTechnical, UNREADABLE } from '../lib/loadError'
import { Icon } from './Icon'

/**
 * Liste ou page qui ne se charge pas (maquettes C1-6 et C1-7) : une phrase en français, « Réessayer » et un chemin vers
 * l'accueil ; le détail technique reste replié, pour l'équipe technique.
 */
export function LoadError({ error, retry, what }: { error: Error; retry?: () => void; what: string }) {
  const technical = isTechnical(error) || error.message === UNREADABLE
  return (
    <div className="v3-loaderr" role="alert">
      <span className="v3-loaderr__icon">
        <Icon name="warn" size={32} />
      </span>
      <h2>Impossible d’afficher {what}</h2>
      <p>
        {technical
          ? 'Le problème est signalé à l’équipe technique. Vos données ne sont pas perdues.'
          : error.message}
      </p>
      <div className="v3-row v3-row--wrap">
        {retry && (
          <button type="button" className="v3-btn v3-btn--primary" onClick={retry}>
            <Icon name="refresh" size={18} />
            Réessayer
          </button>
        )}
        <Link to="/tableau-de-bord" className="v3-btn">
          <Icon name="home" size={18} />
          Ouvrir le tableau de bord
        </Link>
      </div>
    </div>
  )
}
