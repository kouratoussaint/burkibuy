import { Fragment, useRef, useState } from 'react'
import { parseRichBlocks, parseRichInline } from '../lib/richText'

/** Affichage d'un texte enrichi (lot F3) : aucun HTML interprété, seulement les marques autorisées. */
export function RichText({ source, className }: { source: string; className?: string }) {
  const inline = (text: string) =>
    parseRichInline(text).map((r, i) => {
      let node: React.ReactNode = r.text.split('\n').map((l, j) => (
        <Fragment key={j}>
          {j > 0 && <br />}
          {l}
        </Fragment>
      ))
      if (r.bold) node = <strong>{node}</strong>
      if (r.italic) node = <em>{node}</em>
      if (r.underline && !r.link) node = <u>{node}</u>
      if (r.link)
        node = (
          <a href={r.link} target="_blank" rel="noreferrer noopener">
            {node}
          </a>
        )
      return <Fragment key={i}>{node}</Fragment>
    })
  const blocks = parseRichBlocks(source)
  const out: React.ReactNode[] = []
  for (let i = 0; i < blocks.length; i++) {
    const b = blocks[i]!
    if (b.kind === 'bullet' || b.kind === 'numbered') {
      const kind = b.kind
      const items: React.ReactNode[] = []
      const first = i
      while (i < blocks.length && blocks[i]!.kind === kind) {
        items.push(<li key={i}>{inline(blocks[i]!.text)}</li>)
        i++
      }
      i--
      out.push(kind === 'bullet' ? <ul key={first}>{items}</ul> : <ol key={first}>{items}</ol>)
    } else if (b.kind === 'heading') out.push(<h4 key={i}>{inline(b.text)}</h4>)
    else out.push(<p key={i}>{inline(b.text)}</p>)
  }
  return <div className={`rt ${className ?? ''}`}>{out}</div>
}

/** Champ texte enrichi : barre (gras, italique, souligné, listes, intertitre, lien), raccourcis Ctrl B / Ctrl I, aperçu. */
export function RichTextEditor({
  value,
  onChange,
  label,
  maxLength,
  rows = 6,
  placeholder,
}: {
  value: string
  onChange: (v: string) => void
  label: string
  maxLength?: number
  rows?: number
  placeholder?: string
}) {
  const ref = useRef<HTMLTextAreaElement>(null)
  const [preview, setPreview] = useState(false)
  const wrap = (before: string, after: string, sample: string) => {
    const el = ref.current
    const start = el?.selectionStart ?? value.length
    const end = el?.selectionEnd ?? value.length
    const inner = value.slice(start, end) || sample
    onChange(value.slice(0, start) + before + inner + after + value.slice(end))
    requestAnimationFrame(() => {
      el?.focus()
      el?.setSelectionRange(start + before.length, start + before.length + inner.length)
    })
  }
  const line = (prefix: string) => {
    const el = ref.current
    const at = el?.selectionStart ?? value.length
    const start = value.lastIndexOf('\n', at - 1) + 1
    onChange(value.slice(0, start) + prefix + value.slice(start))
  }
  const link = () => {
    const url = window.prompt('Adresse du lien (https://…)', 'https://')
    if (url && /^https:\/\/\S+$/.test(url.trim())) wrap('[', `](${url.trim()})`, 'texte du lien')
  }
  const tools: [string, string, () => void][] = [
    ['G', 'Gras (Ctrl B)', () => wrap('**', '**', 'texte')],
    ['I', 'Italique (Ctrl I)', () => wrap('*', '*', 'texte')],
    ['S', 'Souligné', () => wrap('++', '++', 'texte')],
    ['• Liste', 'Liste à puces', () => line('- ')],
    ['1. Liste', 'Liste numérotée', () => line('1. ')],
    ['Titre', 'Intertitre', () => line('### ')],
    ['Lien', 'Lien', link],
  ]
  return (
    <div className="rt-editor">
      <span className="rt-editor__label">{label}</span>
      <div className="rt-editor__bar" role="toolbar" aria-label={`Mise en forme : ${label}`}>
        {tools.map(([t, title, run]) => (
          <button key={title} type="button" title={title} aria-label={title} onClick={run}>
            {t}
          </button>
        ))}
        <span className="rt-editor__sp" />
        <button type="button" aria-pressed={preview} onClick={() => setPreview(!preview)}>
          {preview ? 'Modifier' : 'Aperçu'}
        </button>
      </div>
      {preview ? (
        <RichText source={value} className="rt-editor__preview" />
      ) : (
        <textarea
          ref={ref}
          className="mm-input rt-editor__area"
          aria-label={label}
          rows={rows}
          maxLength={maxLength}
          placeholder={placeholder}
          value={value}
          onChange={(e) => onChange(e.target.value)}
          onKeyDown={(e) => {
            if (!(e.ctrlKey || e.metaKey)) return
            if (e.key.toLowerCase() === 'b') {
              e.preventDefault()
              wrap('**', '**', 'texte')
            } else if (e.key.toLowerCase() === 'i') {
              e.preventDefault()
              wrap('*', '*', 'texte')
            }
          }}
        />
      )}
      <small className="v3-hint">
        **gras** · *italique* · ++souligné++ · - puce · ### intertitre · [lien](https://…)
      </small>
    </div>
  )
}
