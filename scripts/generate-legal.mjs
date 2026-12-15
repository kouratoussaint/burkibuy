// Textes juridiques (lot 9.3) : docs/legal/*.md est la source unique ; ce script produit le contenu affiché par
// l'application Android (assets) et par les pages publiques de l'admin Web. `--check` échoue si une copie n'est
// pas à jour (CI). Syntaxe reconnue : en-tête --- id/title/version ---, # et ## titres, paragraphes, listes « - »
// et « 1. », tableaux Markdown simples, **gras**.
import { readdirSync, readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..')
const src = join(root, 'docs/legal')
const outputs = [join(root, 'apps/mobile/assets/legal'), join(root, 'apps/admin_web/src/legal')]
const check = process.argv.includes('--check')

function parse(text, file) {
  const m = text.match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/)
  if (!m) throw new Error(`${file} : en-tête --- manquant`)
  const meta = Object.fromEntries(m[1].split('\n').map((l) => l.split(/:\s*/, 2).map((s) => s.trim())))
  for (const k of ['id', 'title', 'version']) if (!meta[k]) throw new Error(`${file} : « ${k} » manquant`)
  const blocks = []
  const lines = m[2].split('\n')
  let para = []
  const flush = () => {
    if (para.length) blocks.push({ type: 'p', text: para.join(' ') })
    para = []
  }
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]
    if (!line.trim()) { flush(); continue }
    if (line.startsWith('# ')) { flush(); continue } // le titre vient de l'en-tête
    if (line.startsWith('## ')) { flush(); blocks.push({ type: 'h2', text: line.slice(3).trim() }); continue }
    const item = line.match(/^(\s*)(- |\d+\. )(.*)$/)
    if (item) {
      flush()
      const ordered = /\d/.test(item[2])
      const nested = item[1].length > 0
      const last = blocks.at(-1)
      if (nested && last && (last.type === 'ul' || last.type === 'ol')) {
        const parent = last.items.at(-1)
        parent.children = parent.children ?? []
        parent.children.push(item[3].trim())
      } else if (last && last.type === (ordered ? 'ol' : 'ul') && lines[i - 1]?.trim()) {
        last.items.push({ text: item[3].trim() })
      } else {
        blocks.push({ type: ordered ? 'ol' : 'ul', items: [{ text: item[3].trim() }] })
      }
      continue
    }
    if (line.startsWith('|')) {
      flush()
      const rows = []
      while (i < lines.length && lines[i].startsWith('|')) {
        const cells = lines[i].split('|').slice(1, -1).map((c) => c.trim())
        if (!cells.every((c) => /^-+$/.test(c))) rows.push(cells)
        i++
      }
      i--
      blocks.push({ type: 'table', header: rows[0], rows: rows.slice(1) })
      continue
    }
    para.push(line.trim())
  }
  flush()
  return { id: meta.id, title: meta.title, version: meta.version, blocks }
}

const docs = readdirSync(src).filter((f) => f.endsWith('.md')).sort()
let stale = 0
for (const f of docs) {
  const doc = parse(readFileSync(join(src, f), 'utf8'), f)
  const json = JSON.stringify(doc, null, 2) + '\n'
  for (const dir of outputs) {
    const target = join(dir, `${doc.id}.json`)
    let current = null
    try { current = readFileSync(target, 'utf8') } catch {}
    if (current === json) continue
    if (check) { console.log(`✗ ${target} n'est pas à jour : exécuter node scripts/generate-legal.mjs`); stale++ }
    else { mkdirSync(dir, { recursive: true }); writeFileSync(target, json); console.log(`✓ ${target}`) }
  }
}
if (stale) process.exit(1)
if (check) console.log('✓ Textes juridiques à jour')
