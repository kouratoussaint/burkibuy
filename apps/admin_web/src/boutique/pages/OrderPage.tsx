import { PlaceCard } from '../../ui/place/PlaceCard'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../../features/peek/QuickPeek'
import { Fragment, useState } from 'react'
import { useParams } from 'react-router'
import { PaymentLogo } from '../../components/PaymentLogo'
import { useSite } from '../../site/context'
import { Failed, Loading, Notice } from '../../site/parts'
import { dateTime, localPhone, money, plural } from '../../site/format'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { initialsOf } from '../../ui/format'
import { getShopOrder, KEY, type OrderAction, orderStep, type SellerOrder } from '../api'
import { moment, orderStepIndex, orderSteps, rate, sellerStatus } from '../logic'
import { Box, Choices, Confirm, Head, Line, Pill, Thumb, Two } from '../parts'

const MAIN: Partial<Record<OrderAction, string>> = { confirm: 'Confirmer la commande', ready: 'La commande est prête', depart: 'Je pars livrer' }
const DONE: Record<OrderAction, string> = {
  confirm: 'Commande confirmée. Le client est prévenu.',
  ready: 'Commande prête.',
  depart: 'Le client est prévenu de votre départ.',
  deliver: 'Commande terminée. Merci !',
  refuse: 'Commande annulée. Le client est prévenu.',
  absent: 'Noté. Convenez d’une nouvelle livraison.',
}

export function SellerOrderPage() {
  const { id = '' } = useParams()
  const query = useQuery({ queryKey: [KEY, 'order', id], queryFn: () => getShopOrder(id), refetchInterval: 120_000 })
  usePageTitle(query.data?.number ?? 'Commande')
  if (query.isPending) return <Loading cards={3} />
  if (query.isError) return <Failed error={query.error} retry={() => void query.refetch()} />
  return <Order o={query.data} />
}

