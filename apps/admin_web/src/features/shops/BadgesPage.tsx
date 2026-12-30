import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../peek/QuickPeek'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { dateTime } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { ImageViewer } from '../../ui/ImageViewer'
import { Avatar, Card, Pill } from '../../ui/ui'
import { type BadgeRequest, decideBadge, DOCUMENT_LABELS, fetchBadgeRequests, openShopDocument } from './shopsApi'

/** Demandes de vérification (maquette V1-W-DemandesDeBadge validée le 25/12/2026) : file, pièces, décision. */
export function BadgesPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('shops.verify')
  const queryClient = useQueryClient()
  const [selected, setSelected] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const q = useQuery({ queryKey: ['badges'], queryFn: fetchBadgeRequests, enabled: allowed })
  const list = q.data ?? []
  const current = list.find((b) => b.id === selected) ?? list[0]
  const decide = useMutation({
    mutationFn: (v: { request: BadgeRequest; approve: boolean; reason?: string }) =>
      decideBadge(v.request.id, v.approve, v.reason),
    onSuccess: async (_, v) => {
      setMessage(
        v.approve
          ? `« ${v.request.shop_name} » a reçu son badge.`
          : `Demande de « ${v.request.shop_name} » refusée ; le vendeur est prévenu.`,
      )
      setSelected(null)
      await queryClient.invalidateQueries({ queryKey: ['badges'] })
      await queryClient.invalidateQueries({ queryKey: ['shops'] })
      await queryClient.invalidateQueries({ queryKey: ['console_header'] })
    },
  })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande le droit « Ouvrir les pièces des vendeurs et donner le badge ».
      </p>
    )
  }
  const error = q.error ?? decide.error
  return (
    <div className="v3-page">
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      {q.isPending && <p>Chargement…</p>}
      {q.data && !current && (
        <Card>
          <p className="v3-done">
            <Icon name="check" size={20} stroke={2.5} />
            Aucune demande de vérification à contrôler.
          </p>
        </Card>
      )}
      {current && (
        <div className="v3-station">
          <ul className="v3-station__queue" aria-label="Demandes de vérification">
            {list.map((b) => (
              <li key={b.id}>
                <button
                  type="button"
                  className={`v3-qitem${b.id === current.id ? ' is-on' : ''}`}
                  aria-current={b.id === current.id ? 'true' : undefined}
                  onClick={() => setSelected(b.id)}
                >
                  <Avatar name={b.shop_name} size={40} />
                  <span className="v3-grow">
                    <b>{b.shop_name}</b>
                    <small>{b.seller_type === 'company' ? 'Entreprise' : 'Particulier'}</small>
                    <small>{dateTime(b.created_at)}</small>
                  </span>
                </button>
              </li>
            ))}
          </ul>
          <Documents key={`d-${current.id}`} request={current} />
          <Decision
            key={current.id}
            request={current}
            busy={decide.isPending}
            onDecide={(approve, reason) => decide.mutate({ request: current, approve, reason })}
          />
        </div>
      )}
    </div>
  )
}

function Documents({ request }: { request: BadgeRequest }) {
  const [urls, setUrls] = useState<Record<string, string>>({})
  const [full, setFull] = useState<{ url: string; label: string } | null>(null)
  const open = useMutation({
    mutationFn: (id: string) => openShopDocument(id),
    onSuccess: (url, id) => setUrls((u) => ({ ...u, [id]: url })),
  })
  return (
    <Card className="sh-panel">
      <div className="v3-row">
        <h2 className="v3-grow">{request.seller_type === 'company' ? 'Documents de l’entreprise' : 'Pièce d’identité'}</h2>
        <Pill tone="mute">{request.seller_type === 'company' ? 'Entreprise' : 'Particulier'}</Pill>
      </div>
      {open.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {open.error.message}
        </p>
      )}
      <div className="sh-docs">
        {(request.documents ?? []).map((d) => {
          const url = urls[d.id]
          const label = DOCUMENT_LABELS[d.kind]
          return (
            <figure key={d.id}>
              {url ? (
                <button type="button" className="sh-doc" onClick={() => setFull({ url, label })} aria-label={`Agrandir : ${label}`}>
                  <img src={url} alt={label} />
                </button>
              ) : (
                <button type="button" className="sh-doc" disabled={open.isPending} onClick={() => open.mutate(d.id)}>
                  <Icon name="eye" />
                  Ouvrir
                </button>
              )}
              <figcaption>{label}</figcaption>
            </figure>
          )
        })}
      </div>
      <p className="sh-private">
        <Icon name="lock" />
        Document privé. Chaque ouverture est inscrite au journal des opérations.
      </p>
      {full && <ImageViewer src={full.url} alt={full.label} onClose={() => setFull(null)} />}
    </Card>
  )
}

const CHECKS = {
  individual: ['Le nom est celui du compte', 'Le document est lisible', 'Il est en cours de validité'],
  company: ['Le nom est celui de l’entreprise', 'Le numéro est celui du document', 'Le document est lisible'],
}

function Decision({
  request,
  busy,
  onDecide,
}: {
  request: BadgeRequest
  busy: boolean
  onDecide: (approve: boolean, reason?: string) => void
}) {
  const checks = CHECKS[request.seller_type]
  const [done, setDone] = useState<Set<string>>(new Set())
  const [reason, setReason] = useState('')
  const rows: [string, string | null][] = [
    ['Nom du compte', request.owner_name],
    ['WhatsApp', request.whatsapp],
    ['Ville', request.city],
    ['Entreprise', request.legal_name],
    ['RCCM', request.rccm],
    ['IFU', request.ifu],
  ]
  return (
    <Card className="sh-panel">
      <h2>
        <QuickPeek kind="shop" id={request.shop_id} label={request.shop_name} />
      </h2>
      <dl className="sh-lines">
        {rows
          .filter(([, v]) => v)
          .map(([k, v]) => (
            <div key={k} className="sh-line">
              <dt>{k}</dt>
              <dd>{v}</dd>
            </div>
          ))}
      </dl>
      <fieldset className="sh-commission">
        <legend>À contrôler</legend>
        {checks.map((c) => (
          <label key={c} className="mm-checkbox">
            <input
              type="checkbox"
              checked={done.has(c)}
              onChange={(e) => {
                const next = new Set(done)
                if (e.target.checked) next.add(c)
                else next.delete(c)
                setDone(next)
              }}
            />
            <span>{c}</span>
          </label>
        ))}
      </fieldset>
      <button
        type="button"
        className="v3-btn v3-btn--primary"
        disabled={busy || done.size < checks.length}
        onClick={() => onDecide(true)}
      >
        Donner le badge
      </button>
      <label className="mm-field">
        <span>Motif, si vous refusez (envoyé au vendeur)</span>
        <textarea
          className="mm-input"
          rows={2}
          maxLength={300}
          value={reason}
          placeholder="Ex. la photo du verso est floue"
          onChange={(e) => setReason(e.target.value)}
        />
      </label>
      <button
        type="button"
        className="v3-btn sh-danger"
        disabled={busy || !reason.trim()}
        onClick={() => onDecide(false, reason.trim())}
      >
        Refuser
      </button>
    </Card>
  )
}
