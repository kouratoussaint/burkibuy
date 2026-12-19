import { useSyncExternalStore } from 'react'
import tapUrl from '../assets/sounds/tap.wav'
import okUrl from '../assets/sounds/ok.wav'
import errUrl from '../assets/sounds/err.wav'
import orderUrl from '../assets/sounds/order.wav'
import cashUrl from '../assets/sounds/cash.wav'

/**
 * Sons et animations de la console Web (lot R3, pendant de D108 et D109) : mêmes sons que l'application Android
 * (`scripts/generate-sounds.py`), réglage « Animations et sons » propre à ce navigateur (activés par défaut).
 * Les animations suivent aussi le réglage « Réduire les animations » de l'ordinateur.
 */
export type FxSound = 'tap' | 'ok' | 'err' | 'order' | 'cash'
export interface FxPrefs {
  animations: boolean
  sounds: boolean
}
const KEY = 'mm.fx.v1'
const URLS: Record<FxSound, string> = { tap: tapUrl, ok: okUrl, err: errUrl, order: orderUrl, cash: cashUrl }
const DEFAULTS: FxPrefs = { animations: true, sounds: true }

function load(): FxPrefs {
  try {
    const raw = localStorage.getItem(KEY)
    if (!raw) return DEFAULTS
    const v = JSON.parse(raw) as Partial<FxPrefs>
    return { animations: v.animations !== false, sounds: v.sounds !== false }
  } catch {
    return DEFAULTS
  }
}

let prefs = load()
const listeners = new Set<() => void>()

function reducedMotion(): boolean {
  try {
    return window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false
  } catch {
    return false
  }
}

/** Animations réellement jouées : réglage de la console et réglage de l'ordinateur. */
export const animationsOn = () => prefs.animations && !reducedMotion()

function applyMotionClass() {
  if (typeof document === 'undefined') return
  document.documentElement.classList.toggle('mm-no-motion', !animationsOn())
}
applyMotionClass()

export function getFxPrefs(): FxPrefs {
  return prefs
}

export function setFxPrefs(next: Partial<FxPrefs>) {
  prefs = { ...prefs, ...next }
  try {
    localStorage.setItem(KEY, JSON.stringify(prefs))
  } catch {
    // Stockage indisponible : le réglage vaut pour cette visite.
  }
  applyMotionClass()
  listeners.forEach((l) => l())
}

export function useFxPrefs(): FxPrefs {
  return useSyncExternalStore(
    (l) => {
      listeners.add(l)
      return () => listeners.delete(l)
    },
    () => prefs,
    () => prefs,
  )
}

const players = new Map<FxSound, HTMLAudioElement>()

/** Joue un son si le réglage le permet. Jamais d'erreur visible : un son qui ne part pas ne bloque rien. */
export function playSound(sound: FxSound, opts: { force?: boolean } = {}) {
  if (!prefs.sounds && !opts.force) return
  try {
    let a = players.get(sound)
    if (!a) {
      a = new Audio(URLS[sound])
      a.preload = 'auto'
      a.volume = 0.7
      players.set(sound, a)
    }
    a.currentTime = 0
    const p = a.play()
    if (p && typeof p.catch === 'function') p.catch(() => undefined)
  } catch {
    // Navigateur sans audio ou lecture refusée avant toute action de l'utilisateur.
  }
}

// --- Bandeaux animés (nouvelle commande, encaissement, validation) --------------------------------------------------
export type FxToastKind = 'order' | 'cash' | 'ok' | 'info'
export interface FxToast {
  id: number
  kind: FxToastKind
  title: string
  body?: string
  to?: string
}
let toasts: FxToast[] = []
let nextId = 1
const toastListeners = new Set<() => void>()
const emitToasts = () => toastListeners.forEach((l) => l())

export function dismissToast(id: number) {
  toasts = toasts.filter((t) => t.id !== id)
  emitToasts()
}

/** Bandeau en haut à droite, fermé seul après quelques secondes ; avec son si [sound] est donné. */
export function showFx(t: Omit<FxToast, 'id'>, sound?: FxSound) {
  const toast = { ...t, id: nextId++ }
  toasts = [...toasts.slice(-2), toast]
  emitToasts()
  if (sound) playSound(sound)
  setTimeout(() => dismissToast(toast.id), t.kind === 'order' ? 9000 : 4500)
}

export function useFxToasts(): FxToast[] {
  return useSyncExternalStore(
    (l) => {
      toastListeners.add(l)
      return () => toastListeners.delete(l)
    },
    () => toasts,
    () => toasts,
  )
}

/** Tests : remet l'état à zéro. */
export function resetFxForTests() {
  prefs = load()
  toasts = []
  players.clear()
  applyMotionClass()
}
