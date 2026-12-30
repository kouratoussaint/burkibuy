import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../peek/QuickPeek'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { REASONS, type ReturnInfo, returnSteps, teamStage, WISHES } from '../../returns/api'
import { StepList, Thread } from '../../returns/parts'
import { localPhone, type Tone as SiteTone } from '../../site/format'
import { dateTime, money } from '../../ui/format'
import { Card, Chip, Pill, type Tone } from '../../ui/ui'
import { CustomerPeek, PeekLinks } from '../peek/Peek'
import { decideReturn, fetchReturns, finishReturn, type ReturnBucket } from './v2Api'

const TABS: { id: ReturnBucket | 'all'; label: string; empty: string }[] = [
  { id: 'all', label: 'Tous', empty: 'Aucun retour.' },
  { id: 'to_decide', label: 'À trancher', empty: 'Aucun retour à trancher.' },
  { id: 'at_shops', label: 'Chez les vendeurs', empty: 'Aucun retour chez les vendeurs.' },
  { id: 'to_finish', label: 'À rembourser', empty: 'Aucun client à rembourser.' },
  { id: 'done', label: 'Terminés', empty: 'Aucun retour terminé.' },
]
const TONES: Record<SiteTone, Tone> = { wait: 'warn', move: 'info', ok: 'ok', off: 'mute', bad: 'bad' }

/** Retours (maquette W-Retours) : BurkiBuy tranche les cas sans réponse ou contestés, et rembourse. */
export function ReturnsPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('orders.manage')
  const queryClient = useQueryClient()
  const [tab, setTab] = useState<ReturnBucket | 'all'>('all')
  const [picked, setPicked] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const q = useQuery({ queryKey: ['returns', tab], queryFn: () => fetchReturns(tab), enabled: allowed, refetchInterval: 60_000 })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Gérer les commandes ».
      </p>
    )
  }
  const items = q.data?.items ?? []
  const hours = q.data?.seller_hours
  const current = items.find((r) => r.id === picked) ?? items[0]
  const done = async (text: string) => {
    setMessage(text)
    setPicked(null)
    await Promise.all([['returns'], ['console_header']].map((queryKey) => queryClient.invalidateQueries({ queryKey })))
  }
  return (
    <div className="v3-page">
      <div className="v3-toolbar">
        {TABS.map((t) => (
          <Chip
            key={t.id}
            active={t.id === tab}
            count={t.id === 'all' ? q.data && Object.values(q.data.counts).reduce((a, n) => a + n, 0) : q.data?.counts[t.id]}
            onClick={() => {
              setTab(t.id)
              setPicked(null)
              setMessage(null)
            }}
          >
            {t.label}
          </Chip>
        ))}
      </div>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {q.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {q.error.message}
        </p>
      )}
      {q.data && (
        <div className="sh-grid">
          <Card className="sh-list">
            {items.length === 0 ? (
              <p className="mm-muted po-empty">{TABS.find((t) => t.id === tab)!.empty}</p>
            ) : (
              <table className="mm-table">
                <thead>
                  <tr>
                    <th>Article</th>
                    <th>Vendeur</th>
                    <th>Client</th>
                    <th>Situation</th>
                    <th className="sh-num">Montant</th>
                  </tr>
                </thead>
                <tbody>
                  {items.map((r) => {
                    const s = teamStage(r, hours)
                    return (
                      <tr key={r.id} className={r.id === current?.id ? 'is-on' : undefined}>
                        <td>
                          <button type="button" className="sh-pick" aria-pressed={r.id === current?.id} onClick={() => setPicked(r.id)}>
                            <span>
                              <b>{r.item.name}</b>
                              <small>
                                {r.order_number}, {dateTime(r.created_at)}
                              </small>
                            </span>
                          </button>
                        </td>
                        <td>
                          <b>
                            <QuickPeek kind="shop" id={r.shop.id} label={r.shop.name} />
                          </b>
                          <small className="mm-muted mm-block">{r.shop.city}</small>
                        </td>
                        <td>
                          <CustomerPeek name={r.customer} customerId={r.customer_id} orderId={r.order_id} />
                        </td>
                        <td>
                          <Pill tone={TONES[s.tone]}>{s.label}</Pill>
                        </td>
                        <td className="sh-num">
                          <b>{money(r.item.total_fcfa)}</b>
                        </td>
                      </tr>
                    )
                  })}
                </tbody>
              </table>
            )}
          </Card>
          {current && <Panel key={`${current.id}-${current.stage}`} r={current} onDone={done} />}
        </div>
      )}
    </div>
  )
}

