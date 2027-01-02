import { ProductQuestions } from '../ProductQuestions'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { ReviewItem } from '../ReviewItem'
import { Fragment, useEffect, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { useMyShop } from '../../boutique/api'
import { Icon } from '../../ui/Icon'
import { RichText } from '../../ui/RichText'
import { addToCart, getProduct, logInterest, getReviews, type ProductData, rpc } from '../api'
import { cities, markSeen, searchPath, setting, useSite, whatsappUrl } from '../context'
import { arrivalLabel, dateOnly, dateTime, decimal, discountPercent, money, plural } from '../format'
import { Cards, Countdown, Crumbs, Dialog, Empty, Failed, Loading, Notice, Photo, Qty, Rating, Section, ShopLogo, Score, Star, Stars, Verified } from '../parts'
import { ImageViewer } from '../ImageViewer'
import { PromoLabel } from '../PromoLabel'
import { SiteIcon, type SiteIconName } from '../SiteIcon'
import { choiceAvailable, choiceList, choicePrice, defaultSelection, missingChoice, pickChoice, type Selection, variantFor } from '../../features/catalog/choices'
import { same } from '../variants'
import { usePageTitle } from '../usePageTitle'


export function ProductPage() {
  const { slug = '' } = useParams()
  const { city, member } = useSite()
  const q = useQuery({ queryKey: ['site', 'product', slug, city], queryFn: () => getProduct(slug, city) })
  usePageTitle(q.data?.name)
  const id = q.data?.id
  useEffect(() => {
    if (!id) return
    markSeen(id)
    if (member) logInterest({ product: id })
  }, [id, member])
  if (q.isPending) return <Loading cards={4} />
  if (q.isError) {
    return q.error.message.includes('en vente') ? (
      <Empty icon="bag" title="Cet article n’est plus en vente">
        <Link to="/recherche" className="s-btn">
          Voir les autres articles
        </Link>
      </Empty>
    ) : (
      <Failed error={q.error} retry={() => void q.refetch()} />
    )
  }
  return <Product key={q.data.id} p={q.data} />
}

function Product({ p }: { p: ProductData }) {
  const { menu, city, setCity, cart, favorites, toggleFavorite, notify, needAccount } = useSite()
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  // Choix du client (B72) : Stockage, RAM, Couleur, Taille, Poids… selon l'article.
  const choices = choiceList(p.choices, p.variants)
  const [chosen, setChosen] = useState<Selection>({})
  const selection = defaultSelection(choices, p.variants, chosen)
  const lacking = missingChoice(choices, selection)
  const colorChoice = choices.find((c) => c.color)
  const color = colorChoice ? (selection[colorChoice.name.toLowerCase()] ?? null) : null
  const [qty, setQty] = useState(1)
  const [shot, setShot] = useState(0)
  const [missing, setMissing] = useState(false)
  const [guide, setGuide] = useState(false)
  const [report, setReport] = useState(false)
  const [zoom, setZoom] = useState(false)
  const variant = lacking ? null : variantFor(p.variants, selection)
  const shown = variant ?? p
  const off = discountPercent(shown.price, shown.regular)
  const own = p.media.filter((m) => m.color && same(m.color, color))
  const photos = own.length ? [...own, ...p.media.filter((m) => !m.color)] : p.media
  const photo = photos[Math.min(shot, photos.length - 1)]
  const limit = setting(menu, 'orders.max_qty_per_item', 0)
  const max = Math.max(1, limit > 0 ? Math.min(limit, p.available) : p.available)
  const soldOut = !p.in_stock || (variant != null && !variant.available)
  const fav = favorites.has(p.id)
  const { permissions } = useSession()
  const mine = useMyShop().data?.id === p.shop_id
  // « Modifier » : le vendeur sur ses articles, l'équipe du catalogue sur ceux de la boutique BurkiBuy.
  const edit = mine ? `/ma-boutique/articles/${p.id}` : p.seller.is_platform && permissions.has('catalog.manage') ? `/catalogue/produits/${p.id}` : null
  const reviews = useQuery({ queryKey: ['site', 'reviews', p.id], queryFn: () => getReviews(p.id) })

  const add = useMutation({
    mutationFn: async (_buy: boolean) => addToCart(p.id, variant!.id, qty, cart),
    onSuccess: async (_, buy) => {
      await queryClient.invalidateQueries({ queryKey: ['site', 'cart'] })
      if (buy) void navigate('/panier')
      else notify(`${p.name} est dans votre panier.`, { to: '/panier', label: 'Voir le panier' })
    },
  })
  const buy = (now: boolean) => {
    if (!variant) {
      setMissing(true)
      document.getElementById('choix')?.scrollIntoView({ block: 'center', behavior: 'smooth' })
      return
    }
    add.mutate(now)
  }
  const share = async () => {
    const data = { title: p.name, text: `${p.name}, ${money(p.price)} sur BurkiBuy`, url: location.href }
    try {
      if (navigator.share) await navigator.share(data)
      else {
        await navigator.clipboard.writeText(location.href)
        notify('Lien copié.')
      }
    } catch {
      // Partage fermé par la personne.
    }
  }
  // Paiement, retour et protection : textes réglés dans la console, les mêmes que dans l'application.
  const saved = menu.settings['product.reassurance']
  const texts = (Array.isArray(saved) ? saved : []) as { title: string; subtitle: string }[]
  const fill = (t: string) => t.replaceAll('{jours_retour}', String(p.return_days))
  const promises: [SiteIconName, (typeof texts)[number] | undefined][] = [
    ['lock', texts[0]],
    ...(setting(menu, 'returns.enabled', true) ? ([['ret', texts[1]]] as [SiteIconName, (typeof texts)[number] | undefined][]) : []),
    ['shield', texts[2]],
  ]
  const specs: [string, string][] = [
    ...(p.brand ? [['Marque', p.brand] as [string, string]] : []),
    ...(p.features ?? []).filter((f) => f.name.toLowerCase() !== 'marque').map((f) => [f.name, f.value] as [string, string]),
    ...(p.variants[0]?.material ? [['Matière', p.variants[0].material] as [string, string]] : []),
    ...choices.map((c) => [c.name, c.values.map((v) => v.value).join(', ')] as [string, string]),
    ['Vendu par', p.shop],
  ]
  const paused = p.seller.paused_until
  const buttons = paused ? (
    <Link to={`/boutique/${p.shop_id}`} className="s-paused s-paused--short">
      <SiteIcon name="pause" size={22} />
      <span>
        <b>Boutique en pause</b>
        Retour le {dateTime(paused)}
      </span>
    </Link>
  ) : soldOut ? (
    <button type="button" className="s-btn" disabled>
      Épuisé
    </button>
  ) : (
    <>
      <button type="button" className="s-btn s-btn--yellow" disabled={add.isPending} onClick={() => buy(false)}>
        <SiteIcon name="cart" />
        Ajouter au panier
      </button>
      <button type="button" className="s-btn" disabled={add.isPending} onClick={() => buy(true)}>
        Commander
      </button>
    </>
  )
  const fact = (icon: SiteIconName, title: string, text: string) => (
    <div className="s-fact">
      <SiteIcon name={icon} />
      <span>
        <b>{title}</b>
        <small>{text}</small>
      </span>
    </div>
  )

  return (
    <>
      <Crumbs items={[{ label: 'Accueil', to: '/' }, ...p.path.map((c) => ({ label: c.name, to: `/produits/${c.slug}` })), { label: p.name }]} />
      <div className="s-product">
        <div className="s-box s-gallery">
          <div className="s-gallery__main">
            {photo ? (
              <button type="button" className="s-gallery__zoom" aria-label={`${photo.alt ?? p.name}, agrandir l’image`} onClick={() => setZoom(true)}>
                <Photo path={photo.path} eager />
              </button>
            ) : (
              <Photo path={null} alt={p.name} eager />
            )}
            {off > 0 && <span className="s-off s-off--big">−{off} %</span>}
            <span className="s-gallery__btns">
              <button type="button" className="s-round" aria-pressed={fav} aria-label={fav ? 'Retirer des favoris' : 'Ajouter aux favoris'} onClick={() => toggleFavorite(p)}>
                <span className={fav ? 'is-on' : undefined}>
                  <SiteIcon name="heart" />
                </span>
              </button>
              <button type="button" className="s-round" aria-label="Partager" onClick={() => void share()}>
                <span>
                  <SiteIcon name="share" size={18} />
                </span>
              </button>
            </span>
          </div>
          {photos.length > 1 && (
            <div className="s-thumbs">
              {photos.map((m, i) => (
                <button key={m.path} type="button" aria-label={`Photo ${i + 1}`} aria-pressed={photo === m} onClick={() => setShot(i)}>
                  <Photo path={m.path} />
                </button>
              ))}
            </div>
          )}
        </div>

        <div className="s-box s-pinfo">
          <div className="s-pinfo__top">
            {p.brand && p.brand_slug && <Link to={searchPath({ marque: p.brand_slug })}>{p.brand}</Link>}
            {p.path.length > 0 && <span className="s-muted">{p.path[p.path.length - 1]!.name}</span>}
          </div>
          <div className="s-pinfo__title">
            <h1>{p.name}</h1>
            {edit && (
              <Link to={edit} className="s-edit" aria-label="Modifier cet article" title="Modifier cet article">
                <Icon name="edit" size={20} />
              </Link>
            )}
          </div>
          <a href="#avis" className="s-pinfo__meta">
            <Score rating={p.rating} reviews={p.reviews} sold={p.sold} big />
          </a>
          {p.ends_at && off > 0 && (
            <div className="s-flashline">
              <b>
                <PromoLabel size={20} />
              </b>
              <Countdown until={p.ends_at} />
            </div>
          )}
          <div className="s-price">
            {!variant && p.varies && <span>Dès</span>}
            <b className={off > 0 ? 'is-promo' : undefined}>{money(shown.price)}</b>
            {off > 0 && (
              <>
                <s>{money(shown.regular)}</s>
                <span className="s-save">Vous économisez {money(shown.regular - shown.price)}</span>
              </>
            )}
          </div>
          <div id="choix" className="s-choices">
            {choices.map((c) => {
              const k = c.name.toLowerCase()
              const prices = c.values.map((v) => choicePrice(p.variants, c.name, v.value, selection))
              const priced = c.price && new Set(prices.filter((x) => x != null)).size > 1
              const pick = (value: string) => {
                setChosen(pickChoice(choices, p.variants, selection, c, value))
                setMissing(false)
                if (c.color) setShot(0)
              }
              return (
                <div key={c.name} className="s-choice">
                  <span className="s-choice__line">
                    <span>
                      {c.name} : <b>{selection[k] ?? 'à choisir'}</b>
                    </span>
                    {p.size_guide && (k === 'taille' || k === 'pointure') && (
                      <button type="button" className="s-textbtn" onClick={() => setGuide(true)}>
                        Guide des tailles
                      </button>
                    )}
                  </span>
                  <div>
                    {c.values.map((v, i) => {
                      const ok = choiceAvailable(p.variants, c.name, v.value, {})
                      const fits = choiceAvailable(p.variants, c.name, v.value, selection)
                      if (c.color) {
                        const pic = p.media.find((m) => same(m.color, v.value))
                        return (
                          <button
                            key={v.value}
                            type="button"
                            aria-pressed={same(v.value, selection[k] ?? null)}
                            aria-label={fits ? v.value : `${v.value}, indisponible`}
                            title={v.value}
                            className={fits ? 's-colorbtn' : 's-colorbtn is-off'}
                            disabled={!ok}
                            onClick={() => pick(v.value)}
                          >
                            {pic ? <Photo path={pic.path} /> : <i style={{ background: v.hex ?? '#E5E7EB' }} />}
                          </button>
                        )
                      }
                      return (
                        <button
                          key={v.value}
                          type="button"
                          className={priced ? 's-sizebtn s-pricebtn' : 's-sizebtn'}
                          aria-pressed={same(v.value, selection[k] ?? null)}
                          disabled={!ok || !fits}
                          onClick={() => pick(v.value)}
                        >
                          {v.value}
                          {priced && <small>{prices[i] == null ? 'Indisponible' : money(prices[i]!)}</small>}
                        </button>
                      )
                    })}
                  </div>
                </div>
              )
            })}
            {missing && lacking && <Notice>Choisissez : {lacking.name.toLowerCase()}.</Notice>}
          </div>
        </div>

        <aside className="s-buy">
          <div className="s-box">
            <label className="s-buy__city">
              <b>Livrer à</b>
              <select className="s-input" value={city} onChange={(e) => setCity(e.target.value)}>
                {cities(menu).map((c) => (
                  <option key={c}>{c}</option>
                ))}
              </select>
            </label>
            {setting(menu, 'orders.delivery_enabled', true) && p.delivery_fee != null && fact('truck', arrivalLabel(p.lead_hours), money(p.delivery_fee))}
            {p.pickup && fact('pin', 'Retrait gratuit', p.seller.is_platform ? setting(menu, 'orders.pickup_place', '') || 'Lieu communiqué par BurkiBuy' : ['Chez ' + p.shop, p.seller.district, p.shop_city].filter(Boolean).join(', '))}
            {promises.map(([icon, x]) => x?.title.trim() && <Fragment key={icon}>{fact(icon, fill(x.title), fill(x.subtitle))}</Fragment>)}
            {p.seller.cod && fact('wallet', 'Espèces acceptées à la livraison', 'Vous payez en recevant votre commande')}
            {!soldOut && (
              <div className="s-buy__qty">
                <Qty value={Math.min(qty, max)} max={max} onChange={setQty} label="Quantité" />
                {setting(menu, 'product.low_stock_note', true) && p.available <= 5 && <b className="s-low">Plus que {p.available} en stock</b>}
              </div>
            )}
            {add.isError && <Notice>{add.error.message}</Notice>}
            <div className="s-buy__btns">{buttons}</div>
          </div>
          <div className="s-box s-seller">
            <div>
              <ShopLogo shop={p.seller} size={46} />
              <span>
                <small>Vendu par</small>
                <b>
                  {p.shop} {p.verified && <Verified />}
                </b>
                <Rating value={p.seller.rating} count={p.seller.reviews} />
              </span>
            </div>
            <div className="s-actions">
              <Link to={`/boutique/${p.shop_id}`} className="s-btn s-btn--line">
                Voir la boutique
              </Link>
              <a className="s-btn s-btn--soft" href={whatsappUrl(menu, `Bonjour, une question sur « ${p.name} » : ${location.href}`)} target="_blank" rel="noreferrer">
                <SiteIcon name="chat" size={18} />
                Question
              </a>
            </div>
          </div>
        </aside>
        <section className="s-box s-pdesc">
          <h2 className="s-h3">Description</h2>
          {p.description ? <RichText source={p.description} /> : <p className="s-muted">Le vendeur n’a pas encore décrit cet article.</p>}
        </section>
      </div>

      <nav aria-label="Dans cette page" className="s-anchors">
        {(
          [
            ['fiche', 'Caractéristiques'],
            ['avis', `Avis (${p.reviews})`],
            ['livraison', 'Livraison et retours'],
          ] as const
        ).map(([id, label]) => (
          <a key={id} href={`#${id}`}>
            {label}
          </a>
        ))}
      </nav>
      <div className="s-two">
        <div className="s-stack">
          <section className="s-box">
            <h2 id="fiche" className="s-h3">
              Caractéristiques
            </h2>
            <dl className="s-specs">
              {specs.map(([k, v]) => (
                <div key={k}>
                  <dt>{k}</dt>
                  <dd>{v}</dd>
                </div>
              ))}
            </dl>
          </section>
          <section className="s-box" id="livraison">
            <h2 className="s-h3">Livraison et retours</h2>
            <p>
              Livré par {p.seller.is_platform ? 'BurkiBuy' : 'le vendeur ou BurkiBuy'} à {city} : {arrivalLabel(p.lead_hours).toLowerCase()}
              {p.delivery_fee != null && `, ${money(p.delivery_fee)}`}.
            </p>
            {setting(menu, 'returns.enabled', true) && (
              <p>
                Retour ou échange pendant {p.return_days} jours. {setting(menu, 'returns.conditions', '')}
              </p>
            )}
          </section>
        </div>
        <section className="s-box" id="avis">
          <h2 className="s-h3">Avis des clients</h2>
          {!reviews.data?.count ? (
            <p className="s-muted">Pas encore d’avis. Seuls les clients livrés peuvent en laisser un.</p>
          ) : (
            <>
              <div className="s-avg">
                <div>
                  <b>{decimal(reviews.data.average ?? 0)}</b>
                  <Stars value={reviews.data.average ?? 0} />
                  <span>{plural(reviews.data.count, 'avis', 'avis')}</span>
                </div>
                <div>
                  {[5, 4, 3, 2, 1].map((n) => {
                    const pct = Math.round(((reviews.data!.distribution[n] ?? 0) * 100) / reviews.data!.count)
                    return (
                      <div key={n} className="s-avg__row">
                        {n} <Star size={11} />
                        <span>
                          <i style={{ width: `${pct}%` }} />
                        </span>
                        <small>{reviews.data!.distribution[n] ?? 0}</small>
                      </div>
                    )
                  })}
                </div>
              </div>
              {reviews.data.items.map((r) => (
                <ReviewItem
                  key={r.id}
                  r={r}
                  meta={
                    <>
                      Achat livré{r.variant ? `, ${r.variant.replaceAll(' · ', ', ')}` : ''}, {dateOnly(r.created_at)}
                    </>
                  }
                />
              ))}
              {reviews.data.count > reviews.data.items.length && <MoreReviews p={p} />}
            </>
          )}
        </section>
        <ProductQuestions id={p.id} mine={mine} />
      </div>
      {p.same_shop.length > 0 && (
        <Section title="De la même boutique" icon="shop" to={`/boutique/${p.shop_id}`} more="Voir la boutique">
          <Cards items={p.same_shop} row />
        </Section>
      )}
      {p.similar.length > 0 && (
        <Section title="Articles similaires" icon="grid" to={p.path[0] ? `/produits/${p.path[p.path.length - 1]!.slug}` : undefined}>
          <Cards items={p.similar} row />
        </Section>
      )}
      {setting(menu, 'marketplace.reports_enabled', true) && (
        <button type="button" className="s-textbtn s-textbtn--muted" onClick={() => needAccount('Signalez un problème') && setReport(true)}>
          Signaler cet article
        </button>
      )}
      <div className="s-buybar">{buttons}</div>
      {guide && p.size_guide && (
        <Dialog title={p.size_guide.title} onClose={() => setGuide(false)}>
          <div className="s-scroll">
            <table className="s-table">
              <thead>
                <tr>
                  {p.size_guide.columns.map((c) => (
                    <th key={c}>{c}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {p.size_guide.rows.map((r, i) => (
                  <tr key={i}>
                    {r.map((c, k) => (
                      <td key={k}>{c}</td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {p.size_guide.note && <p className="s-muted">{p.size_guide.note}</p>}
        </Dialog>
      )}
      {zoom && photo && (
        <ImageViewer images={photos.map((m) => ({ path: m.path, alt: m.alt ?? p.name }))} start={photos.indexOf(photo)} title={p.name} shop={p.shop} download={setting(menu, 'product.image_download', true)} onClose={() => setZoom(false)} />
      )}
      {report && <ReportDialog shopId={p.shop_id} productId={p.id} onClose={() => setReport(false)} />}
    </>
  )
}

function MoreReviews({ p }: { p: ProductData }) {
  const [open, setOpen] = useState(false)
  const all = useQuery({ queryKey: ['site', 'reviews', p.id, 'all'], queryFn: () => getReviews(p.id, 50), enabled: open })
  return (
    <>
      <button type="button" className="s-textbtn" onClick={() => setOpen(true)}>
        Voir les {p.reviews} avis
      </button>
      {open && (
        <Dialog title={`Avis sur ${p.name}`} onClose={() => setOpen(false)}>
          {all.isPending && <p>Chargement…</p>}
          {all.data?.items.map((r) => (
            <ReviewItem
                  key={r.id}
                  r={r}
                  meta={
                    <>
                      {dateOnly(r.created_at)}
                    </>
                  }
                />
          ))}
        </Dialog>
      )}
    </>
  )
}

const REASONS = {
  forbidden: 'Produit interdit',
  counterfeit: 'Contrefaçon',
  fraud: 'Arnaque',
  offensive: 'Contenu choquant',
  other: 'Autre',
}
/** Signalement d'un article ou d'une boutique : mêmes motifs que l'application. */
export function ReportDialog({ shopId, productId, onClose }: { shopId: string; productId?: string; onClose: () => void }) {
  const [reason, setReason] = useState('')
  const [text, setText] = useState('')
  const send = useMutation({
    mutationFn: () => rpc('report_shop', { p_shop_id: shopId, p_reason: reason, p_details: text.trim() || null, p_product_id: productId ?? null }),
  })
  return (
    <Dialog title={productId ? 'Signaler cet article' : 'Signaler cette boutique'} onClose={onClose}>
      {send.isSuccess ? (
        <Notice kind="ok">Merci. L’équipe BurkiBuy va regarder.</Notice>
      ) : (
        <form
          className="s-stack"
          onSubmit={(e) => {
            e.preventDefault()
            send.mutate()
          }}
        >
          <fieldset className="s-radios">
            <legend>Motif</legend>
            {Object.entries(REASONS).map(([k, l]) => (
              <label key={k} className="s-check">
                <input type="radio" name="motif" checked={reason === k} onChange={() => setReason(k)} />
                <span>{l}</span>
              </label>
            ))}
          </fieldset>
          <label className="s-field">
            Précisions {reason !== 'other' && '(facultatif)'}
            <textarea maxLength={500} rows={3} value={text} onChange={(e) => setText(e.target.value)} />
          </label>
          {send.isError && <Notice>{send.error.message}</Notice>}
          <button type="submit" className="s-btn" disabled={!reason || send.isPending}>
            Envoyer
          </button>
        </form>
      )}
    </Dialog>
  )
}
