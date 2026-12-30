import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../../features/peek/QuickPeek'
import { useState } from 'react'
import { parseFcfa } from '../../features/catalog/api'
import { rpc, SiteError } from '../../site/api'
import { mobileMoney, useSite } from '../../site/context'
import { dateOnly, dateTime, localPhone, money, plural } from '../../site/format'
import { Failed, Loading, Notice } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { type Courier, getMoney, getMonth, getPayouts, KEY, type Money, type Movement, type Payout, removeImages, sendImage, WALLETS, type Wallet } from '../api'
import { useShop } from '../BoutiqueLayout'
import { monthLabel, monthsSince, movementDetail, movementTitle, moment, signed } from '../logic'
import { Box, Choices, Confirm, Field, Head, Line, PickImage, Pill, Two } from '../parts'
import { MonthBox, Wallet as WalletCard } from './OverviewPage'
import { StatementList } from '../../features/shops/statements'
import { fetchMyStatements } from '../../features/shops/shopsApi'

/** Mon argent (WEB-V-Argent) et somme due à BurkiBuy (WEB-V-SommeDue). */
export function MoneyPage() {
  const shop = useShop()
  usePageTitle('Mon argent')
  const query = useQuery({ queryKey: [KEY, 'money'], queryFn: getMoney })
  const payouts = useQuery({ queryKey: [KEY, 'payouts'], queryFn: getPayouts })
  const months = monthsSince(shop.created_at)
  const [month, setMonth] = useState(months[0]!)
  const other = month !== months[0]
  const past = useQuery({ queryKey: [KEY, 'month', month], queryFn: () => getMonth(month), enabled: other })
  if (query.isPending) return <Loading cards={3} />
  if (query.isError) return <Failed error={query.error} retry={() => void query.refetch()} />
  const m = query.data
  const shown = other ? past.data?.movements : m.movements.filter((x) => x.created_at.slice(0, 7) === month.slice(0, 7))
  const debt = m.debt_fcfa > 0
  return (
    <>
      <Head title="Mon argent" />
      <Two
        main={
          <>
            {debt && <Debt m={m} />}
            <Box
              title="Mouvements"
              more={
                months.length > 1 ? (
                  <select className="s-input b-month" aria-label="Mois" value={month} onChange={(e) => setMonth(e.target.value)}>
                    {months.map((x) => (
                      <option key={x} value={x}>
                        {monthLabel(x)}
                      </option>
                    ))}
                  </select>
                ) : undefined
              }
            >
              {past.isError ? (
                <Failed error={past.error} retry={() => void past.refetch()} />
              ) : !shown ? (
                <Loading cards={2} />
              ) : shown.length ? (
                <Movements list={shown} />
              ) : (
                <p className="s-muted">Aucun mouvement ce mois-ci. Vos ventes terminées apparaissent ici.</p>
              )}
            </Box>
            <Payouts list={payouts.data} error={payouts.error} delay={m.delay_hours} />
          </>
        }
        side={
          <>
            {debt ? <Settle m={m} shopId={shop.id} /> : <WalletCard m={m} />}
            {m.pending_fcfa > 0 && (
              <Box className="b-pending">
                <SiteIcon name="clock" size={24} />
                <span>
                  <b>En attente</b>
                  <small>
                    {m.return_days > 0
                      ? `${m.release_on_confirm ? 'Dès que le client confirme la réception, sinon ' : 'Disponible '}${m.return_days} jour${m.return_days > 1 ? 's' : ''} après la livraison`
                      : 'Disponible dès la livraison'}
                    {(m.month.awaiting_client ?? 0) > 0 && `. ${m.month.awaiting_client} commande${m.month.awaiting_client! > 1 ? 's' : ''} attend${m.month.awaiting_client! > 1 ? 'ent' : ''} la confirmation du client.`}
                  </small>
                </span>
                <strong>{money(m.pending_fcfa)}</strong>
              </Box>
            )}
            {(!other || past.data) && <MonthBox title={other ? monthLabel(month) : 'Ce mois-ci'} month={other ? past.data!.month : m.month} commission={m.commission_rate} />}
            <CourierBox c={other ? past.data?.courier : m.courier} />
            <Statements />
          </>
        }
      />
    </>
  )
}

/** Livraisons du mois : pour le livreur, jamais dans l'argent de la boutique. */
function CourierBox({ c }: { c: Courier | undefined }) {
  if (!c?.count) return null
  return (
    <Box title="Livraisons" icon="truck" more={<Pill tone="off">Hors de votre argent</Pill>}>
      <Line label={`Frais payés par les clients, ${plural(c.count, 'livraison')}`} value={money(c.fcfa)} />
      <p className="s-muted">Cette somme est pour le livreur. Elle ne compte ni dans vos ventes, ni dans votre disponible, ni dans la commission.</p>
    </Box>
  )
}

