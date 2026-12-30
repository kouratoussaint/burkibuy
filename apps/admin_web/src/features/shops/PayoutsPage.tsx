import { LoadError } from '../../ui/LoadError'
import { QuickPeek } from '../peek/QuickPeek'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { type ReactNode, useState } from 'react'
import { useSession } from '../../app/session-context'
import { dateTime, money } from '../../ui/format'
import { ImageViewer } from '../../ui/ImageViewer'
import { Avatar, Card, Chip, PayMethod, Pill } from '../../ui/ui'
import {
  captureUrl,
  decideSettlement,
  fetchPayout,
  fetchPayouts,
  lineLabel,
  localPhone,
  METHOD_LABELS,
  type Payout,
  PAYOUT_FILTERS,
  type PayoutDetail,
  type PayoutFilter,
  payPayout,
  refusePayout,
  type Settlement,
  timeLeft,
} from './payoutsApi'
import { openShopDocument } from './shopsApi'

type Picked = { kind: 'payout'; id: string } | { kind: 'settlement'; id: string }

/** Retraits des vendeurs et règlements de leurs sommes dues (maquette V3-W-Versements). */
export function PayoutsPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('shops.payouts')
  const queryClient = useQueryClient()
  const [filter, setFilter] = useState<PayoutFilter>('all')
  const [picked, setPicked] = useState<Picked | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const q = useQuery({ queryKey: ['payouts', filter], queryFn: () => fetchPayouts(filter), enabled: allowed, refetchInterval: 60_000 })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande le droit « Envoyer les retraits des vendeurs ».
      </p>
    )
  }
  const done = async (text: string) => {
    setMessage(text)
    setPicked(null)
    await Promise.all(
      [['payouts'], ['console_header'], ['shops'], ['shop-figures']].map((queryKey) => queryClient.invalidateQueries({ queryKey })),
    )
  }
  const d = q.data
  const settlement = picked?.kind === 'settlement' ? d?.settlements.find((s) => s.id === picked.id) : undefined
  return (
    <div className="v3-page">
      <div className="v3-toolbar">
        {PAYOUT_FILTERS.map((f) => (
          <Chip
            key={f.id}
            active={filter === f.id}
            count={d ? (f.id === 'all' ? ['requested', 'paid', 'refused'].reduce((a, k) => a + (d.counts[k] ?? 0), 0) : (d.counts[f.id] ?? 0)) : null}
            onClick={() => {
              setFilter(f.id)
              setPicked(null)
            }}
          >
            {f.label}
          </Chip>
        ))}
        <span className="v3-grow" />
        {d && (
          <span>
            À envoyer <b className="po-due">{money(d.due_fcfa)}</b>
          </span>
        )}
      </div>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {q.error && <LoadError error={q.error} retry={() => void q.refetch()} what="les retraits" />}
      {q.isPending && <p>Chargement…</p>}
      {d && (
        <div className="sh-grid">
          <div className="mm-stack">
            <Card className="sh-list">
              {d.items.length === 0 ? (
                <p className="mm-muted po-empty">{filter === 'requested' ? 'Aucun retrait à envoyer pour le moment.' : 'Rien ici pour le moment.'}</p>
              ) : (
                <PayoutTable
                  items={d.items}
                  selected={picked?.kind === 'payout' ? picked.id : null}
                  onPick={(id) => {
                    setMessage(null)
                    setPicked({ kind: 'payout', id })
                  }}
                />
              )}
            </Card>
            {(filter === 'requested' || filter === 'all') && d.settlements.length > 0 && (
              <Card className="sh-list">
                <h2 className="po-title">Règlements à vérifier</h2>
                <table className="mm-table">
                  <thead>
                    <tr>
                      <th>Vendeur</th>
                      <th className="sh-num">Montant</th>
                      <th>Reçu sur</th>
                      <th>Envoyé</th>
                    </tr>
                  </thead>
                  <tbody>
                    {d.settlements.map((s) => (
                      <tr key={s.id} className={settlement?.id === s.id ? 'is-on' : undefined}>
                        <td>
                          <Pick name={s.shop.name} on={settlement?.id === s.id} onClick={() => setPicked({ kind: 'settlement', id: s.id })} />
                        </td>
                        <td className="sh-num">
                          <b>{money(s.amount_fcfa)}</b>
                        </td>
                        <td>{METHOD_LABELS[s.method]}</td>
                        <td>{dateTime(s.created_at)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </Card>
            )}
            {(filter === 'requested' || filter === 'all') && d.debtors.length > 0 && (
              <Card className="sh-list">
                <h2 className="po-title">Ils vous doivent</h2>
                <table className="mm-table">
                  <thead>
                    <tr>
                      <th>Vendeur</th>
                      <th className="sh-num">Somme due</th>
                      <th className="sh-num">Limite</th>
                      <th>État</th>
                    </tr>
                  </thead>
                  <tbody>
                    {d.debtors.map((s) => (
                      <tr key={s.id}>
                        <td>
                          <QuickPeek kind="shop" id={s.id} label={s.name} />
                          <small className="mm-muted mm-block">{s.city}</small>
                        </td>
                        <td className="sh-num">
                          <b>{money(s.debt_fcfa)}</b>
                        </td>
                        <td className="sh-num">{money(d.debt_limit_fcfa)}</td>
                        <td>
                          <DebtState blocked={s.blocked} warned={s.warned} />
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </Card>
            )}
          </div>
          {picked?.kind === 'payout' ? (
            <PayoutPanel key={picked.id} id={picked.id} onDone={done} />
          ) : settlement ? (
            <SettlementPanel key={settlement.id} settlement={settlement} onDone={done} />
          ) : (
            <Card className="sh-panel">
              <p className="mm-muted">Choisissez une ligne pour voir le détail.</p>
            </Card>
          )}
        </div>
      )}
    </div>
  )
}

export function DebtState({ blocked, warned }: { blocked: boolean; warned: boolean }) {
  if (blocked) return <Pill tone="bad">Bloquée</Pill>
  if (warned) return <Pill tone="warn">Bientôt bloquée</Pill>
  return <Pill tone="ok">Ouverte</Pill>
}

function Pick({ name, detail, on, onClick }: { name: string; detail?: string; on: boolean; onClick: () => void }) {
  return (
    <button type="button" className="sh-pick" aria-pressed={on} onClick={onClick}>
      <Avatar name={name} size={36} />
      <span>
        <b>{name}</b>
        {detail && <small>{detail}</small>}
      </span>
    </button>
  )
}

function PayoutTable({ items, selected, onPick }: { items: Payout[]; selected: string | null; onPick: (id: string) => void }) {
  return (
    <table className="mm-table">
      <thead>
        <tr>
          <th>Vendeur</th>
          <th className="sh-num">Montant</th>
          <th>Recevoir sur</th>
          <th>Demandé</th>
          <th>{items.every((p) => p.status === 'requested') ? 'Reste' : items.some((p) => p.status === 'requested') ? 'Reste ou traité' : 'Traité'}</th>
        </tr>
      </thead>
      <tbody>
        {items.map((p) => {
          const left = timeLeft(p.due_at)
          return (
            <tr key={p.id} className={p.id === selected ? 'is-on' : undefined}>
              <td>
                <Pick
                  name={p.shop.name}
                  detail={[p.shop.seller_type === 'company' ? 'Entreprise' : 'Particulier', p.shop.city].filter(Boolean).join(', ')}
                  on={p.id === selected}
                  onClick={() => onPick(p.id)}
                />
              </td>
              <td className="sh-num">
                <b>{money(p.amount_fcfa)}</b>
              </td>
              <td>
                {METHOD_LABELS[p.method]}
                <small className="mm-muted mm-block">{localPhone(p.phone)}</small>
              </td>
              <td>{dateTime(p.requested_at)}</td>
              <td>
                {p.status === 'requested' ? (
                  <Pill tone={left.tone}>{left.label}</Pill>
                ) : (
                  <>
                    {dateTime(p.decided_at)}
                    <small className="mm-muted mm-block">{p.reference ? `Réf. ${p.reference}` : p.reason}</small>
                  </>
                )}
              </td>
            </tr>
          )
        })}
      </tbody>
    </table>
  )
}

function Line({ label, children, strong }: { label: ReactNode; children: ReactNode; strong?: boolean }) {
  return (
    <div className={`sh-line${strong ? ' po-total' : ''}`}>
      <dt>{label}</dt>
      <dd>{children}</dd>
    </div>
  )
}

function ErrorText({ error }: { error: Error | null }) {
  return error ? (
    <p className="mm-banner mm-banner--error" role="alert">
      {error.message}
    </p>
  ) : null
}

function PayoutPanel({ id, onDone }: { id: string; onDone: (text: string) => Promise<void> }) {
  const q = useQuery({ queryKey: ['payout', id], queryFn: () => fetchPayout(id), staleTime: 0, gcTime: 0 })
  if (q.isPending) return <Card className="sh-panel">Chargement…</Card>
  if (q.isError) {
    return (
      <Card className="sh-panel">
        <ErrorText error={q.error} />
      </Card>
    )
  }
  return <PayoutForm p={q.data} onDone={onDone} />
}

function PayoutForm({ p, onDone }: { p: PayoutDetail; onDone: (text: string) => Promise<void> }) {
  const [reference, setReference] = useState('')
  const [proof, setProof] = useState<File | null>(null)
  const [refusing, setRefusing] = useState(false)
  const [reason, setReason] = useState('')
  const [copied, setCopied] = useState(false)
  const [full, setFull] = useState<{ url: string; label: string } | null>(null)
  const open = p.status === 'requested'
  const show = useMutation({
    mutationFn: async (v: { load: () => Promise<string>; label: string }) => ({ url: await v.load(), label: v.label }),
    onSuccess: setFull,
  })
  const pay = useMutation({
    mutationFn: () => payPayout(p, reference.trim(), proof),
    onSuccess: () => onDone(`${money(p.amount_fcfa)} envoyés à « ${p.shop.name} » ; le vendeur est prévenu.`),
  })
  const refuse = useMutation({
    mutationFn: () => refusePayout(p.id, reason.trim()),
    onSuccess: () => onDone(`Demande de retrait de « ${p.shop.name} » refusée ; l’argent revient dans son solde.`),
  })
  const busy = pay.isPending || refuse.isPending
  return (
    <Card className="sh-panel">
      <div className="po-hero">
        <h2>
          <QuickPeek kind="shop" id={p.shop.id} label={p.shop.name} />
        </h2>
        <b>{money(p.amount_fcfa)}</b>
        <span>
          {open
            ? `Au plus tard le ${dateTime(p.due_at)}`
            : `${p.status === 'paid' ? 'Envoyé' : 'Refusé'} le ${dateTime(p.decided_at)}${p.decided_by ? `, par ${p.decided_by}` : ''}`}
        </span>
      </div>
      <div className="v3-row">
        <PayMethod method={p.method} size={32} />
        <span className="v3-grow">
          <b className="mm-block">{METHOD_LABELS[p.method]}</b>
          <small className="mm-muted">Au nom de {p.holder}</small>
        </span>
        <b>{localPhone(p.phone)}</b>
        <button
          type="button"
          className="v3-btn v3-btn--sm"
          onClick={() => {
            void navigator.clipboard?.writeText(localPhone(p.phone).replaceAll(' ', ''))
            setCopied(true)
          }}
        >
          {copied ? 'Copié' : 'Copier'}
        </button>
      </div>
      {open && (
        <div>
          <b>{p.identity.length ? 'Le nom doit être celui de la pièce d’identité.' : 'Pas de pièce d’identité envoyée.'}</b>
          {p.identity.length > 0 && !p.can_verify && (
            <p className="mm-muted">L’ouvrir demande le droit de contrôler les pièces des vendeurs.</p>
          )}
          {p.can_verify && p.identity.length > 0 && (
            <div className="v3-row po-docs">
              {p.identity.map((doc) => {
                const label = doc.kind === 'id_front' ? 'Recto' : 'Verso'
                return (
                  <button
                    key={doc.id}
                    type="button"
                    className="v3-btn v3-btn--sm"
                    disabled={show.isPending}
                    onClick={() => show.mutate({ load: () => openShopDocument(doc.id), label: `Pièce d’identité, ${label.toLowerCase()}` })}
                  >
                    {label}
                  </button>
                )
              })}
            </div>
          )}
        </div>
      )}
      <dl className="sh-lines po-lines">
        {p.carried_fcfa !== 0 && (
          <Line label={p.carried_fcfa > 0 ? 'Solde précédent' : 'Déjà retiré ou dû'}>{money(p.carried_fcfa)}</Line>
        )}
        {p.lines.map((l, i) => (
          <Line key={i} label={lineLabel(l)}>
            {money(l.amount_fcfa)}
          </Line>
        ))}
        {p.left_fcfa !== 0 && <Line label="Laissé par le vendeur">{money(-p.left_fcfa)}</Line>}
        <Line label="Total" strong>
          {money(p.amount_fcfa)}
        </Line>
      </dl>
      <ErrorText error={show.error ?? pay.error ?? refuse.error} />
      {!open && (
        <dl className="sh-lines">
          {p.reference && <Line label="Référence">{p.reference}</Line>}
          {p.reason && <Line label="Motif">{p.reason}</Line>}
        </dl>
      )}
      {p.proof_path && (
        <button
          type="button"
          className="v3-btn"
          onClick={() => show.mutate({ load: () => captureUrl(p.proof_path!), label: `Retrait ${p.number}` })}
        >
          Voir la capture
        </button>
      )}
      {open && p.own_shop && (
        <p className="mm-banner mm-banner--info" role="status">
          C’est votre boutique : une autre personne de l’équipe doit envoyer ce retrait.
        </p>
      )}
      {open && !p.own_shop && !refusing && (
        <>
          <label className="mm-field">
            <span>Référence de la transaction</span>
            <input
              className="mm-input"
              maxLength={60}
              placeholder="Écrite dans le SMS de l’opérateur"
              value={reference}
              onChange={(e) => setReference(e.target.value)}
            />
          </label>
          <label className="v3-btn po-file">
            {proof ? `Capture : ${proof.name}` : 'Joindre la capture'}
            <input
              type="file"
              className="v3-sr"
              accept="image/jpeg,image/png,image/webp"
              onChange={(e) => setProof(e.target.files?.[0] ?? null)}
            />
          </label>
          <div className="v3-row v3-row--2">
            <button type="button" className="v3-btn sh-danger" disabled={busy} onClick={() => setRefusing(true)}>
              Refuser
            </button>
            <button type="button" className="v3-btn v3-btn--primary" disabled={busy || !reference.trim()} onClick={() => pay.mutate()}>
              {pay.isPending ? 'Enregistrement…' : 'C’est envoyé'}
            </button>
          </div>
        </>
      )}
      {open && refusing && (
        <Refusal reason={reason} setReason={setReason} busy={busy} onCancel={() => setRefusing(false)} onConfirm={() => refuse.mutate()} />
      )}
      {full && <ImageViewer src={full.url} alt={full.label} onClose={() => setFull(null)} />}
    </Card>
  )
}

function Refusal({
  reason,
  setReason,
  busy,
  onCancel,
  onConfirm,
}: {
  reason: string
  setReason: (v: string) => void
  busy: boolean
  onCancel: () => void
  onConfirm: () => void
}) {
  return (
    <>
      <label className="mm-field">
        <span>Motif du refus (envoyé au vendeur)</span>
        <textarea className="mm-input" rows={2} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} />
      </label>
      <div className="v3-row v3-row--2">
        <button type="button" className="v3-btn" onClick={onCancel}>
          Annuler
        </button>
        <button type="button" className="v3-btn sh-danger" disabled={busy || !reason.trim()} onClick={onConfirm}>
          Confirmer le refus
        </button>
      </div>
    </>
  )
}

/** Capture envoyée par un vendeur pour régler ce qu'il doit à BurkiBuy. */
function SettlementPanel({ settlement: s, onDone }: { settlement: Settlement; onDone: (text: string) => Promise<void> }) {
  const [amount, setAmount] = useState(String(s.amount_fcfa))
  const [refusing, setRefusing] = useState(false)
  const [reason, setReason] = useState('')
  const [full, setFull] = useState(false)
  const image = useQuery({ queryKey: ['settlement-image', s.image_path], queryFn: () => captureUrl(s.image_path), staleTime: 300_000 })
  const value = /^\d+$/.test(amount.replace(/\s/g, '')) ? Number(amount.replace(/\s/g, '')) : 0
  const decide = useMutation({
    mutationFn: (accept: boolean) => decideSettlement(s.id, accept, accept ? value : null, accept ? null : reason.trim()),
    onSuccess: (_, accept) =>
      onDone(accept ? `Règlement de « ${s.shop.name} » enregistré.` : `Capture de « ${s.shop.name} » refusée ; le vendeur est prévenu.`),
  })
  return (
    <Card className="sh-panel">
      <div className="po-hero">
        <h2>
          Règlement de <QuickPeek kind="shop" id={s.shop.id} label={s.shop.name} />
        </h2>
        <b>{money(s.amount_fcfa)}</b>
        <span>
          {METHOD_LABELS[s.method]}, envoyé le {dateTime(s.created_at)}
        </span>
      </div>
      <button type="button" className="sh-doc" disabled={!image.data} onClick={() => setFull(true)} aria-label="Agrandir la capture">
        {image.data ? <img src={image.data} alt="Capture du paiement" /> : image.isError ? 'Capture introuvable' : 'Chargement…'}
      </button>
      <ErrorText error={decide.error} />
      {refusing ? (
        <Refusal
          reason={reason}
          setReason={setReason}
          busy={decide.isPending}
          onCancel={() => setRefusing(false)}
          onConfirm={() => decide.mutate(false)}
        />
      ) : (
        <>
          <label className="mm-field">
            <span>Montant reçu</span>
            <input className="mm-input" inputMode="numeric" value={amount} onChange={(e) => setAmount(e.target.value)} />
          </label>
          <div className="v3-row v3-row--2">
            <button type="button" className="v3-btn sh-danger" disabled={decide.isPending} onClick={() => setRefusing(true)}>
              Refuser
            </button>
            <button type="button" className="v3-btn v3-btn--primary" disabled={decide.isPending || value <= 0} onClick={() => decide.mutate(true)}>
              Argent reçu
            </button>
          </div>
        </>
      )}
      {full && image.data && <ImageViewer src={image.data} alt={`Capture de ${s.shop.name}`} onClose={() => setFull(false)} />}
    </Card>
  )
}