function Order({ o }: { o: SellerOrder }) {
  const { notify } = useSite()
  const queryClient = useQueryClient()
  const [ask, setAsk] = useState<'refuse' | 'absent' | 'deliver' | null>(null)
  const [reason, setReason] = useState('')
  const [payment, setPayment] = useState<'cash' | 'mobile' | null>(o.proof_pending ? 'mobile' : null)
  const step = useMutation({
    mutationFn: (action: OrderAction) =>
      orderStep(o.id, action, {
        ...(action === 'refuse' || action === 'absent' ? { reason: reason.trim() } : {}),
        ...(action === 'deliver' && o.balance_fcfa > 0 && payment ? { payment } : {}),
      }),
    onSuccess: (next, action) => {
      queryClient.setQueryData([KEY, 'order', o.id], next)
      setAsk(null)
      setReason('')
      notify(DONE[action])
      return queryClient.invalidateQueries({ queryKey: [KEY], predicate: (q) => q.queryKey[1] !== 'order' })
    },
    onError: (e) => {
      notify(e.message)
      void queryClient.invalidateQueries({ queryKey: [KEY, 'order', o.id] })
    },
  })
  const s = sellerStatus(o.status)
  const main = (['confirm', 'ready', 'depart', 'deliver'] as const).find((a) => o.actions.includes(a))
  const pickup = o.fulfillment === 'pickup'
  const label = main === 'deliver' ? (pickup ? 'Retirée' : 'Livrée') : main && MAIN[main]
  const pieces = o.items.reduce((n, i) => n + i.quantity, 0)
  const late = o.confirm_before != null && new Date(o.confirm_before) < new Date()
  const head: Record<string, [string, string]> = {
    confirm: [late ? 'En retard : à confirmer' : `À confirmer avant ${o.confirm_before ? moment(o.confirm_before) : ''}`, pieces > 1 ? `Vérifiez que les ${pieces} articles sont prêts à partir.` : 'Vérifiez que l’article est prêt à partir.'],
    ready: ['À préparer', o.handed_by === 'platform' && !pickup ? 'BurkiBuy livre : préparez l’article, un livreur passe le prendre.' : pickup ? 'Le client vient chercher sa commande chez vous.' : 'Vous livrez cette commande.'],
    depart: [o.status === 'delivery_failed' ? 'Client absent : à livrer de nouveau' : 'Prête à partir', 'Le client est prévenu quand vous partez.'],
    deliver: [pickup ? 'Prête, le client peut venir' : 'En route', o.balance_fcfa > 0 ? `À encaisser pour votre commande : ${money(o.balance_fcfa)}` : 'Rien à encaisser, la commande est déjà payée.'],
  }
  return (
    <>
      <Head title={o.number} sub={`Reçue le ${dateTime(o.created_at)}`} back={{ to: '/ma-boutique/commandes', label: 'Commandes' }}>
        <Pill tone={s.tone}>{s.label}</Pill>
      </Head>
      {o.status === 'cancelled' && <Notice>{(o.cancel_reason ?? 'Commande annulée').replace(/\.\s*$/, '')}. Ne la préparez pas.</Notice>}
      {o.status === 'ready' && !main && <Notice kind="info">BurkiBuy livre cette commande : un livreur passe la prendre chez vous.</Notice>}
      {main && (
        <section className="b-acthead s-only-phone">
          <b>{head[main]![0]}</b>
          {head[main]![1]}
        </section>
      )}
      {main && (
        <section className="b-act">
          <span>
            <b>{head[main]![0]}</b>
            {head[main]![1]}
          </span>
          {o.actions.includes('absent') && (
            <button type="button" className="s-btn s-btn--soft" disabled={step.isPending} onClick={() => setAsk('absent')}>
              Client absent
            </button>
          )}
          {o.actions.includes('refuse') && (
            <button type="button" className="s-btn s-btn--soft" disabled={step.isPending} onClick={() => setAsk('refuse')}>
              {o.status === 'received' ? 'Refuser' : 'Annuler'}
            </button>
          )}
          <button
            type="button"
            className="s-btn s-btn--yellow"
            disabled={step.isPending}
            onClick={() => (main === 'deliver' && o.balance_fcfa > 0 ? setAsk('deliver') : step.mutate(main))}
          >
            <SiteIcon name="check" size={19} />
            {step.isPending && !ask ? 'Un instant…' : label}
          </button>
        </section>
      )}
      <Progress o={o} />
      <Two
        main={
          <>
            <Box title={o.status === 'cancelled' ? 'Articles' : 'Articles à préparer'}>
              <ul className="b-rows">
                {o.items.map((i) => {
                  const left = i.available
                  return (
                    <li key={i.id}>
                      <Thumb path={i.thumb} size={68} />
                      <span>
                        <b>{i.name}</b>
                        <small>
                          {i.lines
                            .map((l) => [l.size && `Taille ${l.size}`, l.color_name, i.lines.length > 1 && `× ${l.quantity}`].filter(Boolean).join(', '))
                            .filter(Boolean)
                            .join(' ; ')}
                        </small>
                        {left != null && o.status === 'received' && (
                          <small className={left < 0 ? 'is-bad' : undefined}>{left < 0 ? 'Stock insuffisant pour cette commande' : `Stock restant après cette vente : ${left}`}</small>
                        )}
                      </span>
                      <span className="is-num">
                        <b>{money(i.total_fcfa)}</b>
                        <small>Quantité {i.quantity}</small>
                      </span>
                    </li>
                  )
                })}
              </ul>
              {o.note && (
                <p className="b-note">
                  <SiteIcon name="msg" />
                  <span>
                    <b>Note du client</b>
                    {o.note}
                  </span>
                </p>
              )}
            </Box>
            <Box title={pickup ? 'Retrait et paiement' : 'Livraison et paiement'}>
              <p className="b-note">
                <SiteIcon name={pickup ? 'shop' : 'truck'} size={22} />
                <span>
                  <b>{pickup ? 'Retrait chez vous' : o.handed_by === 'seller' ? 'Vous livrez' : 'BurkiBuy livre'}</b>
                  {pickup ? 'Le client vient chercher sa commande.' : o.estimated_at && sellerStatus(o.status).tone !== 'ok' && o.status !== 'cancelled' ? `Arrivée prévue : ${moment(o.estimated_at)}` : ''}
                </span>
              </p>
              <p className="b-note">
                <SiteIcon name="cash" size={22} />
                <span>
                  <b>{o.balance_fcfa === 0 ? 'Déjà payé' : o.proof_pending ? 'Mobile money, en vérification' : `À encaisser pour votre commande, à ${pickup ? 'la remise' : 'la livraison'}`}</b>
                  {o.balance_fcfa === 0
                    ? money(o.due_fcfa ?? o.total_fcfa)
                    : o.proof_pending
                      ? `Le client a envoyé une capture de ${money(o.proof_fcfa ?? o.balance_fcfa)}. BurkiBuy la vérifie.`
                      : `${money(o.balance_fcfa)}, en espèces ou par mobile money à BurkiBuy`}
                </span>
              </p>
              {o.balance_fcfa > 0 && !o.proof_pending && (
                <p className="b-paylogos">
                  <PaymentLogo method="orange_money" size={28} />
                  <PaymentLogo method="moov_money" size={28} />
                </p>
              )}
              <Availability o={o} />
            </Box>
          </>
        }
        side={
          <>
            <Client o={o} />
            <Box title="Votre argent" icon="wallet">
              <Line label="Articles" value={money(o.money.items_fcfa)} />
              <Line label={`Commission BurkiBuy${o.money.commission_rate == null ? '' : `, ${rate(o.money.commission_rate)}`}`} value={`−${money(o.money.commission_fcfa)}`} />
              {o.money.offered_by === 'shop' && <Line label="Livraison offerte, à votre charge" value={`−${money(o.money.offered_fcfa ?? 0)}`} />}
              <hr />
              <Line label="Vous gagnez" value={money(o.money.earnings_fcfa)} strong />
              {o.discount_fcfa > 0 && <small>La remise de {money(o.discount_fcfa)} faite au client est à la charge de BurkiBuy.</small>}
            </Box>
            {(o.money.offered_fcfa ?? 0) > 0 && o.status !== 'cancelled' && (
              <Box title="Livraison offerte" icon="truck" more={<b>{money(o.money.offered_fcfa!)}</b>}>
                <p className="s-muted">
                  {o.money.offered_by === 'shop'
                    ? `Le client ne paie pas la livraison. ${o.handed_by === 'seller' ? 'Vous payez le livreur.' : 'BurkiBuy retient ce montant pour le livreur.'}`
                    : o.handed_by === 'seller'
                      ? 'Payée par BurkiBuy : ajoutée à votre argent, pour votre livreur.'
                      : 'Payée au livreur par BurkiBuy.'}
                </p>
              </Box>
            )}
            {o.delivery_fee_fcfa > 0 && o.status !== 'cancelled' && (
              <Box title="Livraison" icon="truck" more={<b>{money(o.delivery_fee_fcfa)}</b>}>
                <p className="s-muted">Pour le livreur, payée en espèces par le client. Ne compte pas dans votre argent.</p>
              </Box>
            )}
          </>
        }
      />
      {(ask === 'refuse' || ask === 'absent') && (
        <Confirm
          title={ask === 'absent' ? 'Le client est absent ?' : o.status === 'received' ? 'Refuser la commande ?' : 'Annuler la commande ?'}
          text={ask === 'absent' ? 'La commande reste à livrer. Vous pourrez repartir quand vous voulez.' : 'Le client reçoit ce motif. S’il a déjà payé, BurkiBuy le rembourse.'}
          action={ask === 'absent' ? 'Enregistrer' : o.status === 'received' ? 'Refuser' : 'Annuler la commande'}
          danger={ask === 'refuse'}
          busy={step.isPending}
          onClose={() => setAsk(null)}
          onYes={() => (reason.trim() ? step.mutate(ask) : notify('Indiquez un motif.'))}
        >
          <label className="s-field">
            Motif
            <textarea rows={3} maxLength={300} value={reason} placeholder={ask === 'absent' ? 'Ex. Ne répond pas au téléphone.' : 'Ex. Plus en stock.'} onChange={(e) => setReason(e.target.value)} />
          </label>
        </Confirm>
      )}
      {ask === 'deliver' && (
        <Confirm title={`Comment le client a payé ${money(o.balance_fcfa)} ?`} action="Terminer la commande" busy={step.isPending} onClose={() => setAsk(null)} onYes={() => (payment ? step.mutate('deliver') : notify('Indiquez comment le client a payé.'))}>
          {o.proof_pending && <Notice kind="info">Le client a envoyé une capture de paiement. BurkiBuy la vérifie.</Notice>}
          <Choices
            legend="Paiement"
            name="paiement"
            value={payment}
            onChange={setPayment}
            options={[
              { value: 'cash', label: 'En espèces, à vous', hint: `Le client le confirme. La commission de ${money(o.money.commission_fcfa)} sera retenue sur votre argent` },
              {
                value: 'mobile',
                label: 'Par mobile money, à BurkiBuy',
                hint: 'Orange Money ou Moov Money. Nous vous reversons votre part',
                icon: (
                  <span className="b-paylogos">
                    <PaymentLogo method="orange_money" size={24} />
                    <PaymentLogo method="moov_money" size={24} />
                  </span>
                ),
              },
            ]}
          />
        </Confirm>
      )}
    </>
  )
}

