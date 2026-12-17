import { type Ref, useImperativeHandle, useRef } from 'react'

/**
 * Champs avec balises {{famille.champ}} surlignées (ME2, maquette ME-W-Modeles) : un calque derrière le champ
 * reprend le même texte et colore le fond des balises ; le champ reste un vrai champ de saisie (clavier, copier-coller,
 * lecteur d'écran).
 */
export interface TagFieldHandle {
  /** Insère le texte à la position du curseur (ou remplace la sélection), puis replace le curseur après. */
  insert: (text: string) => void
  focus: () => void
}

const TAG = /(\{\{[^{}\n]*\}\})/g

function Backdrop({ value, single }: { value: string; single?: boolean }) {
  const parts = value.split(TAG)
  return (
    <>
      {parts.map((p, i) => (i % 2 === 1 ? <mark key={i}>{p}</mark> : <span key={i}>{p}</span>))}
      {/* Un retour à la ligne final doit compter dans la hauteur du calque. */}
      {!single && ' '}
    </>
  )
}

function useInsert(
  el: React.RefObject<HTMLTextAreaElement | HTMLInputElement | null>,
  value: string,
  onChange: (v: string) => void,
  ref?: Ref<TagFieldHandle>,
) {
  useImperativeHandle(
    ref,
    () => ({
      insert: (text: string) => {
        const node = el.current
        const start = node?.selectionStart ?? value.length
        const end = node?.selectionEnd ?? value.length
        onChange(value.slice(0, start) + text + value.slice(end))
        requestAnimationFrame(() => {
          node?.focus()
          node?.setSelectionRange(start + text.length, start + text.length)
        })
      },
      focus: () => el.current?.focus(),
    }),
    [el, value, onChange],
  )
}

export function TagTextArea({
  value,
  onChange,
  label,
  rows = 6,
  maxLength,
  placeholder,
  className,
  onFocus,
  onKeyDown,
  inputRef,
  ref,
}: {
  value: string
  onChange: (v: string) => void
  label: string
  rows?: number
  maxLength?: number
  placeholder?: string
  className?: string
  onFocus?: () => void
  onKeyDown?: (e: React.KeyboardEvent<HTMLTextAreaElement>) => void
  inputRef?: React.RefObject<HTMLTextAreaElement | null>
  ref?: Ref<TagFieldHandle>
}) {
  const own = useRef<HTMLTextAreaElement>(null)
  const area = inputRef ?? own
  const back = useRef<HTMLDivElement>(null)
  useInsert(area, value, onChange, ref)
  return (
    <div className={`tag-field ${className ?? ''}`}>
      <div className="tag-field__back" ref={back} aria-hidden="true">
        <Backdrop value={value} />
      </div>
      <textarea
        ref={area}
        className="tag-field__input"
        aria-label={label}
        rows={rows}
        maxLength={maxLength}
        placeholder={placeholder}
        value={value}
        spellCheck
        onFocus={onFocus}
        onKeyDown={onKeyDown}
        onChange={(e) => onChange(e.target.value)}
        onScroll={(e) => {
          if (back.current) back.current.scrollTop = e.currentTarget.scrollTop
        }}
      />
    </div>
  )
}

export function TagInput({
  value,
  onChange,
  label,
  maxLength,
  onFocus,
  ref,
}: {
  value: string
  onChange: (v: string) => void
  label: string
  maxLength?: number
  onFocus?: () => void
  ref?: Ref<TagFieldHandle>
}) {
  const input = useRef<HTMLInputElement>(null)
  const back = useRef<HTMLDivElement>(null)
  useInsert(input, value, onChange, ref)
  const sync = () => {
    if (back.current && input.current) back.current.scrollLeft = input.current.scrollLeft
  }
  return (
    <div className="tag-field tag-field--single">
      <div className="tag-field__back" ref={back} aria-hidden="true">
        <Backdrop value={value} single />
      </div>
      <input
        ref={input}
        className="tag-field__input"
        aria-label={label}
        maxLength={maxLength}
        value={value}
        onFocus={onFocus}
        onChange={(e) => {
          onChange(e.target.value)
          requestAnimationFrame(sync)
        }}
        onScroll={sync}
        onSelect={sync}
        onKeyUp={sync}
      />
    </div>
  )
}
