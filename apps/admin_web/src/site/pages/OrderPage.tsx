import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useParams, useSearchParams } from 'react-router'
import { PaymentLogo } from '../../components/PaymentLogo'
import { getOrderGroup, type OrderGroup, type OrderItem, type OrderPart, rpc, sendProof, SiteError } from '../api'
import { mobileMoney, setting, useSite, whatsappUrl } from '../context'
import { arrivalAt, dateTime, isDone, localPhone, money, overallStatus, plural, statusLabel, statusTone, stepIndex } from '../format'
import { Crumbs, Dialog, Empty, Failed, Loading, Notice, Photo, Star } from '../parts'
import { SiteIcon } from '../SiteIcon'
import { usePageTitle } from '../usePageTitle'
import { askReturn, clientStage, getMyReturns, REASONS, WISHES } from '../../returns/api'
import { ShopLine } from './CartPage'

export function StatusBadge({ status }: { status: string }) {
  return <span className={`s-status s-status--${statusTone(status)}`}>{statusLabel(status)}</span>
}
const errorText = (e: Error) => <Notice>{e.message}</Notice>

export function OrderPage() {
  const { id = '' } = useParams()
  const { member, session } = useSite()
  const [params] = useSearchParams()
  const thanks = params.has('merci')
  const q = useQuery({
    queryKey: ['site', 'order', id],
    queryFn: () => getOrderGroup(id),
    enabled: Boolean(session),
    // Suivi en direct tant que la commande avance.
    refetchInterval: (x) => (x.state.data && !isDone(overallStatus(x.state.data.parts.map((p) => p.status))) ? 60_000 : false),
  })
  usePageTitle(q.data ? `Commande ${q.data.number}` : 'Commande')
  if (!session || (q.isError && q.error instanceof SiteError && q.error.code === 'P0002')) {
    return (
      <Empty icon="box" title="Commande introuvable" text="Connectez-vous, ou retrouvez-la avec son numéro et votre WhatsApp.">
        <Link to={`/connexion?suite=/commande/${id}`} className="s-btn">
          Se connecter
        </Link>
        <Link to="/suivi" className="s-btn s-btn--line">
          Retrouver ma commande
        </Link>
      </Empty>
    )
  }
  if (q.isPending) return <Loading cards={2} />
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  const g = q.data
  const alive = g.parts.filter((p) => p.status !== 'cancelled')
  const going = alive.filter((p) => !isDone(p.status))
  const title = thanks
    ? 'Merci, votre commande est reçue'
    : !alive.length
      ? 'Commande annulée'
      : !going.length
        ? 'Commande livrée'
        : going.every((p) => p.fulfillment === 'delivery')
          ? `${plural(going.length, 'livraison')} en cours`
          : 'Commande en cours'
  const items = g.parts.reduce((a, p) => a + (p.status === 'cancelled' ? 0 : p.items_total_fcfa), 0)
  const fees = alive.reduce((a, p) => a + p.delivery_fee_fcfa, 0)
  const off = alive.reduce((a, p) => a + p.discount_fcfa, 0)
  const address = g.parts.find((p) => p.fulfillment === 'delivery')?.address
  return (
    <>
      <Crumbs items={[{ label: 'Mon compte', to: '/compte' }, { label: 'Mes commandes', to: '/compte/commandes' }, { label: g.number }]} />
      <section className="s-ohead">
        <h1>{title}</h1>
        <p>
          Commande {g.number}, passée le {dateTime(g.created_at)}.{g.parts.length > 1 && ' Chaque vendeur prépare et livre sa part.'}
        </p>
      </section>
      {thanks && !member && (
        <Notice kind="info">
          Notez le numéro {g.number} : avec votre WhatsApp, il suffit pour retrouver la commande. <Link to="/connexion?creer=1">Créer un compte</Link> la garde sur tous vos appareils.
        </Notice>
      )}
      <div className="s-checkout">
        <div className="s-stack">
          {g.parts.map((p) => (
            <Part key={p.id} p={p} orderId={id} many={g.parts.length > 1} />
          ))}
        </div>
        <div className="s-stack">
          <section className="s-box s-sums">
            <div>
              <span>Articles</span>
              <b>{money(items)}</b>
            </div>
            {fees > 0 && (
              <div>
                <span>{plural(alive.filter((p) => p.fulfillment === 'delivery').length, 'livraison')}</span>
                <b>{money(fees)}</b>
              </div>
            )}
            {off > 0 && (
              <div>
                <span>Réductions</span>
                <b>−{money(off)}</b>
              </div>
            )}
            {g.paid_fcfa > 0 && (
              <div>
                <span>Déjà payé</span>
                <b>{money(g.paid_fcfa)}</b>
              </div>
            )}
            <hr />
            <div className="s-sums__total">
              <b>{g.balance_fcfa > 0 ? 'Reste à payer' : 'Total payé'}</b>
              <strong>{money(g.balance_fcfa > 0 ? g.balance_fcfa : g.total_fcfa)}</strong>
            </div>
          </section>
          {alive.length > 0 && <Pay g={g} orderId={id} open={params.has('payer')} />}
          {address && (
            <section className="s-box">
              <h2 className="s-h3 s-h3--icon">
                <i>
                  <SiteIcon name="pin" size={18} />
                </i>
                Livré à
              </h2>
              <span>
                <b>{[address.label, address.city].filter(Boolean).join(', ')}</b>
                <small className="s-block-text">{[address.district, address.landmark].filter(Boolean).join(', ')}</small>
                <small className="s-block-text">{localPhone(g.parts[0]?.contact_phone)}</small>
              </span>
            </section>
          )}
          <Ask number={g.number} />
        </div>
      </div>
    </>
  )
}

