import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { Icon } from './Icon'

/**
 * Lecteur d'image interne (17/12/2026 : « la capture d'un paiement s'ouvre dans un lecteur interne et non dans un
 * nouvel onglet ») : plein écran sombre, zoom (molette, boutons, double clic), déplacement à la souris ou au doigt,
 * rotation, Échap ou clic sur le fond pour fermer.
 */
export function ImageViewer({ src, alt, onClose }: { src: string; alt: string; onClose: () => void }) {
  const [zoom, setZoom] = useState(1)
  const [turn, setTurn] = useState(0)
  const [pos, setPos] = useState({ x: 0, y: 0 })
  const drag = useRef<{ x: number; y: number; px: number; py: number } | null>(null)
  const close = useRef<HTMLButtonElement>(null)
  const clamp = (z: number) => Math.min(6, Math.max(1, Math.round(z * 100) / 100))
  const setZ = (z: number) => {
    const n = clamp(z)
    setZoom(n)
    if (n === 1) setPos({ x: 0, y: 0 })
  }
  useEffect(() => {
    close.current?.focus()
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
      else if (e.key === '+' || e.key === '=') setZ(zoom * 1.25)
      else if (e.key === '-') setZ(zoom / 1.25)
      else if (e.key.toLowerCase() === 'r') setTurn((t) => (t + 90) % 360)
    }
    document.addEventListener('keydown', onKey)
    const prev = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    return () => {
      document.removeEventListener('keydown', onKey)
      document.body.style.overflow = prev
    }
  })
  return createPortal(
    <div className="iv" role="dialog" aria-modal="true" aria-label={alt} onClick={onClose}>
      <div className="iv__bar" onClick={(e) => e.stopPropagation()}>
        <span className="iv__title">{alt}</span>
        <button type="button" className="iv__btn" aria-label="Zoom arrière" onClick={() => setZ(zoom / 1.25)}>
          <Icon name="minus" size={18} />
        </button>
        <span className="iv__zoom">{Math.round(zoom * 100)} %</span>
        <button type="button" className="iv__btn" aria-label="Zoom avant" onClick={() => setZ(zoom * 1.25)}>
          <Icon name="plus" size={18} />
        </button>
        <button type="button" className="iv__btn" aria-label="Tourner" onClick={() => setTurn((t) => (t + 90) % 360)}>
          <Icon name="ret" size={18} />
        </button>
        <button
          type="button"
          className="iv__btn"
          aria-label="Taille d’origine"
          onClick={() => {
            setZ(1)
            setTurn(0)
          }}
        >
          <Icon name="zoom" size={18} />
        </button>
        <button ref={close} type="button" className="iv__btn" aria-label="Fermer" onClick={onClose}>
          <Icon name="x" size={18} />
        </button>
      </div>
      <div
        className="iv__stage"
        onWheel={(e) => setZ(zoom * (e.deltaY < 0 ? 1.15 : 1 / 1.15))}
        onPointerDown={(e) => {
          if (zoom === 1) return
          drag.current = { x: e.clientX, y: e.clientY, px: pos.x, py: pos.y }
          ;(e.target as HTMLElement).setPointerCapture?.(e.pointerId)
        }}
        onPointerMove={(e) => {
          const d = drag.current
          if (d) setPos({ x: d.px + e.clientX - d.x, y: d.py + e.clientY - d.y })
        }}
        onPointerUp={() => (drag.current = null)}
      >
        <img
          src={src}
          alt={alt}
          draggable={false}
          className={zoom > 1 ? 'is-zoomed' : ''}
          style={{ transform: `translate(${pos.x}px, ${pos.y}px) rotate(${turn}deg) scale(${zoom})` }}
          onClick={(e) => e.stopPropagation()}
          onDoubleClick={() => setZ(zoom > 1 ? 1 : 2.5)}
        />
      </div>
    </div>,
    document.body,
  )
}
