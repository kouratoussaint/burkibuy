import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useMemo, useRef, useState } from 'react'
import { useSession } from '../../app/session-context'
import { dateTime } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { Drawer } from '../../ui/list/List'
import '../../ui/list/window.css'
import { Chip, Pill } from '../../ui/ui'
import {
  discardLegalDraft,
  getLegal,
  getLegalVersion,
  LEGAL_IDS,
  listLegal,
  publishLegal,
  saveLegalDraft,
  type LegalDetail,
  type LegalId,
  type LegalVersion,
} from './legalApi'
import { legalDate, parseLegal } from './legalMarkdown'
import { LEGAL_PATHS } from './legalPaths'
import { LegalBlocks } from './LegalPage'
import { chunkAt, legalChunks } from './legalChunks'
import { useScrollSync } from './useScrollSync'

const SHORT: Record<LegalId, string> = {
  cgu: 'Conditions',
  confidentialite: 'Confidentialité',
  'suppression-compte': 'Suppression de compte',
  vendeurs: 'Vendeurs',
}
const when = (s: string) => dateTime(s)

/** Administration › Textes juridiques (P2-D ; lot 3, maquettes L3-10 et L3-11) : l'aperçu suit le texte. */
export function LegalAdminPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('settings.manage')
  const [id, setId] = useState<LegalId>('cgu')
  const list = useQuery({ queryKey: ['legal_admin'], queryFn: listLegal, enabled: allowed })
  const detail = useQuery({ queryKey: ['legal_admin', id], queryFn: () => getLegal(id), enabled: allowed })
  if (!allowed)
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Paramètres ».
      </p>
    )
  return (
    <section className="v3-page">
      <div className="v3-toolbar">
        <h1 className="v3-sr">Textes juridiques</h1>
        {LEGAL_IDS.map((k) => {
          const item = list.data?.find((x) => x.id === k)
          return (
            <Chip key={k} active={id === k} onClick={() => setId(k)}>
              {SHORT[k]}
              {item?.draft_at && <span className="lg-dot" aria-label="Brouillon en cours" />}
            </Chip>
          )
        })}
      </div>
      {detail.error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {detail.error.message}
        </p>
      )}
      {detail.data && <LegalEditor key={`${id}:${detail.data.version}`} doc={detail.data} />}
    </section>
  )
}

type Mark = 'h2' | 'bold' | 'ul' | 'ol'
const MARKS: { id: Mark; label: string; text: React.ReactNode }[] = [
  { id: 'h2', label: 'Intertitre', text: 'T' },
  { id: 'bold', label: 'Gras', text: 'G' },
  { id: 'ul', label: 'Liste', text: <Icon name="list" size={18} /> },
  { id: 'ol', label: 'Liste numérotée', text: '1.' },
]

