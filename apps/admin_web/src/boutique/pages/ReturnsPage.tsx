import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router'
import { REASONS, type ReturnInfo, returnStep, type ReturnStep, returnSteps, shopStage, WISHES } from '../../returns/api'
import { StepList, Thread } from '../../returns/parts'
import { useSite } from '../../site/context'
import { dateTime, localPhone, money } from '../../site/format'
import { Empty, Failed, Loading, Notice } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { answerReturn, getShopReturn, getShopReturns, KEY, type ReturnTab } from '../api'
import { useShop } from '../BoutiqueLayout'
import { moment } from '../logic'
import { Box, Choices, Confirm, Field, Head, Line, Pill, Switch, Tabs, Thumb } from '../parts'

const TABS: { id: ReturnTab; label: string; empty: string }[] = [
  { id: 'to_answer', label: 'À répondre', empty: 'Aucun retour à traiter' },
  { id: 'open', label: 'En cours', empty: 'Aucun retour en cours' },
  { id: 'done', label: 'Terminés', empty: 'Aucun retour terminé' },
]
const tabOf = (r: ReturnInfo): ReturnTab => (r.stage === 'shop' ? 'to_answer' : r.stage === 'closed' || r.stage === 'rejected' ? 'done' : 'open')

/** Retours des clients (maquettes B-Retours et B-M-Retour) : liste et réponse côte à côte, une page chacune au téléphone. */
export function ShopReturnsPage() {
  usePageTitle('Retours de ma boutique')
  const { id } = useParams()
  const navigate = useNavigate()
  const [params, setParams] = useSearchParams()
  const picked = useQuery({ queryKey: [KEY, 'return', id], queryFn: () => getShopReturn(id!), enabled: Boolean(id), refetchInterval: 120_000 })
  const asked = TABS.find((t) => t.id === params.get('etat'))
  const tab = asked ?? TABS.find((t) => picked.data && t.id === tabOf(picked.data)) ?? TABS[0]!
  const list = useQuery({ queryKey: [KEY, 'returns', tab.id], queryFn: () => getShopReturns(tab.id), enabled: !id || !picked.isPending, refetchInterval: 120_000 })
  const items = list.data?.items ?? []
  const current = id ? picked.data : items[0]
  const first = id ? (current?.stage === 'shop' ? current : undefined) : tab.id === 'to_answer' ? items[0] : undefined
  return (
    <div className={id ? 'b-rets b-rets--one' : 'b-rets'}>
      <Head title={id ? 'Retour' : 'Retours'} back={id ? { to: `/ma-boutique/retours?etat=${tab.id}`, label: 'Retours' } : undefined} />
      <div className="b-rets__top">
        <Tabs
          label="État"
          value={tab.id}
          tabs={TABS.map((t) => ({ id: t.id, label: t.label, count: list.data?.counts[t.id] ?? 0 }))}
          onChange={(etat) => (id ? void navigate(`/ma-boutique/retours?etat=${etat}`) : setParams({ etat }))}
        />
      </div>
      {first?.due_at && (
        <Notice kind="wait">
          <b>Répondez avant {moment(first.due_at)}.</b> Sans réponse en {list.data?.seller_hours ?? 48} h, BurkiBuy décide à votre place.
        </Notice>
      )}
      {id && picked.isError ? (
        <Failed error={picked.error} retry={() => void picked.refetch()} />
      ) : list.isError ? (
        <Failed error={list.error} retry={() => void list.refetch()} />
      ) : list.isPending || (id && picked.isPending) ? (
        <Loading cards={3} />
      ) : !items.length && !current ? (
        <Box>
          <Empty icon="ret" title={tab.empty} />
        </Box>
      ) : (
        <div className="b-rets__two">
          <Box className="b-rets__list">
            <ul>
              {items.map((r) => {
                const s = shopStage(r)
                return (
                  <li key={r.id}>
                    <Link to={`/ma-boutique/retours/${r.id}?etat=${tab.id}`} className={r.id === current?.id ? 'is-on' : undefined} aria-current={r.id === current?.id ? 'true' : undefined}>
                      <Thumb path={r.item.thumb} size={56} />
                      <span>
                        <b>{r.item.name}</b>
                        <small>
                          {r.order_number}, {r.customer}
                        </small>
                      </span>
                      <span className="b-rets__wish">
                        {r.wish === 'refund' ? 'Remboursement' : 'Échange'}
                        <small>{REASONS[r.reason]}</small>
                      </span>
                      <Pill tone={s.tone}>{s.label}</Pill>
                    </Link>
                  </li>
                )
              })}
            </ul>
          </Box>
          {current && <Detail key={`${current.id}-${current.stage}`} r={current} />}
        </div>
      )}
    </div>
  )
}