function Ask({ number }: { number: string }) {
  const { menu } = useSite()
  return (
    <a className="s-box s-ask" href={whatsappUrl(menu, `Bonjour, une question sur ma commande ${number}.`)} target="_blank" rel="noreferrer">
      <SiteIcon name="chat" />
      Une question ? Écrire à BurkiBuy
    </a>
  )
}

function Steps({ p }: { p: OrderPart }) {
  const at = stepIndex(p.status)
  if (at == null) return null
  const pickup = p.fulfillment === 'pickup'
  const names = [at === 0 ? 'À confirmer' : 'Confirmée', 'Prête', pickup ? 'À retirer' : 'En route', pickup ? 'Retirée' : 'Livrée']
  const codes = [['approved'], ['ready'], ['out_for_delivery', 'ready_for_pickup'], ['delivered', 'collected']]
  const when = (k: number) => {
    const e = p.events.filter((x) => codes[k]!.includes(x.to_status)).at(-1)
    return e ? dateTime(e.created_at).split(' à ')[1] : undefined
  }
  // « Confirmée » seulement : le vendeur prépare, l'étape « Prête » reste en cours.
  const ready = !['approved', 'production_preparation', 'in_production', 'quality_control'].includes(p.status)
  return (
    <ol className="s-track">
      {names.map((n, k) => {
        const done = k < at || at === 3 || (k === 1 && at === 1 && ready)
        const now = !done && k === at
        return (
          <li key={n} className={done ? 'is-done' : now ? 'is-now' : undefined} aria-current={now ? 'step' : undefined}>
            <i>{done && <SiteIcon name="check" size={14} stroke={2.4} />}</i>
            <span>{n}</span>
            <small>{when(k)}</small>
          </li>
        )
      })}
    </ol>
  )
}

