import { imageUrl } from './api'

/** « BurkiBuy - FS SHOP » ; « BurkiBuy » pour sa propre boutique. */
export const watermarkText = (shop: string) => (!shop.trim() || shop.trim().toLowerCase() === 'burkibuy' ? 'BurkiBuy' : `BurkiBuy - ${shop.trim()}`)

/** Image avec [mark] en travers, au milieu, en blanc un peu transparent. L'image d'origine n'est jamais modifiée. */
async function watermarked(path: string, mark: string): Promise<Blob> {
  const res = await fetch(imageUrl(path))
  if (!res.ok) throw new Error('image')
  const image = await createImageBitmap(await res.blob())
  const canvas = document.createElement('canvas')
  const { width: w, height: h } = image
  canvas.width = w
  canvas.height = h
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('canvas')
  ctx.fillStyle = '#fff'
  ctx.fillRect(0, 0, w, h)
  ctx.drawImage(image, 0, 0)
  const font = (size: number) => `700 ${size}px Poppins, sans-serif`
  ctx.font = font(100)
  const size = Math.max(8, Math.min((100 * w * 0.74) / ctx.measureText(mark).width, h * 0.12))
  ctx.font = font(size)
  ctx.textAlign = 'center'
  ctx.textBaseline = 'middle'
  ctx.fillStyle = 'rgb(255 255 255 / 0.72)'
  ctx.shadowColor = 'rgb(0 0 0 / 0.65)'
  ctx.shadowBlur = size * 0.08
  ctx.shadowOffsetY = size * 0.03
  ctx.translate(w / 2, h / 2)
  ctx.rotate(-Math.PI / 10)
  ctx.fillText(mark, 0, 0)
  const blob = await new Promise<Blob | null>((r) => canvas.toBlob(r, 'image/jpeg', 0.9))
  if (!blob) throw new Error('jpeg')
  return blob
}

/** Télécharge les images, avec le filigrane. Rend le nombre d'images téléchargées. */
export async function downloadImages(paths: string[], shop: string, name: string): Promise<number> {
  await document.fonts?.load('700 40px Poppins').catch(() => [])
  const slug = name.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'image'
  let done = 0
  for (const [i, path] of paths.entries()) {
    try {
      const url = URL.createObjectURL(await watermarked(path, watermarkText(shop)))
      const a = document.createElement('a')
      a.href = url
      a.download = `burkibuy-${slug}${paths.length > 1 ? `-${i + 1}` : ''}.jpg`
      a.click()
      setTimeout(() => URL.revokeObjectURL(url), 10_000)
      done++
      // Plusieurs fichiers d'un coup : le navigateur en perd s'ils partent au même instant.
      if (i < paths.length - 1) await new Promise((r) => setTimeout(r, 350))
    } catch {
      // Image suivante ; le nombre rendu dit combien ont réussi.
    }
  }
  return done
}
