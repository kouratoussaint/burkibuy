/**
 * Texte enrichi (lot F3, maquette TX-W-Editeur) : Markdown restreint, identique à l'application Android.
 *   **gras**  *italique*  ++souligné++  [texte](https://…)
 *   ### intertitre     - puce     1. liste numérotée
 * Rien d'autre n'est interprété (pas de HTML) ; un lien n'est actif qu'en https.
 */
export type RichBlock =
  { kind: 'paragraph' | 'heading' | 'bullet'; text: string } | { kind: 'numbered'; text: string; number: number }

export interface RichRun {
  text: string
  bold?: boolean
  italic?: boolean
  underline?: boolean
  link?: string
}

const BULLET = /^\s*[-•*]\s+(.*)$/
const NUMBERED = /^\s*(\d{1,3})[.)]\s+(.*)$/
const HEADING = /^\s*#{1,3}\s+(.*)$/

export function parseRichBlocks(source: string): RichBlock[] {
  const blocks: RichBlock[] = []
  let para: string[] = []
  const flush = () => {
    if (para.length) blocks.push({ kind: 'paragraph', text: para.join('\n') })
    para = []
  }
  for (const line of source.replace(/\r\n/g, '\n').split('\n')) {
    let m: RegExpMatchArray | null
    if (!line.trim()) flush()
    else if ((m = line.match(HEADING))) {
      flush()
      blocks.push({ kind: 'heading', text: m[1]!.trim() })
    } else if ((m = line.match(BULLET))) {
      flush()
      blocks.push({ kind: 'bullet', text: m[1]!.trim() })
    } else if ((m = line.match(NUMBERED))) {
      flush()
      blocks.push({ kind: 'numbered', text: m[2]!.trim(), number: Number(m[1]) })
    } else para.push(line.trimEnd())
  }
  flush()
  return blocks
}

const INLINE =
  /\*\*(.+?)\*\*|\+\+(.+?)\+\+|\[([^\]\n]+)\]\(([^)\s]+)\)|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])|(?<![\w_])_(?!\s)(.+?)(?<!\s)_(?![\w_])/g

export function parseRichInline(text: string, style: Omit<RichRun, 'text' | 'link'> = {}): RichRun[] {
  const runs: RichRun[] = []
  let at = 0
  for (const m of text.matchAll(INLINE)) {
    const start = m.index ?? 0
    if (start > at) runs.push({ text: text.slice(at, start), ...style })
    if (m[1] !== undefined) runs.push(...parseRichInline(m[1], { ...style, bold: true }))
    else if (m[2] !== undefined) runs.push(...parseRichInline(m[2], { ...style, underline: true }))
    else if (m[3] !== undefined) {
      const safe = m[4]!.startsWith('https://') ? m[4] : undefined
      runs.push({ text: m[3], ...style, underline: safe ? true : style.underline, link: safe })
    } else runs.push(...parseRichInline((m[5] ?? m[6])!, { ...style, italic: true }))
    at = start + m[0].length
  }
  if (at < text.length) runs.push({ text: text.slice(at), ...style })
  return runs
}

/** Texte sans mise en forme (exports, aperçus courts). */
export function richTextPlain(source: string): string {
  return parseRichBlocks(source)
    .map((b) => {
      const t = parseRichInline(b.text)
        .map((r) => r.text)
        .join('')
      return b.kind === 'bullet' ? `• ${t}` : b.kind === 'numbered' ? `${b.number}. ${t}` : t
    })
    .join('\n')
}
