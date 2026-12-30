import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../peek/QuickPeek'
import { useState } from 'react'
import { Link } from 'react-router'
import { useSession } from '../../app/session-context'
import { dateTime, money } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { Avatar, Card, Pill } from '../../ui/ui'
import { publicUrl } from '../catalog/api'
import { fetchReports, groupReports, handleReport, REPORT_REASONS, type ReportAction, type ReportGroup } from './shopsApi'

/** Signalements des clients (maquette V1-W-Signalements validée le 25/12/2026) : file, détail, décision. */
export function ReportsPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('shops.read')
  const queryClient = useQueryClient()
  const [selected, setSelected] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const q = useQuery({ queryKey: ['reports'], queryFn: () => fetchReports(), enabled: allowed })
  const groups = groupReports(q.data ?? [])
  const current = groups.find((g) => g.key === selected) ?? groups[0]
  const decide = useMutation({
    mutationFn: async (v: { group: ReportGroup; action: ReportAction; reason: string }) => {
      if (v.action === 'dismiss') {
        for (const r of v.group.reports) await handleReport(r.id, 'dismiss', null)
      } else {
        await handleReport(v.group.first.id, v.action, v.reason)
      }
    },
    onSuccess: (_, v) => {
      setMessage(
        v.action === 'dismiss'
          ? 'Signalement classé sans suite.'
          : v.action === 'remove_product'
            ? `« ${v.group.first.product_name} » est retiré ; le vendeur est prévenu.`
            : `La boutique « ${v.group.first.shop_name} » est suspendue ; le vendeur est prévenu.`,
      )
      setSelected(null)
    },
    onSettled: async () => {
      await queryClient.invalidateQueries({ queryKey: ['reports'] })
      await queryClient.invalidateQueries({ queryKey: ['shops'] })
      await queryClient.invalidateQueries({ queryKey: ['console_header'] })
    },
  })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande le droit « Consulter les boutiques des vendeurs et les signalements ».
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
            Aucun signalement à traiter.
          </p>
        </Card>
      )}
      {current && (
        <div className="v3-station">
          <ul className="v3-station__queue" aria-label="Signalements à traiter">
            {groups.map((g) => (
              <li key={g.key}>
                <button
                  type="button"
                  className={`v3-qitem${g.key === current.key ? ' is-on' : ''}`}
                  aria-current={g.key === current.key ? 'true' : undefined}
                  onClick={() => setSelected(g.key)}
                >
                  <span className="v3-grow">
                    <b>{g.first.product_name ?? `Boutique ${g.first.shop_name}`}</b>
                    <small>
                      {g.first.product_name ? `${g.first.shop_name}, ` : ''}
                      {g.reports.length > 1 ? `${g.reports.length} signalements` : g.first.product_name
                          ? REPORT_REASONS[g.first.reason].toLowerCase()
                          : REPORT_REASONS[g.first.reason]}
                    </small>
                    <small>{dateTime(g.first.created_at)}</small>
                  </span>
                </button>
              </li>
            ))}
          </ul>
          <Detail group={current} />
          <Decision
            key={current.key}
            group={current}
            canDecide={permissions.has('shops.manage')}
            busy={decide.isPending}
            onDecide={(action, reason) => decide.mutate({ group: current, action, reason })}
          />
        </div>
      )}
    </div>
  )
}

function Detail({ group }: { group: ReportGroup }) {
  const r = group.first
  return (
    <Card className="sh-panel">
      {r.product_id && (
        <div className="sh-product">
          {r.product_thumb ? (
            <img src={publicUrl(r.product_thumb)} alt={r.product_name ?? ''} />
          ) : (
            <span className="sh-noimg">Sans photo</span>
          )}
          <div>
            <h2>
              <QuickPeek kind="product" id={r.product_id} label={r.product_name ?? ''} />
            </h2>
            <b>{money(r.product_price)}</b>
            <p>
              {r.product_status === 'published' ? <Pill tone="ok">En ligne</Pill> : <Pill tone="mute">Hors ligne</Pill>}
            </p>
          </div>
        </div>
      )}
      <h3>Ce que disent les clients</h3>
      <ul className="sh-quotes">
        {group.reports.map((x) => (
          <li key={x.id}>
            <b>{REPORT_REASONS[x.reason]}</b>
            <span>{x.details ?? 'Sans détail.'}</span>
            <small className="mm-muted">{dateTime(x.created_at)}</small>
          </li>
        ))}
      </ul>
      <div className="v3-person">
        <Avatar name={r.shop_name} size={40} />
        <span className="v3-grow">
          <b>
            <QuickPeek kind="shop" id={r.shop_id} label={r.shop_name} />
          </b>
          <small className="mm-muted">{r.shop_verified ? 'Boutique vérifiée' : 'Sans badge'}</small>
        </span>
        <Link to={`/vendeurs?q=${encodeURIComponent(r.shop_name)}`} className="v3-link">
          Voir le vendeur
        </Link>
      </div>
    </Card>
  )
}

function Decision({
  group,
  canDecide,
  busy,
  onDecide,
}: {
  group: ReportGroup
  canDecide: boolean
  busy: boolean
  onDecide: (action: ReportAction, reason: string) => void
}) {
  const r = group.first
  const [action, setAction] = useState<ReportAction>(r.product_id ? 'remove_product' : 'dismiss')
  const [reason, setReason] = useState('')
  const options: { id: ReportAction; label: string }[] = [
    ...(r.product_id ? [{ id: 'remove_product' as const, label: 'Retirer l’article' }] : []),
    ...(r.shop_is_platform ? [] : [{ id: 'suspend_shop' as const, label: 'Suspendre la boutique' }]),
    { id: 'dismiss', label: 'Classer sans suite' },
  ]
  if (!canDecide) {
    return (
      <Card>
        <p className="mm-muted">Votre rôle permet de lire les signalements, pas de décider.</p>
      </Card>
    )
  }
  const needsReason = action !== 'dismiss'
  return (
    <Card className="sh-panel">
      <h2>Décision</h2>
      <div role="radiogroup" aria-label="Décision">
        {options.map((o) => (
          <label key={o.id} className="mm-checkbox">
            <input type="radio" name="decision" checked={action === o.id} onChange={() => setAction(o.id)} />
            <span>{o.label}</span>
          </label>
        ))}
      </div>
      {needsReason && (
        <label className="mm-field">
          <span>Motif envoyé au vendeur</span>
          <textarea
            className="mm-input"
            rows={3}
            maxLength={300}
            value={reason}
            placeholder="Ex. Produit interdit sur BurkiBuy."
            onChange={(e) => setReason(e.target.value)}
          />
        </label>
      )}
      <button
        type="button"
        className="v3-btn v3-btn--primary"
        disabled={busy || (needsReason && !reason.trim())}
        onClick={() => onDecide(action, reason.trim())}
      >
        Appliquer
      </button>
      {action === 'remove_product' && (
        <p className="v3-hint">Un article retiré ne peut pas être remis en ligne par le vendeur.</p>
      )}
    </Card>
  )
}
