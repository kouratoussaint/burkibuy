export interface LegalChunk {
  text: string
  /** Position du premier caractère dans le texte entier. */
  start: number
}

/** Le texte découpé en morceaux (un intertitre, un paragraphe, une liste) : l'aperçu et l'éditeur se suivent morceau par morceau. */
export function legalChunks(body: string): LegalChunk[] {
  const out: LegalChunk[] = []
  let at = 0
  let blank = true
  for (const line of body.split('\n')) {
    const last = out.at(-1)
    // Une sous-liste reste avec la liste qui la précède, même après une ligne vide.
    if (line.trim() && last && (/^\s+(- |\d+\. )/.test(line) || (!blank && !line.startsWith('## ') && !last.text.startsWith('## ')))) last.text = body.slice(last.start, at + line.length)
    else if (line.trim()) out.push({ text: line, start: at })
    blank = !line.trim()
    at += line.length + 1
  }
  return out
}

/** Morceau où se trouve le curseur. */
export function chunkAt(chunks: LegalChunk[], caret: number): number {
  let i = chunks.length - 1
  while (i > 0 && chunks[i]!.start > caret) i--
  return i
}

/** Position correspondante, d'une liste de repères à l'autre (même nombre, croissants). */
export function mapPosition(from: number[], to: number[], y: number): number {
  let i = from.length - 2
  while (i > 0 && from[i]! > y) i--
  const size = (from[i + 1] ?? 0) - (from[i] ?? 0)
  const part = size > 0 ? Math.min(1, Math.max(0, (y - from[i]!) / size)) : 0
  return (to[i] ?? 0) + part * ((to[i + 1] ?? 0) - (to[i] ?? 0))
}