function Part({ p, orderId, many }: { p: OrderPart; orderId: string; many: boolean }) {
  const { menu } = useSite()
  const queryClient = useQueryClient()
  const [asking, setAsking] = useState(false)
  const [review, setReview] = useState<OrderItem | null>(null)
  const [back, setBack] = useState<OrderItem | null>(null)
  const returns = useQuery({ queryKey: ['site', 'returns', p.id], queryFn: () => getMyReturns(p.id), enabled: isDone(p.status) })
  const cancel = useMutation({
    mutationFn: () => rpc('cancel_order', { p_order_id: p.id }),
    onSuccess: async () => {
      setAsking(false)
      await queryClient.invalidateQueries({ queryKey: ['site', 'order', orderId] })
      await queryClient.invalidateQueries({ queryKey: ['site', 'orders'] })
    },
  })
  const due = p.balance_fcfa ?? p.total_fcfa - p.paid_fcfa
  const message = p.step_messages.filter((m) => m.to_status === p.status).at(-1)?.message
  const eta = p.estimated_delivery_at ? arrivalAt(p.estimated_delivery_at) : null
  const who = p.shop.is_platform ? 'BurkiBuy' : 'Le vendeur'
  const note =
    p.status === 'received' ? (
      <Notice kind="wait">{who} doit confirmer. Nous le relançons si besoin.</Notice>
    ) : p.status === 'out_for_delivery' ? (
      <Notice kind="ok">
        {eta && `Arrivée prévue ${eta.toLowerCase()}. `}
        {due > 0 && `Préparez ${money(due)}.`}
      </Notice>
    ) : p.status === 'ready_for_pickup' ? (
      <Notice kind="ok">
        À retirer : {p.pickup_place ?? 'lieu communiqué par BurkiBuy'}. {due > 0 && `À payer sur place : ${money(due)}.`}
      </Notice>
    ) : !isDone(p.status) && p.status !== 'cancelled' && eta && p.fulfillment === 'delivery' ? (
      <Notice kind="info">Livraison prévue {eta.toLowerCase()}.</Notice>
    ) : null
  const returnable = setting(menu, 'returns.enabled', true) && isDone(p.status)
  return (
    <section className="s-box">
      <ShopLine shop={p.shop}>
        <StatusBadge status={p.status} />
      </ShopLine>
      <Steps p={p} />
      {note}
      {message && <Notice kind="info">{message}</Notice>}
      {p.items.map((i) => {
        const asked = returns.data?.find((r) => r.order_item_id === i.id)
        return (
          <div className="s-line s-line--small" key={i.id}>
            <span className="s-line__pic">
              <Photo path={p.thumbs[i.id]} />
            </span>
            <div className="s-line__text">
              <b>{i.title}</b>
              <small>{i.lines.map((l) => [l.size && `Taille ${l.size}`, l.color_name, `quantité ${l.quantity}`].filter(Boolean).join(', ')).join(' ; ')}</small>
              <span className="s-line__acts">
                {i.can_review && (
                  <button type="button" className="s-textbtn" onClick={() => setReview(i)}>
                    {i.review ? 'Modifier mon avis' : 'Donner mon avis'}
                  </button>
                )}
                {asked && (
                  <Link to={`/compte/retours/${asked.id}`} className="s-textbtn">
                    Retour : {clientStage(asked).label.toLowerCase().replace('burkibuy', 'BurkiBuy')}
                  </Link>
                )}
                {returnable && !asked && (
                  <button type="button" className="s-textbtn" onClick={() => setBack(i)}>
                    Demander un retour
                  </button>
                )}
              </span>
            </div>
            <b>{money(i.total_fcfa)}</b>
          </div>
        )
      })}
      <div className="s-row">
        <span>{p.fulfillment === 'pickup' ? 'Retrait' : 'Livraison'}</span>
        <b>{p.delivery_fee_fcfa > 0 ? money(p.delivery_fee_fcfa) : 'Gratuit'}</b>
      </div>
      {p.courier?.phone && (
        <a className="s-btn s-btn--soft" href={`tel:${p.courier.phone}`}>
          <SiteIcon name="phone" size={18} />
          Appeler le livreur
        </a>
      )}
      {p.can_cancel && (
        <button type="button" className="s-btn s-btn--danger" onClick={() => setAsking(true)}>
          Annuler cette {many ? 'partie' : 'commande'}
        </button>
      )}
      {asking && (
        <Dialog title="Annuler ?" onClose={() => setAsking(false)}>
          <p>
            {p.shop.name}, {money(p.total_fcfa)}. Cette action est définitive.
          </p>
          {cancel.isError && errorText(cancel.error)}
          <div className="s-actions">
            <button type="button" className="s-btn s-btn--danger" disabled={cancel.isPending} onClick={() => cancel.mutate()}>
              Oui, annuler
            </button>
            <button type="button" className="s-btn s-btn--line" onClick={() => setAsking(false)}>
              Garder
            </button>
          </div>
        </Dialog>
      )}
      {review && <ReviewDialog item={review} orderId={orderId} onClose={() => setReview(null)} />}
      {back && <ReturnDialog item={back} part={p} onClose={() => setBack(null)} />}
    </section>
  )
}

