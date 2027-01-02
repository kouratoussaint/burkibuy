import { useEffect, useRef, useState } from 'react'
import { Icon } from '../Icon'
import { cityCenter, locate, MAX_SECONDS, type Place } from './place'
import { TileMap } from './TileMap'
import { clock, Voice } from './Voice'

/** « Où êtes-vous ? » et « Expliquez le chemin » (maquette GP-1). */
export function PlaceFields({ value, city, position, voice, onChange }: { value: Place; city: string; position: boolean; voice: boolean; onChange: (p: Place) => void }) {
  const [moving, setMoving] = useState<[number, number] | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const at: [number, number] | null = value.lat == null || value.lng == null ? null : [value.lat, value.lng]
  const put = ([lat, lng]: [number, number]) => {
    onChange({ ...value, lat: Number(lat.toFixed(6)), lng: Number(lng.toFixed(6)) })
    setMoving(null)
  }
  const me = async () => {
    setBusy(true)
    setError(null)
    try {
      put(await locate())
    } catch (e) {
      setError((e as Error).message)
    } finally {
      setBusy(false)
    }
  }
  if (!position && !voice) return null
  return (
    <div className="pl">
      {position && (
        <fieldset>
          <legend>
            Où êtes-vous ? <small>Facultatif</small>
          </legend>
          {moving ? (
            <>
              <p>Déplacez la carte pour mettre le repère sur votre porte.</p>
              <TileMap at={moving} zoom={at ? 17 : 13} onMove={setMoving} height={280} />
              <button type="button" className="pl-btn pl-btn--main" onClick={() => put(moving)}>
                C’est ici
              </button>
            </>
          ) : (
            <>
              <div className="pl-still">
                <TileMap key={at?.join() ?? city} at={at ?? cityCenter(city)} zoom={at ? 17 : 12} pinned={Boolean(at)} />
                <button type="button" aria-label="Placer sur la carte" onClick={() => setMoving(at ?? cityCenter(city))}>
                  {!at && <span>Placer sur la carte</span>}
                </button>
              </div>
              <button type="button" className="pl-btn" disabled={busy} onClick={() => void me()}>
                <Icon name="pin" size={18} />
                {busy ? 'Recherche…' : 'Utiliser ma position'}
              </button>
              {at && (
                <button type="button" className="pl-link" onClick={() => onChange({ ...value, lat: null, lng: null })}>
                  Retirer la position
                </button>
              )}
            </>
          )}
          {error && (
            <p className="pl-error" role="alert">
              {error}
            </p>
          )}
        </fieldset>
      )}
      {voice && <Recorder value={value} onChange={onChange} />}
    </div>
  )
}

function Recorder({ value, onChange }: { value: Place; onChange: (p: Place) => void }) {
  const rec = useRef<MediaRecorder | null>(null)
  const [seconds, setSeconds] = useState<number | null>(null)
  const [error, setError] = useState<string | null>(null)
  const latest = useRef(value)
  useEffect(() => {
    latest.current = value
  }, [value])
  useEffect(
    () => () => {
      const r = rec.current
      if (!r) return
      r.onstop = null
      r.stream.getTracks().forEach((t) => t.stop())
    },
    [],
  )
  const on = seconds != null
  useEffect(() => {
    if (!on) return
    const t = setInterval(() => setSeconds((s) => (s == null ? s : s + 1)), 1000)
    return () => clearInterval(t)
  }, [on])
  useEffect(() => {
    if (seconds != null && seconds >= MAX_SECONDS) rec.current?.stop()
  }, [seconds])
  const start = async () => {
    setError(null)
    if (!navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === 'undefined') return setError('Ce navigateur ne peut pas enregistrer. Écrivez plutôt un repère.')
    let stream: MediaStream
    try {
      stream = await navigator.mediaDevices.getUserMedia({ audio: true })
    } catch {
      return setError('Micro refusé. Autorisez-le dans les réglages du navigateur.')
    }
    // Lu par les téléphones Android comme par les navigateurs.
    const mimeType = ['audio/mp4', 'audio/webm'].find((t) => MediaRecorder.isTypeSupported(t))
    const r = new MediaRecorder(stream, { ...(mimeType ? { mimeType } : {}), audioBitsPerSecond: 32_000 })
    const parts: Blob[] = []
    const began = Date.now()
    r.ondataavailable = (e) => parts.push(e.data)
    r.onstop = () => {
      stream.getTracks().forEach((t) => t.stop())
      rec.current = null
      setSeconds(null)
      const s = Math.min(MAX_SECONDS, Math.round((Date.now() - began) / 1000))
      if (s < 1 || !parts.length) return setError('Enregistrement trop court. Parlez au moins une seconde.')
      onChange({ ...latest.current, voice: null, seconds: s, blob: new Blob(parts, { type: r.mimeType }) })
    }
    rec.current = r
    r.start()
    setSeconds(0)
  }
  const has = value.voice != null || value.blob != null
  return (
    <fieldset>
      <legend>
        Expliquez le chemin <small>Facultatif</small>
      </legend>
      <p>Votre voix, 30 secondes au plus. Le livreur l’écoute avant de venir.</p>
      {on ? (
        <div className="pl-rec" role="status">
          <span>
            Parlez… {clock(seconds)} sur {clock(MAX_SECONDS)}
          </span>
          <button type="button" onClick={() => rec.current?.stop()}>
            Arrêter
          </button>
        </div>
      ) : (
        <>
          {has && <Voice key={value.voice ?? value.blob?.size} place={value} onDelete={() => onChange({ lat: value.lat, lng: value.lng, voice: null, seconds: null })} />}
          <button type="button" className="pl-btn" onClick={() => void start()}>
            <Icon name="chat" size={18} />
            {has ? 'Enregistrer de nouveau' : 'Enregistrer ma voix'}
          </button>
        </>
      )}
      {error && (
        <p className="pl-error" role="alert">
          {error}
        </p>
      )}
    </fieldset>
  )
}