function LegalEditor({ doc }: { doc: LegalDetail }) {
  const queryClient = useQueryClient()
  const area = useRef<HTMLTextAreaElement>(null)
  const view = useRef<HTMLDivElement>(null)
  const [title, setTitle] = useState(doc.draft?.title ?? doc.title)
  const [body, setBody] = useState(doc.draft?.body ?? doc.body)
  const [show, setShow] = useState<'write' | 'read'>('write')
  const [caret, setCaret] = useState<number | null>(null)
  const [publishing, setPublishing] = useState(false)
  const [history, setHistory] = useState(false)
  const [viewing, setViewing] = useState<LegalVersion | null>(null)
  const chunks = useMemo(() => legalChunks(body), [body])
  const here = caret === null ? -1 : chunkAt(chunks, caret)
  const { onWrite, onRead } = useScrollSync(area, view, chunks)
  const base = doc.draft ?? doc
  const dirty = title !== base.title || body !== base.body
  const changed = title !== doc.title || body !== doc.body
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['legal_admin'] })
  const save = useMutation({ mutationFn: () => saveLegalDraft(doc.id, title, body), onSuccess: refresh })
  const discard = useMutation({
    mutationFn: () => discardLegalDraft(doc.id),
    onSuccess: () => {
      setTitle(doc.title)
      setBody(doc.body)
      return refresh()
    },
  })

  const mark = (m: Mark) => {
    const el = area.current
    if (!el) return
    const [a, b] = [el.selectionStart, el.selectionEnd]
    let next = body
    let caret = b
    if (m === 'bold') {
      const sel = body.slice(a, b) || 'texte'
      next = `${body.slice(0, a)}**${sel}**${body.slice(b)}`
      caret = a + sel.length + 4
    } else {
      const start = body.lastIndexOf('\n', a - 1) + 1
      const end = body.indexOf('\n', b) === -1 ? body.length : body.indexOf('\n', b)
      const lines = body.slice(start, end).split('\n')
      const prefixed = lines.map((l, i) => {
        const bare = l.replace(/^(## |- |\d+\. )/, '')
        return m === 'h2' ? `## ${bare}` : m === 'ul' ? `- ${bare}` : `${i + 1}. ${bare}`
      })
      next = body.slice(0, start) + prefixed.join('\n') + body.slice(end)
      caret = start + prefixed.join('\n').length
    }
    setBody(next)
    requestAnimationFrame(() => {
      el.focus()
      el.setSelectionRange(caret, caret)
    })
  }

  return (
    <>
      <div className="lt-foot">
        <label className="v3-input v3-grow">
          <input aria-label="Titre" value={title} maxLength={120} onChange={(e) => setTitle(e.target.value)} />
        </label>
        {dirty ? <Pill tone="warn">Pas encore enregistré</Pill> : doc.draft ? <Pill tone="warn">Brouillon non publié</Pill> : <Pill tone="ok">En ligne</Pill>}
      </div>
      <div className="lt-switch" role="group" aria-label="Affichage">
        <button type="button" aria-pressed={show === 'write'} onClick={() => setShow('write')}>
          Écrire
        </button>
        <button type="button" aria-pressed={show === 'read'} onClick={() => setShow('read')}>
          Aperçu
        </button>
      </div>
      <div className="lt-pair" data-show={show}>
        <section className="lt-pane" aria-label="Texte à modifier">
          <header role="toolbar" aria-label="Mise en forme">
            {MARKS.map((m) => (
              <button key={m.id} type="button" title={m.label} aria-label={m.label} onClick={() => mark(m.id)}>
                {m.text}
              </button>
            ))}
            <span className="v3-grow" />
            <span className="mm-muted">{body.length.toLocaleString('fr-FR')} caractères</span>
          </header>
          <textarea
            ref={area}
            aria-label="Texte"
            value={body}
            spellCheck
            onChange={(e) => {
              setBody(e.target.value)
              setCaret(e.target.selectionStart)
            }}
            onSelect={(e) => setCaret(e.currentTarget.selectionStart)}
            onScroll={onWrite}
          />
        </section>
        <section className="lt-pane" aria-label="Aperçu">
          <header>
            <b className="v3-grow">Aperçu</b>
            <span className="mm-muted">suit votre texte</span>
          </header>
          <div ref={view} className="lt-view mm-legal__body" tabIndex={0} onScroll={onRead}>
            {chunks.map((c, i) => (
              <div key={i} className={i === here ? 'is-here' : undefined}>
                <LegalBlocks blocks={parseLegal(c.text)} />
              </div>
            ))}
          </div>
        </section>
      </div>
      <details className="v3-hint">
        <summary>Aide à la mise en forme</summary>« ## » en début de ligne : intertitre. « - » ou « 1. » : liste (deux espaces devant pour une sous-liste). **mot** : gras.
        Tableau : lignes commençant par « | ».
      </details>
      {(save.error ?? discard.error) && (
        <p role="alert" className="mm-banner mm-banner--error">
          {(save.error ?? discard.error)!.message}
        </p>
      )}
      <div className="lt-foot">
        <span className="v3-grow v3-hint">
          {doc.draft && `Brouillon enregistré le ${when(doc.draft.updated_at)}${doc.draft.updated_by ? ` par ${doc.draft.updated_by}` : ''}. `}
          Version en ligne : {legalDate(doc.version)}.
        </span>
        {doc.draft && (
          <button
            type="button"
            className="v3-btn"
            disabled={discard.isPending}
            onClick={() => {
              if (window.confirm('Abandonner le brouillon et revenir au texte publié ?')) discard.mutate()
            }}
          >
            Abandonner le brouillon
          </button>
        )}
        <button type="button" className="v3-btn" onClick={() => setHistory(true)}>
          Versions précédentes
        </button>
        <a className="v3-btn" href={LEGAL_PATHS[doc.id]} target="_blank" rel="noreferrer">
          Page publique
        </a>
        <button type="button" className="v3-btn" disabled={!dirty || save.isPending} onClick={() => save.mutate()}>
          {save.isPending ? 'Enregistrement…' : 'Enregistrer le brouillon'}
        </button>
        <button type="button" className="v3-btn v3-btn--primary" disabled={!changed || !body.trim() || title.trim().length < 3} onClick={() => setPublishing(true)}>
          <Icon name="check" size={17} /> Publier…
        </button>
      </div>
      {history && (
        <Drawer wide title="Versions précédentes" onClose={() => setHistory(false)}>
          <ul className="lg-versions">
            {doc.versions.map((v) => (
              <li key={v.id}>
                <span className="lg-versions__main">
                  <b>Version du {legalDate(v.version)}</b>
                  <Pill tone={v.minor ? 'mute' : 'info'}>{v.minor ? 'Correction mineure' : 'Nouvelle version'}</Pill>
                  <span className="v3-hint">
                    {when(v.published_at)}
                    {v.published_by ? `, ${v.published_by}` : ''}
                    {v.note ? `. ${v.note}` : ''}
                  </span>
                </span>
                <button type="button" className="v3-btn v3-btn--sm" onClick={() => setViewing(v)}>
                  Voir
                </button>
              </li>
            ))}
          </ul>
        </Drawer>
      )}
      {publishing && (
        <PublishDialog
          doc={doc}
          onClose={() => setPublishing(false)}
          publish={async (minor, note) => {
            if (dirty) await saveLegalDraft(doc.id, title, body)
            const r = await publishLegal(doc.id, minor, note)
            await refresh()
            await queryClient.invalidateQueries({ queryKey: ['legal_public'] })
            return r
          }}
        />
      )}
      {viewing && <VersionDialog version={viewing} onClose={() => setViewing(null)} />}
    </>
  )
}

function PublishDialog({
  doc,
  onClose,
  publish,
}: {
  doc: LegalDetail
  onClose: () => void
  publish: (minor: boolean, note: string) => Promise<{ version: string; acceptance: boolean }>
}) {
  const [minor, setMinor] = useState(false)
  const [note, setNote] = useState('')
  const m = useMutation({ mutationFn: () => publish(minor, note), onSuccess: onClose })
  const [today] = useState(() => new Date().toLocaleDateString('fr-FR'))
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="legal-publish-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          m.mutate()
        }}
      >
        <h2 id="legal-publish-title">Publier « {doc.title} »</h2>
        <label className="lg-choice">
          <input type="radio" name="kind" checked={!minor} onChange={() => setMinor(false)} />
          <span>
            <b>Nouvelle version</b> (version du {today})
            <span className="v3-hint">
              {doc.requires_acceptance
                ? 'Chaque client devra accepter ce texte à sa prochaine ouverture de l’application.'
                : 'Aucune acceptation demandée aux clients pour ce texte.'}
            </span>
          </span>
        </label>
        <label className="lg-choice">
          <input type="radio" name="kind" checked={minor} onChange={() => setMinor(true)} />
          <span>
            <b>Correction mineure, sans nouvelle acceptation</b>
            <span className="v3-hint">
              Faute de frappe, mise en forme, coordonnée : la version du {legalDate(doc.version)} est gardée.
            </span>
          </span>
        </label>
        <label className="mm-field">
          <span>Note pour l’historique (facultatif)</span>
          <input maxLength={300} value={note} onChange={(e) => setNote(e.target.value)} />
        </label>
        {m.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {m.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Retour
          </button>
          <button type="submit" className="mm-button" disabled={m.isPending}>
            {m.isPending ? 'Publication…' : 'Publier'}
          </button>
        </div>
      </form>
    </div>
  )
}

function VersionDialog({ version, onClose }: { version: LegalVersion; onClose: () => void }) {
  const q = useQuery({ queryKey: ['legal_version', version.id], queryFn: () => getLegalVersion(version.id) })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <div
        className="mm-dialog mm-stack lg-version-dialog"
        role="dialog"
        aria-modal="true"
        aria-label={`Version du ${legalDate(version.version)}`}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="lg-actions">
          <b>
            Version du {legalDate(version.version)}
            {version.minor ? ' · correction mineure' : ''}
          </b>
          <span className="v3-grow" />
          <button type="button" className="v3-iconbtn" aria-label="Fermer" onClick={onClose}>
            <Icon name="x" size={16} />
          </button>
        </div>
        <div className="mm-legal__body lg-render">
          {q.data ? (
            <>
              <h1>{q.data.title}</h1>
              <LegalBlocks blocks={parseLegal(q.data.body)} />
            </>
          ) : (
            <p className="v3-hint">{q.error ? q.error.message : 'Chargement…'}</p>
          )}
        </div>
      </div>
    </div>
  )
}
