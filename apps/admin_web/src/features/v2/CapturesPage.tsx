import { LoadError } from '../../ui/LoadError'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router'
import { OrderPeek, PeekLinks } from '../peek/Peek'
import { useSession } from '../../app/session-context'
import {
  fetchPendingProofs,
  fetchProofList,
  METHOD_NAMES,
  type PendingProof,
  type ProofRow,
  type ProofStatus,
  proofUrl,
  reviewProof,
} from './v2Api'
import { Icon } from '../../ui/Icon'
import { ImageViewer } from '../../ui/ImageViewer'
import { Avatar, Card, Kbd, PayMethod } from '../../ui/ui'
import { dateTime, money } from '../../ui/format'
import { showFx } from '../../lib/fx'

type Tab = ProofStatus | 'all'
const TABS: { id: Tab; label: string }[] = [
  { id: 'all', label: 'Toutes' },
  { id: 'pending', label: 'À vérifier' },
  { id: 'validated', label: 'Validées' },
  { id: 'rejected', label: 'Refusées' },
]

/**
 * Captures de paiement (correction du 19/12/2026) : « Toutes » (par défaut) et « À vérifier » ouvrent le poste de vérification ; les
 * onglets listent les captures, reliées à leur commande et à leur client.
 */
export function CapturesPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('payments.record')
  const [tab, setTab] = useState<Tab>('all')
  const counts = useQuery({
    queryKey: ['proofs', 'list', 'all'],
    queryFn: () => fetchProofList(null),
    enabled: allowed,
  })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Encaissements ».
      </p>
    )
  }
  const c = counts.data?.counts
  return (
    <div className="v3-page">
      <div className="v3-tabs" role="tablist" aria-label="Captures">
        {TABS.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            aria-selected={tab === t.id}
            className={`v3-tab${tab === t.id ? ' is-on' : ''}`}
            onClick={() => setTab(t.id)}
          >
            {t.label}
            {c && <span className="v3-tab__count">{c[t.id]}</span>}
          </button>
        ))}
      </div>
      {(tab === 'pending' || tab === 'all') && <ProofStation quiet={tab === 'all'} />}
      {tab !== 'pending' && <ProofHistory status={tab === 'all' ? null : tab} />}
    </div>
  )
}

const STATUS_LABEL: Record<ProofStatus, string> = {
  pending: 'À vérifier',
  validated: 'Validée',
  rejected: 'Refusée',
}

