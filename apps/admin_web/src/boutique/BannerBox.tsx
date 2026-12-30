import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useEffect, useRef, useState } from 'react'
import { imageUrl, rpc, SiteError } from '../site/api'
import { useSite } from '../site/context'
import { Dialog, Notice } from '../site/parts'
import { SiteIcon } from '../site/SiteIcon'
import { KEY, type MyShop, sendImage } from './api'
import { bannerCrop } from './logic'
import { Box, Logo, PickImage } from './parts'

/** Bannière en haut de la boutique (maquettes B5-7 et B5-8, B97) : changer, recadrer, retirer ; en ligne tout de suite. */
export function ShopBannerBox({ shop, title = 'Bannière' }: { shop: MyShop; title?: string }) {
  const { notify } = useSite()
  const queryClient = useQueryClient()
  const [picked, setPicked] = useState<ImageBitmap | null>(null)
  const save = useMutation({
    mutationFn: async (file: File | null) => {
      const path = file && (await sendImage('catalog-public', `boutiques/${shop.id}`, file, 1200))
      await rpc('update_shop', { p_shop_id: shop.id, p_changes: { banner_path: path } })
    },
    onSuccess: async (_, file) => {
      setPicked(null)
      notify(file ? 'Bannière en ligne.' : 'Bannière retirée.')
      await queryClient.invalidateQueries({ queryKey: ['site', 'shop', shop.id] })
      await queryClient.invalidateQueries({ queryKey: [KEY, 'shop'] })
    },
  })
  const pick = async (file: File) => {
    save.reset()
    try {
      setPicked(await createImageBitmap(file))
    } catch {
      notify('Cette image ne s’ouvre pas. Choisissez-en une autre.')
    }
  }
  if (shop.banner_state === 'off' && !shop.banner_path) return null
  const allowed = shop.banner_state === 'on'
  return (
    <Box title={title}>
      {shop.banner_path && <img className="b-banner" src={imageUrl(shop.banner_path)} alt="Votre bannière" />}
      {(allowed || shop.banner_path) && (
        <div className="s-actions">
          {allowed && (
            <PickImage className="s-btn s-btn--soft" label="Image de la bannière" disabled={save.isPending} onPick={(x) => void pick(x[0]!)}>
              <SiteIcon name="upload" size={19} />
              {shop.banner_path ? 'Changer' : 'Ajouter une bannière'}
            </PickImage>
          )}
          {shop.banner_path && (
            <button type="button" className="s-btn s-btn--danger" disabled={save.isPending} onClick={() => save.mutate(null)}>
              Retirer
            </button>
          )}
        </div>
      )}
      {save.isError && !picked && <Notice>{save.error.message}</Notice>}
      <p className="s-muted">
        {allowed
          ? 'Visible en haut de votre boutique. Idéal : 1200 × 400 px.'
          : shop.banner_state === 'verified_only'
            ? 'Les bannières sont réservées aux boutiques vérifiées. Demandez la vérification pour en ajouter une.'
            : 'Les bannières sont coupées pour le moment. La vôtre est gardée.'}
      </p>
      {picked && <CropDialog image={picked} shop={shop} busy={save.isPending} error={save.error?.message} onClose={() => setPicked(null)} onDone={(f) => save.mutate(f)} />}
    </Box>
  )
}

const MAX_ZOOM = 4