/** Paiement mobile : numéros de BurkiBuy, puis capture de la transaction ; en une fois pour toute la commande. */
function Pay({ g, orderId, open }: { g: OrderGroup; orderId: string; open: boolean }) {
  const { menu, notify } = useSite()
  const queryClient = useQueryClient()
  const methods = mobileMoney(menu)
  const [sending, setSending] = useState(open)
  const [method, setMethod] = useState<string>(methods[0]?.code ?? 'orange_money')
  const [amount, setAmount] = useState(String(g.balance_fcfa))
  const [file, setFile] = useState<File | null>(null)
  const send = useMutation({
    mutationFn: () => sendProof(orderId, method, Number(amount), file!, g.parts.length > 1),
    onSuccess: async () => {
      setSending(false)
      notify('Capture envoyée. BurkiBuy la vérifie.')
      await queryClient.invalidateQueries({ queryKey: ['site', 'order', orderId] })
    },
  })
  if (g.balance_fcfa <= 0 || !methods.length || !setting(menu, 'payments.proofs_enabled', true)) return null
  if (g.proof_pending) return <Notice kind="wait">Votre capture de paiement est en cours de vérification.</Notice>
  return (
    <section className="s-box">
      <h2 className="s-h3 s-h3--icon">
        <i>
          <SiteIcon name="mobile" size={18} />
        </i>
        Payer maintenant par mobile money
      </h2>
      <p className="s-muted">Facultatif : vous pouvez aussi payer à la réception.</p>
      {methods.map((m) => (
        <div className="s-row" key={m.code}>
          <span>
            <b>
              <PaymentLogo method={m.code} />
              {m.label}
            </b>
            <small>Au nom de {m.holder}</small>
          </span>
          <b>{localPhone(m.number)}</b>
          <button
            type="button"
            className="s-btn s-btn--soft"
            onClick={() => void navigator.clipboard.writeText(localPhone(m.number).replace(/\s/g, '')).then(() => notify('Numéro copié.'))}
          >
            Copier
          </button>
        </div>
      ))}
      <button type="button" className="s-btn s-btn--line" onClick={() => setSending(true)}>
        Envoyer la capture
      </button>
      {sending && (
        <Dialog title="Payer par mobile money" onClose={() => setSending(false)}>
          <form
            className="s-stack"
            onSubmit={(e) => {
              e.preventDefault()
              send.mutate()
            }}
          >
            <ol className="s-how">
              <li>
                Envoyez <b>{money(g.balance_fcfa)}</b> à l’un de ces numéros, au nom de BurkiBuy.
                {methods.map((m) => (
                  <span key={m.code} className="s-block-text">
                    {m.label} : <b>{localPhone(m.number)}</b>
                  </span>
                ))}
              </li>
              <li>Faites une capture du message de confirmation.</li>
              <li>Envoyez-la ici.</li>
            </ol>
            <label className="s-field">
              Moyen utilisé
              <select value={method} onChange={(e) => setMethod(e.target.value)}>
                {methods.map((m) => (
                  <option key={m.code} value={m.code}>
                    {m.label}
                  </option>
                ))}
              </select>
            </label>
            <label className="s-field">
              Montant envoyé (F)
              <input inputMode="numeric" value={amount} onChange={(e) => setAmount(e.target.value.replace(/\D/g, ''))} />
            </label>
            <label className="s-field">
              Capture de la transaction
              <input type="file" accept="image/png,image/jpeg,image/webp" onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
            </label>
            {send.isError && errorText(send.error)}
            <button type="submit" className="s-btn" disabled={!file || !Number(amount) || send.isPending}>
              {send.isPending ? 'Envoi…' : 'Envoyer'}
            </button>
          </form>
        </Dialog>
      )}
    </section>
  )
}

