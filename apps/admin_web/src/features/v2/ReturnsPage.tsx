import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../peek/QuickPeek'
import { useMemo, useState } from 'react'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { DataList, Drawer, type FilterValue, IconAction, ListBar, SelectionBar } from '../../ui/list/List'
import { dayGroup, facet, groupRows } from '../../ui/list/spec'
import { useSelection } from '../../ui/list/useSelection'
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

const GROUPS = [
  { id: 'shop', label: 'Boutique' },
  { id: 'stage', label: 'Situation' },
  { id: 'day', label: 'Jour' },
  { id: 'none', label: 'Aucun' },
] as const
const SORTS = [
  { id: 'urgent', label: 'À traiter d’abord' },
  { id: 'recent', label: 'Plus récents' },
  { id: 'amount', label: 'Montant' },
] as const
const idOf = (r: ReturnInfo) => r.id
const plural = (n: number) => `${n} retour${n > 1 ? 's' : ''}`
const fold = (t: string) => t.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()
const NONE: ReturnInfo[] = []

/** Retours (lot 2 ; détail : maquette W-Retours) : BurkiBuy tranche les cas sans réponse ou contestés, et rembourse. */
export function ReturnsPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('orders.manage')
  const queryClient = useQueryClient()
  const [tab, setTab] = useState<ReturnBucket | 'all'>('all')
  const [picked, setPicked] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const q = useQuery({ queryKey: ['returns', tab], queryFn: () => fetchReturns(tab), enabled: allowed, refetchInterval: 60_000 })
  const items = q.data?.items ?? NONE
  const hours = q.data?.seller_hours
  const [search, setSearch] = useState('')
  const [group, setGroup] = useState('shop')
  const [sort, setSort] = useState('urgent')
  const [chosen, setChosen] = useState<FilterValue>({})
  const rows = useMemo(() => {
    const text = fold(search.trim())
    const list = items.filter(
      (r) =>
        (!text || fold(`${r.item.name} ${r.order_number} ${r.shop.name} ${r.customer}`).includes(text)) &&
        (!chosen['shop']?.length || chosen['shop'].includes(r.shop.id)) &&
        (!chosen['wish']?.length || chosen['wish'].includes(r.wish)),
    )
    if (sort === 'recent') list.sort((a, b) => b.created_at.localeCompare(a.created_at))
    if (sort === 'amount') list.sort((a, b) => b.item.total_fcfa - a.item.total_fcfa)
    return list
  }, [items, search, sort, chosen])
  const groups = useMemo(
    () =>
      groupRows(
        rows,
        group === 'shop'
          ? (r) => ({ id: r.shop.id, label: r.shop.name })
          : group === 'stage'
            ? (r) => ({ id: teamStage(r, hours).label, label: teamStage(r, hours).label })
            : group === 'day'
              ? (r) => dayGroup(r.created_at)
              : null,
      ),
    [rows, group, hours],
  )
  const sel = useSelection(rows, idOf)
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Gérer les commandes ».
      </p>
    )
  }
  const current = picked ? items.find((r) => r.id === picked) : undefined
  const spec = (list: ReturnInfo[]): ExportSpec<ReturnInfo> => ({
    title: 'Retours',
    subtitle: plural(list.length),
    filename: exportName('retours'),
    totals: true,
    rows: list,
    columns: [
      { header: 'Commande', value: (r) => r.order_number, width: 14 },
      { header: 'Demandé', value: (r) => dateTime(r.created_at), width: 17 },
      { header: 'Article', value: (r) => r.item.name, width: 28 },
      { header: 'Boutique', value: (r) => r.shop.name, width: 20 },
      { header: 'Client', value: (r) => r.customer, width: 20 },
      { header: 'Motif', value: (r) => REASONS[r.reason] ?? '', width: 20 },
      { header: 'Situation', value: (r) => teamStage(r, hours).label, width: 20 },
      { header: 'Montant (FCFA)', value: (r) => r.item.total_fcfa, money: true, width: 14 },
    ],
  })
  const done = async (text: string) => {
    setMessage(text)
    setPicked(null)
    await Promise.all([['returns'], ['console_header']].map((queryKey) => queryClient.invalidateQueries({ queryKey })))
  }
  return (
    <div className="v3-page ls-page">
      <div className="ls-top">
        {TABS.map((t) => (
          <Chip
            key={t.id}
            active={t.id === tab}
            count={t.id === 'all' ? q.data && Object.values(q.data.counts).reduce((a, n) => a + n, 0) : q.data?.counts[t.id]}
            onClick={() => {
              setTab(t.id)
              setPicked(null)
              setMessage(null)
              sel.clear()
            }}
          >
            {t.label}
          </Chip>
        ))}
        <span className="v3-grow" />
        <ExportMenu compact load={() => spec(rows)} />
      </div>
      <ListBar
        search={{ placeholder: 'Article, commande, boutique ou client', value: search, onChange: setSearch }}
        group={{ value: group, options: GROUPS, onChange: setGroup }}
        sort={{ value: sort, options: SORTS, onChange: setSort }}
        filters={{
          value: chosen,
          onChange: setChosen,
          sections: [
            { id: 'shop', label: 'Boutique', options: facet(items, (r) => ({ id: r.shop.id, label: r.shop.name })) },
            { id: 'wish', label: 'Demande du client', options: facet(items, (r) => ({ id: r.wish, label: WISHES[r.wish] ?? r.wish })) },
          ],
        }}
        total={q.data && plural(rows.length)}
        result={`Voir ${plural(rows.length)}`}
        onSelectAll={rows.length ? sel.toggleAll : undefined}
      />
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
      {q.data && rows.length === 0 && <p className="ls-empty">{items.length ? 'Aucun retour ne correspond.' : TABS.find((t) => t.id === tab)!.empty}</p>}
      <DataList
        label="Retours"
        groups={groups}
        grouped={group !== 'none'}
        expandAll={Boolean(search.trim())}
        idOf={idOf}
        nameOf={(r) => `le retour de ${r.item.name}`}
        selection={sel}
        currentId={picked}
        onOpen={(r) => setPicked(r.id)}
        groupInfo={(g) => ({ count: plural(g.rows.length), total: money(g.rows.reduce((a, r) => a + r.item.total_fcfa, 0)) })}
        actionsWidth="52px"
        columns={[
          {
            id: 'item',
            head: 'Article',
            width: 'minmax(0, 1.4fr)',
            cell: (r) => (
              <>
                <b>{r.item.name}</b>
                <small>
                  {r.order_number}, {dateTime(r.created_at)}
                </small>
              </>
            ),
          },
          {
            id: 'shop',
            head: 'Boutique',
            width: 'minmax(0, 1fr)',
            cell: (r) => (
              <>
                <QuickPeek kind="shop" id={r.shop.id} label={r.shop.name} />
                <small>{r.shop.city}</small>
              </>
            ),
          },
          { id: 'customer', head: 'Client', width: 'minmax(0, 1fr)', cell: (r) => <CustomerPeek name={r.customer} customerId={r.customer_id} orderId={r.order_id} /> },
          {
            id: 'stage',
            head: 'Situation',
            width: '190px',
            cell: (r) => {
              const s = teamStage(r, hours)
              return <Pill tone={TONES[s.tone]}>{s.label}</Pill>
            },
          },
          { id: 'amount', head: 'Montant', width: '100px', num: true, cell: (r) => <b>{money(r.item.total_fcfa)}</b> },
        ]}
        actions={(r) => <IconAction kind="view" name={r.item.name} onClick={() => setPicked(r.id)} />}
      />
      <SelectionBar count={sel.picked.length} label={plural(sel.picked.length)} onClear={sel.clear} spec={() => spec(sel.picked)} />
      {current && (
        <Drawer wide title="Retour" onClose={() => setPicked(null)}>
          <Panel key={`${current.id}-${current.stage}`} r={current} onDone={done} />
        </Drawer>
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
