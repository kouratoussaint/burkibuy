import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../../features/peek/QuickPeek'
import { useState } from 'react'
import { Link, Navigate, useParams } from 'react-router'
import { clientStage, contestReturn, getMyReturns, REASONS, type ReturnInfo, returnSteps, WISHES } from '../../returns/api'
import { StepList, Thread } from '../../returns/parts'
import { useSite, whatsappUrl } from '../context'
import { dateTime, money } from '../format'
import { Crumbs, Empty, Failed, Loading, Notice, Photo } from '../parts'
import { SiteIcon } from '../SiteIcon'
import { usePageTitle } from '../usePageTitle'

/** Suivi d'un retour par le client (maquettes C-Retour et C-RetourSuivi). */
export function ReturnPage() {
  const { id = '' } = useParams()
  const { member } = useSite()
  const q = useQuery({ queryKey: ['site', 'returns', 'all'], queryFn: () => getMyReturns(), enabled: member, refetchInterval: 120_000 })
  usePageTitle('Mon retour')
  if (!member) return <Navigate to={`/connexion?suite=/compte/retours/${id}`} replace />
  if (q.isPending) return <Loading cards={2} />
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  const r = q.data.find((x) => x.id === id)
  if (!r)
    return (
      <Empty icon="ret" title="Retour introuvable">
        <Link to="/compte/retours" className="s-btn">
          Mes retours
        </Link>
      </Empty>
    )
  return <Follow r={r} />
}

function Follow({ r }: { r: ReturnInfo }) {
  const { menu } = useSite()
  const s = clientStage(r)
  const going = ['to_receive', 'to_refund', 'to_exchange', 'closed'].includes(r.stage)
  const head =
    r.stage === 'closed'
      ? ['Retour terminé', r.wish === 'refund' ? `Vous êtes remboursé de ${money(r.refund_fcfa)}.` : 'L’échange est fait.']
      : r.stage === 'to_receive'
        ? ['Retour accepté', r.note ?? `Rendez l’article à ${r.shop.name}${r.shop.city ? `, à ${r.shop.city}` : ''}.`]
        : r.stage === 'to_refund'
          ? ['Article bien rendu', r.refund_by === 'shop' ? `${r.shop.name} vous rend ${money(r.refund_fcfa)}.` : `BurkiBuy vous rembourse ${money(r.refund_fcfa)}.`]
          : r.stage === 'to_exchange'
            ? ['Article bien rendu', 'Votre nouvel article arrive.']
            : null
  return (
    <>
      <Crumbs items={[{ label: 'Mon compte', to: '/compte' }, { label: 'Retours et échanges', to: '/compte/retours' }, { label: r.order_number }]} />
      <div className="s-return">
        {head ? (
          <section className="s-return__head">
            <h1>{head[0]}</h1>
            <p>{head[1]}</p>
          </section>
        ) : (
          <h1>Mon retour</h1>
        )}
        <section className="s-box">
          <div className="s-row">
            <span>
              <b>{r.shop.name}</b>
              <small>
                <QuickPeek kind="order" id={r.order_id} side="client" label={`Commande ${r.order_number}`} />
              </small>
            </span>
            <span className={`s-status s-status--${s.tone}`}>{s.label}</span>
          </div>
          <div className="s-line s-line--small">
            <span className="s-line__pic">
              <Photo path={r.item.thumb} />
            </span>
            <div className="s-line__text">
              <b>{r.item.name}</b>
              <small>{r.item.options ?? `Quantité ${r.item.quantity}`}</small>
              <small>
                {REASONS[r.reason]}. {WISHES[r.wish]}
              </small>
            </div>
            <b>{money(r.item.total_fcfa)}</b>
          </div>
          {r.stage === 'shop' && <Notice kind="wait">{r.due_at ? `Le vendeur a jusqu’au ${dateTime(r.due_at)} pour répondre. Sans réponse, BurkiBuy décide.` : 'Le vendeur vous répond bientôt.'}</Notice>}
          {r.stage === 'team' && <Notice kind="wait">BurkiBuy lit les réponses et décide. Vous recevez une notification.</Notice>}
          {r.stage === 'rejected' && r.decided_by === 'team' && <Notice>Retour refusé par BurkiBuy.{r.note && ` ${r.note}`}</Notice>}
          {r.stage === 'to_receive' && r.client_pays && <Notice kind="info">Le transport de l’article rendu est à votre charge.</Notice>}
        </section>
        {going && (
          <section className="s-box">
            <h2 className="s-h3">Suivi</h2>
            <StepList steps={returnSteps(r, 'client')} />
          </section>
        )}
        {r.thread.length > 0 && (
          <section className="s-box">
            <h2 className="s-h3">Échanges</h2>
            <Thread items={r.thread} names={{ client: 'Vous', shop: r.shop.name }} />
          </section>
        )}
        {r.stage === 'refused' && <Contest r={r} />}
        <a className="s-box s-ask" href={whatsappUrl(menu, `Bonjour, une question sur le retour de ma commande ${r.order_number}.`)} target="_blank" rel="noreferrer">
          <SiteIcon name="chat" />
          Une question ? Écrire à BurkiBuy
        </a>
      </div>
    </>
  )
}

function Contest({ r }: { r: ReturnInfo }) {
  const { notify } = useSite()
  const queryClient = useQueryClient()
  const [text, setText] = useState('')
  const [file, setFile] = useState<File | null>(null)
  const send = useMutation({
    mutationFn: () => contestReturn(r, text, file),
    onSuccess: async () => {
      notify('Demande envoyée à BurkiBuy.')
      await queryClient.invalidateQueries({ queryKey: ['site', 'returns'] })
    },
  })
  return (
    <form
      className="s-box s-contest"
      onSubmit={(e) => {
        e.preventDefault()
        send.mutate()
      }}
    >
      <h2>Vous n’êtes pas d’accord ?</h2>
      <p>BurkiBuy lit vos deux réponses et décide. L’argent du vendeur reste bloqué en attendant.</p>
      <label className="s-field">
        Votre réponse
        <textarea rows={3} maxLength={1000} value={text} placeholder="Ex. La tache était déjà là, voir la photo." onChange={(e) => setText(e.target.value)} />
      </label>
      <label className="s-field">
        Photo (facultatif)
        <input type="file" accept="image/png,image/jpeg" onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
      </label>
      {send.isError && <Notice>{send.error.message}</Notice>}
      {r.contest_until && (
        <small className="s-contest__until">
          <SiteIcon name="clock" size={18} />
          Possible jusqu’au {dateTime(r.contest_until)}
        </small>
      )}
      <button type="submit" className="s-btn" disabled={!text.trim() || send.isPending}>
        {send.isPending ? 'Envoi…' : 'Demander à BurkiBuy'}
      </button>
    </form>
  )
}
