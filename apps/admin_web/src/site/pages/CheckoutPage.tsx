import { useMyOffers, VoucherCard } from '../Offers'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useNavigate } from 'react-router'
import { LEGAL_PATHS } from '../../features/legal/legalPaths'
import { PaymentLogo } from '../../components/PaymentLogo'
import { NO_PLACE, type Place } from '../../ui/place/place'
import { PlaceFields } from '../../ui/place/PlaceFields'
import { type CartShop, placeOrder, rpc, saveAddress, saveProfile, SiteError } from '../api'
import { cities, mobileMoney, setting, useAddresses, useCart, usePreferences, useProfile, useSite } from '../context'
import { arrivalLabel, localPhone, money, plural, toE164 } from '../format'
import { arrivalHours, missingFree, missingMin, shareDiscount } from '../rules'
import { Empty, Failed, Loading, Notice, Photo } from '../parts'
import { SiteIcon, type SiteIconName } from '../SiteIcon'
import { usePageTitle } from '../usePageTitle'
import { claimVisits } from './ShortLinkPage'
import { cartGroups, itemCount, lineLabel, regularOf, splitName } from '../logic'
import { useCartCards } from '../useCartCards'
import { ShopLine } from './CartPage'

type Mode = 'delivery' | 'pickup'

const validEmail = (v: string) => /^[^@\s]+@[^@\s]+\.[a-z]{2,}$/i.test(v.trim())

