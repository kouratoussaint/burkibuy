import { Fragment, type ReactNode, type Ref, useRef, useState } from 'react'
import { parseRichBlocks, parseRichInline } from '../lib/richText'
import { type TagFieldHandle, TagTextArea } from './TagField'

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
  tags,
  actions,
  hidePreview,
  onFocus,
  ref,
}: {
  value: string
  onChange: (v: string) => void
  label: string
  maxLength?: number
  rows?: number
  placeholder?: string
  /** Balises {{famille.champ}} surlignées (modèles d'e-mails, ME2). */
  tags?: boolean
  /** Boutons ajoutés à droite de la barre (ex. « Insérer une information »). */
  actions?: ReactNode
  /** Sans le bouton Aperçu (quand l'écran a déjà un aperçu à côté). */
  hidePreview?: boolean
  onFocus?: () => void
  ref?: Ref<TagFieldHandle>
}) {
  const textRef = useRef<HTMLTextAreaElement>(null)
  const [preview, setPreview] = useState(false)
  const wrap = (before: string, after: string, sample: string) => {
    const el = textRef.current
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
    const el = textRef.current
    const at = el?.selectionStart ?? value.length
    const start = value.lastIndexOf('\n', at - 1) + 1
    onChange(value.slice(0, start) + prefix + value.slice(start))
  }
  const link = () => {
    const url = window.prompt('Adresse du lien (https://…)', 'https://')
    if (url && /^https:\/\/\S+$/.test(url.trim())) wrap('[', `](${url.trim()})`, 'texte du lien')
  }
  const shortcuts = (e: React.KeyboardEvent<HTMLTextAreaElement>) => {
    if (!(e.ctrlKey || e.metaKey)) return
    if (e.key.toLowerCase() === 'b') {
      e.preventDefault()
      wrap('**', '**', 'texte')
    } else if (e.key.toLowerCase() === 'i') {
      e.preventDefault()
      wrap('*', '*', 'texte')
    }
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
        {actions}
        {!hidePreview && (
          <button type="button" aria-pressed={preview} onClick={() => setPreview(!preview)}>
            {preview ? 'Modifier' : 'Aperçu'}
          </button>
        )}
      </div>
      {tags ? (
        <TagTextArea
          ref={ref}
          inputRef={textRef}
          className="rt-editor__tags"
          label={label}
          rows={rows}
          maxLength={maxLength}
          placeholder={placeholder}
          value={value}
          onChange={onChange}
          onFocus={onFocus}
          onKeyDown={shortcuts}
        />
      ) : preview ? (
        <RichText source={value} className="rt-editor__preview" />
      ) : (
        <textarea
          ref={textRef}
          className="mm-input rt-editor__area"
          aria-label={label}
          rows={rows}
          maxLength={maxLength}
          placeholder={placeholder}
          value={value}
          onChange={(e) => onChange(e.target.value)}
          onKeyDown={shortcuts}
        />
      )}
      <small className="v3-hint">
        **gras** · *italique* · ++souligné++ · - puce · ### intertitre · [lien](https://…)
      </small>
    </div>
  )
}
