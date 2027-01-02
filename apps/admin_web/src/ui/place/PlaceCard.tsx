import { Icon } from '../Icon'
import { directionsUrl, hasPlace, toPlace } from './place'
import { TileMap } from './TileMap'
import { Voice } from './Voice'

/** Chez celui qui livre (maquette GP-2) : carte, écoute du repère, itinéraire. Rien si le client n'a rien mis. */
export function PlaceCard({ address }: { address: unknown }) {
  const p = toPlace(address)
  if (!hasPlace(p)) return null
  return (
    <div className="pl">
      {p.lat != null && p.lng != null && <TileMap at={[p.lat, p.lng]} />}
      {p.voice && <Voice place={p} />}
      {p.lat != null && p.lng != null && (
        <a className="pl-btn pl-btn--main" href={directionsUrl(p.lat, p.lng)} target="_blank" rel="noreferrer">
          <Icon name="pin" size={18} />
          Itinéraire
        </a>
      )}
    </div>
  )
}
