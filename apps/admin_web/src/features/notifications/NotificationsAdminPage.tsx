import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { SettingRow, Toggle } from '../../ui/SettingRow'
import { IconAction } from '../../ui/list/List'
import { Tabs } from '../../ui/list/Window'
import { Card, CardTitle, Pill } from '../../ui/ui'
import { AnnouncementsTile, SentAnnouncements } from './AnnouncementsTile'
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

const TABS = [
  { id: 'annonces', label: 'Annonces' },
  { id: 'messages', label: 'Messages automatiques' },
  { id: 'canaux', label: 'Canaux' },
  { id: 'envois', label: 'Envois' },
] as const
type TabId = (typeof TABS)[number]['id']

/** Notifications (lot 6.6 ; onglets, modèles d'annonce et aperçu : lot 3, maquette L3-8). */
export function NotificationsAdminPage() {
  const { permissions } = useSession()
  const [params, setParams] = useSearchParams()
  const tab: TabId = TABS.find((t) => t.id === params.get('onglet'))?.id ?? 'annonces'
  const setTab = (id: TabId) => setParams(id === 'annonces' ? {} : { onglet: id })
  if (!permissions.has('notifications.manage')) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Gérer les modèles et canaux de notification ».
      </p>
    )
  }
  return (
    <section className="v3-page">
      <h1 className="v3-sr">Notifications</h1>
      <Tabs label="Notifications" tabs={TABS} value={tab} onChange={setTab} />
      {tab === 'annonces' && <AnnouncementsTile onAll={() => setTab('envois')} />}
      {tab === 'messages' && <AutoMessages />}
      {tab === 'canaux' && <ChannelsCard />}
      {tab === 'envois' && <SentAnnouncements />}
    </section>
  )
}

function ChannelsCard() {
  const queryClient = useQueryClient()
  const channels = useQuery({ queryKey: ['notifications', 'channels'], queryFn: getChannels })
  const toggle = useMutation({
    mutationFn: (c: { channel: Channel; on: boolean }) => setChannels({ ...channels.data!, [c.channel]: c.on }),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['notifications', 'channels'] }),
  })
  return (
    <Card>
      <CardTitle>Canaux d’envoi</CardTitle>
      {(channels.error ?? toggle.error) && (
        <p className="mm-banner mm-banner--error" role="alert">
          {(channels.error ?? toggle.error)!.message}
        </p>
      )}
      <SettingRow label="Dans l’application" hint="La cloche de l’accueil">
        <b>Toujours</b>
      </SettingRow>
      {(Object.keys(CHANNELS) as Channel[]).map((c) => (
        <SettingRow key={c} label={CHANNELS[c]} hint={CHANNEL_PROVIDERS[c]}>
          <Toggle label={CHANNELS[c]} checked={channels.data?.[c] ?? false} onChange={(on) => channels.data && !toggle.isPending && toggle.mutate({ channel: c, on })} />
        </SettingRow>
      ))}
    </Card>
  )
}

/** « Vendeur : badge refusé, avec le motif (V1) » : seulement le moment d'envoi. */
function whenOf(description: string): string {
  const text = description.replace(/^[^:]{3,40} : /, '').replace(/\s*\((?:V\d|lot|B\d|[^)]*\d{2}\/\d{2}\/\d{4})[^)]*\)$/i, '')
  return text.charAt(0).toUpperCase() + text.slice(1)
}

function AutoMessages() {
  const queryClient = useQueryClient()
  const templates = useQuery({ queryKey: ['notifications', 'templates'], queryFn: listTemplates })
  const [editing, setEditing] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const list = templates.data ?? []
  const groups = [
    { label: 'Aux clients', rows: list.filter((t) => t.audience === 'client' && !t.code.startsWith('shop.')) },
    { label: 'Aux vendeurs', rows: list.filter((t) => t.code.startsWith('shop.')) },
    { label: 'À l’équipe', rows: list.filter((t) => t.audience === 'team') },
  ].filter((g) => g.rows.length > 0)
  return (
    <>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {templates.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {templates.error.message}
        </p>
      )}
      {groups.map((g) => (
        <Card key={g.label}>
          <CardTitle right={<span className="v3-hint">{g.rows.length}</span>}>{g.label}</CardTitle>
          <ul className="wn-list">
            {g.rows.map((t) => (
              <li key={t.code}>
                {editing === t.code ? (
                  <TemplateForm
                    template={t}
                    onCancel={() => setEditing(null)}
                    onSaved={async () => {
                      setEditing(null)
                      setMessage('Modèle enregistré.')
                      await queryClient.invalidateQueries({ queryKey: ['notifications', 'templates'] })
                    }}
                  />
                ) : (
                  <div className="wn-line">
                    <span className="v3-grow">
                      <b>{t.title_tpl}</b>
                      <small>{whenOf(t.description)}</small>
                    </span>
                    {t.active ? <Pill tone="ok">Actif</Pill> : <Pill tone="mute">Désactivé</Pill>}
                    <IconAction kind="edit" name={t.title_tpl} onClick={() => setEditing(t.code)} />
                  </div>
                )}
              </li>
            ))}
          </ul>
        </Card>
      ))}
    </>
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
          rows={4}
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
