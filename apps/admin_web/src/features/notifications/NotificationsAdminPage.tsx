import { AnnouncementsTile } from './AnnouncementsTile'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import {
  CHANNEL_PROVIDERS,
  CHANNELS,
  type Channel,
  getChannels,
  listTemplates,
  setChannels,
  type Template,
  updateTemplate,
} from './notificationsApi'

/** Administration des notifications (lot 6.6) : canaux et modèles de messages. */
export function NotificationsAdminPage() {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const allowed = permissions.has('notifications.manage')
  const channels = useQuery({ queryKey: ['notifications', 'channels'], queryFn: getChannels, enabled: allowed })
  const templates = useQuery({ queryKey: ['notifications', 'templates'], queryFn: listTemplates, enabled: allowed })
  const [editing, setEditing] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const toggle = useMutation({
    mutationFn: (c: { channel: Channel; on: boolean }) => setChannels({ ...channels.data!, [c.channel]: c.on }),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['notifications', 'channels'] }),
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Gérer les modèles et canaux de notification ».
      </p>
    )
  }
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Notifications</h1>
      </header>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {toggle.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {toggle.error.message}
        </p>
      )}
      <AnnouncementsTile />
      <div className="mm-tile mm-stack">
        <h2>Canaux</h2>
        <p>Notifications dans l’application : toujours actives.</p>
        {(Object.keys(CHANNELS) as Channel[]).map((c) => (
          <label key={c} className="mm-checkbox">
            <input
              type="checkbox"
              checked={channels.data?.[c] ?? false}
              disabled={!channels.data || toggle.isPending}
              onChange={(e) => toggle.mutate({ channel: c, on: e.target.checked })}
            />
            <span>
              {CHANNELS[c]} <small className="mm-muted">— {CHANNEL_PROVIDERS[c]}</small>
            </span>
          </label>
        ))}
        <p className="mm-muted">
          Un canal activé met les messages en file d’envoi ; ils partent dès que son fournisseur est branché.
        </p>
      </div>
      <div className="mm-tile mm-stack">
        <h2>Modèles de messages</h2>
        <p className="mm-muted">
          Variables : {'{{numero}}'} (numéro de commande), {'{{total}}'} (montant, équipe).
        </p>
        {templates.isError && (
          <p className="mm-banner mm-banner--error" role="alert">
            {templates.error.message}
          </p>
        )}
        <table className="mm-table">
          <thead>
            <tr>
              <th>Destinataire</th>
              <th>Événement</th>
              <th>Titre</th>
              <th>État</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {(templates.data ?? []).map((t) =>
              editing === t.code ? (
                <tr key={t.code}>
                  <td colSpan={5}>
                    <TemplateForm
                      template={t}
                      onCancel={() => setEditing(null)}
                      onSaved={async () => {
                        setEditing(null)
                        setMessage('Modèle enregistré.')
                        await queryClient.invalidateQueries({ queryKey: ['notifications', 'templates'] })
                      }}
                    />
                  </td>
                </tr>
              ) : (
                <tr key={t.code}>
                  <td>{t.audience === 'client' ? 'Client' : 'Équipe'}</td>
                  <td>{t.description}</td>
                  <td>{t.title_tpl}</td>
                  <td>
                    {t.active ? (
                      <span className="mm-badge mm-badge--success">Actif</span>
                    ) : (
                      <span className="mm-badge">Désactivé</span>
                    )}
                  </td>
                  <td>
                    <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(t.code)}>
                      Modifier
                    </button>
                  </td>
                </tr>
              ),
            )}
          </tbody>
        </table>
      </div>
    </section>
  )
}

function TemplateForm(props: { template: Template; onCancel: () => void; onSaved: () => Promise<void> }) {
  const t = props.template
  const [title, setTitle] = useState(t.title_tpl)
  const [body, setBody] = useState(t.body_tpl)
  const [push, setPush] = useState(t.push_body_tpl)
  const [active, setActive] = useState(t.active)
  const save = useMutation({
    mutationFn: () =>
      updateTemplate(t.code, { title_tpl: title.trim(), body_tpl: body.trim(), push_body_tpl: push.trim(), active }),
    onSuccess: props.onSaved,
  })
  const valid = title.trim() !== '' && body.trim() !== '' && push.trim() !== ''
  return (
    <form
      className="mm-stack"
      onSubmit={(e) => {
        e.preventDefault()
        if (valid) save.mutate()
      }}
    >
      {save.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      <label className="mm-field">
        <span>Titre</span>
        <input className="mm-input" maxLength={120} value={title} onChange={(e) => setTitle(e.target.value)} />
      </label>
      <label className="mm-field">
        <span>Message</span>
        <textarea
          className="mm-input"
          maxLength={500}
          rows={3}
          value={body}
          onChange={(e) => setBody(e.target.value)}
        />
      </label>
      <label className="mm-field">
        <span>Texte de l’écran verrouillé (push)</span>
        <input className="mm-input" maxLength={200} value={push} onChange={(e) => setPush(e.target.value)} />
      </label>
      <p className="mm-muted">Sans donnée personnelle : il peut s’afficher sur un téléphone verrouillé.</p>
      <label className="mm-checkbox">
        <input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} />
        <span>Modèle actif</span>
      </label>
      <div className="mm-row">
        <button type="submit" className="mm-button" disabled={!valid || save.isPending}>
          Enregistrer
        </button>
        <button type="button" className="mm-button mm-button--secondary" onClick={props.onCancel}>
          Annuler
        </button>
      </div>
    </form>
  )
}
