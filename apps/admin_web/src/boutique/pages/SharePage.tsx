import { useMutation, useQuery } from '@tanstack/react-query'
import qrcode from 'qrcode-generator'
import { useMemo } from 'react'
import { useSite } from '../../site/context'
import { Failed, Loading, Notice } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { KEY } from '../api'
import { useShop } from '../BoutiqueLayout'
import { getShare, shortLink } from '../options'
import { Box, Head, Two } from '../parts'

const DARK = '#14361a'

/** Cases noires du QR code. */
function modules(text: string): { size: number; on: (r: number, c: number) => boolean } {
  const q = qrcode(0, 'M')
  q.addData(text)
  q.make()
  return { size: q.getModuleCount(), on: (r, c) => q.isDark(r, c) }
}
export function Qr({ text }: { text: string }) {
  const { size, d } = useMemo(() => {
    const m = modules(text)
    let path = ''
    for (let r = 0; r < m.size; r++) for (let c = 0; c < m.size; c++) if (m.on(r, c)) path += `M${c} ${r}h1v1h-1z`
    return { size: m.size, d: path }
  }, [text])
  return (
    <svg className="b-qr" viewBox={`0 0 ${size} ${size}`} role="img" aria-label="QR code de la boutique" shapeRendering="crispEdges">
      <path d={d} fill={DARK} />
    </svg>
  )
}
function draw(ctx: CanvasRenderingContext2D, text: string, x: number, y: number, side: number) {
  const m = modules(text)
  const u = side / m.size
  ctx.fillStyle = DARK
  for (let r = 0; r < m.size; r++) {
    for (let c = 0; c < m.size; c++) {
      if (m.on(r, c)) ctx.fillRect(Math.floor(x + c * u), Math.floor(y + r * u), Math.ceil(u), Math.ceil(u))
    }
  }
}
function canvasOf(w: number, h: number): [HTMLCanvasElement, CanvasRenderingContext2D] {
  const c = document.createElement('canvas')
  c.width = w
  c.height = h
  const ctx = c.getContext('2d')
  if (!ctx) throw new Error('Ce navigateur ne peut pas préparer l’image.')
  ctx.fillStyle = '#fff'
  ctx.fillRect(0, 0, w, h)
  return [c, ctx]
}
function save(url: string, name: string) {
  const a = document.createElement('a')
  a.href = url
  a.download = name
  a.click()
}
/** Affiche A4 : le nom de la boutique, la bande tissée, le QR code et le lien. Dessinée puis mise en PDF. */
async function poster(shop: string, link: string, slug: string) {
  await document.fonts?.ready
  const [c, ctx] = canvasOf(1654, 2339)
  ctx.fillStyle = DARK
  ctx.fillRect(0, 0, 1654, 700)
  ctx.textAlign = 'center'
  ctx.fillStyle = '#ffe15a'
  let size = 150
  do ctx.font = `700 ${size}px Poppins, sans-serif`
  while (ctx.measureText(shop).width > 1450 && (size -= 6) > 40)
  ctx.fillText(shop, 827, 370)
  ctx.fillStyle = '#fff'
  ctx.font = '500 72px Inter, sans-serif'
  ctx.fillText('est sur BurkiBuy', 827, 510)
  const threads: [number, string][] = [[24, '#edc307'], [12, DARK], [12, '#fff'], [12, '#b91c1c'], [20, DARK]]
  for (let x = 0, i = 0; x < 1654; i++) {
    const [w, color] = threads[i % 5]!
    ctx.fillStyle = color
    ctx.fillRect(x, 700, w, 50)
    x += w
  }
  draw(ctx, link, 397, 860, 860)
  ctx.fillStyle = '#111827'
  ctx.font = '700 92px Poppins, sans-serif'
  ctx.fillText('Scannez et commandez', 827, 1900)
  ctx.font = '500 58px Inter, sans-serif'
  ctx.fillText(link.replace('https://', ''), 827, 2010)
  ctx.fillStyle = '#4b5563'
  ctx.font = '400 42px Inter, sans-serif'
  ctx.fillText('Achetez et vendez en toute sérénité.', 827, 2230)
  const { jsPDF } = await import('jspdf')
  const doc = new jsPDF({ unit: 'mm', format: 'a4' })
  doc.addImage(c.toDataURL('image/jpeg', 0.92), 'JPEG', 0, 0, 210, 297)
  doc.save(`affiche-${slug}.pdf`)
}

