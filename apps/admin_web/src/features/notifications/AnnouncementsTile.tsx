import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { listProductOptions } from '../catalog/api'
import {
  type Audience,
  AUDIENCE_LABELS,
  listAnnouncements,
  previewAnnouncement,
  sendAnnouncement,
} from './announcementsApi'

const at = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })

/** Notifications › Annonces aux clients (lot C5). */
export function AnnouncementsTile() {
  const queryClient = useQueryClient()
  const [title, setTitle] = useState('')
  const [message, setMessage] = useState('')
  const [audience, setAudience] = useState<Audience>('all')
  const [productId, setProductId] = useState('')
  const [done, setDone] = useState<string | null>(null)
  const product = audience === 'favorites' ? productId || null : null
  const products = useQuery({
    queryKey: ['catalog', 'product-options'],
    queryFn: listProductOptions,
    enabled: audience === 'favorites',
  })
  const preview = useQuery({
    queryKey: ['announcements', 'preview', audience, product],
    queryFn: () => previewAnnouncement(audience, product),
    enabled: audience !== 'favorites' || product !== null,
  })
  const history = useQuery({ queryKey: ['announcements', 'list'], queryFn: listAnnouncements })
  const send = useMutation({
    mutationFn: () => sendAnnouncement(title, message, audience, product),
    onSuccess: async (r) => {
      setDone(`Annonce envoyée à ${r.recipients} client${r.recipients > 1 ? 's' : ''}.`)
      setTitle('')
      setMessage('')
      await queryClient.invalidateQueries({ queryKey: ['announcements'] })
    },
  })
  const p = preview.data
  const full = p ? p.sent_this_week >= p.weekly_max : false
  const ready = title.trim().length >= 3 && message.trim().length >= 5 && (audience !== 'favorites' || product) && !full

  return (
    <div className="mm-tile mm-stack">
      <h2>Annonces aux clients</h2>
      <p className="mm-muted">
        Nouvelle collection, promotion… Envoyée comme notification « Promotions » : les clients qui les ont coupées ne
        la reçoivent pas.
      </p>
      {done && (
        <p className="mm-banner mm-banner--success" role="status">
          {done}
        </p>
      )}
      <label className="mm-field">
        <span>Titre</span>
        <input className="mm-input" maxLength={60} value={title} onChange={(e) => setTitle(e.target.value)} />
      </label>
      <label className="mm-field">
        <span>Message ({message.length}/300)</span>
        <textarea
          className="mm-input"
          rows={3}
          maxLength={300}
          value={message}
          onChange={(e) => setMessage(e.target.value)}
        />
      </label>
      <label className="mm-field">
        <span>Public</span>
        <select className="mm-input" value={audience} onChange={(e) => setAudience(e.target.value as Audience)}>
          {(Object.keys(AUDIENCE_LABELS) as Audience[]).map((a) => (
            <option key={a} value={a}>
              {AUDIENCE_LABELS[a]}
            </option>
          ))}
        </select>
      </label>
      {audience === 'favorites' && (
        <label className="mm-field">
          <span>Article en favori</span>
          <select className="mm-input" value={productId} onChange={(e) => setProductId(e.target.value)}>
            <option value="">Choisir…</option>
            {(products.data ?? [])
              .filter((x) => x.status === 'published')
              .map((x) => (
                <option key={x.id} value={x.id}>
                  {x.name}
                </option>
              ))}
          </select>
        </label>
      )}
      {p && (
        <p className={full ? 'mm-banner mm-banner--info' : 'mm-muted'} role="status">
          {p.recipients} destinataire{p.recipients > 1 ? 's' : ''} · {p.sent_this_week} annonce
          {p.sent_this_week > 1 ? 's' : ''} sur {p.weekly_max} ces 7 derniers jours
          {full ? ' : limite atteinte (réglable dans Paramètres).' : '.'}
        </p>
      )}
      {send.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {send.error.message}
        </p>
      )}
      <button type="button" className="mm-button" disabled={!ready || send.isPending} onClick={() => send.mutate()}>
        Envoyer l’annonce
      </button>
      {(history.data ?? []).length > 0 && (
        <ul className="pr-list">
          {history.data!.map((a) => (
            <li key={a.id}>
              <span className="v3-grow">
                <b>{a.title}</b> · {a.recipients} destinataire{a.recipients > 1 ? 's' : ''}
                <small>
                  {at(a.sent_at)} · {AUDIENCE_LABELS[a.audience]}
                  {a.product ? ` (${a.product})` : ''}
                  {a.sent_by ? ` · ${a.sent_by}` : ''}
                </small>
              </span>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