/** Historique : date et heure d'envoi, client et commande (aperçus), décision et capture en grand. */
function ProofHistory({ status }: { status: ProofStatus | null }) {
  const q = useQuery({
    queryKey: ['proofs', 'list', status ?? 'all'],
    queryFn: () => fetchProofList(status),
  })
  const [open, setOpen] = useState<ProofRow | null>(null)
  if (q.isPending) return <p>Chargement…</p>
  if (q.isError) return <LoadError error={q.error} retry={() => void q.refetch()} what="les captures" />
  const items = q.data.items
  if (items.length === 0)
    return (
      <Card>
        <p className="v3-done">Aucune capture ici pour le moment.</p>
      </Card>
    )
  return (
    <Card>
      <table className="mm-table pf-table">
        <thead>
          <tr>
            <th>Envoyée le</th>
            <th>Client et commande</th>
            <th>Moyen</th>
            <th>Montant</th>
            <th>État</th>
            <th>Capture</th>
          </tr>
        </thead>
        <tbody>
          {items.map((p) => (
            <tr key={p.id}>
              <td>{dateTime(p.created_at)}</td>
              <td>
                <PeekLinks
                  customerName={p.customer}
                  customerId={p.customer_id}
                  orderId={p.order_id}
                  orderNumber={p.number}
                />
              </td>
              <td>{METHOD_NAMES[p.method]}</td>
              <td>{money(p.amount_fcfa)}</td>
              <td>
                <span className={`pf-pill pf-pill--${p.status}`}>{STATUS_LABEL[p.status]}</span>
                {p.status === 'validated' && p.reviewed_at && (
                  <small className="pf-note">
                    Validée le {dateTime(p.reviewed_at)}
                    {p.reviewed_by && ` par ${p.reviewed_by}`}
                    {p.receipt_number && ` · reçu ${p.receipt_number}`}
                    {p.validated_fcfa != null &&
                      p.validated_fcfa !== p.amount_fcfa &&
                      ` · ${money(p.validated_fcfa)} encaissés`}
                  </small>
                )}
                {p.status === 'rejected' && (
                  <small className="pf-note">
                    {p.reviewed_at && `Refusée le ${dateTime(p.reviewed_at)}`}
                    {p.reviewed_by && ` par ${p.reviewed_by}`}
                    {p.reject_reason && ` · ${p.reject_reason}`}
                  </small>
                )}
              </td>
              <td>
                {p.image_path ? (
                  <button type="button" className="v3-link" onClick={() => setOpen(p)}>
                    Voir la capture
                  </button>
                ) : (
                  <small className="mm-muted">Capture effacée</small>
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {open && <FullProof proof={open} onClose={() => setOpen(null)} />}
    </Card>
  )
}

function FullProof({ proof, onClose }: { proof: ProofRow; onClose: () => void }) {
  const url = useQuery({
    queryKey: ['proof-url', proof.image_path],
    queryFn: () => proofUrl(proof.image_path ?? ''),
    enabled: !!proof.image_path,
  })
  if (!url.data) return null
  return (
    <ImageViewer
      src={url.data}
      alt={`Capture ${METHOD_NAMES[proof.method]} de ${proof.customer} (${proof.number})`}
      onClose={onClose}
    />
  )
}

/**
 * Poste de vérification des captures (maquette W3-Paiements) : la file à gauche, la capture en grand au centre, le
 * contrôle à droite. V valide au montant lu (encaissement et reçu), R ouvre le refus (motif envoyé au client) ;
 * la capture suivante s'ouvre seule.
 */
function ProofStation({ quiet }: { quiet?: boolean }) {
  const queryClient = useQueryClient()
  const [message, setMessage] = useState<string | null>(null)
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const proofs = useQuery({
    queryKey: ['proofs'],
    queryFn: fetchPendingProofs,
  })
  const list = proofs.data ?? []
  const current = list.find((p) => p.id === selectedId) ?? list[0]
  const review = useMutation({
    mutationFn: (v: { proof: PendingProof; accept: boolean; amount?: number; reason?: string; parts?: string[] }) =>
      reviewProof(v.proof.id, v.accept, v.amount, v.reason, v.parts),
    onSuccess: async (r, v) => {
      if (v.accept) {
        showFx(
          { kind: 'cash', title: `${v.proof.number} : paiement enregistré`, body: `Reçu ${String(r.receipt_number ?? '')}` },
          'cash',
        )
      }
      setMessage(
        v.accept
          ? `${v.proof.number} : paiement enregistré, reçu ${String(r.receipt_number ?? '')}.`
          : `${v.proof.number} : capture refusée ; le client est prévenu.`,
      )
      // La suivante s'ouvre seule : on garde la position dans la file.
      const i = list.findIndex((p) => p.id === v.proof.id)
      setSelectedId(list[i + 1]?.id ?? list[i - 1]?.id ?? null)
      await queryClient.invalidateQueries({ queryKey: ['proofs'] })
      await queryClient.invalidateQueries({ queryKey: ['console_overview'] })
    },
  })

  return (
    <>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {proofs.error && <LoadError error={proofs.error} retry={() => void proofs.refetch()} what="les captures à vérifier" />}
      {review.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {review.error.message}
        </p>
      )}
      {proofs.isPending && <p>Chargement…</p>}
      {proofs.data && list.length === 0 && !quiet && (
        <Card>
          <p className="v3-done">
            <Icon name="check" size={20} stroke={2.5} />
            Aucune capture à vérifier. Les nouvelles arrivent ici et dans le compteur du menu.
          </p>
        </Card>
      )}
      {current && (
        <div className="v3-station">
          <ul className="v3-station__queue" aria-label="Captures à vérifier">
            {list.map((p) => (
              <li key={p.id}>
                <button
                  type="button"
                  className={`v3-qitem${p.id === current.id ? ' is-on' : ''}`}
                  aria-current={p.id === current.id ? 'true' : undefined}
                  onClick={() => setSelectedId(p.id)}
                >
                  <PayMethod method={p.method} size={36} />
                  <span className="v3-grow">
                    <b>{p.number}</b>
                    <small>{p.customer}</small>
                  </span>
                  <span className="v3-qitem__amt">
                    <b>{money(p.amount_fcfa)}</b>
                    <small>{dateTime(p.created_at)}</small>
                  </span>
                </button>
              </li>
            ))}
          </ul>
          <Viewer key={`v-${current.id}`} proof={current} />
          <Check
            key={current.id}
            proof={current}
            busy={review.isPending}
            onReview={(accept, amount, reason, parts) => review.mutate({ proof: current, accept, amount, reason, parts })}
          />
        </div>
      )}
    </>
  )
}

/** La capture en grand, sur fond sombre ; zoom et rotation pour lire un relevé de travers. */
function Viewer({ proof }: { proof: PendingProof }) {
  const url = useQuery({
    queryKey: ['proof-url', proof.image_path],
    queryFn: () => proofUrl(proof.image_path ?? ''),
    enabled: !!proof.image_path,
  })
  const [zoom, setZoom] = useState(false)
  const [turn, setTurn] = useState(0)
  const [full, setFull] = useState(false)
  return (
    <div className="v3-station__viewer">
      {url.data ? (
        <img
          src={url.data}
          alt={`Capture ${METHOD_NAMES[proof.method]} de ${proof.customer}`}
          className={zoom ? 'is-zoom' : ''}
          onDoubleClick={() => setFull(true)}
          style={{ transform: `rotate(${turn}deg)${zoom ? ' scale(1.6)' : ''}` }}
        />
      ) : (
        <p className="v3-station__noimg">{proof.image_path ? 'Chargement de la capture…' : 'Capture indisponible.'}</p>
      )}
      <div className="v3-station__tools">
        <button type="button" className="v3-darkbtn" onClick={() => setZoom((z) => !z)} aria-pressed={zoom}>
          <Icon name="zoom" label={zoom ? 'Taille normale' : 'Agrandir'} />
        </button>
        <button type="button" className="v3-darkbtn" onClick={() => setTurn((t) => (t + 90) % 360)}>
          <Icon name="ret" label="Tourner" />
        </button>
        {url.data && (
          <button type="button" className="v3-darkbtn" onClick={() => setFull(true)}>
            <Icon name="eye" label="Plein écran" />
          </button>
        )}
      </div>
      {full && url.data && (
        <ImageViewer
          src={url.data}
          alt={`Capture ${METHOD_NAMES[proof.method]} de ${proof.customer}`}
          onClose={() => setFull(false)}
        />
      )}
    </div>
  )
}

/** Contrôle : reste attendu, montant lu, valider (V) ou refuser avec un motif (R). */
function Check({
  proof,
  busy,
  onReview,
}: {
  proof: PendingProof
  busy: boolean
  onReview: (accept: boolean, amount?: number, reason?: string, parts?: string[]) => void
}) {
  const [amount, setAmount] = useState(String(proof.amount_fcfa))
  // Capture commune : l'équipe coche les parties payées, leur somme doit égaler le montant validé (maquette P-W-Capture).
  const group = Boolean(proof.group_wide && proof.parts?.length)
  const open = (proof.parts ?? []).filter((p) => p.due_fcfa > 0)
  const [picked, setPicked] = useState<string[]>(() => open.filter((p) => p.intended).map((p) => p.id))
  const [refusing, setRefusing] = useState(false)
  const [reason, setReason] = useState('')
  const reasonRef = useRef<HTMLInputElement>(null)
  const value = Number(amount.replace(/\D/g, ''))
  const pickedSum = open.filter((p) => picked.includes(p.id)).reduce((a, p) => a + p.due_fcfa, 0)
  const canValidate = value > 0 && (!group || (picked.length > 0 && pickedSum === value))
  const validate = () => onReview(true, value, undefined, group ? picked : undefined)

  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      const el = e.target instanceof HTMLElement ? e.target : null
      if (el?.closest('input, textarea, select, [role="dialog"]') || e.ctrlKey || e.metaKey || e.altKey) return
      if (e.key.toLowerCase() === 'v' && !busy && canValidate && !refusing) {
        e.preventDefault()
        validate()
      } else if (e.key.toLowerCase() === 'r' && !refusing) {
        e.preventDefault()
        setRefusing(true)
        setTimeout(() => reasonRef.current?.focus(), 0)
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  return (
    <aside className="v3-station__check" aria-label={`Vérifier ${proof.number}`}>
      <Card>
        <div className="v3-person">
          <Avatar name={proof.customer} size={40} />
          <span className="v3-grow">
            <PeekLinks customerName={proof.customer} orderId={proof.order_id} orderNumber={proof.number} />
            <small className="mm-muted">Envoyée le {dateTime(proof.created_at)}</small>
          </span>
          <Link to={`/commandes/${proof.order_id}`} className="v3-link">
            Commande
          </Link>
        </div>
        <div className="v3-row v3-row--2">
          <div className="v3-mini">
            <small>
              <PayMethod method={proof.method} size={18} /> Déclaré
            </small>
            <b>{money(proof.amount_fcfa)}</b>
          </div>
          <div className="v3-mini v3-mini--amber">
            <small>Reste attendu</small>
            <b>{money(proof.balance_fcfa)}</b>
          </div>
        </div>
      </Card>
      <Card>
        <label className="v3-field">
          Montant lu sur la capture (FCFA)
          <span className="v3-input">
            <input inputMode="numeric" value={amount} onChange={(e) => setAmount(e.target.value)} />
            {value > 0 && value === proof.balance_fcfa && (
              <span className="v3-ok">
                <Icon name="check" size={14} stroke={3} />
                Solde exact
              </span>
            )}
          </span>
        </label>
        {value > proof.balance_fcfa && proof.balance_fcfa > 0 && (
          <p className="v3-hint">Plus que le reste attendu : vérifiez le relevé avant de valider.</p>
        )}
      </Card>
      {group && (
        <Card>
          <fieldset className="v3-proofparts">
            <legend>Parties payées par cette capture</legend>
            {open.map((p) => (
              <label key={p.id} className="v3-proofpart">
                <input
                  type="checkbox"
                  className="v3-check"
                  data-testid={`proof-part-${p.number}`}
                  checked={picked.includes(p.id)}
                  onChange={(e) => setPicked(e.target.checked ? [...picked, p.id] : picked.filter((x) => x !== p.id))}
                />
                <span className="v3-grow">
                  <b>{p.shop}</b>
                  <small className="mm-muted">
                    <OrderPeek orderId={p.id} number={p.number} />
                    {p.awaiting_payment ? ', à payer d’abord' : p.cod_enabled ? ', paiement à la livraison possible' : ''}
                  </small>
                </span>
                <b>{money(p.due_fcfa)}</b>
              </label>
            ))}
          </fieldset>
          <p className="v3-hint" data-testid="proof-parts-sum">
            Total coché : {money(pickedSum)}
            {pickedSum !== value && value > 0 ? `, différent du montant lu (${money(value)}).` : '.'}
          </p>
        </Card>
      )}
      {refusing ? (
        <Card>
          <label className="v3-field">
            Motif du refus (envoyé au client)
            <span className="v3-input v3-input--sm">
              <input
                ref={reasonRef}
                value={reason}
                placeholder="ex. montant illisible"
                onChange={(e) => setReason(e.target.value)}
              />
            </span>
          </label>
          <div className="v3-row v3-row--2 v3-mt">
            <button
              type="button"
              className="v3-btn v3-btn--dark"
              disabled={busy || !reason.trim()}
              onClick={() => onReview(false, undefined, reason.trim())}
            >
              Refuser la capture
            </button>
            <button type="button" className="v3-btn" onClick={() => setRefusing(false)}>
              Annuler
            </button>
          </div>
        </Card>
      ) : (
        <>
          <button
            type="button"
            className="v3-btn v3-btn--primary v3-btn--block"
            disabled={busy || !canValidate}
            onClick={validate}
          >
            <Icon name="check" size={18} stroke={2.5} />
            Valider et envoyer le reçu <Kbd>V</Kbd>
          </button>
          <button
            type="button"
            className="v3-btn v3-btn--block v3-btn--outline"
            disabled={busy}
            onClick={() => setRefusing(true)}
          >
            <Icon name="x" size={16} />
            Refuser avec un motif <Kbd>R</Kbd>
          </button>
        </>
      )}
      <p className="v3-hint">
        Comparez avec le relevé {METHOD_NAMES[proof.method]} avant de valider. La capture reste privée (client et équipe
        autorisée).
      </p>
    </aside>
  )
}
