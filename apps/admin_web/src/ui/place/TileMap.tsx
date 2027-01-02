import { type PointerEvent, useEffect, useRef, useState } from 'react'
import { Icon } from '../Icon'
import { project, unproject } from './place'
import './place.css'

const TILE = 256

/** Carte OpenStreetMap légère, sans bibliothèque : figée, ou déplaçable sous un repère fixe. */
export function TileMap({ at, zoom: start = 17, pinned = true, onMove, height = 200 }: { at: [number, number]; zoom?: number; pinned?: boolean; onMove?: (at: [number, number]) => void; height?: number }) {
  const box = useRef<HTMLDivElement>(null)
  const drag = useRef<{ x: number; y: number; cx: number; cy: number } | null>(null)
  const [width, setWidth] = useState(360)
  const [zoom, setZoom] = useState(start)
  useEffect(() => {
    const el = box.current
    if (!el || typeof ResizeObserver === 'undefined') return
    const o = new ResizeObserver(([e]) => e && setWidth(Math.max(1, e.contentRect.width)))
    o.observe(el)
    return () => o.disconnect()
  }, [])
  const c = project(at[0], at[1], zoom)
  const left = c.x - width / 2
  const top = c.y - height / 2
  const last = 2 ** zoom
  const tiles: { x: number; y: number }[] = []
  for (let x = Math.floor(left / TILE); x * TILE < left + width; x++) {
    for (let y = Math.floor(top / TILE); y * TILE < top + height; y++) if (y >= 0 && y < last) tiles.push({ x, y })
  }
  const go = (e: PointerEvent) => {
    const d = drag.current
    if (d && onMove) onMove(unproject(d.cx - (e.clientX - d.x), d.cy - (e.clientY - d.y), zoom))
  }
  return (
    <div
      ref={box}
      className={onMove ? 'pl-map is-live' : 'pl-map'}
      style={{ height }}
      role="img"
      aria-label={pinned ? 'Position sur la carte' : 'Carte'}
      onPointerDown={(e) => {
        if (!onMove || (e.target as HTMLElement).closest('button')) return
        e.currentTarget.setPointerCapture?.(e.pointerId)
        drag.current = { x: e.clientX, y: e.clientY, cx: c.x, cy: c.y }
      }}
      onPointerMove={go}
      onPointerUp={() => (drag.current = null)}
      onPointerCancel={() => (drag.current = null)}
    >
      {tiles.map(({ x, y }) => (
        <img
          key={`${zoom}/${x}/${y}`}
          src={`https://tile.openstreetmap.org/${zoom}/${((x % last) + last) % last}/${y}.png`}
          alt=""
          draggable={false}
          loading="lazy"
          style={{ transform: `translate(${Math.round(x * TILE - left)}px, ${Math.round(y * TILE - top)}px)` }}
        />
      ))}
      {pinned && (
        <span className="pl-pin">
          <Icon name="pin" size={42} stroke={2} />
        </span>
      )}
      {onMove && (
        <span className="pl-zoom">
          <button type="button" aria-label="Agrandir la carte" disabled={zoom >= 19} onClick={() => setZoom(zoom + 1)}>
            <Icon name="plus" size={18} />
          </button>
          <button type="button" aria-label="Réduire la carte" disabled={zoom <= 6} onClick={() => setZoom(zoom - 1)}>
            <Icon name="minus" size={18} />
          </button>
        </span>
      )}
      <small>© OpenStreetMap</small>
    </div>
  )
}
