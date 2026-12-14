import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import * as fontkit from 'fontkit'

/**
 * Polices de l'éditeur (M13) : même liste et mêmes fichiers que le rendu Flutter
 * (packages/creation_schema/fonts.json, vérifié côté Flutter par un test).
 */
export type FontEntry = {
  family: string
  style: string
  weights: number[]
  variable: boolean
  file?: string
  files?: Record<string, string>
}

export type FontCatalog = {
  /** Police prête à mettre en page pour une famille et une graisse (repli : Poppins). */
  font(family: string, weight: number): fontkit.Font
  entries: FontEntry[]
}

/** Graisse disponible la plus proche (comme `EditorFont.closestWeight`). */
export function closestWeight(weights: number[], weight: number): number {
  return weights.reduce((a, b) => (Math.abs(a - weight) <= Math.abs(b - weight) ? a : b))
}

/**
 * Charge le catalogue. [catalogPath] : fonts.json ; [fontDir] : dossier des fichiers.
 */
export function loadFontCatalog(catalogPath: string, fontDir: string): FontCatalog {
  const entries = (JSON.parse(readFileSync(catalogPath, 'utf8')) as { fonts: FontEntry[] }).fonts
  const cache = new Map<string, fontkit.Font>()
  const open = (file: string) => fontkit.openSync(join(fontDir, file)) as fontkit.Font
  return {
    entries,
    font(family, weight) {
      const entry = entries.find((f) => f.family === family) ?? entries[0]!
      const w = closestWeight(entry.weights, weight)
      const key = `${entry.family}@${w}`
      let font = cache.get(key)
      if (!font) {
        // Police variable : graisse réglée sur l'axe wght (comme FontVariation côté Flutter).
        font = entry.variable ? open(entry.file!).getVariation({ wght: w }) : open(entry.files![String(w)]!)
        cache.set(key, font)
      }
      return font
    },
  }
}
