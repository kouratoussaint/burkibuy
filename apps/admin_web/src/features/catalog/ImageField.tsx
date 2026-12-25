import { useRef } from 'react'
import { publicUrl } from './api'

/** Image facultative d'une catégorie ou logo d'une marque. */
export function ImageField({ label, path, busy, onPick, onRemove }: { label: string; path: string | null; busy: boolean; onPick: (f: File) => void; onRemove: () => void }) {
  const input = useRef<HTMLInputElement>(null)
  return (
    <div className="mm-field">
      <span>{label}</span>
      <div className="mm-row">
        {path && <img src={publicUrl(path)} alt="" width={56} height={56} style={{ objectFit: 'contain', borderRadius: 8, background: '#F6F7F9' }} />}
        <button type="button" className="mm-button mm-button--secondary" disabled={busy} onClick={() => input.current?.click()}>
          {busy ? 'Envoi…' : path ? 'Changer' : 'Ajouter une image'}
        </button>
        {path && (
          <button type="button" className="mm-button mm-button--ghost" disabled={busy} onClick={onRemove}>
            Retirer
          </button>
        )}
        <input
          ref={input}
          type="file"
          hidden
          accept="image/jpeg,image/png,image/webp"
          data-testid={label}
          onChange={(e) => {
            const f = e.target.files?.[0]
            e.target.value = ''
            if (f) onPick(f)
          }}
        />
      </div>
    </div>
  )
}