function Movements({ list }: { list: Movement[] }) {
  return (
    <ul className="b-moves">
      {list.map((x) => (
        <li key={x.id}>
          <span>
            <b>
              <QuickPeek kind="order" id={x.order_number ? x.order_id : null} side="shop" label={movementTitle(x)} />
            </b>
            <small>{movementDetail(x)}</small>
          </span>
          <b className={x.amount_fcfa > 0 ? 'is-in' : undefined}>{signed(x.amount_fcfa)}</b>
        </li>
      ))}
    </ul>
  )
}

const STATE = { requested: ['En cours', 'move'], paid: ['Envoyé', 'ok'], refused: ['Refusé', 'bad'], cancelled: ['Annulé', 'off'] } as const
function Payouts({ list, error, delay }: { list: Payout[] | undefined; error: Error | null; delay: number }) {
  const { notify } = useSite()
  const queryClient = useQueryClient()
  const [ask, setAsk] = useState<Payout | null>(null)
  const cancel = useMutation({
    mutationFn: (p: Payout) => rpc('cancel_shop_payout', { p_id: p.id }),
    onSuccess: () => notify('Demande annulée.'),
    onError: (e) => notify(e.message),
    onSettled: () => {
      setAsk(null)
      return queryClient.invalidateQueries({ queryKey: [KEY] })
    },
  })
  return (
    <Box title="Mes retraits" more={<small>{delay} h au plus</small>}>
      {error ? (
        <Notice>{error.message}</Notice>
      ) : !list ? (
        <Loading cards={1} />
      ) : list.length === 0 ? (
        <p className="s-muted">Vos demandes de retrait apparaissent ici.</p>
      ) : (
        <ul className="b-moves">
          {list.map((p) => {
            const late = p.status === 'requested' && new Date(p.due_at) < new Date()
            return (
              <li key={p.id}>
                <span>
                  <b>{p.number}</b>
                  <small>
                    {WALLETS[p.method]} {localPhone(p.phone)}, {p.status === 'requested' ? (late ? 'en retard, BurkiBuy est prévenu' : `au plus tard ${moment(p.due_at)}`) : dateOnly(p.decided_at ?? p.requested_at)}
                  </small>
                  {p.reason && <small className="is-bad">Motif : {p.reason}</small>}
                  {p.reference && <small>Référence : {p.reference}</small>}
                  {p.can_cancel && (
                    <button type="button" className="s-textbtn" onClick={() => setAsk(p)}>
                      Annuler la demande
                    </button>
                  )}
                </span>
                <span className="is-num">
                  <b>{money(p.amount_fcfa)}</b>
                  <Pill tone={STATE[p.status][1]}>{STATE[p.status][0]}</Pill>
                </span>
              </li>
            )
          })}
        </ul>
      )}
      {ask && (
        <Confirm title="Annuler la demande ?" text={`${money(ask.amount_fcfa)} reviennent dans votre argent disponible.`} action="Annuler la demande" danger busy={cancel.isPending} onClose={() => setAsk(null)} onYes={() => cancel.mutate(ask)} />
      )}
    </Box>
  )
}

function Debt({ m }: { m: Money }) {
  const pct = m.debt_limit_fcfa > 0 ? Math.min(100, Math.round((m.debt_fcfa * 100) / m.debt_limit_fcfa)) : 0
  const why = m.debt_reason
  return (
    <>
      <section className="b-debt">
        <div>
          <SiteIcon name="shield" size={22} />
          <b>{m.blocked ? 'Boutique bloquée : vous devez à BurkiBuy' : 'Vous devez à BurkiBuy'}</b>
          {m.blocked ? <Pill tone="bad">Bloquée</Pill> : m.debt_warning && <Pill tone="wait">Bientôt bloquée</Pill>}
        </div>
        <strong>{money(m.debt_fcfa)}</strong>
        {m.debt_limit_fcfa > 0 && (
          <div role="img" aria-label={`${pct} % de la limite`} className="b-debt__bar">
            <i style={{ width: `${pct}%` }} />
          </div>
        )}
        <p>
          {m.blocked
            ? `Vos articles sont cachés et vous ne recevez plus de commandes. Terminez celles en cours normalement. ${m.auto_reopen ? 'Votre boutique rouvre toute seule dès que BurkiBuy a vérifié le paiement.' : 'BurkiBuy rouvre votre boutique après avoir vérifié le paiement.'}`
            : `${m.debt_limit_fcfa > 0 ? `À ${money(m.debt_limit_fcfa)}, votre boutique ne reçoit plus de commandes. ` : ''}Vos prochaines ventes par mobile money règlent aussi cette somme.`}
        </p>
      </section>
      {why && (
        <Box title="Pourquoi ?">
          <p>{why.commission_fcfa > 0 ? 'Vos clients vous ont payé en espèces. La commission de BurkiBuy reste à régler.' : 'Une vente déjà retirée a été annulée ou remboursée au client.'}</p>
          {why.cash_fcfa > 0 && <Line label="Ventes en espèces" value={money(why.cash_fcfa)} />}
          {why.commission_fcfa > 0 && <Line label="Commission" value={money(why.commission_fcfa)} />}
          {why.other_fcfa !== 0 && <Line label={why.other_fcfa > 0 ? 'Autres sommes dues' : 'Déjà réglé par vos ventes'} value={signed(why.other_fcfa)} />}
        </Box>
      )}
    </>
  )
}

