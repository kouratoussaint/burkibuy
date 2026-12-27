import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Icon } from '../../ui/Icon'
import { EmailTemplatesEditor, type TemplatesApi } from './AdminEmailTemplates'
import {
  type ClientEmailDraft,
  getClientEmail,
  getClientTemplates,
  previewClientTemplate,
  resetClientTemplate,
  saveClientEmail,
  saveClientFooter,
  saveClientTemplate,
  setClientEvent,
  testClientTemplate,
  toClientDraft,
  usedToday,
} from './clientEmailApi'

const CLIENT_API: TemplatesApi = {
  key: 'client-email',
  list: getClientTemplates,
  preview: previewClientTemplate,
  save: saveClientTemplate,
  reset: resetClientTemplate,
  saveFooter: saveClientFooter,
  test: testClientTemplate,
  setEnabled: setClientEvent,
  button: 'Ouvrir l’application',
  footerTitle: 'Pied de page des e-mails clients',
  hint: 'Le test part aux adresses de l’équipe (E-mails à l’administrateur), jamais à un client. Information absente : « — ».',
  footerHint:
    'Ajouté automatiquement dessous, non modifiable : « Vous recevez cet e-mail parce que vous avez passé une commande » (Commandes) ou « … parce que vous avez accepté les e-mails Promotions » et le lien « Ne plus recevoir ces e-mails » (Promotions).',
}

const GROUPS: Record<string, { label: string; pill: string; tone: string }> = {
  orders: { label: 'Commandes', pill: 'Activé par défaut', tone: 'ok' },
  promotions: { label: 'Promotions', pill: 'Coupé par défaut : le client l’active', tone: 'warn' },
}