/** Quand l'argent de cette commande devient disponible (maquette P-V-Livree, 29/12/2026). */
function Availability({ o }: { o: SellerOrder }) {
  if (!o.handed_at || o.status === 'cancelled') return null
  const days = o.return_days ?? 0
  const delay = days > 0 ? `après le délai de retour (${plural(days, 'jour')})` : 'tout de suite'
  const [title, text] = o.received_confirmed_at
    ? ['Le client a confirmé la réception', o.release_on_confirm ? 'Votre argent est disponible : vous pouvez faire une demande de retrait.' : `Votre argent sera disponible ${delay}.`]
    : [
        'En attente de la confirmation du client',
        o.release_on_confirm ? `Votre argent est disponible dès qu’il confirme, sinon ${delay}.` : `Votre argent sera disponible ${delay}.`,
      ]
  return (
    <p className="b-note">
      <SiteIcon name={o.received_confirmed_at ? 'check' : 'clock'} size={22} />
      <span>
        <b>{title}</b>
        {text}
      </span>
    </p>
  )
}

function Progress({ o }: { o: SellerOrder }) {
  const at = orderStepIndex(o)
  if (at == null) return null
  const steps = orderSteps(o)
  return (
    <ol className="b-steps" aria-label={`Étape ${Math.min(at + 1, steps.length)} sur ${steps.length}`}>
      {steps.map((label, i) => (
        <li key={label} className={i < at ? 'is-done' : i === at ? 'is-now' : undefined} aria-current={i === at ? 'step' : undefined}>
          <i>{i < at && <SiteIcon name="check" size={14} stroke={2.8} />}</i>
          {label}
        </li>
      ))}
    </ol>
  )
}