/** Partager ma boutique : lien court, QR code et affiche (maquette L4-13). */
export function SharePage() {
  usePageTitle('Partager ma boutique')
  const shop = useShop()
  const { notify } = useSite()
  const q = useQuery({ queryKey: [KEY, 'share'], queryFn: getShare })
  const file = useMutation({
    mutationFn: async (kind: 'poster' | 'qr') => {
      const link = shortLink(q.data!.slug)
      if (kind === 'poster') return poster(shop.name, link, q.data!.slug)
      const [c, ctx] = canvasOf(1200, 1200)
      draw(ctx, link, 96, 96, 1008)
      save(c.toDataURL('image/png'), `qr-${q.data!.slug}.png`)
    },
  })
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  if (!q.data) return <Loading cards={2} />
  const link = shortLink(q.data.slug)
  const text = `${shop.name} est sur BurkiBuy. Commandez ici : ${link}`
  const copy = () =>
    void navigator.clipboard.writeText(link).then(
      () => notify('Lien copié.'),
      () => notify(link),
    )
  return (
    <>
      <Head title="Partager ma boutique" />
      <Two
        main={
          <>
            <Box title="Votre lien">
              <a className="b-short" href={link} target="_blank" rel="noreferrer">
                {link.replace('https://', '')}
              </a>
              <div className="s-actions">
                <button type="button" className="s-btn" onClick={copy}>
                  Copier le lien
                </button>
                <a className="s-btn s-btn--soft" href={`https://wa.me/?text=${encodeURIComponent(text)}`} target="_blank" rel="noreferrer">
                  <SiteIcon name="chat" size={18} />
                  WhatsApp
                </a>
                <a className="s-btn s-btn--soft" href={`https://www.facebook.com/sharer/sharer.php?u=${encodeURIComponent(link)}`} target="_blank" rel="noreferrer">
                  Facebook
                </a>
              </div>
            </Box>
            <Box title="Visites par votre lien">
              <div className="b-three b-three--flat">
                {(
                  [
                    [q.data.week, 'en 7 jours'],
                    [q.data.month, 'en 30 jours'],
                    [q.data.orders, q.data.orders > 1 ? 'commandes' : 'commande'],
                  ] as const
                ).map(([n, l]) => (
                  <span key={l}>
                    <strong className="b-big">{n}</strong>
                    <small>{l}</small>
                  </span>
                ))}
              </div>
            </Box>
          </>
        }
        side={
          <Box title="Affiche à imprimer">
            <div className="b-poster">
              <span>
                <b>{shop.name}</b>
                est sur BurkiBuy
              </span>
              <i className="bn-danfani" aria-hidden="true" />
              <Qr text={link} />
              <strong>Scannez et commandez</strong>
              <small>{link.replace('https://', '')}</small>
            </div>
            {file.isError && <Notice>{file.error.message}</Notice>}
            <div className="s-actions">
              <button type="button" className="s-btn" disabled={file.isPending} onClick={() => file.mutate('poster')}>
                <SiteIcon name="download" size={18} />
                {file.isPending ? 'Préparation…' : 'Affiche A4'}
              </button>
              <button type="button" className="s-btn s-btn--soft" disabled={file.isPending} onClick={() => file.mutate('qr')}>
                QR code seul
              </button>
            </div>
          </Box>
        }
      />
    </>
  )
}
