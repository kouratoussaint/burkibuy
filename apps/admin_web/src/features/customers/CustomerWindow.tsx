import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { OrderPeek } from '../peek/Peek'
import { dateOnly, dateTime, money } from '../../ui/format'
import { ConfirmDialog, IconAction } from '../../ui/list/List'
import { Block, Info, type Tab, Tabs, Window } from '../../ui/list/Window'
import { Avatar, Pill } from '../../ui/ui'
import { type OrderStatus, STATUS_LABELS, statusTone } from '../orders/ordersApi'
import { stars } from '../reviews/reviewsApi'
import { getCustomerLoyalty } from '../settings/loyalty'
import { CustomerEmails } from './CustomerEmails'
import { CustomerLoyalty } from './CustomerLoyalty'
import { CustomerNotes } from './CustomerNotes'
import { type CustomerDetail, getCustomer, setCustomerStatus } from './customersApi'
import { customerLoyaltyKey, useOrderPoints } from './loyaltyHooks'
import { getCustomerNotes } from './notesApi'

type TabId = 'resume' | 'commandes' | 'avis' | 'points' | 'notes' | 'emails'
const PAY: Record<string, string> = { orange_money: 'Orange Money', moov_money: 'Moov Money', cash: 'Espèces', mobile_money: 'Mobile money', other: 'Autre moyen' }

/** Une personne cliente, en fenêtre par-dessus la liste (lot 3, maquette L3-3). */
export function CustomerWindow({ id, onClose }: { id: string; onClose: () => void }) {
  const queryClient = useQueryClient()
  const [tab, setTab] = useState<TabId>('resume')
  const [confirming, setConfirming] = useState(false)
  const customer = useQuery({ queryKey: ['customer', id], queryFn: () => getCustomer(id) })
  const loyalty = useQuery({ queryKey: customerLoyaltyKey(id), queryFn: () => getCustomerLoyalty(id) })
  const status = useMutation({
    mutationFn: (suspend: boolean) => setCustomerStatus(id, suspend),
    onSuccess: async () => {
      setConfirming(false)
      await queryClient.invalidateQueries({ queryKey: ['customer', id] })
      await queryClient.invalidateQueries({ queryKey: ['customers'] })
    },
  })
  const c = customer.data
  if (!c) {
    return (
      <Window title="Fiche client" onClose={onClose} head={<div className="wn-head__text"><h2>Fiche client</h2></div>}>
        {customer.error ? (
          <p className="mm-banner mm-banner--error" role="alert">
            {customer.error.message}
          </p>
        ) : (
          <p>Chargement…</p>
        )}
      </Window>
    )
  }
  const s = c.stats
  const name = c.name ?? c.email ?? 'Client sans nom'
  const suspended = c.status === 'suspended'
  const points = loyalty.data?.enabled ? loyalty.data : null
  const waiting = points?.pending.reduce((n, p) => n + (p.points ?? 0), 0) ?? 0
  const tabs: Tab<TabId>[] = [
    { id: 'resume', label: 'Résumé' },
    { id: 'commandes', label: 'Commandes', count: c.orders.length },
    { id: 'avis', label: 'Avis', count: c.reviews_count },
    ...(points || loyalty.data?.history.length ? [{ id: 'points' as const, label: 'Points' }] : []),
    { id: 'notes', label: 'Notes', count: c.notes_count },
    { id: 'emails', label: 'E-mails' },
  ]
  return (
    <Window
      title={`Fiche de ${name}`}
      onClose={onClose}
      head={
        <>
          <Avatar name={name} size={64} />
          <div className="wn-head__text">
            <h2>
              {name}
              {suspended && (
                <Pill tone="bad" icon="lock">
                  Suspendu
                </Pill>
              )}
              {c.is_staff && <Pill tone="info">Équipe</Pill>}
            </h2>
            <span>
              {[c.whatsapp, c.gender === 'female' ? 'Femme' : c.gender === 'male' ? 'Homme' : null, `depuis le ${dateOnly(c.created_at)}`, !c.profile_completed && 'profil incomplet'].filter(Boolean).join(', ')}
            </span>
          </div>
        </>
      }
      actions={
        <>
          {c.whatsapp && <IconAction kind="chat" label="Écrire sur WhatsApp" href={`https://wa.me/${c.whatsapp.replace(/\D/g, '')}`} />}
          {c.whatsapp && <IconAction kind="call" href={`tel:${c.whatsapp}`} />}
          {c.can_manage && <IconAction kind={suspended ? 'restore' : 'suspend'} label={suspended ? 'Réactiver le compte' : 'Suspendre le compte'} onClick={() => setConfirming(true)} />}
        </>
      }
      top={
        <div className="wn-top">
          <div className="wn-cells">
            <Cell label="Commandes" value={s.orders_count} hint={s.cancelled_count > 0 && `dont ${s.cancelled_count} annulée${s.cancelled_count > 1 ? 's' : ''}`} />
            <Cell label="Commandé" value={money(s.ordered_fcfa)} hint={`${money(s.paid_fcfa)} encaissés`} />
            <Cell label="Reste à payer" value={money(s.balance_fcfa)} />
            {points && <Cell label="Points" value={points.balance.toLocaleString('fr-FR')} hint={waiting > 0 && `${waiting} en attente`} />}
            <Cell label="Avis" value={c.reviews_count} hint={c.rating_avg != null && `${String(c.rating_avg).replace('.', ',')} sur 5 en moyenne`} />
          </div>
          <Tabs label="Client" tabs={tabs} value={tab} onChange={setTab} />
        </div>
      }
    >
      {tab === 'resume' && <Summary c={c} open={setTab} />}
      {tab === 'commandes' && <Orders c={c} />}
      {tab === 'avis' && <Reviews c={c} />}
      {tab === 'points' && <CustomerLoyalty userId={id} />}
      {tab === 'notes' && <CustomerNotes userId={id} />}
      {tab === 'emails' && <CustomerEmails userId={id} />}
      {confirming && (
        <ConfirmDialog
          title={suspended ? 'Réactiver ce compte ?' : 'Suspendre ce compte ?'}
          confirm={suspended ? 'Confirmer la réactivation' : 'Confirmer la suspension'}
          danger={!suspended}
          busy={status.isPending}
          error={status.error}
          onConfirm={() => status.mutate(!suspended)}
          onClose={() => setConfirming(false)}
        >
          <p>
            {suspended
              ? `${name} pourra de nouveau commander.`
              : `${name} ne pourra plus commander ni publier d’avis. Ses commandes en cours ne sont pas modifiées.`}
          </p>
        </ConfirmDialog>
      )}
    </Window>
  )
}