function Client({ o }: { o: SellerOrder }) {
  const a = o.address
  const place = [a?.city, a?.district, a?.sector].filter(Boolean).join(', ')
  return (
    <Box title="Client">
      <div className="b-client">
        <span>{initialsOf(o.customer)}</span>
        <div>
          <b>
            <QuickPeek kind="customer" id={o.id} side="shop" label={o.customer} />
          </b>
          <small>{place || plural(o.items.length, 'article')}</small>
        </div>
      </div>
      {a?.landmark && (
        <p className="b-note">
          <SiteIcon name="pin" />
          <span>{a.landmark}</span>
        </p>
      )}
      <PlaceCard address={a} />
      {o.phone && (
        <Fragment>
          <div className="s-actions">
            <a className="s-btn s-btn--soft" href={`tel:${o.phone}`}>
              <SiteIcon name="phone" size={19} />
              Appeler
            </a>
            <a className="s-btn b-btn" target="_blank" rel="noreferrer" href={`https://wa.me/${o.phone.replace(/\D/g, '')}?text=${encodeURIComponent(`Bonjour, je vous écris au sujet de votre commande ${o.number} sur BurkiBuy.`)}`}>
              <SiteIcon name="chat" size={19} />
              WhatsApp
            </a>
          </div>
          <small className="b-lock">
            <SiteIcon name="lock" size={16} />
            {localPhone(o.phone)}. Ce numéro sert seulement à cette commande.
          </small>
        </Fragment>
      )}
    </Box>
  )
}
