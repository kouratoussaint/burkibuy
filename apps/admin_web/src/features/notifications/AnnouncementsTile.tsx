import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { dateTime } from '../../ui/format'
import { Icon, type IconName } from '../../ui/Icon'
import { ConfirmDialog, IconAction } from '../../ui/list/List'
import { Card, CardTitle, Pill } from '../../ui/ui'
import { listProductOptions } from '../catalog/api'
import {
  type Announcement,
  type Audience,
  AUDIENCE_LABELS,
  cancelAnnouncement,
  listAnnouncements,
  previewAnnouncement,
  sendAnnouncement,
  type Target,
  TARGET_LABELS,
} from './announcementsApi'

/** Modèles (lot 3, maquette L3-8) : un texte de départ à adapter, et la page qui va avec. */
const MODELS: { label: string; icon: IconName; tone: string; title: string; message: string; target: Target }[] = [
  { label: 'Promo', icon: 'tag', tone: 'red', title: 'Promo sur BurkiBuy', message: 'Des articles à prix réduit vous attendent, jusqu’à épuisement du stock.', target: 'promo' },
  { label: 'Fêtes', icon: 'spark', tone: 'amber', title: 'Bonnes fêtes avec BurkiBuy', message: 'Toute l’équipe vous souhaite de belles fêtes. Trouvez vos cadeaux dans nos boutiques.', target: 'home' },
  { label: 'Nouveautés', icon: 'box', tone: 'blue', title: 'Nouveautés sur BurkiBuy', message: 'De nouveaux articles viennent d’arriver. Découvrez-les.', target: 'new' },
  { label: 'Livraison', icon: 'truck', tone: 'green', title: 'Livraison à Ouagadougou', message: 'Commandez aujourd’hui, vous êtes livré rapidement.', target: 'home' },
]
const people = (n: number) => `${n} personne${n > 1 ? 's' : ''}`

/** « 2026-12-31T09:00 » pour un champ date et heure, heure locale. */
const local = (d: Date) => new Date(d.getTime() - d.getTimezoneOffset() * 60_000).toISOString().slice(0, 16)

