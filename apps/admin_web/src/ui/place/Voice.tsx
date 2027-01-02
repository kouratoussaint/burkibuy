import { useEffect, useRef, useState } from 'react'
import { Icon } from '../Icon'
import { type Place, voiceUrl } from './place'
import './place.css'

export const clock = (s: number) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`

/** Repère vocal : écouter, et le supprimer si c'est le sien. */
export function Voice({ place, onDelete }: { place: Place; onDelete?: () => void }) {
  const audio = useRef<HTMLAudioElement | null>(null)
  const [on, setOn] = useState(false)
  const [error, setError] = useState(false)
  useEffect(() => () => audio.current?.pause(), [])
  const toggle = async () => {
    if (on) {
      audio.current?.pause()
      return setOn(false)
    }
    setError(false)
    setOn(true)
    let local: string | null = null
    try {
      const url = place.blob ? (local = URL.createObjectURL(place.blob)) : await voiceUrl(place.voice!)
      const a = new Audio(url)
      audio.current = a
      a.onended = () => {
        setOn(false)
        if (local) URL.revokeObjectURL(local)
      }
      await a.play()
    } catch {
      setOn(false)
      setError(true)
    }
  }
  return (
    <div className="pl-voice">
      <button type="button" className="pl-play" aria-label={on ? 'Arrêter' : 'Écouter le repère'} onClick={() => void toggle()}>
        <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
          <path d={on ? 'M6 6h12v12H6z' : 'M7 4.5v15l12-7.5z'} />
        </svg>
      </button>
      <span>{error ? 'Lecture impossible' : 'Repère vocal'}</span>
      <b>{clock(place.seconds ?? 0)}</b>
      {onDelete && (
        <button type="button" className="pl-del" aria-label="Supprimer l’enregistrement" onClick={onDelete}>
          <Icon name="trash" size={18} />
        </button>
      )}
    </div>
  )
}