function CropDialog({ image, shop, busy, error, onClose, onDone }: { image: ImageBitmap; shop: MyShop; busy: boolean; error?: string; onClose: () => void; onDone: (file: File) => void }) {
  const [zoom, setZoom] = useState(1)
  const [center, setCenter] = useState({ x: 0.5, y: 0.5 })
  const [failed, setFailed] = useState('')
  const frame = useRef<HTMLCanvasElement>(null)
  const preview = useRef<HTMLCanvasElement>(null)
  const c = bannerCrop(image.width, image.height, zoom, center)
  useEffect(() => {
    for (const canvas of [frame.current, preview.current]) {
      canvas?.getContext('2d')?.drawImage(image, c.x * image.width, c.y * image.height, c.w * image.width, c.h * image.height, 0, 0, canvas.width, canvas.height)
    }
  }, [image, c.x, c.y, c.w, c.h])
  const move = (dx: number, dy: number) => {
    const n = bannerCrop(image.width, image.height, zoom, { x: c.x + c.w / 2 - dx * c.w, y: c.y + c.h / 2 - dy * c.h })
    setCenter({ x: n.x + n.w / 2, y: n.y + n.h / 2 })
  }
  const done = async () => {
    setFailed('')
    try {
      const out = document.createElement('canvas')
      out.width = Math.min(1200, Math.round(c.w * image.width))
      out.height = Math.round(out.width / 3)
      const ctx = out.getContext('2d')
      if (!ctx) throw new SiteError('')
      ctx.fillStyle = '#fff'
      ctx.fillRect(0, 0, out.width, out.height)
      ctx.drawImage(image, c.x * image.width, c.y * image.height, c.w * image.width, c.h * image.height, 0, 0, out.width, out.height)
      const blob = await new Promise<Blob | null>((r) => out.toBlob(r, 'image/jpeg', 0.92))
      if (!blob) throw new SiteError('')
      onDone(new File([blob], 'banniere.jpg', { type: 'image/jpeg' }))
    } catch {
      setFailed('Cette image ne peut pas être recadrée. Choisissez-en une autre.')
    }
  }
  return (
    <Dialog title="Recadrer la bannière" onClose={onClose}>
      <canvas
        ref={frame}
        width={1200}
        height={400}
        className="b-crop"
        tabIndex={0}
        role="application"
        aria-label="Image à placer. Glissez-la, ou utilisez les flèches du clavier."
        onPointerDown={(e) => e.currentTarget.setPointerCapture(e.pointerId)}
        onPointerMove={(e) => {
          if (!e.currentTarget.hasPointerCapture(e.pointerId)) return
          const box = e.currentTarget.getBoundingClientRect()
          move(e.movementX / box.width, e.movementY / box.height)
        }}
        onKeyDown={(e) => {
          const by = { ArrowLeft: [0.05, 0], ArrowRight: [-0.05, 0], ArrowUp: [0, 0.05], ArrowDown: [0, -0.05] }[e.key]
          if (!by) return
          e.preventDefault()
          move(by[0]!, by[1]!)
        }}
      />
      <div className="b-zoom">
        <button type="button" className="s-btn s-btn--soft" aria-label="Réduire" onClick={() => setZoom(Math.max(1, zoom - 0.25))}>
          −
        </button>
        <input type="range" min={1} max={MAX_ZOOM} step={0.05} value={zoom} aria-label="Agrandir l’image" onChange={(e) => setZoom(Number(e.target.value))} />
        <button type="button" className="s-btn s-btn--soft" aria-label="Agrandir" onClick={() => setZoom(Math.min(MAX_ZOOM, zoom + 0.25))}>
          +
        </button>
      </div>
      <p className="s-muted">Glissez l’image pour la placer. Gardez le texte et les produits au milieu : sur un ordinateur, le haut et le bas sont coupés.</p>
      <div className="b-croppreview">
        <b>Aperçu sur un ordinateur</b>
        <canvas ref={preview} width={1200} height={400} aria-hidden="true" />
        <span>
          <Logo path={shop.logo_path} name={shop.name} size={36} />
          <b>{shop.name}</b>
        </span>
      </div>
      {(failed || error) && <Notice>{failed || error}</Notice>}
      <div className="s-actions">
        <button type="button" className="s-btn s-btn--soft" onClick={onClose}>
          Retour
        </button>
        <button type="button" className="s-btn" disabled={busy} onClick={() => void done()}>
          {busy ? 'Envoi…' : 'Utiliser cette bannière'}
        </button>
      </div>
    </Dialog>
  )
}