const DONE: Record<ReturnStep, string> = {
  received: 'Article reçu. Le client est prévenu.',
  refunded: 'Remboursement noté. Le client est prévenu.',
  exchanged: 'Échange terminé. Le client est prévenu.',
  problem: 'BurkiBuy est prévenu et décide.',
}

function Detail({ r }: { r: ReturnInfo }) {
  const { notify } = useSite()
  const shop = useShop()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [accept, setAccept] = useState<'yes' | 'no'>('yes')
  const [note, setNote] = useState('')
  const [ask, setAsk] = useState<ReturnStep | null>(null)
  const [problem, setProblem] = useState('')
  const [restock, setRestock] = useState(true)
  const refresh = () => queryClient.invalidateQueries({ queryKey: [KEY] })
  const failed = (e: Error) => {
    notify(e.message)
    void refresh()
  }
  const answer = useMutation({
    mutationFn: () => answerReturn(r.id, accept === 'yes', note),
    onSuccess: async () => {
      notify('Réponse envoyée. Le client est prévenu.')
      await refresh()
      void navigate(accept === 'yes' ? `/ma-boutique/retours/${r.id}` : '/ma-boutique/retours')
    },
    onError: failed,
  })
  const step = useMutation({
    mutationFn: (s: ReturnStep) => returnStep(r.id, s, { note: s === 'problem' ? problem : undefined, restock: s === 'received' && restock }),
    onSuccess: async (_, s) => {
      setAsk(null)
      notify(DONE[s])
      await refresh()
    },
    onError: failed,
  })
  const s = shopStage(r)
  const yes = accept === 'yes'
  const active = r.stage === 'to_receive' || r.stage === 'to_refund' || r.stage === 'to_exchange'
  const mine = r.stage === 'to_exchange' || (r.stage === 'to_refund' && r.refund_by === 'shop')
  const sum = money(r.refund_fcfa)
  return (
    <div className="b-rets__detail">
      <Box title={r.item.name} more={<Pill tone={s.tone}>{s.label}</Pill>}>
        <div className="b-rets__item">
          <Thumb path={r.item.thumb} size={68} />
          <span>
            {r.item.options ?? `Quantité ${r.item.quantity}`}
            <small>
              <Link to={`/ma-boutique/commandes/${r.order_id}`} className="b-link">
                {r.order_number}
              </Link>
              , {r.customer}
            </small>
          </span>
          <b>{money(r.item.total_fcfa)}</b>
        </div>
        <Line label="Motif" value={REASONS[r.reason]} />
        <Line label="Il demande" value={WISHES[r.wish]} />
        {r.delivered_at && <Line label="Commande livrée" value={dateTime(r.delivered_at)} />}
        <Thread items={r.thread} names={{ shop: shop.name }} />
        {r.stage === 'team' && <Notice kind="wait">BurkiBuy lit les réponses et décide. L’argent de cette vente reste bloqué en attendant.</Notice>}
        {r.stage === 'refused' && r.contest_until && <Notice kind="info">Le client peut demander l’avis de BurkiBuy jusqu’au {dateTime(r.contest_until)}. L’argent de cette vente reste bloqué en attendant.</Notice>}
      </Box>
      {r.stage === 'shop' && (
        <>
          <Box title="Votre réponse">
            <Choices
              legend="Votre réponse"
              name={`reponse-${r.id}`}
              value={accept}
              onChange={setAccept}
              options={[
                { value: 'yes', label: 'J’accepte', hint: 'Le client vous rend l’article' },
                { value: 'no', label: 'Je refuse', hint: 'Il peut demander l’avis de BurkiBuy' },
              ]}
            />
            <Field label={yes ? 'Comment vous rendre l’article ?' : 'Pourquoi refusez-vous ?'} hint={yes && r.client_pays ? 'Le transport de l’article rendu est à la charge du client.' : undefined}>
              {(fid) => (
                <textarea
                  id={fid}
                  rows={3}
                  maxLength={500}
                  value={note}
                  placeholder={yes ? 'Ex. Apportez-le à la boutique, près du marché, de 9 h à 18 h.' : 'Ex. L’article a été porté.'}
                  onChange={(e) => setNote(e.target.value)}
                />
              )}
            </Field>
            {yes && r.wish === 'refund' && (
              <p className="b-gain b-rets__money">
                <SiteIcon name="wallet" />
                <span>
                  <b>{r.refund_by === 'team' ? `${sum} retirés de cette vente. ` : `${sum} à rendre au client. `}</b>
                  {r.refund_by === 'team' ? 'Le client a payé par mobile money : BurkiBuy le rembourse.' : 'Vous avez encaissé cette vente en espèces. La commission est annulée.'}
                </span>
              </p>
            )}
            {yes && r.wish === 'exchange' && <p className="b-gain b-rets__money"><SiteIcon name="ret" /><span>Vérifiez l’article rendu, puis remettez le nouveau au client.</span></p>}
          </Box>
          <div className="b-save">
            <button type="button" className="s-btn s-btn--yellow" disabled={answer.isPending} onClick={() => (note.trim() ? answer.mutate() : notify(yes ? 'Dites au client comment vous rendre l’article.' : 'Indiquez la raison du refus.'))}>
              {answer.isPending ? 'Envoi…' : 'Envoyer ma réponse'}
            </button>
          </div>
        </>
      )}
      {(active || r.stage === 'closed') && (
        <Box title="Suivi">
          <StepList steps={returnSteps(r, 'shop')} />
          {active && r.phone && (
            <>
              <div className="s-actions">
                <a className="s-btn s-btn--soft" href={`tel:${r.phone}`}>
                  <SiteIcon name="phone" size={19} />
                  Appeler
                </a>
                <a className="s-btn b-btn" target="_blank" rel="noreferrer" href={`https://wa.me/${r.phone.replace(/\D/g, '')}?text=${encodeURIComponent(`Bonjour, je vous écris au sujet du retour de votre commande ${r.order_number} sur BurkiBuy.`)}`}>
                  <SiteIcon name="chat" size={19} />
                  WhatsApp
                </a>
              </div>
              <small className="b-lock">
                <SiteIcon name="lock" size={16} />
                {localPhone(r.phone)}. Ce numéro sert seulement à cette commande.
              </small>
            </>
          )}
        </Box>
      )}
      {(r.stage === 'to_receive' || mine) && (
        <div className="b-save">
          <button type="button" className="s-btn s-btn--danger" disabled={step.isPending} onClick={() => setAsk('problem')}>
            {r.stage === 'to_receive' ? 'Article abîmé' : 'Un problème'}
          </button>
          {r.stage === 'to_receive' && (
            <button type="button" className="s-btn s-btn--yellow" disabled={step.isPending} onClick={() => setAsk('received')}>
              Article reçu
            </button>
          )}
          {mine && (
            <button type="button" className="s-btn s-btn--yellow" disabled={step.isPending} onClick={() => setAsk(r.stage === 'to_exchange' ? 'exchanged' : 'refunded')}>
              {r.stage === 'to_exchange' ? 'Échange fait' : `J’ai rendu ${sum}`}
            </button>
          )}
        </div>
      )}
      {ask === 'received' && (
        <Confirm title="Article reçu ?" text="Le client est prévenu que son article est bien revenu." action="Article reçu" busy={step.isPending} onClose={() => setAsk(null)} onYes={() => step.mutate('received')}>
          <Switch label="Le remettre en stock" hint={`Quantité ${r.item.quantity}. Laissez coupé s’il n’est plus vendable.`} checked={restock} onChange={setRestock} />
        </Confirm>
      )}
      {ask === 'refunded' && <Confirm title={`Vous avez rendu ${sum} ?`} text="Le client est prévenu et le retour est terminé." action="Oui, c’est rendu" busy={step.isPending} onClose={() => setAsk(null)} onYes={() => step.mutate('refunded')} />}
      {ask === 'exchanged' && <Confirm title="L’échange est fait ?" text="Le client est prévenu et le retour est terminé." action="Oui, c’est fait" busy={step.isPending} onClose={() => setAsk(null)} onYes={() => step.mutate('exchanged')} />}
      {ask === 'problem' && (
        <Confirm title="Quel est le problème ?" text="BurkiBuy lit votre message et décide." action="Envoyer à BurkiBuy" danger busy={step.isPending} onClose={() => setAsk(null)} onYes={() => (problem.trim() ? step.mutate('problem') : notify('Décrivez le problème.'))}>
          <label className="s-field">
            Problème
            <textarea rows={3} maxLength={1000} value={problem} placeholder="Ex. La robe est tachée." onChange={(e) => setProblem(e.target.value)} />
          </label>
        </Confirm>
      )}
    </div>
  )
}
