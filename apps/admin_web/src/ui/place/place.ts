import { supabase } from '../../lib/supabase'

/** Position et repère vocal d'une adresse (maquettes GP-1 et GP-2) : les deux sont facultatifs. */
export interface Place {
  lat: number | null
  lng: number | null
  voice: string | null
  seconds: number | null
  /** Enregistrement fait à l'instant, envoyé avec l'adresse. */
  blob?: Blob
}
export const NO_PLACE: Place = { lat: null, lng: null, voice: null, seconds: null }
export const MAX_SECONDS = 30
const BUCKET = 'address-voices'

/** Adresse enregistrée (`voice_path`) ou adresse d'une commande (`voice`). */
export function toPlace(a: unknown): Place {
  const r = (a && typeof a === 'object' ? a : {}) as Record<string, unknown>
  const n = (v: unknown) => (typeof v === 'number' ? v : null)
  const voice = r['voice_path'] ?? r['voice']
  const both = n(r['lat']) != null && n(r['lng']) != null
  return { lat: both ? n(r['lat']) : null, lng: both ? n(r['lng']) : null, voice: typeof voice === 'string' ? voice : null, seconds: n(r['voice_seconds']) }
}
export const hasPlace = (p: Place) => p.lat != null || p.voice != null || p.blob != null

const CENTERS: Record<string, [number, number]> = {
  'bobo-dioulasso': [11.1771, -4.2979],
  koudougou: [12.2526, -2.3627],
  banfora: [10.6333, -4.7667],
  ouahigouya: [13.5828, -2.4216],
  kaya: [13.0917, -1.0844],
}
export const cityCenter = (city: string | null | undefined): [number, number] => CENTERS[(city ?? '').trim().toLowerCase()] ?? [12.3714, -1.5197]
export const directionsUrl = (lat: number, lng: number) => `https://www.google.com/maps/dir/?api=1&destination=${lat},${lng}`

// Projection des cartes Web (256 points par tuile).
export const project = (lat: number, lng: number, zoom: number) => {
  const size = 256 * 2 ** zoom
  const s = Math.sin((lat * Math.PI) / 180)
  return { x: ((lng + 180) / 360) * size, y: (0.5 - Math.log((1 + s) / (1 - s)) / (4 * Math.PI)) * size }
}
export const unproject = (x: number, y: number, zoom: number): [number, number] => {
  const size = 256 * 2 ** zoom
  return [(Math.atan(Math.sinh(Math.PI * (1 - (2 * y) / size))) * 180) / Math.PI, (x / size) * 360 - 180]
}

/** Position du navigateur, demandée seulement quand la personne appuie sur le bouton. */
export function locate(): Promise<[number, number]> {
  return new Promise((done, fail) => {
    if (!navigator.geolocation) return fail(new Error('Position indisponible ici. Placez le repère sur la carte.'))
    navigator.geolocation.getCurrentPosition(
      (p) => done([p.coords.latitude, p.coords.longitude]),
      (e) => fail(new Error(e.code === 1 ? 'Position refusée. Placez le repère sur la carte.' : 'Position introuvable. Placez le repère sur la carte.')),
      { enableHighAccuracy: true, timeout: 20_000 },
    )
  })
}

export async function uploadVoice(userId: string, blob: Blob): Promise<string> {
  const type = blob.type.split(';')[0] || 'audio/webm'
  const ext = type === 'audio/mp4' ? 'm4a' : type === 'audio/ogg' ? 'ogg' : 'webm'
  const path = `${userId}/${Date.now()}.${ext}`
  const { error } = await supabase.storage.from(BUCKET).upload(path, new Blob([blob], { type }), { contentType: type })
  if (error) throw new Error('Votre enregistrement n’a pas pu être envoyé. Réessayez.')
  return path
}
/** Lien d'écoute, valable dix minutes. */
export async function voiceUrl(path: string): Promise<string> {
  const { data, error } = await supabase.storage.from(BUCKET).createSignedUrl(path, 600)
  if (error) throw new Error('Repère vocal illisible.')
  return data.signedUrl
}