function Panel({ r, onDone }: { r: ReturnInfo; onDone: (text: string) => Promise<void> }) {
  const [note, setNote] = useState('')
  const sum = money(r.refund_fcfa)
  const decide = useMutation({
    mutationFn: (accept: boolean) => decideReturn(r.id, accept ? 'accepted' : 'rejected', note),
    onSuccess: (_, accept) => onDone(`Retour ${accept ? 'accepté' : 'refusé'} : ${r.order_number}. Le client et le vendeur sont prévenus.`),
  })
  const finish = useMutation({
    mutationFn: (step: 'received' | 'refunded' | 'exchanged') => finishReturn(r.id, step, note),
    onSuccess: (_, step) => onDone(step === 'received' ? `Article reçu : ${r.order_number}.` : `Retour terminé : ${r.order_number}. Le client est prévenu.`),
  })
  const busy = decide.isPending || finish.isPending
  const error = decide.error ?? finish.error
  const open = r.stage === 'to_receive' || r.stage === 'to_refund' || r.stage === 'to_exchange'
  const step = r.stage === 'to_receive' ? 'received' : r.stage === 'to_refund' ? 'refunded' : 'exchanged'
  return (
    <Card className="sh-panel">
      <div className="po-hero rt-hero">
        <h2>{r.item.name}</h2>
        <span>
          {REASONS[r.reason]}. Il demande {WISHES[r.wish]!.toLowerCase()}.
        </span>
      </div>
      <div className="v3-row">
        <span className="v3-grow">
          <PeekLinks customerName={r.customer} customerId={r.customer_id} orderId={r.order_id} orderNumber={r.order_number} />
        </span>
        {r.phone && <b>{localPhone(r.phone)}</b>}
      </div>
      {r.delivered_at && <small className="mm-muted">Livrée le {dateTime(r.delivered_at)}</small>}
      <Thread items={r.thread} names={{ shop: r.shop.is_platform ? 'BurkiBuy' : r.shop.name }} />
      {(open || r.stage === 'closed') && <StepList steps={returnSteps(r, 'client')} />}
      {r.stage === 'shop' && r.due_at && <p className="mm-muted">Le vendeur a jusqu’au {dateTime(r.due_at)} pour répondre. Vous pouvez décider dès maintenant.</p>}
      {r.stage === 'refused' && r.contest_until && <p className="mm-muted">Le client peut contester jusqu’au {dateTime(r.contest_until)}.</p>}
      {r.refund_ref && <p className="mm-muted">Référence du remboursement : {r.refund_ref}</p>}
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      {(r.stage === 'team' || r.stage === 'shop' || r.stage === 'refused') && (
        <>
          <label className="mm-field">
            <span>Motif envoyé aux deux</span>
            <textarea className="mm-input" rows={2} maxLength={500} placeholder="Si vous acceptez, dites où rendre l’article." value={note} onChange={(e) => setNote(e.target.value)} />
          </label>
          <div className="v3-row v3-row--2">
            <button type="button" className="v3-btn sh-danger" disabled={busy || !note.trim()} onClick={() => decide.mutate(false)}>
              Refuser le retour
            </button>
            <button type="button" className="v3-btn v3-btn--primary" disabled={busy || !note.trim()} onClick={() => decide.mutate(true)}>
              Accepter le retour
            </button>
          </div>
          <small className="mm-muted">
            {r.wish === 'exchange' ? 'Accepter : l’article est rendu, puis échangé.' : r.refund_by === 'team' ? `Accepter : BurkiBuy rembourse ${sum} au client.` : `Accepter : le vendeur, payé en espèces, rend ${sum} au client.`}
          </small>
        </>
      )}
      {open && (
        <>
          {r.stage === 'to_refund' && (
            <label className="mm-field">
              <span>Référence de la transaction</span>
              <input className="mm-input" maxLength={60} placeholder="Facultatif" value={note} onChange={(e) => setNote(e.target.value)} />
            </label>
          )}
          <button type="button" className="v3-btn v3-btn--primary" disabled={busy} onClick={() => finish.mutate(step)}>
            {step === 'received' ? 'Article rendu au vendeur' : step === 'refunded' ? `Client remboursé de ${sum}` : 'Échange fait'}
          </button>
        </>
      )}
    </Card>
  )
}