/** Paramètres › E-mails aux clients : « Réglages » | « Modèles » (maquettes EC-W-Reglages et EC-W-Modeles). */
export function ClientEmailSettingsTab() {
  const [part, setPart] = useState<'reglages' | 'modeles'>('reglages')
  return (
    <div className="mm-stack">
      <div className="v3-tabs me-tabs" role="tablist" aria-label="E-mails aux clients">
        {(
          [
            ['reglages', 'Réglages'],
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
      {part === 'reglages' ? <ClientEmailPanel /> : <EmailTemplatesEditor api={CLIENT_API} />}
    </div>
  )
}

function Switch({ checked, onChange, label }: { checked: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <label className="mm-switch">
      <input type="checkbox" role="switch" checked={checked} onChange={(e) => onChange(e.target.checked)} />
      <span className="mm-switch__track" aria-hidden="true" />
      <span>{label}</span>
    </label>
  )
}

function ClientEmailPanel() {
  const queryClient = useQueryClient()
  const query = useQuery({ queryKey: ['client-email'], queryFn: getClientEmail })
  const [draft, setDraft] = useState<ClientEmailDraft | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const form = draft ?? (query.data ? toClientDraft(query.data) : null)
  const save = useMutation({
    mutationFn: () => saveClientEmail(form!),
    onSuccess: async () => {
      setDraft(null)
      setMessage('Réglages des e-mails aux clients enregistrés.')
      await queryClient.invalidateQueries({ queryKey: ['client-email'] })
      await queryClient.invalidateQueries({ queryKey: ['client-email-templates'] })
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
  const set = (patch: Partial<ClientEmailDraft>) => {
    setMessage(null)
    setDraft({ ...form, ...patch })
  }
  const u = s.usage
  const used = usedToday(u)
  const pct = (n: number) => `${Math.min(100, (n * 100) / Math.max(1, u.limit))}%`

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
      {save.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      <div className="ec-grid">
        <div className="mm-stack">
          <section className="v3-card mm-stack" aria-label="Envoi aux clients">
            <h2 className="ec-title">
              <Icon name="msg" size={16} /> Envoi aux clients
            </h2>
            <Switch
              checked={form.enabled}
              onChange={(enabled) => set({ enabled })}
              label="Envoyer des e-mails aux clients"
            />
            <p className="mm-muted">
              Coupé au déploiement, jusqu’à votre premier essai. Coupé : aucun e-mail client ne part (ceux de compte,
              si).
            </p>
            <label className="mm-field">
              <span>Expéditeur</span>
              <input className="mm-input" value={s.sender ? `BurkiBuy <${s.sender}>` : '—'} readOnly />
              <small className="mm-muted">
                Le même que pour les e-mails à l’administrateur (adresse validée dans Brevo).
              </small>
            </label>
            <label className="mm-field">
              <span>Répondre à</span>
              <input
                className="mm-input"
                value={form.replyTo}
                placeholder="contact@burkibuy.com"
                onChange={(e) => set({ replyTo: e.target.value })}
              />
              <small className="mm-muted">
                Adresse qui reçoit les réponses des clients. Vide : pas de réponse possible.
              </small>
            </label>
            <label className="mm-field">
              <span>Texte du bouton</span>
              <input className="mm-input" maxLength={40} value={form.buttonLabel} onChange={(e) => set({ buttonLabel: e.target.value })} />
            </label>
            <label className="mm-field">
              <span>Lien du bouton</span>
              <input
                className="mm-input"
                inputMode="url"
                value={form.buttonUrl}
                placeholder="https://…"
                onChange={(e) => set({ buttonUrl: e.target.value })}
              />
              <small className="mm-muted">
                Par défaut, le téléchargement de l’APK Android. Vide : le lien de l’application (Paramètres › Partage).
              </small>
            </label>
          </section>

          <section className="v3-card mm-stack" aria-label="Ce que reçoivent les clients">
            <h2 className="ec-title">
              <Icon name="msg" size={16} /> Ce que reçoivent les clients
            </h2>
            {Object.entries(GROUPS).map(([g, meta]) => (
              <div key={g} className="ec-group">
                <div className="ec-group__head">
                  <b>{meta.label.toUpperCase()}</b>
                  <span className={`ec-pill ec-pill--${meta.tone}`}>{meta.pill}</span>
                </div>
                {s.events
                  .filter((e) => e.group === g)
                  .map((e) => (
                    <label key={e.code} className="ec-row">
                      <span>
                        {e.label}
                        {e.code === 'payment.received' && form.attachReceipt ? ' (reçu PDF joint)' : ''}
                      </span>
                      <input
                        type="checkbox"
                        role="switch"
                        aria-label={e.label}
                        className="ec-switch"
                        checked={form.events[e.code] ?? true}
                        onChange={(ev) => set({ events: { ...form.events, [e.code]: ev.target.checked } })}
                      />
                    </label>
                  ))}
              </div>
            ))}
            <Switch
              checked={form.attachReceipt}
              onChange={(attachReceipt) => set({ attachReceipt })}
              label="Joindre le reçu PDF à « Paiement reçu »"
            />
            <p className="mm-muted">
              Sans e-mail (notification seulement) : Vérification en cours, En préparation, Prête, Correction demandée.
            </p>
          </section>
        </div>

        <div className="mm-stack">
          <section className="v3-card mm-stack" aria-label="Quota Brevo du jour">
            <div className="ec-group__head">
              <h2 className="ec-title">Quota Brevo du jour</h2>
              <span className="ec-pill ec-pill--info">
                {u.limit === 300 ? 'Offre gratuite' : `${u.limit} par jour`}
              </span>
            </div>
            <p className="ec-quota">
              <b>{used}</b> / {u.limit} e-mails envoyés aujourd’hui
            </p>
            <div className="ec-bar" aria-hidden="true">
              <i style={{ width: pct(u.account), background: 'var(--mm-ink, #111827)' }} />
              <i style={{ width: pct(u.orders), background: '#306E35' }} />
              <i style={{ width: pct(u.promotions), background: '#6D28D9' }} />
              <i style={{ width: pct(u.team), background: '#1D4ED8' }} />
            </div>
            <p className="mm-muted ec-legend">
              Compte {u.account} · Commandes {u.orders} · Promotions {u.promotions} · Équipe {u.team}
              {s.pending ? ` · ${s.pending} en attente` : ''}
              {s.failed_7d ? ` · ${s.failed_7d} en échec sur 7 jours` : ''}
            </p>
            {s.last_error && <p className="mm-muted">Dernière erreur : {s.last_error}</p>}
            <b>Ordre d’envoi quand le quota approche</b>
            <ol className="ec-order">
              <li>E-mails de compte (confirmation, mot de passe)</li>
              <li>E-mails de commande</li>
              <li>E-mails à l’administrateur</li>
              <li>Promotions et annonces : reportées au lendemain si le quota est atteint</li>
            </ol>
            <label className="mm-field ec-limit">
              <span>E-mails par jour</span>
              <input
                className="mm-input"
                inputMode="numeric"
                value={form.dailyLimit}
                onChange={(e) => set({ dailyLimit: e.target.value.replace(/\D/g, '') })}
              />
              <small className="mm-muted">À changer si vous passez à une offre Brevo payante.</small>
            </label>
          </section>

          <section className="v3-card mm-stack" aria-label="E-mails de compte">
            <div className="ec-group__head">
              <h2 className="ec-title">
                <Icon name="lock" size={16} /> E-mails de compte
              </h2>
              <span className={s.account_smtp ? 'ec-pill ec-pill--ok' : 'ec-pill ec-pill--warn'}>
                {s.account_smtp ? 'Envoyés par Brevo' : 'Clé SMTP à ajouter'}
              </span>
            </div>
            {[
              'Confirmez votre adresse e-mail',
              'Choisissez un nouveau mot de passe',
              'Confirmer votre nouvelle adresse',
            ].map((t) => (
              <div key={t} className="ec-row">
                <span>{t}</span>
                <span className="ec-pill ec-pill--ok">Français · logo</span>
              </div>
            ))}
            <p className="mm-muted">
              Envoyés par Brevo quand le SMTP Brevo est réglé dans Supabase (ou par le secret GitHub{' '}
              <b>BREVO_SMTP_KEY</b>) ; textes en français avec le logo posés au déploiement. Textes fixes : toujours
              envoyés, le client ne peut pas les couper.
            </p>
          </section>
        </div>
      </div>
      <div>
        <button type="button" className="mm-button" disabled={save.isPending || !draft} onClick={() => save.mutate()}>
          <Icon name="check" size={16} /> {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
        </button>
      </div>
    </div>
  )
}
