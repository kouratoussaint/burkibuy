import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../../features/peek/QuickPeek'
import { Link } from 'react-router'
import { type CartItem, type CartShop, removeFromCart, search, setFavorite, setQuantity } from '../api'
import { mobileMoney, setting, useCart, useSite } from '../context'
import { arrivalDay, money, plural } from '../format'
import { arrivalHours, missingFree, missingMin } from '../rules'
import { Empty, Failed, Loading, Notice, Photo, Qty, Section, ShopLogo, Verified, Cards } from '../parts'
import { SiteIcon } from '../SiteIcon'
import { cartGroups, itemCount, lineLabel, regularOf } from '../logic'
import { useCartCards } from '../useCartCards'
import { usePageTitle } from '../usePageTitle'


export function CartPage() {
  usePageTitle('Panier')
  const { menu, city, session, member, favorites, needAccount, notify } = useSite()
  const queryClient = useQueryClient()
  const q = useCart(session?.user.id)
  const cart = q.data
  const cards = useCartCards(cart)
  const groups = cartGroups(cart)
  const fee = menu.delivery_from
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['site', 'cart'] })
  const change = useMutation({ mutationFn: ({ item, n }: { item: CartItem; n: number }) => setQuantity(item, n), onSettled: refresh })
  const remove = useMutation({ mutationFn: (id: string) => removeFromCart(id), onSettled: refresh })
  const keep = useMutation({
    mutationFn: async (i: CartItem) => {
      if (!favorites.has(i.product_id)) await setFavorite(i.product_id, true)
      await removeFromCart(i.id)
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['site', 'favorites'] })
      notify('Article gardé dans vos favoris.', { to: '/compte/favoris', label: 'Voir' })
    },
    onError: (e) => notify(e.message),
    onSettled: refresh,
  })
  const ids = new Set(cart?.items.map((i) => i.product_id))
  const same = useQuery({
    queryKey: ['site', 'cart-more', city, groups[0]?.shop.id],
    queryFn: () => search({ shop: groups[0]!.shop.id, city, stock: true, sort: 'best', size: '12' }),
    enabled: groups.length > 0,
    staleTime: 60_000,
  })
  if (session && q.isPending) return <Loading cards={4} />
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  if (!groups.length || !cart) {
    return (
      <Empty icon="cart" title="Votre panier est vide" text="Ajoutez des articles pour commander.">
        <Link to="/" className="s-btn">
          Voir les articles
        </Link>
        {!member && (
          <Link to="/connexion?suite=/panier" className="s-btn s-btn--line">
            Se connecter
          </Link>
        )}
      </Empty>
    )
  }
  const count = itemCount(cart.items)
  const totalOf = (g: (typeof groups)[number]) => g.items.reduce((a, i) => a + (i.quote?.total_fcfa ?? 0), 0)
  const short = groups.filter((g) => missingMin(cart.rules, totalOf(g)) > 0)
  const payable = groups.filter((g) => missingFree(cart.rules, city, totalOf(g)) !== 0).length
  const before = cart.items.reduce((a, i) => a + (regularOf(i, cards.get(i.product_id)) ?? i.quote?.total_fcfa ?? 0), 0)
  const more = (same.data?.items ?? []).filter((c) => !ids.has(c.id)).slice(0, 6)
  const pay = ['Espèces à la livraison', ...mobileMoney(menu).map((m) => m.label)]
  return (
    <>
      <div>
        <h1 className="s-title">Mon panier</h1>
        <p className="s-muted">
          {plural(count, 'article')}
          {groups.length > 1 ? ` chez ${groups.length} vendeurs. Une seule commande, une livraison par vendeur.` : ` chez ${groups[0]!.shop.name}.`}
        </p>
      </div>
      {(change.isError || remove.isError) && <Notice>{(change.error ?? remove.error)!.message}</Notice>}
      <div className="s-checkout">
        <div className="s-stack">
          {groups.map((g) => (
            <section className="s-box" key={g.shop.id}>
              <ShopLine shop={g.shop} />
              <ShopRules shop={g.shop.name} city={city} missing={missingMin(cart.rules, totalOf(g))} min={cart.rules?.min_shop ?? 0} free={missingFree(cart.rules, city, totalOf(g))} from={cart.rules?.free_min ?? 0} />
              {g.items.map((i) => {
                const card = cards.get(i.product_id)
                const old = regularOf(i, card)
                const n = itemCount([i])
                return (
                  <div className="s-line" key={i.id}>
                    <span className="s-line__pic">
                      <Photo path={card?.thumb} />
                    </span>
                    <div className="s-line__text">
                      {card?.brand && <small>{card.brand}</small>}
                      {card ? <Link to={`/article/${card.slug}`}>{i.title}</Link> : <b>{i.title}</b>}
                      <small>{lineLabel(i)}</small>
                      {i.error && <Notice>{i.error}</Notice>}
                      <span className="s-line__acts">
                        <button type="button" className="s-textbtn" disabled={remove.isPending} onClick={() => remove.mutate(i.id)}>
                          Retirer
                        </button>
                        <button type="button" className="s-textbtn" disabled={keep.isPending} onClick={() => needAccount('Gardez vos articles préférés') && keep.mutate(i)}>
                          Garder en favori
                        </button>
                      </span>
                    </div>
                    {i.lines.length === 1 && <Qty value={n} label={`Quantité de ${i.title}`} disabled={change.isPending} onChange={(v) => change.mutate({ item: i, n: v })} />}
                    <span className="s-line__price">
                      <b className={old ? 'is-promo' : undefined}>{i.quote ? money(i.quote.total_fcfa) : '—'}</b>
                      {old && <s>{money(old)}</s>}
                    </span>
                  </div>
                )
              })}
              {setting(menu, 'orders.delivery_enabled', true) && (
                <div className="s-line__ship">
                  <SiteIcon name="truck" />
                  <span>
                    Livré {arrivalDay(arrivalHours(menu.settings, city, g.shop.city))} à {city}
                  </span>
                </div>
              )}
            </section>
          ))}
        </div>
        <div className="s-stack">
          <section className="s-total">
            <h2>Votre commande</h2>
            <div>
              <span>{plural(count, 'article')}</span>
              <b>{money(before)}</b>
            </div>
            {before > cart.total_fcfa && (
              <div>
                <span>Remises</span>
                <b className="is-yellow">−{money(before - cart.total_fcfa)}</b>
              </div>
            )}
            {fee != null && setting(menu, 'orders.delivery_enabled', true) && (
              <div>
                <span>
                  {plural(groups.length, 'livraison')}
                  {payable > 0 && ', à partir de'}
                </span>
                <b>{payable > 0 ? money(fee * payable) : groups.length > 1 ? 'Offertes' : 'Offerte'}</b>
              </div>
            )}
            <hr />
            <div className="s-total__sum">
              <span>Articles</span>
              <strong>{money(cart.total_fcfa)}</strong>
            </div>
            {short.length > 0 ? (
              <p>
                Complétez ou retirez {short.map((g) => g.shop.name).join(', ')} pour valider.
              </p>
            ) : cart.complete ? (
              <Link to="/valider" className="s-btn s-btn--yellow">
                Commander
              </Link>
            ) : (
              <p>Corrigez les lignes en rouge avant de commander.</p>
            )}
          </section>
          <section className="s-box">
            <h2 className="s-h3">Vous payez comme vous voulez</h2>
            <p>{pay.join(', ')}.</p>
            {setting(menu, 'returns.enabled', true) && (
              <div className="s-fact">
                <SiteIcon name="clock" />
                <span>
                  <b>Retour pendant {setting(menu, 'returns.window_days', 7)} jours</b>
                  <small>Après la livraison</small>
                </span>
              </div>
            )}
          </section>
        </div>
      </div>
      {more.length > 0 && (
        <Section title="Complétez votre panier" icon="spark" to={`/boutique/${groups[0]!.shop.id}`} more="Voir la boutique">
          <Cards items={more} row />
        </Section>
      )}
    </>
  )
}

