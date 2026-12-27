import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useRef, useState } from 'react'
import { emailHtml } from '../../../../../supabase/functions/admin-mailer/render'
import { Icon } from '../../ui/Icon'
import { RichTextEditor } from '../../ui/RichText'
import { type TagFieldHandle, TagInput, TagTextArea } from '../../ui/TagField'
import {
  type EmailPreview,
  type EmailTemplate,
  type EmailTemplates,
  getTemplates,
  previewTemplate,
  resetTemplate,
  saveFooter,
  saveTemplate,
  testTemplate,
} from './adminEmailApi'
import { TagMenu } from './TagMenu'

/** Ce qui change entre les modèles de l'équipe (ME2) et ceux des clients (D96). */
export interface TemplatesApi {
  key: string
  list: () => Promise<EmailTemplates>
  preview: (event: string, subject: string, body: string, footer?: string) => Promise<EmailPreview>
  save: (event: string, subject: string, body: string, showButton: boolean) => Promise<void>
  reset: (event: string) => Promise<void>
  saveFooter: (footer: string) => Promise<void>
  test: (event: string) => Promise<void>
  /** Interrupteur « E-mail envoyé aux clients » dans l'éditeur. */
  setEnabled?: (event: string, enabled: boolean) => Promise<void>
  button: string
  footerTitle: string
  hint: string
  footerHint?: string
}

const ADMIN_API: TemplatesApi = {
  key: 'admin-email',
  list: getTemplates,
  preview: previewTemplate,
  save: saveTemplate,
  reset: resetTemplate,
  saveFooter,
  test: testTemplate,
  button: 'Ouvrir dans la console',
  footerTitle: 'Pied de page commun',
  hint: 'Une information inconnue ou sans rapport avec cette action est refusée à l’enregistrement. Information vide : « — ».',
}

/** Valeur stabilisée après une courte pause de saisie (aperçu sans appel à chaque lettre). */
function useSettled<T>(value: T, ms = 400): T {
  const [settled, setSettled] = useState(value)
  useEffect(() => {
    const t = setTimeout(() => setSettled(value), ms)
    return () => clearTimeout(t)
  }, [value, ms])
  return settled
}

/** Logo officiel des e-mails (public/email/logo.png, copie de docs/brand/logo-email.png). */
const logoUrl = () => new URL('email/logo.png', new URL(import.meta.env.BASE_URL, window.location.href)).href

interface Draft {
  event: string
  subject: string
  body: string
  showButton: boolean
}
const toDraft = (t: EmailTemplate): Draft => ({
  event: t.event,
  subject: t.subject,
  body: t.body,
  showButton: t.show_button,
})

/** Aperçu : l'e-mail exact (même mise en page que l'expéditeur), dans un cadre isolé. */
function EmailFrame({ html }: { html: string }) {
  const frame = useRef<HTMLIFrameElement>(null)
  const [height, setHeight] = useState(560)
  return (
    <iframe
      ref={frame}
      title="Aperçu de l’e-mail"
      className="me-frame"
      sandbox="allow-same-origin"
      srcDoc={html}
      style={{ height }}
      onLoad={() => {
        const h = frame.current?.contentDocument?.documentElement.scrollHeight
        if (h) setHeight(h + 4)
      }}
    />
  )
}

/** Paramètres › E-mails à l'administrateur › Modèles (maquette ME-W-Modeles validée le 17/12/2026). */
export function AdminEmailTemplates() {
  return <EmailTemplatesEditor api={ADMIN_API} />
}