/** Notifications › Annonces (lot C5 ; modèles, aperçu, page ouverte et envoi programmé : lot 3). */
export function AnnouncementsTile({ onAll }: { onAll: () => void }) {
  const queryClient = useQueryClient()
  const [title, setTitle] = useState('')
  const [message, setMessage] = useState('')
  const [audience, setAudience] = useState<Audience>('all')
  const [target, setTarget] = useState<Target>('home')
  const [productId, setProductId] = useState('')
  const [later, setLater] = useState(false)
  const [at, setAt] = useState('')
  const [now] = useState(() => new Date())
  const [confirming, setConfirming] = useState(false)
  const [done, setDone] = useState<string | null>(null)
  const needsProduct = audience === 'favorites' || target === 'product'
  const product = needsProduct ? productId || null : null
  const products = useQuery({ queryKey: ['catalog', 'product-options'], queryFn: listProductOptions, enabled: needsProduct })
  const preview = useQuery({
    queryKey: ['announcements', 'preview', audience, audience === 'favorites' ? product : null],
    queryFn: () => previewAnnouncement(audience, audience === 'favorites' ? product : null),
    enabled: audience !== 'favorites' || product !== null,
  })
  const history = useQuery({ queryKey: ['announcements', 'list'], queryFn: listAnnouncements })
  const send = useMutation({
    mutationFn: () => sendAnnouncement({ title, message, audience, productId: product, target, at: later ? new Date(at).toISOString() : null }),
    onSuccess: async (r) => {
      setDone(later ? `Annonce programmée pour le ${dateTime(new Date(at))}.` : `Annonce envoyée à ${people(r.recipients)}.`)
      setConfirming(false)
      setTitle('')
      setMessage('')
      setLater(false)
      await queryClient.invalidateQueries({ queryKey: ['announcements'] })
    },
  })
  const p = preview.data
  // Une annonce programmée peut tomber une autre semaine : le serveur vérifie la limite à sa date.
  const full = p ? !later && p.sent_this_week >= p.weekly_max : false
  const ready = title.trim().length >= 3 && message.trim().length >= 5 && (!needsProduct || product) && !full && (!later || at)

  return (
    <div className="nt-grid">
      <div className="nt-col">
        {done && (
          <p className="mm-banner mm-banner--success" role="status">
            {done}
          </p>
        )}
        <Card>
          <CardTitle>Partir d’un modèle</CardTitle>
          <div className="nt-models">
            {MODELS.map((m) => (
              <button
                key={m.label}
                type="button"
                onClick={() => {
                  setTitle(m.title)
                  setMessage(m.message)
                  setTarget(m.target)
                  setDone(null)
                }}
              >
                <span className={`db-icon v3-tint--${m.tone}`}>
                  <Icon name={m.icon} size={19} />
                </span>
                {m.label}
              </button>
            ))}
          </div>
        </Card>
        <Card className="nt-form">
          <label className="mm-field">
            <span>Titre</span>
            <input className="mm-input" maxLength={60} value={title} onChange={(e) => setTitle(e.target.value)} />
          </label>
          <label className="mm-field">
            <span>Message</span>
            <textarea className="mm-input" rows={4} maxLength={300} value={message} onChange={(e) => setMessage(e.target.value)} />
            <small className="mm-muted">{message.length} sur 300 caractères</small>
          </label>
          <div className="nt-three">
            <label className="mm-field">
              <span>Pour qui ?</span>
              <select className="mm-input" value={audience} onChange={(e) => setAudience(e.target.value as Audience)}>
                {(Object.keys(AUDIENCE_LABELS) as Audience[]).map((a) => (
                  <option key={a} value={a}>
                    {AUDIENCE_LABELS[a]}
                  </option>
                ))}
              </select>
            </label>
            <label className="mm-field">
              <span>Ouvre</span>
              <select className="mm-input" value={target} onChange={(e) => setTarget(e.target.value as Target)}>
                {(Object.keys(TARGET_LABELS) as Target[]).map((t) => (
                  <option key={t} value={t}>
                    {TARGET_LABELS[t]}
                  </option>
                ))}
              </select>
            </label>
            <label className="mm-field">
              <span>Quand ?</span>
              <select
                className="mm-input"
                value={later ? 'later' : 'now'}
                onChange={(e) => {
                  setLater(e.target.value === 'later')
                  if (!at) setAt(local(new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 9)))
                }}
              >
                <option value="now">Maintenant</option>
                <option value="later">À une date choisie</option>
              </select>
            </label>
          </div>
          {later && (
            <label className="mm-field">
              <span>Date et heure d’envoi</span>
              <input className="mm-input" type="datetime-local" min={local(now)} value={at} onChange={(e) => setAt(e.target.value)} />
              <small className="mm-muted">Elle part dans les dix minutes qui suivent cette heure.</small>
            </label>
          )}
          {needsProduct && (
            <label className="mm-field">
              <span>Article</span>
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
          <div className="nt-send">
            <span className={`v3-grow ${full ? 'mm-banner mm-banner--info' : 'mm-muted'}`} role="status">
              {p &&
                `${people(p.recipients)} ${p.recipients > 1 ? 'peuvent' : 'peut'} la recevoir. ${p.sent_this_week} annonce${p.sent_this_week > 1 ? 's' : ''} sur ${p.weekly_max} ces 7 derniers jours${full ? ' : limite atteinte, réglable dans Paramètres.' : '.'}`}
            </span>
            <button type="button" className="v3-btn v3-btn--primary" disabled={!ready} onClick={() => setConfirming(true)}>
              <Icon name="send" size={17} /> {later ? 'Programmer l’annonce' : 'Envoyer l’annonce'}
            </button>
          </div>
        </Card>
        {(history.data?.length ?? 0) > 0 && (
          <Card>
            <CardTitle
              right={
                <button type="button" className="v3-link" onClick={onAll}>
                  Tous les envois
                </button>
              }
            >
              Dernières annonces
            </CardTitle>
            <SentList items={history.data!.slice(0, 3)} />
          </Card>
        )}
      </div>
      <aside className="nt-phone" aria-label="Sur le téléphone du client">
        <b>Sur le téléphone du client</b>
        <div>
          <time>{`${now.getHours()}:${String(now.getMinutes()).padStart(2, '0')}`}</time>
          {now.toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long' })}
          <div className="nt-bubble">
            <span aria-hidden="true">B</span>
            <span>
              <b>{title.trim() || 'Titre de l’annonce'}</b>
              {message.trim() || 'Votre message s’affiche ici.'}
            </span>
          </div>
        </div>
      </aside>
      {confirming && (
        <ConfirmDialog
          title={later ? 'Programmer cette annonce ?' : 'Envoyer cette annonce ?'}
          confirm={later ? 'Programmer' : 'Envoyer'}
          busy={send.isPending}
          error={send.error}
          onConfirm={() => send.mutate()}
          onClose={() => setConfirming(false)}
        >
          <p>
            « {title.trim()} », {AUDIENCE_LABELS[audience].toLowerCase()}
            {later ? `, le ${dateTime(new Date(at))}. Vous pourrez l’annuler avant l’envoi.` : '. Une fois envoyée, elle ne peut plus être reprise.'}
          </p>
        </ConfirmDialog>
      )}
    </div>
  )
}

function SentList({ items }: { items: Announcement[] }) {
  const queryClient = useQueryClient()
  const cancel = useMutation({ mutationFn: cancelAnnouncement, onSuccess: () => queryClient.invalidateQueries({ queryKey: ['announcements'] }) })
  return (
    <>
      {cancel.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {cancel.error.message}
        </p>
      )}
      <ul className="wn-list">
        {items.map((a) => (
          <li key={a.id} className="wn-line">
            <span className="db-icon v3-tint--violet">
              <Icon name="bell" size={19} />
            </span>
            <span className="v3-grow">
              <b>{a.title}</b> {a.scheduled && <Pill tone="warn">Programmée</Pill>}
              <small>
                {dateTime(a.sent_at)}, {AUDIENCE_LABELS[a.audience].toLowerCase()}
                {a.product ? `, ${a.product}` : ''}
              </small>
            </span>
            {a.scheduled ? (
              <IconAction kind="remove" label="Annuler" name={`l’annonce ${a.title}`} disabled={cancel.isPending} onClick={() => cancel.mutate(a.id)} />
            ) : (
              <span className="ls-num">
                <b>{a.read}</b>
                <small>{`lue${a.read > 1 ? 's' : ''} sur ${a.received}`}</small>
              </span>
            )}
          </li>
        ))}
      </ul>
    </>
  )
}

/** Notifications › Envois : toutes les annonces, programmées d'abord. */
export function SentAnnouncements() {
  const q = useQuery({ queryKey: ['announcements', 'list'], queryFn: listAnnouncements })
  return (
    <Card>
      <CardTitle>Annonces envoyées et programmées</CardTitle>
      {q.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {q.error.message}
        </p>
      )}
      {q.data?.length === 0 && <p className="v3-hint">Aucune annonce pour l’instant.</p>}
      <SentList items={q.data ?? []} />
    </Card>
  )
}