export function ReviewDialog({ item, orderId, onClose }: { item: OrderItem; orderId: string; onClose: () => void }) {
  const queryClient = useQueryClient()
  const { member, notify } = useSite()
  const [rating, setRating] = useState(item.review?.rating ?? 0)
  const [text, setText] = useState(item.review?.comment ?? '')
  const send = useMutation({
    mutationFn: () => rpc('submit_review', { p_order_item_id: item.id, p_rating: rating, p_comment: text.trim() || null }),
    onSuccess: async () => {
      notify('Merci pour votre avis.')
      onClose()
      await queryClient.invalidateQueries({ queryKey: ['site', 'order', orderId] })
      await queryClient.invalidateQueries({ queryKey: ['site', 'orders'] })
    },
  })
  return (
    <Dialog title="Votre avis" onClose={onClose}>
      {!member ? (
        <>
          <p>Un compte est nécessaire pour noter vos articles.</p>
          <Link to="/connexion?creer=1" className="s-btn">
            Créer un compte
          </Link>
        </>
      ) : (
        <form
          className="s-stack"
          onSubmit={(e) => {
            e.preventDefault()
            send.mutate()
          }}
        >
          <b>{item.title}</b>
          <div className="s-ratepick" role="radiogroup" aria-label="Note">
            {[1, 2, 3, 4, 5].map((n) => (
              <button key={n} type="button" role="radio" aria-checked={rating === n} aria-label={`${n} sur 5`} onClick={() => setRating(n)}>
                <Star on={n <= rating} size={34} />
              </button>
            ))}
          </div>
          <label className="s-field">
            Commentaire (facultatif)
            <textarea rows={4} maxLength={1000} value={text} onChange={(e) => setText(e.target.value)} />
          </label>
          {send.isError && errorText(send.error)}
          <button type="submit" className="s-btn" disabled={!rating || send.isPending}>
            Publier mon avis
          </button>
        </form>
      )}
    </Dialog>
  )
}

function ReturnDialog({ item, part, onClose }: { item: OrderItem; part: OrderPart; onClose: () => void }) {
  const { member, menu, notify } = useSite()
  const queryClient = useQueryClient()
  const [reason, setReason] = useState('defective')
  const [wish, setWish] = useState('exchange')
  const [text, setText] = useState('')
  const [file, setFile] = useState<File | null>(null)
  const send = useMutation({
    mutationFn: () => askReturn(part.id, item.id, reason, wish, text, file),
    onSuccess: async () => {
      notify('Demande envoyée.')
      onClose()
      await queryClient.invalidateQueries({ queryKey: ['site', 'returns'] })
    },
  })
  return (
    <Dialog title="Demander un retour" onClose={onClose}>
      {!member ? (
        <>
          <p>Un compte est nécessaire pour demander un retour.</p>
          <Link to="/connexion?creer=1" className="s-btn">
            Créer un compte
          </Link>
        </>
      ) : (
        <form
          className="s-stack"
          onSubmit={(e) => {
            e.preventDefault()
            send.mutate()
          }}
        >
          <b>{item.title}</b>
          <label className="s-field">
            Motif
            <select value={reason} onChange={(e) => setReason(e.target.value)}>
              {Object.entries(REASONS).map(([k, l]) => (
                <option key={k} value={k}>
                  {l}
                </option>
              ))}
            </select>
          </label>
          <label className="s-field">
            Vous souhaitez
            <select value={wish} onChange={(e) => setWish(e.target.value)}>
              {Object.entries(WISHES).map(([k, l]) => (
                <option key={k} value={k}>
                  {l}
                </option>
              ))}
            </select>
          </label>
          <label className="s-field">
            Précisions (facultatif)
            <textarea rows={3} maxLength={1000} value={text} onChange={(e) => setText(e.target.value)} />
          </label>
          <label className="s-field">
            Photo (facultatif)
            <input type="file" accept="image/png,image/jpeg" onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
          </label>
          <p className="s-muted">
            {setting(menu, 'returns.conditions', '')} {setting(menu, 'returns.client_pays', true) && 'Si le retour est accepté, le transport de l’article rendu est à votre charge.'}
          </p>
          {!part.shop.is_platform && <p className="s-muted">Le vendeur vous répond sous {setting(menu, 'returns.seller_hours', 48)} h. Sans réponse, BurkiBuy décide.</p>}
          {send.isError && errorText(send.error)}
          <button type="submit" className="s-btn" disabled={send.isPending}>
            Envoyer la demande
          </button>
        </form>
      )}
    </Dialog>
  )
}
