import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { imageUrl } from './api'
import { useSite } from './context'
import { Photo } from './parts'
import { SiteIcon } from './SiteIcon'
import { downloadImages } from './watermark'

/** Images d'un article en plein écran, et leur téléchargement avec le nom de la boutique (maquette L1-11, B98). */
export function ImageViewer({ images, start, title, shop, download, onClose }: { images: { path: string; alt: string }[]; start: number; title: string; shop: string; download: boolean; onClose: () => void }) {
  const { notify } = useSite()
  const [at, setAt] = useState(Math.max(0, start))
  const [menu, setMenu] = useState(false)
  const [busy, setBusy] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const n = images.length
  const go = (d: number) => setAt((i) => (i + d + n) % n)
  const keys = useRef<(e: KeyboardEvent) => void>(() => {})
  useEffect(() => {
    keys.current = (e) => {
      if (e.key === 'Escape') {
        if (menu) setMenu(false)
        else onClose()
      } else if (e.key === 'ArrowRight' && n > 1) go(1)
      else if (e.key === 'ArrowLeft' && n > 1) go(-1)
      else if (e.key === 'Tab') {
        // Le clavier reste dans la fenêtre.
        const f = [...(box.current?.querySelectorAll<HTMLElement>('button') ?? [])]
        const edge = e.shiftKey ? f[0] : f[f.length - 1]
        if (document.activeElement === edge) {
          e.preventDefault()
          ;(e.shiftKey ? f[f.length - 1] : f[0])?.focus()
        }
      }
    }
  })
  useEffect(() => {
    const before = document.activeElement as HTMLElement | null
    const overflow = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    box.current?.focus()
    const on = (e: KeyboardEvent) => keys.current(e)
    document.addEventListener('keydown', on)
    return () => {
      document.removeEventListener('keydown', on)
      document.body.style.overflow = overflow
      before?.focus?.()
    }
  }, [])
  const save = async (paths: string[]) => {
    setMenu(false)
    setBusy(true)
    const done = await downloadImages(paths, shop, title)
    setBusy(false)
    notify(
      done === paths.length
        ? done === 1
          ? 'Image téléchargée.'
          : `${done} images téléchargées.`
        : done === 0
          ? 'Téléchargement impossible. Vérifiez votre réseau et réessayez.'
          : `${done} image${done > 1 ? 's' : ''} sur ${paths.length} téléchargée${done > 1 ? 's' : ''}. Réessayez.`,
    )
  }
  const current = images[at]!
  return createPortal(
    <div className="site s-viewer" role="dialog" aria-modal="true" aria-label={`Images : ${title}`} tabIndex={-1} ref={box}>
      <div className="s-viewer__head">
        <b>
          {title}
          {n > 1 && `, ${at + 1} / ${n}`}
        </b>
        {download && (
          <span className="s-viewer__dl">
            <button type="button" className="s-viewer__btn" disabled={busy} aria-expanded={n > 1 ? menu : undefined} onClick={() => (n > 1 ? setMenu(!menu) : void save([current.path]))}>
              <SiteIcon name="download" />
              {busy ? 'Un instant…' : 'Télécharger'}
            </button>
            {menu && (
              <span className="s-viewer__menu">
                <button type="button" onClick={() => void save([current.path])}>
                  <SiteIcon name="img" />
                  Cette image
                </button>
                <button type="button" onClick={() => void save(images.map((i) => i.path))}>
                  <SiteIcon name="grid" />
                  Toutes les images ({n})
                </button>
              </span>
            )}
          </span>
        )}
        <button type="button" className="s-viewer__round" onClick={onClose}>
          <SiteIcon name="x" label="Fermer" />
        </button>
      </div>
      <div className="s-viewer__stage">
        {n > 1 && (
          <button type="button" className="s-viewer__round" onClick={() => go(-1)}>
            <SiteIcon name="back" label="Image précédente" />
          </button>
        )}
        <img src={imageUrl(current.path)} alt={current.alt} />
        {n > 1 && (
          <button type="button" className="s-viewer__round" onClick={() => go(1)}>
            <SiteIcon name="chev" label="Image suivante" />
          </button>
        )}
      </div>
      {n > 1 && (
        <div className="s-viewer__thumbs">
          {images.map((m, i) => (
            <button key={m.path} type="button" aria-label={`Image ${i + 1}`} aria-pressed={i === at} onClick={() => setAt(i)}>
              <Photo path={m.path} />
            </button>
          ))}
        </div>
      )}
    </div>,
    document.body,
  )
}