function Settle({ m, shopId }: { m: Money; shopId: string }) {
  const { menu, notify } = useSite()
  const queryClient = useQueryClient()
  const wallets = mobileMoney(menu)
  const [amount, setAmount] = useState(String(m.debt_fcfa))
  const [method, setMethod] = useState<Wallet | null>(wallets.length === 1 ? wallets[0]!.code : null)
  const [file, setFile] = useState<File | null>(null)
  const send = useMutation({
    mutationFn: async () => {
      const n = parseFcfa(amount)
      if (!n || n > m.debt_fcfa) throw new SiteError(`Indiquez le montant envoyé, ${money(m.debt_fcfa)} au plus.`)
      if (!method) throw new SiteError('Choisissez le moyen utilisé.')
      if (!file) throw new SiteError('Ajoutez la capture du paiement.')
      const path = await sendImage('shop-payments', shopId, file)
      try {
        await rpc('submit_shop_settlement', { p_amount_fcfa: n, p_method: method, p_image_path: path })
      } catch (e) {
        await removeImages('shop-payments', [path])
        throw e
      }
    },
    onSuccess: () => {
      notify('Capture envoyée. BurkiBuy la vérifie.')
      return queryClient.invalidateQueries({ queryKey: [KEY] })
    },
  })
  const last = m.settlement
  if (last?.status === 'pending') {
    return (
      <Box title="Règlement envoyé">
        <Notice kind="info">BurkiBuy vérifie votre capture.</Notice>
        <Line label="Montant envoyé" value={money(last.amount_fcfa)} />
        <Line label="Moyen" value={WALLETS[last.method]} />
        <Line label="Envoyé le" value={dateTime(last.created_at)} />
      </Box>
    )
  }
  return (
    <Box title="Régler maintenant">
      {last?.status === 'rejected' && <Notice>Dernière capture refusée : {last.reason ?? 'paiement introuvable'}.</Notice>}
      <span className="b-label">1. Envoyez l’argent à BurkiBuy</span>
      <div className="b-gain b-gain--soft">
        {wallets.map((w) => (
          <Line key={w.code} label={w.label} value={localPhone(w.number)} />
        ))}
        {wallets[0] && <Line label="Au nom de" value={wallets[0].holder} />}
      </div>
      <span className="b-label">2. Ajoutez la capture</span>
      {wallets.length > 1 && <Choices legend="Moyen utilisé" name="moyen" value={method} onChange={setMethod} options={wallets.map((w) => ({ value: w.code, label: w.label }))} />}
      <Field label="Montant envoyé" suffix="F" wide>
        {(id) => <input id={id} inputMode="numeric" value={amount} onChange={(e) => setAmount(e.target.value)} />}
      </Field>
      <PickImage className={file ? 'b-drop is-done' : 'b-drop'} label="Capture du paiement" onPick={(f) => setFile(f[0]!)}>
        <SiteIcon name={file ? 'check' : 'upload'} size={26} />
        {file ? file.name : 'Ajouter la capture du paiement'}
      </PickImage>
      {send.isError && <Notice>{send.error.message}</Notice>}
      <button type="button" className="s-btn s-btn--yellow" disabled={send.isPending} onClick={() => send.mutate()}>
        {send.isPending ? 'Envoi…' : 'Envoyer'}
      </button>
    </Box>
  )
}

/** Relevés mensuels en PDF (lot C3) : le 1er du mois, une notification annonce le relevé du mois précédent. */
function Statements() {
  const q = useQuery({ queryKey: [KEY, 'statements'], queryFn: fetchMyStatements })
  return (
    <Box title="Relevés mensuels" icon="doc">
      {q.isError ? (
        <Failed error={q.error} retry={() => void q.refetch()} />
      ) : !q.data ? (
        <Loading cards={1} />
      ) : (
        <StatementList
          months={q.data}
          shopId={null}
          renderButton={({ label, busy, onClick }) => (
            <button type="button" className="s-btn s-btn--line b-pdf" aria-label={label} disabled={busy} onClick={onClick}>
              <SiteIcon name="download" size={18} />
              {busy ? 'Préparation…' : 'PDF'}
            </button>
          )}
          renderPending={() => <Pill tone="move">En cours</Pill>}
        />
      )}
      <p className="s-muted">Le 1er du mois, une notification vous prévient que le relevé du mois précédent est prêt.</p>
    </Box>
  )
}
