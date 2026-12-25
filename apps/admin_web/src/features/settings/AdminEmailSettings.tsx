import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { type AdminEmailDraft, getAdminEmail, saveAdminEmail, sendTestEmail, toDraft } from './adminEmailApi'
import { AdminEmailTemplates } from './AdminEmailTemplates'

const at = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })

/** Paramètres › E-mails à l'administrateur : « Adresses et actions » | « Modèles » (ME2). */
export function AdminEmailSettingsTab() {
  const [part, setPart] = useState<'adresses' | 'modeles'>('adresses')
  return (
    <div className="mm-stack">
      <div className="v3-tabs me-tabs" role="tablist" aria-label="E-mails à l’administrateur">
        {(
          [
            ['adresses', 'Adresses et actions'],
            ['modeles', 'Modèles'],
          ] as const
        ).map(([id, label]) => (
          <button
            key={id}
            type="button"
            role="tab"
            aria-selected={part === id}
            className={part === id ? 'v3-tab is-on' : 'v3-tab'}
            onClick={() => setPart(id)}
          >
            {label}
          </button>
        ))}
      </div>
      {part === 'adresses' ? <AddressesPanel /> : <AdminEmailTemplates />}
    </div>
  )
}

/** Adresses, expéditeur Brevo, actions à recevoir, test. */
function AddressesPanel() {
  const queryClient = useQueryClient()
  const query = useQuery({ queryKey: ['admin-email'], queryFn: getAdminEmail })
  const [draft, setDraft] = useState<AdminEmailDraft | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const form = draft ?? (query.data ? toDraft(query.data) : null)
  const save = useMutation({
    mutationFn: () => saveAdminEmail(form!),
    onSuccess: async () => {
      setDraft(null)
      setMessage('Réglages des e-mails enregistrés.')
      await queryClient.invalidateQueries({ queryKey: ['admin-email'] })
    },
  })
  const test = useMutation({
    mutationFn: sendTestEmail,
    onSuccess: async () => {
      setMessage('E-mail de test mis en file : il arrive dans quelques instants.')
      await queryClient.invalidateQueries({ queryKey: ['admin-email'] })
    },
  })

  if (query.isError) {
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {query.error.message}
      </p>
    )
  }
  const s = query.data
  if (!s || !form) return <p>Chargement…</p>
  const set = (patch: Partial<AdminEmailDraft>) => {
    setMessage(null)
    setDraft({ ...form, ...patch })
  }
  const groups = [...new Set(s.events.map((e) => e.group))]

  return (
    <div className="mm-stack">
      {!s.configured && (
        <p className="mm-banner mm-banner--info" role="status">
          Envoi pas encore activé : ajoutez la clé API Brevo dans le secret GitHub « BREVO_API_KEY », puis relancez le
          déploiement. Les réglages ci-dessous peuvent être faits dès maintenant.
        </p>
      )}
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {(save.error ?? test.error) && (
        <p className="mm-banner mm-banner--error" role="alert">
          {(save.error ?? test.error)!.message}
        </p>
      )}
      <div className="st-settings-grid">
        <div className="mm-tile mm-stack">
          <h2>Adresses</h2>
          <label className="mm-field">
            <span>Destinataires (une adresse par ligne, 10 au plus)</span>
            <textarea
              className="mm-input"
              rows={4}
              value={form.recipients}
              placeholder="vous@exemple.com"
              onChange={(e) => set({ recipients: e.target.value })}
            />
          </label>
          <label className="mm-field">
            <span>Adresse d’expédition (validée dans Brevo)</span>
            <input
              className="mm-input"
              value={form.sender}
              placeholder="notifications@burkibuy.com"
              onChange={(e) => set({ sender: e.target.value })}
            />
          </label>
          <p className="mm-muted">
            {s.sent_7d} e-mail{s.sent_7d > 1 ? 's' : ''} envoyé{s.sent_7d > 1 ? 's' : ''} sur 7 jours · {s.pending} en
            attente{s.failed_7d ? ` · ${s.failed_7d} en échec` : ''}
            {s.last_sent_at ? ` · dernier envoi ${at(s.last_sent_at)}` : ''}
          </p>
          {s.last_error && <p className="mm-muted">Dernière erreur : {s.last_error}</p>}
          <div>
            <button
              type="button"
              className="mm-button mm-button--secondary"
              disabled={test.isPending || draft !== null}
              onClick={() => test.mutate()}
            >
              Envoyer un e-mail de test
            </button>
          </div>
        </div>
        <div className="mm-tile mm-stack">
          <h2>Actions à recevoir par e-mail</h2>
          {groups.map((g) => (
            <fieldset key={g} className="mail-group">
              <legend>{g}</legend>
              {s.events
                .filter((e) => e.group === g)
                .map((e) => (
                  <label key={e.code} className="no-check">
                    <input
                      type="checkbox"
                      checked={form.events[e.code] ?? true}
                      onChange={(ev) => set({ events: { ...form.events, [e.code]: ev.target.checked } })}
                    />
                    {e.label}
                  </label>
                ))}
            </fieldset>
          ))}
        </div>
      </div>
      <div>
        <button type="button" className="mm-button" disabled={save.isPending} onClick={() => save.mutate()}>
          {save.isPending ? 'Enregistrement…' : 'Enregistrer les e-mails'}
        </button>
      </div>
    </div>
  )
}
