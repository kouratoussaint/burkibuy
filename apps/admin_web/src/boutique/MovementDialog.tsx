import { useMutation, useQuery } from '@tanstack/react-query'
import { Link } from 'react-router'
import { dateOnly, dateTime, localPhone, money, plural } from '../site/format'
import { Dialog, Loading, Notice } from '../site/parts'
import { SiteIcon } from '../site/SiteIcon'
import { KEY, type Movement, WALLETS } from './api'
import { useShop } from './BoutiqueLayout'
import { movementTitle, rate, signed } from './logic'
import { getMovement, type MovementDetail } from './options'
import { Line, Pill, Thumb } from './parts'

const METHODS: Record<string, string> = { ...WALLETS, cash: 'espèces' }

/** Détail d'un mouvement : une vente ou un retrait (maquettes L4-3, L4-4 et L4-20). */
export function MovementDialog({ m, onClose }: { m: Movement; onClose: () => void }) {
  const q = useQuery({ queryKey: [KEY, 'movement', m.id], queryFn: () => getMovement(m.id) })
  const name = m.kind === 'payout' || m.kind === 'payout_back' ? `Retrait ${m.payout_number ?? ''}` : m.order_number ? `${m.kind === 'return' ? 'Retour' : m.kind === 'correction' ? 'Correction' : 'Vente'} ${m.order_number}` : movementTitle(m)
  return (
    <Dialog title={name} onClose={onClose}>
      {q.isError ? (
        <Notice>{q.error.message}</Notice>
      ) : !q.data ? (
        <Loading cards={1} />
      ) : q.data.payout ? (
        <PayoutDetail p={q.data.payout} />
      ) : q.data.order_id ? (
        <Sale d={q.data} />
      ) : (
        <>
          <strong className="b-big">{money(q.data.amount_fcfa)}</strong>
          <p className="s-muted">{dateTime(q.data.created_at)}</p>
        </>
      )}
    </Dialog>
  )
}

type Step = { title: string; text: string; done: boolean }
const Steps = ({ steps }: { steps: (Step | false | null)[] }) => (
  <ol className="b-track">
    {steps.map(
      (s) =>
        s && (
          <li key={s.title} className={s.done ? 'is-done' : undefined}>
            <span>{s.done && <SiteIcon name="check" size={13} stroke={3} label="Fait" />}</span>
            <div>
              <b>{s.title}</b>
              <small>{s.text}</small>
            </div>
          </li>
        ),
    )}
  </ol>
)

function Sale({ d }: { d: MovementDetail }) {
  const sale = d.kind === 'order'
  const waits = !d.free || d.held_by_return
  return (
    <>
      <ul className="b-rows">
        {d.items.map((i, k) => (
          <li key={k}>
            <Thumb path={i.thumb} size={52} />
            <span>
              <b>{i.name}</b>
              <small>{[plural(i.quantity, 'article'), i.detail].filter(Boolean).join(', ')}</small>
            </span>
          </li>
        ))}
      </ul>
      <div className="b-gain b-gain--soft">
        <Line label={sale ? 'Prix des articles' : 'Ventes'} value={sale ? money(d.sales_fcfa + d.code_fcfa) : signed(d.sales_fcfa)} />
        {d.code_fcfa > 0 && <Line label={`Votre code ${d.code ?? ''}`} value={signed(-d.code_fcfa)} />}
        <Line label={`Commission de BurkiBuy${d.commission_rate == null ? '' : `, ${rate(d.commission_rate)}`}`} value={d.commission_fcfa ? signed(-d.commission_fcfa) : money(0)} />
        {(d.delivery_fcfa ?? 0) !== 0 && <Line label={d.delivery_fcfa! < 0 ? 'Livraison offerte, à votre charge' : 'Livraison payée par BurkiBuy, pour votre livreur'} value={signed(d.delivery_fcfa!)} />}
        {d.cash_fcfa > 0 && <Line label="Déjà reçu en espèces" value={signed(-d.cash_fcfa)} />}
        <hr />
        <Line label={d.cash_fcfa > 0 || !sale ? 'Sur votre compte' : 'Vous gagnez'} value={d.amount_fcfa < 0 ? signed(d.amount_fcfa) : money(d.amount_fcfa)} strong />
      </div>
      {d.delivery_fee_fcfa > 0 && <p className="s-muted">Livraison, {money(d.delivery_fee_fcfa)} : payée au livreur, hors de votre argent.</p>}
      {sale && (
        <Steps
          steps={[
            d.paid_at != null && { title: `Payée${d.methods.length ? `, ${d.methods.map((x) => METHODS[x] ?? 'mobile money').join(' et ')}` : ''}`, text: dateTime(d.paid_at), done: true },
            { title: 'Remise au client', text: d.handed_at ? dateTime(d.handed_at) : 'Pas encore', done: Boolean(d.handed_at) },
            d.free_at != null && {
              title: d.held_by_return ? 'En attente : retour en cours' : 'Argent disponible',
              text: !waits ? dateTime(d.free_at) : d.held_by_return ? 'Dès que le retour est réglé' : d.release_on_confirm ? `Dès que le client confirme la réception, au plus tard le ${dateOnly(d.free_at)}` : `Le ${dateOnly(d.free_at)}`,
              done: !waits,
            },
          ]}
        />
      )}
      <Link to={`/ma-boutique/commandes/${d.order_id}`} className="s-btn">
        Voir la commande
      </Link>
    </>
  )
}

const STATE = { requested: ['En cours', 'move'], paid: ['Envoyé', 'ok'], refused: ['Refusé', 'bad'], cancelled: ['Annulé', 'off'] } as const
function PayoutDetail({ p }: { p: NonNullable<MovementDetail['payout']> }) {
  const shop = useShop()
  const receipt = useMutation({ mutationFn: async () => (await import('../lib/payoutReceipt')).downloadPayoutReceipt(p, shop.name) })
  return (
    <>
      <div className="b-center">
        <strong className="b-big">{money(p.amount_fcfa)}</strong>
        <Pill tone={STATE[p.status][1]}>{STATE[p.status][0]}</Pill>
      </div>
      <div className="b-gain b-gain--soft">
        <Line label="Compte" value={`${WALLETS[p.method]}, ${localPhone(p.phone)}`} />
        <Line label="Au nom de" value={p.holder} />
        {p.reference && <Line label="Référence" value={p.reference} />}
        {p.left_fcfa != null && <Line label="Restait disponible" value={money(p.left_fcfa)} />}
      </div>
      {p.reason && <Notice>Motif : {p.reason}</Notice>}
      <Steps
        steps={[
          { title: 'Demandé', text: dateTime(p.requested_at), done: true },
          p.status === 'refused' || p.status === 'cancelled'
            ? { title: p.status === 'refused' ? 'Refusé' : 'Annulé', text: `${dateTime(p.decided_at ?? p.requested_at)}. La somme est revenue dans votre disponible.`, done: true }
            : { title: 'Envoyé', text: p.decided_at ? dateTime(p.decided_at) : `Au plus tard le ${dateTime(p.due_at)}`, done: p.status === 'paid' },
        ]}
      />
      {receipt.isError && <Notice>{receipt.error.message}</Notice>}
      {p.status === 'paid' && (
        <button type="button" className="s-btn" disabled={receipt.isPending} onClick={() => receipt.mutate()}>
          <SiteIcon name="download" size={18} />
          {receipt.isPending ? 'Préparation…' : 'Télécharger le reçu'}
        </button>
      )}
    </>
  )
}