function Cell({ label, value, hint }: { label: string; value: React.ReactNode; hint?: React.ReactNode }) {
  return (
    <div>
      <small>{label}</small>
      <b>{value}</b>
      {hint && <small>{hint}</small>}
    </div>
  )
}

function OrderLines({ c, list }: { c: CustomerDetail; list: CustomerDetail['orders'] }) {
  const orderPoints = useOrderPoints(c.id)
  if (list.length === 0) return <p className="mm-muted">Aucune commande.</p>
  return (
    <ul className="wn-list">
      {list.map((o) => {
        const due = (o.due_fcfa ?? o.total_fcfa) - o.paid_fcfa
        return (
          <li key={o.id} className="wn-line">
            <span className="v3-grow">
              <b>{c.titles?.[o.id] ?? `${o.articles} article${o.articles > 1 ? 's' : ''}`}</b>
              <small>
                <OrderPeek orderId={o.id} number={o.number} />, {dateTime(o.created_at)}
                {orderPoints(o.id) && `, points ${orderPoints(o.id)}`}
                {o.status !== 'cancelled' && due > 0 && `, reste ${money(due)}`}
              </small>
            </span>
            <b className="wn-amount">{money(o.total_fcfa)}</b>
            <Pill tone={statusTone(o.status as OrderStatus)}>{STATUS_LABELS[o.status as OrderStatus] ?? o.status}</Pill>
          </li>
        )
      })}
    </ul>
  )
}
const Orders = ({ c }: { c: CustomerDetail }) => <OrderLines c={c} list={c.orders} />

function Reviews({ c }: { c: CustomerDetail }) {
  const list = c.reviews ?? []
  if (list.length === 0) return <p className="mm-muted">Aucun avis.</p>
  return (
    <>
      <ul className="wn-list">
        {list.map((r, i) => (
          <li key={i} className="wn-line">
            <span className="v3-grow">
              <span className="ls-stars" role="img" aria-label={`${r.rating} sur 5`}>
                {stars(r.rating)}
              </span>{' '}
              <b>{r.product_name}</b> {r.status === 'hidden' && <Pill tone="mute">Masqué</Pill>}
              <span className="mm-block">{r.comment ?? <span className="mm-muted">Sans commentaire</span>}</span>
              <small>{dateTime(r.created_at)}</small>
            </span>
          </li>
        ))}
      </ul>
      {c.reviews_count > list.length && <p className="mm-muted">Les {list.length} derniers avis, sur {c.reviews_count}.</p>}
    </>
  )
}

function Summary({ c, open }: { c: CustomerDetail; open: (t: TabId) => void }) {
  const notes = useQuery({ queryKey: ['customer-notes', c.id], queryFn: () => getCustomerNotes(c.id) })
  const note = notes.data?.items[0]
  return (
    <div className="wn-cols">
      <div>
        <Block
          title="Dernières commandes"
          right={
            c.orders.length > 3 && (
              <button type="button" className="v3-link" onClick={() => open('commandes')}>
                Toutes
              </button>
            )
          }
        >
          <OrderLines c={c} list={c.orders.slice(0, 3)} />
        </Block>
        {note && (
          <Block
            title="Note de l’équipe"
            right={
              (c.notes_count ?? 0) > 1 && (
                <button type="button" className="v3-link" onClick={() => open('notes')}>
                  Les {c.notes_count}
                </button>
              )
            }
          >
            <div className="wn-note">
              {note.body}
              <small>
                {note.author}, {dateTime(note.created_at)}. Le client ne la voit pas.
              </small>
            </div>
          </Block>
        )}
      </div>
      <Block title="Coordonnées">
        {c.addresses.map((a) => (
          <Info key={a.id} icon="pin" hint={[a.landmark, a.phone, a.is_default && 'par défaut'].filter(Boolean).join(', ') || a.label}>
            {[a.city, a.district, a.sector && `secteur ${a.sector}`].filter(Boolean).join(', ')}
          </Info>
        ))}
        {c.addresses.length === 0 && <Info icon="pin">Aucune adresse enregistrée</Info>}
        {c.email && (
          <Info icon="msg" hint="E-mail du compte">
            {c.email}
          </Info>
        )}
        {c.insights?.preferred_payment && (
          <Info icon="cash" hint="Moyen de paiement le plus utilisé">
            {PAY[c.insights.preferred_payment] ?? c.insights.preferred_payment}
          </Info>
        )}
        {lastOrder(c) && (
          <Info icon="clock" hint="Dernière commande">
            {lastOrder(c)}
          </Info>
        )}
      </Block>
    </div>
  )
}
const lastOrder = (c: CustomerDetail) => (c.stats.last_order_at ? dateTime(c.stats.last_order_at) : null)