/** Éditeur de modèles d'e-mails : liste, objet et texte avec balises, pied de page, aperçu exact, essai. */
export function EmailTemplatesEditor({ api }: { api: TemplatesApi }) {
  const queryClient = useQueryClient()
  const query = useQuery({ queryKey: [`${api.key}-templates`], queryFn: api.list })
  const [selected, setSelected] = useState<string | null>(null)
  const [draft, setDraft] = useState<Draft | null>(null)
  const [footerDraft, setFooterDraft] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const [target, setTarget] = useState<'subject' | 'body'>('body')
  const subjectRef = useRef<TagFieldHandle>(null)
  const bodyRef = useRef<TagFieldHandle>(null)
  const footerRef = useRef<TagFieldHandle>(null)

  const templates = query.data?.templates ?? []
  const current = templates.find((t) => t.event === selected) ?? templates[0]
  const form = draft && draft.event === current?.event ? draft : current ? toDraft(current) : null
  const dirty = !!(
    current &&
    form &&
    (form.subject !== current.subject || form.body !== current.body || form.showButton !== current.show_button)
  )
  const footer = footerDraft ?? query.data?.footer ?? ''

  const settled = useSettled({ event: form?.event ?? '', subject: form?.subject ?? '', body: form?.body ?? '', footer })
  const preview = useQuery({
    queryKey: [`${api.key}-preview`, settled],
    queryFn: () => api.preview(settled.event, settled.subject, settled.body, settled.footer),
    enabled: settled.event !== '',
    placeholderData: (previous) => previous,
  })

  const refresh = () => queryClient.invalidateQueries({ queryKey: [`${api.key}-templates`] })
  const save = useMutation({
    mutationFn: (d: Draft) => api.save(d.event, d.subject, d.body, d.showButton),
    onSuccess: async () => {
      await refresh()
      setDraft(null)
      setMessage('Modèle enregistré : les prochains e-mails l’utilisent.')
    },
  })
  const reset = useMutation({
    mutationFn: (event: string) => api.reset(event),
    onSuccess: async () => {
      await refresh()
      setDraft(null)
      setMessage('Texte d’origine rétabli.')
    },
  })
  const test = useMutation({
    mutationFn: (event: string) => api.test(event),
    onSuccess: () => setMessage('E-mail de test mis en file : il arrive dans quelques instants.'),
  })
  const saveFoot = useMutation({
    mutationFn: (f: string) => api.saveFooter(f),
    onSuccess: async () => {
      await refresh()
      setFooterDraft(null)
      setMessage('Pied de page enregistré.')
    },
  })
  const toggle = useMutation({
    mutationFn: ({ event, on }: { event: string; on: boolean }) => api.setEnabled!(event, on),
    onSuccess: async (_, v) => {
      await refresh()
      setMessage(v.on ? 'E-mail activé : il part aux clients.' : 'E-mail coupé : il ne part plus aux clients.')
    },
  })
  const error = save.error ?? reset.error ?? test.error ?? saveFoot.error ?? toggle.error

  if (query.isError) {
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {query.error.message}
      </p>
    )
  }
  if (!current || !form) return <p>Chargement…</p>

  const set = (patch: Partial<Draft>) => {
    setMessage(null)
    setDraft({ ...form, ...patch })
  }
  const choose = (event: string) => {
    if (event === current.event) return
    if (dirty && !window.confirm('Les changements de ce modèle ne sont pas enregistrés. Les abandonner ?')) return
    setDraft(null)
    setMessage(null)
    setSelected(event)
  }
  const insert = (tag: string) => (target === 'subject' ? subjectRef : bodyRef).current?.insert(tag)
  const groups = [...new Set(templates.map((t) => t.group))]
  const values = preview.data?.values ?? null
  const shopTags = templates
    .flatMap((t) => t.tags)
    .filter((t, i, all) => t.family === 'boutique' && all.findIndex((x) => x.tag === t.tag) === i)
  const sample = values?.['commande.numero']
  const html = preview.data
    ? emailHtml({
        subject: preview.data.subject,
        body: preview.data.body,
        articles: preview.data.articles,
        footer: preview.data.footer,
        link: form.showButton ? (preview.data.link ?? '#') : null,
        button: preview.data.button || api.button,
        notice: preview.data.notice ?? null,
        unsubscribe: preview.data.unsubscribe ? 'https://exemple/desabonnement' : null,
        logo: logoUrl(),
        shop: values?.['boutique.nom'] ?? null,
      })
    : null

  return (
    <div className="mm-stack">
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
      <div className="me-grid">
        <nav className="v3-card me-list" aria-label="Modèles d’e-mails">
          {groups.map((g) => (
            <div key={g} className="me-list__group">
              <h3>{g}</h3>
              <ul>
                {templates
                  .filter((t) => t.group === g)
                  .map((t) => (
                    <li key={t.event}>
                      <button
                        type="button"
                        className={t.event === current.event ? 'is-on' : ''}
                        aria-current={t.event === current.event ? 'true' : undefined}
                        onClick={() => choose(t.event)}
                      >
                        <span>{t.label}</span>
                        <span className={t.modified ? 'me-badge me-badge--modified' : 'me-badge'}>
                          {t.enabled === false ? 'Coupé' : t.modified ? 'Modifié' : 'Par défaut'}
                        </span>
                      </button>
                    </li>
                  ))}
              </ul>
            </div>
          ))}
        </nav>

        <div className="mm-stack me-editor">
          <section className="v3-card mm-stack" aria-label={`Modèle : ${current.label}`}>
            <div className="me-head">
              <h2>
                <Icon name="edit" size={16} /> {current.label}
              </h2>
              {(current.modified || dirty) && (
                <button
                  type="button"
                  className="me-link"
                  disabled={reset.isPending}
                  onClick={() => {
                    if (!window.confirm('Revenir au texte d’origine de ce modèle ?')) return
                    if (current.modified) reset.mutate(current.event)
                    else setDraft(null)
                  }}
                >
                  Revenir au texte d’origine
                </button>
              )}
            </div>
            {api.setEnabled && (
              <label className="mm-switch">
                <input
                  type="checkbox"
                  role="switch"
                  checked={current.enabled !== false}
                  disabled={toggle.isPending}
                  onChange={(e) => toggle.mutate({ event: current.event, on: e.target.checked })}
                />
                <span className="mm-switch__track" aria-hidden="true" />
                <span>E-mail envoyé aux clients</span>
              </label>
            )}
            <div className="mm-field">
              <span>Objet</span>
              <TagInput
                ref={subjectRef}
                label="Objet"
                maxLength={150}
                value={form.subject}
                onFocus={() => setTarget('subject')}
                onChange={(v) => set({ subject: v })}
              />
            </div>
            <RichTextEditor
              ref={bodyRef}
              label="Texte"
              rows={11}
              maxLength={5000}
              tags
              hidePreview
              value={form.body}
              onFocus={() => setTarget('body')}
              onChange={(v) => set({ body: v })}
              actions={<TagMenu tags={current.tags} values={values} onPick={insert} />}
            />
            <label className="mm-switch">
              <input
                type="checkbox"
                role="switch"
                checked={form.showButton}
                onChange={(e) => set({ showButton: e.target.checked })}
              />
              <span className="mm-switch__track" aria-hidden="true" />
              <span>Bouton « {api.button} »</span>
            </label>
            <div className="me-actions">
              <button
                type="button"
                className="mm-button"
                disabled={!dirty || save.isPending}
                onClick={() => save.mutate(form)}
              >
                <Icon name="check" size={16} /> {save.isPending ? 'Enregistrement…' : 'Enregistrer le modèle'}
              </button>
              <button
                type="button"
                className="mm-button mm-button--secondary"
                disabled={dirty || test.isPending}
                title={dirty ? 'Enregistrez d’abord le modèle.' : undefined}
                onClick={() => test.mutate(current.event)}
              >
                <Icon name="msg" size={16} /> Envoyer ce modèle en test
              </button>
            </div>
            <p className="mm-muted me-hint">{api.hint}</p>
          </section>

          <section className="v3-card mm-stack" aria-label={api.footerTitle}>
            <div className="me-head">
              <h2>
                <Icon name="doc" size={16} /> {api.footerTitle}
              </h2>
              <TagMenu
                compact
                label="Insérer"
                tags={shopTags}
                values={values}
                onPick={(tag) => footerRef.current?.insert(tag)}
              />
            </div>
            <TagTextArea
              ref={footerRef}
              label={api.footerTitle}
              rows={3}
              maxLength={500}
              value={footer}
              onChange={(v) => {
                setMessage(null)
                setFooterDraft(v)
              }}
            />
            <div>
              <button
                type="button"
                className="mm-button mm-button--secondary"
                disabled={footerDraft === null || saveFoot.isPending}
                onClick={() => saveFoot.mutate(footer)}
              >
                Enregistrer le pied de page
              </button>
            </div>
            {api.footerHint && <p className="mm-muted me-hint">{api.footerHint}</p>}
          </section>
        </div>

        <section className="v3-card me-preview" aria-label="Aperçu">
          <div className="me-head">
            <h2>
              <Icon name="eye" size={16} /> Aperçu
            </h2>
            <span className="mm-muted">{sample ? `avec la commande ${sample}` : 'avec des exemples'}</span>
          </div>
          {preview.isError ? (
            <p className="mm-banner mm-banner--error" role="alert">
              {preview.error.message}
            </p>
          ) : html ? (
            <EmailFrame html={html} />
          ) : (
            <p>Chargement de l’aperçu…</p>
          )}
        </section>
      </div>
    </div>
  )
}