/** Commande minimum et livraison offerte d'une boutique (lot 5, maquette L5-7). */
function ShopRules({ shop, city, missing, min, free, from }: { shop: string; city: string; missing: number; min: number; free: number | null; from: number }) {
  if (missing > 0) {
    return (
      <p className="s-rule s-rule--wait" role="status">
        <SiteIcon name="clock" size={19} />
        <span>
          Commande minimum : {money(min)}. Il manque <b>{money(missing)}</b> chez cette boutique.
        </span>
      </p>
    )
  }
  if (free === null) return null
  return (
    <div className="s-rule" role="status">
      <SiteIcon name="truck" size={19} />
      <span>{free === 0 ? `Livraison offerte à ${city}` : <>Encore <b>{money(free)}</b> chez {shop} et la livraison est offerte à {city}.</>}</span>
      {free > 0 && <progress max={from} value={from - free} aria-label="Montant déjà atteint" />}
    </div>
  )
}

export function ShopLine({ shop, children }: { shop: Pick<CartShop, 'id' | 'name' | 'city' | 'logo_path' | 'verified'>; children?: React.ReactNode }) {
  return (
    <div className="s-shopline">
      <ShopLogo shop={shop} size={38} />
      <span className="s-shopline__name">
        <b>
          <QuickPeek kind="shop" id={shop.id} side="client" label={shop.name} /> {shop.verified && <Verified />}
        </b>
        <small>{shop.city}</small>
      </span>
      {children}
    </div>
  )
}
