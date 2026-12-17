import type { LegalDoc } from './legalDocs'

export type LegalBlock = LegalDoc['blocks'][number]

/**
 * Texte juridique (P2-D) : même syntaxe que docs/legal/*.md et scripts/generate-legal.mjs — « ## » intertitre,
 * paragraphes, listes « - » et « 1. » (sous-liste indentée), tableaux Markdown simples, **gras**.
 */
export function parseLegal(body: string): LegalBlock[] {
  const blocks: LegalBlock[] = []
  const lines = body.replace(/\r\n?/g, '\n').split('\n')
  let para: string[] = []
  const flush = () => {
    if (para.length) blocks.push({ type: 'p', text: para.join(' ') })
    para = []
  }
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]!
    if (!line.trim()) {
      flush()
      continue
    }
    if (line.startsWith('# ')) {
      flush()
      continue
    }
    if (line.startsWith('## ')) {
      flush()
      blocks.push({ type: 'h2', text: line.slice(3).trim() })
      continue
    }
    const item = /^(\s*)(- |\d+\. )(.*)$/.exec(line)
    if (item) {
      flush()
      const ordered = /\d/.test(item[2]!)
      const nested = item[1]!.length > 0
      const last = blocks.at(-1)
      if (nested && last && (last.type === 'ul' || last.type === 'ol')) {
        const parent = last.items.at(-1)!
        parent.children = [...(parent.children ?? []), item[3]!.trim()]
      } else if (last && last.type === (ordered ? 'ol' : 'ul') && lines[i - 1]?.trim() && 'items' in last) {
        last.items.push({ text: item[3]!.trim() })
      } else {
        blocks.push({ type: ordered ? 'ol' : 'ul', items: [{ text: item[3]!.trim() }] })
      }
      continue
    }
    if (line.startsWith('|')) {
      flush()
      const rows: string[][] = []
      while (i < lines.length && lines[i]!.startsWith('|')) {
        const cells = lines[i]!.split('|')
          .slice(1, -1)
          .map((c) => c.trim())
        if (!cells.every((c) => /^-+$/.test(c))) rows.push(cells)
        i++
      }
      i--
      blocks.push({ type: 'table', header: rows[0] ?? [], rows: rows.slice(1) })
      continue
    }
    para.push(line.trim())
  }
  flush()
  return blocks
}

/** « 2026-12-17 » → « 17/12/2026 » ; « 2026-12-17.2 » → « 17/12/2026 (2) ». */
export function legalDate(version: string): string {
  const [day, n] = version.split('.')
  const d = (day ?? '').split('-').reverse().join('/')
  return n ? `${d} (${n})` : d
}