export function CheckoutPage() {
  usePageTitle('Valider la commande')
  const { menu, city, session, member } = useSite()
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  const userId = session?.user.id
  const cartQuery = useCart(userId)
  const profile = useProfile()
  const addresses = useAddresses()
  const vouchers = useMyOffers().data?.vouchers
  const cart = cartQuery.data
  const cards = useCartCards(cart)
  const groups = cartGroups(cart)
  // Créée une fois et gardée à chaque nouvel essai : une validation répétée renvoie la même commande.
  const [key] = useState(() => crypto.randomUUID())
  const [chosen, setChosen] = useState<Record<string, Mode>>({})
  const [name, setName] = useState('')
  const [phone, setPhone] = useState('')
  const [email, setEmail] = useState('')
  const [offers, setOffers] = useState(false)
  const [town, setTown] = useState(city)
  const [place, setPlace] = useState('')
  const [spot, setSpot] = useState<Place>(NO_PLACE)
  const [addressId, setAddressId] = useState<string | null>(null)
  const [picking, setPicking] = useState(false)
  const [adding, setAdding] = useState(false)
  // Boutiques payées maintenant par choix du client ; celles sans paiement à la livraison le sont toujours.
  const [chosenNow, setPayNow] = useState<string[] | null>(null)
  const preferred = usePreferences(userId, member).data?.payment
  const [note, setNote] = useState('')
  const [code, setCode] = useState('')
  const [promo, setPromo] = useState<{ code: string; discount_fcfa: number; shop_id?: string | null; shop?: string | null } | null>(null)

  // Paiement préféré : déjà choisi, modifiable à chaque commande.
  const payNow = chosenNow ?? (preferred === 'orange_money' || preferred === 'moov_money' ? groups.map((g) => g.shop.id) : [])

  const modesOf = (s: CartShop): Mode[] => [
    ...(setting(menu, 'orders.delivery_enabled', true) ? (['delivery'] as const) : []),
    ...((s.is_platform ? setting(menu, 'orders.pickup_enabled', true) : s.pickup) ? (['pickup'] as const) : []),
  ]
  const modes: Record<string, Mode> = {}
  for (const g of groups) {
    const allowed = modesOf(g.shop)
    const m = chosen[g.shop.id]
    if (allowed.length) modes[g.shop.id] = m && allowed.includes(m) ? m : allowed[0]!
  }
  const deliveries = Object.values(modes).filter((m) => m === 'delivery').length
  const saved = addresses.data ?? []
  const withContact = profile.isSuccess && !profile.data?.whatsapp_e164
  const withAddress = deliveries > 0 && (adding || (addresses.isSuccess && saved.length === 0))
  const current = saved.find((a) => a.id === addressId) ?? saved[0]
  const target = withAddress ? town : current?.city
  const fee = useQuery({
    queryKey: ['site', 'fee', target],
    queryFn: () => rpc<number>('delivery_quote', { p_city: target }),
    enabled: Boolean(session && target) && deliveries > 0,
    staleTime: 60_000,
  })
  const applyPromo = useMutation({
    mutationFn: async (voucher: string | null) => {
      const r = await rpc<{ code?: string; discount_fcfa?: number; shop_id?: string | null; shop?: string | null; error?: string }>('check_promo_code', { p_code: voucher ?? code.trim() })
      if (r.error) throw new SiteError(r.error)
      return { code: r.code!, discount_fcfa: r.discount_fcfa!, shop_id: r.shop_id, shop: r.shop }
    },
    onSuccess: setPromo,
    onError: () => setPromo(null),
  })
  const methods = mobileMoney(menu)
  const canPayNow = methods.length > 0 && setting(menu, 'payments.proofs_enabled', true)
  const items = cart?.total_fcfa ?? 0
  const discount = Math.min(promo?.discount_fcfa ?? 0, items)
  const totals = groups.map((g) => g.items.reduce((a, i) => a + (i.quote?.total_fcfa ?? 0), 0))
  // Le code d'une boutique ne baisse que sa partie.
  const shares = shareDiscount(totals, discount, promo?.shop_id ? groups.findIndex((g) => g.shop.id === promo.shop_id) : null)
  /** Livraison offerte par boutique, après réduction ; même calcul que le serveur. */
  const offered = (i: number) => modes[groups[i]!.shop.id] === 'delivery' && Boolean(target) && missingFree(cart?.rules, target!, totals[i]! - shares[i]!) === 0
  const paidDeliveries = groups.filter((g, i) => modes[g.shop.id] === 'delivery' && !offered(i)).length
  const short = groups.filter((_, i) => missingMin(cart?.rules, totals[i]!) > 0)
  const fees = deliveries === 0 ? 0 : fee.data != null ? fee.data * paidDeliveries : null
  const total = fees == null ? null : items + fees - discount
  // Paiement boutique par boutique (maquette P-Valider, 29/12/2026).
  const now = (shop: CartShop) => shop.cod === false || (canPayNow && payNow.includes(shop.id))
  // La livraison se paie en espèces au livreur : jamais à l'avance (B87).
  const partTotal = (g: (typeof groups)[number]) => {
    const i = groups.indexOf(g)
    return totals[i]! - shares[i]!
  }
  const nowGroups = groups.filter((g) => now(g.shop))
  const payNowFcfa = nowGroups.reduce((a, g) => a + partTotal(g), 0)
  const blocked = nowGroups.length > 0 && !canPayNow

  const send = useMutation({
    mutationFn: async () => {
      if (!member && email.trim()) {
        if (!validEmail(email)) throw new SiteError('Adresse e-mail non valide.')
        await rpc('set_my_contact_email', { p_email: email.trim(), p_promotions: offers })
      }
      if (withContact) {
        const e164 = toE164(phone)
        if (!e164) throw new SiteError('Numéro WhatsApp : saisissez les 8 chiffres.')
        await saveProfile(userId!, { ...splitName(name), whatsapp_e164: e164 })
      }
      let id = deliveries > 0 && !withAddress ? (current?.id ?? null) : null
      if (withAddress) {
        if (!place.trim()) throw new SiteError('Indiquez votre quartier et un repère.')
        id = await saveAddress(userId!, { label: 'Livraison', city: town, place, makeDefault: saved.length === 0, spot })
        // Enregistrée : un nouvel essai la reprend au lieu d'en créer une autre.
        setAddressId(id)
        setAdding(false)
        await queryClient.invalidateQueries({ queryKey: ['site', 'addresses'] })
      }
      claimVisits()
      return placeOrder({ key, modes, addressId: id, note, expectedTotal: total!, promo: promo?.code ?? null, payNow: payNow.filter((x) => x in modes) })
    },
    onSuccess: async (o) => {
      void queryClient.invalidateQueries({ queryKey: ['site', 'cart'] })
      void queryClient.invalidateQueries({ queryKey: ['site', 'orders'] })
      void queryClient.invalidateQueries({ queryKey: ['site', 'profile'] })
      // Parties à payer tout de suite : le paiement s'ouvre sur la commande (capture rattachée à ces parties).
      const pay = (o.orders ?? []).filter((x) => x.pay_first).map((x) => x.id)
      await navigate(`/commande/${o.id}?merci=1${pay.length ? `&payer=${pay.join(',')}` : ''}`, { replace: true })
    },
    // Prix revu ou article épuisé : le panier est relu pour montrer l'état réel.
    onError: () => {
      void queryClient.invalidateQueries({ queryKey: ['site', 'cart'] })
      // BurkiBuy vient peut-être de fermer pour maintenance.
      void queryClient.invalidateQueries({ queryKey: ['site', 'menu'] })
    },
  })

  if (session && cartQuery.isPending) return <Loading cards={3} />
  if (cartQuery.isError) return <Failed error={cartQuery.error} retry={() => void cartQuery.refetch()} />
  if (!cart || !groups.length) {
    return (
      <Empty icon="cart" title="Votre panier est vide">
        <Link to="/" className="s-btn">
          Voir les articles
        </Link>
      </Empty>
    )
  }
  const count = itemCount(cart.items)
  const before = cart.items.reduce((a, i) => a + (regularOf(i, cards.get(i.product_id)) ?? i.quote?.total_fcfa ?? 0), 0)
  const ready =
    cart.complete && short.length === 0 && total != null && Object.keys(modes).length === groups.length && !blocked && !send.isPending && profile.isSuccess && addresses.isSuccess
  const head = (icon: SiteIconName, title: string) => (
    <h2 className="s-h3 s-h3--icon">
      <i>
        <SiteIcon name={icon} size={18} />
      </i>
      {title}
    </h2>
  )
  const pickupPlace = (s: CartShop) =>
    s.is_platform ? setting(menu, 'orders.pickup_place', '') || 'Lieu de retrait communiqué par BurkiBuy' : ['Chez ' + s.name, s.district, s.city].filter(Boolean).join(', ')

  return (
    <form
      className="s-stack"
      noValidate
      onSubmit={(e) => {
        e.preventDefault()
        if (ready) send.mutate()
      }}
    >
      <div className="s-titlebar">
        <h1 className="s-title">Valider la commande</h1>
        <ol className="s-steps">
          <li className="is-done">
            <i>
              <SiteIcon name="check" size={15} />
            </i>
            Panier
          </li>
          <li aria-current="step">
            <i>2</i>Livraison et paiement
          </li>
          <li>
            <i>3</i>Confirmation
          </li>
        </ol>
      </div>
      <div className="s-checkout">
        <div className="s-stack">
          {!member && (
            <section className="s-box s-row">
              <span>
                <b>Pas besoin de compte</b>
                <small>Déjà un compte ? Retrouvez vos adresses et vos commandes.</small>
              </span>
              <Link to="/connexion?suite=/valider" className="s-textbtn">
                Se connecter
              </Link>
            </section>
          )}
          {(withContact || !member) && (
            <section className="s-box">
              {head('user', 'Vos coordonnées')}
              {withContact && (
                <>
                  <label className="s-field">
                    Nom et prénom (facultatif)
                    <input autoComplete="name" maxLength={80} value={name} onChange={(e) => setName(e.target.value)} />
                  </label>
                  <label className="s-field">
                    Numéro WhatsApp
                    <input type="tel" autoComplete="tel-national" placeholder="70 00 00 00" value={phone} onChange={(e) => setPhone(e.target.value)} />
                    <small>Pour la livraison et pour retrouver votre commande.</small>
                  </label>
                </>
              )}
              {!member && (
                <>
                  <label className="s-field">
                    E-mail (facultatif)
                    <input type="email" autoComplete="email" placeholder="nom@exemple.bf" value={email} onChange={(e) => setEmail(e.target.value)} />
                    <small>Pour recevoir le suivi et le reçu.</small>
                  </label>
                  {email.trim() && (
                    <label className="s-check">
                      <input type="checkbox" checked={offers} onChange={(e) => setOffers(e.target.checked)} />
                      <span>Recevoir aussi les offres et nouveautés</span>
                    </label>
                  )}
                </>
              )}
            </section>
          )}
          {deliveries > 0 && (
            <section className="s-box">
              {head('pin', 'Adresse de livraison')}
              {withAddress ? (
                <>
                  <label className="s-field">
                    Ville
                    <select value={town} onChange={(e) => setTown(e.target.value)}>
                      {cities(menu).map((c) => (
                        <option key={c}>{c}</option>
                      ))}
                    </select>
                  </label>
                  <label className="s-field">
                    Quartier et repère
                    <input maxLength={200} placeholder="Gounghin, près de la pharmacie" value={place} onChange={(e) => setPlace(e.target.value)} />
                  </label>
                  <PlaceFields
                    value={spot}
                    city={town}
                    position={setting(menu, 'addresses.position', false)}
                    voice={setting(menu, 'addresses.voice', false)}
                    onChange={setSpot}
                  />
                  {saved.length > 0 && (
                    <button type="button" className="s-textbtn" onClick={() => setAdding(false)}>
                      Garder une adresse enregistrée
                    </button>
                  )}
                </>
              ) : picking ? (
                <fieldset className="s-radios">
                  <legend className="s-hidden">Adresse</legend>
                  {saved.map((a) => (
                    <label key={a.id} className="s-check">
                      <input
                        type="radio"
                        name="adresse"
                        checked={a.id === current?.id}
                        onChange={() => {
                          setAddressId(a.id)
                          setPicking(false)
                        }}
                      />
                      <span>
                        <b>
                          {a.label}, {a.city}
                        </b>
                        <small>{[a.district, a.landmark].filter(Boolean).join(', ')}</small>
                      </span>
                    </label>
                  ))}
                  <button type="button" className="s-textbtn" onClick={() => setAdding(true)}>
                    Nouvelle adresse
                  </button>
                </fieldset>
              ) : (
                current && (
                  <div className="s-row">
                    <span>
                      <b>
                        {current.label}, {current.city}
                      </b>
                      <small>{[current.district, current.landmark].filter(Boolean).join(', ')}</small>
                      <small>{localPhone(current.phone ?? profile.data?.whatsapp_e164)}</small>
                    </span>
                    <button type="button" className="s-textbtn" onClick={() => setPicking(true)}>
                      Changer
                    </button>
                  </div>
                )
              )}
              {fee.isError && <Notice>{fee.error.message}</Notice>}
            </section>
          )}
          {groups.map((g, at) => {
            const allowed = modesOf(g.shop)
            const mode = modes[g.shop.id]
            return (
              <section className="s-box" key={g.shop.id}>
                <ShopLine shop={g.shop} />
                {allowed.length === 0 ? (
                  <Notice>Ce vendeur ne livre pas et ne propose pas de retrait pour le moment.</Notice>
                ) : (
                  <div className="s-modes" role="radiogroup" aria-label={`Remise par ${g.shop.name}`}>
                    {allowed.map((m) => (
                      <label key={m} className={m === mode ? 'is-on' : undefined}>
                        <input type="radio" name={`mode-${g.shop.id}`} checked={m === mode} onChange={() => setChosen({ ...chosen, [g.shop.id]: m })} />
                        <SiteIcon name={m === 'delivery' ? 'truck' : 'pin'} />
                        {m === 'delivery' ? 'Livraison' : 'Retrait'}
                      </label>
                    ))}
                  </div>
                )}
                {g.items.map((i) => (
                  <div className="s-line s-line--small" key={i.id}>
                    <span className="s-line__pic">
                      <Photo path={cards.get(i.product_id)?.thumb} />
                    </span>
                    <div className="s-line__text">
                      <b>{i.title}</b>
                      <small>{[lineLabel(i), `quantité ${itemCount([i])}`].filter(Boolean).join(', ')}</small>
                      {i.error && <Notice>{i.error}</Notice>}
                    </div>
                    <b>{money(i.quote?.total_fcfa)}</b>
                  </div>
                ))}
                <div className="s-row">
                  <span>{mode === 'pickup' ? pickupPlace(g.shop) : target ? `Livré ${arrivalLabel(arrivalHours(menu.settings, target, g.shop.city)).toLowerCase()}` : 'Livraison'}</span>
                  <b>{mode === 'pickup' ? 'Gratuit' : offered(at) ? 'Offerte' : fee.data != null ? money(fee.data) : '…'}</b>
                </div>
              </section>
            )
          })}
          <section className="s-box">
            {head('wallet', 'Paiement')}
            {groups.map((g) => (
              <div className="s-paypart" key={g.shop.id}>
                <div className="s-row">
                  <b>{g.shop.name}</b>
                  <b>{total != null ? money(partTotal(g)) : '…'}</b>
                </div>
                {g.shop.cod === false ? (
                  <Notice>À payer maintenant : cette boutique ne prend pas le paiement à la livraison.</Notice>
                ) : canPayNow ? (
                  <div className="s-pays s-pays--two" role="radiogroup" aria-label={`Paiement de ${g.shop.name}`}>
                    <label className={!now(g.shop) ? 'is-on' : undefined}>
                      <input type="radio" name={`pay-${g.shop.id}`} checked={!now(g.shop)} onChange={() => setPayNow(payNow.filter((x) => x !== g.shop.id))} />
                      <span>
                        <b>À la livraison</b>
                      </span>
                    </label>
                    <label className={now(g.shop) ? 'is-on' : undefined}>
                      <input type="radio" name={`pay-${g.shop.id}`} checked={now(g.shop)} onChange={() => setPayNow([...payNow.filter((x) => x !== g.shop.id), g.shop.id])} />
                      <span>
                        <b>Maintenant</b>
                      </span>
                    </label>
                  </div>
                ) : (
                  <small className="s-muted">Articles à la réception, en espèces ou par mobile money.</small>
                )}
              </div>
            ))}
            {blocked ? (
              <Notice>Le paiement mobile est indisponible pour le moment : retirez les articles des boutiques qui le demandent.</Notice>
            ) : (
              canPayNow && (
                <p className="s-paylogos">
                  <PaymentLogo method="orange_money" size={28} />
                  <PaymentLogo method="moov_money" size={28} />
                  <small className="s-muted">Maintenant : à BurkiBuy. Une boutique reçoit sa commande une fois votre paiement vérifié.</small>
                </p>
              )
            )}
          </section>
          <section className="s-box">
            <label className="s-field">
              Note pour {groups.length > 1 ? 'les vendeurs' : 'le vendeur'} (facultatif)
              <input maxLength={500} placeholder="Ex. livrer après 17 h" value={note} onChange={(e) => setNote(e.target.value)} />
            </label>
          </section>
        </div>
        <div className="s-stack s-sticky">
          <section className="s-total">
            <h2>Votre commande</h2>
            <div>
              <span>{plural(count, 'article')}</span>
              <b>{money(before)}</b>
            </div>
            {before > items && (
              <div>
                <span>Remises</span>
                <b className="is-yellow">−{money(before - items)}</b>
              </div>
            )}
            {deliveries > 0 && (
              <div>
                <span>{plural(deliveries, 'livraison')}</span>
                <b>{fees == null ? '…' : fees === 0 ? (deliveries > 1 ? 'Offertes' : 'Offerte') : money(fees)}</b>
              </div>
            )}
            {promo && (
              <div>
                <span>
                  Code {promo.code}
                  {promo.shop && `, chez ${promo.shop}`}
                </span>
                <b className="is-yellow">−{money(discount)}</b>
              </div>
            )}
            {!promo && vouchers?.map((v) => <VoucherCard key={v.code} v={v} busy={applyPromo.isPending} onUse={() => applyPromo.mutate(v.code)} />)}
            <div className="s-total__promo">
              <input
                aria-label="Code promo"
                placeholder="Code promo"
                maxLength={40}
                value={code}
                onChange={(e) => {
                  setCode(e.target.value)
                  setPromo(null)
                }}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') {
                    e.preventDefault()
                    if (code.trim()) applyPromo.mutate(null)
                  }
                }}
              />
              <button type="button" disabled={!code.trim() || applyPromo.isPending} onClick={() => applyPromo.mutate(null)}>
                Appliquer
              </button>
            </div>
            {applyPromo.isError && !promo && (
              <p role="alert" className="is-yellow">
                {applyPromo.error.message}
              </p>
            )}
            <hr />
            <div className="s-total__sum">
              <span>Total</span>
              <strong>{total == null ? '…' : money(total)}</strong>
            </div>
            {payNowFcfa > 0 && total != null && (
              <>
                <div>
                  <span>À payer maintenant</span>
                  <b>{money(payNowFcfa)}</b>
                </div>
                {total - (fees ?? 0) - payNowFcfa > 0 && (
                  <div>
                    <span>Articles, à payer à la réception</span>
                    <b>{money(total - (fees ?? 0) - payNowFcfa)}</b>
                  </div>
                )}
              </>
            )}
            {(fees ?? 0) > 0 && (
              <div>
                <span>Livraison, en espèces au livreur</span>
                <b>{money(fees)}</b>
              </div>
            )}
            <button type="submit" className="s-btn s-btn--yellow" disabled={!ready}>
              {send.isPending ? 'Envoi…' : payNowFcfa > 0 && total != null ? `Commander et payer ${money(payNowFcfa)}` : 'Confirmer la commande'}
            </button>
          </section>
          {short.length > 0 && <Notice kind="wait">Commande minimum : {money(cart.rules!.min_shop)} par boutique. Complétez ou retirez {short.map((g) => g.shop.name).join(', ')}.</Notice>}
          {send.isError && <Notice>{send.error.message}</Notice>}
          <p className="s-muted">
            En commandant, vous acceptez les <Link to={LEGAL_PATHS.cgu}>conditions d’utilisation</Link> de BurkiBuy.
          </p>
        </div>
      </div>
    </form>
  )
}
