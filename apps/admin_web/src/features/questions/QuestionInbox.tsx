import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { dateTime } from '../../ui/format'
import { publicUrl } from '../catalog/api'
import { answerQuestion, getInbox, type InboxQuestion, type QuestionFilter, reportQuestion, setQuestionVisible } from './questionsApi'
import './questions.css'

const TABS: [QuestionFilter, string][] = [
  ['todo', 'À répondre'],
  ['answered', 'Répondues'],
]
const TEAM_TABS: [QuestionFilter, string][] = [...TABS, ['reported', 'Signalées'], ['hidden', 'Masquées'], ['all', 'Toutes']]
type Doing = { id: string; what: 'answer' | 'report' | 'hide'; text: string }

/** Questions à traiter : celles du vendeur, ou celles de l'équipe (articles de BurkiBuy, signalements). */
export function QuestionInbox({ team }: { team: boolean }) {
  const client = useQueryClient()
  const [filter, setFilter] = useState<QuestionFilter>('todo')
  const [doing, setDoing] = useState<Doing | null>(null)
  const [done, setDone] = useState<string | null>(null)
  const q = useQuery({ queryKey: ['questions', team, filter], queryFn: () => getInbox(team, filter), placeholderData: (x) => x })
  const act = useMutation({
    mutationFn: async (v: { run: () => Promise<unknown>; done: string }) => {
      await v.run()
      return v.done
    },
    onSuccess: async (text) => {
      setDoing(null)
      setDone(text)
      await client.invalidateQueries({ queryKey: ['questions'] })
    },
  })
  const open = (d: Doing) => {
    act.reset()
    setDone(null)
    setDoing(d)
  }
  return (
    <div className="qa">
      <div className="qa-tabs" role="group" aria-label="Questions">
        {(team ? TEAM_TABS : TABS).map(([id, label]) => (
          <button key={id} type="button" aria-pressed={id === filter} onClick={() => setFilter(id)}>
            {label} <b>{q.data?.counts[id] ?? 0}</b>
          </button>
        ))}
      </div>
      {done && <p role="status">{done}</p>}
      {(q.error ?? act.error) && (
        <p className="qa-error" role="alert">
          {(q.error ?? act.error)!.message}
        </p>
      )}
      {q.data?.items.length === 0 && <p className="qa-muted">{filter === 'todo' ? 'Aucune question en attente.' : 'Aucune question ici.'}</p>}
      {q.data?.items.map((x) => (
        <Row key={x.id} x={x} team={team} doing={doing?.id === x.id ? doing : null} busy={act.isPending} open={open} set={setDoing} run={(run, text) => act.mutate({ run, done: text })} />
      ))}
    </div>
  )
}

function Row({
  x,
  team,
  doing,
  busy,
  open,
  set,
  run,
}: {
  x: InboxQuestion
  team: boolean
  doing: Doing | null
  busy: boolean
  open: (d: Doing) => void
  set: (d: Doing | null) => void
  run: (f: () => Promise<unknown>, done: string) => void
}) {
  const hidden = x.status === 'hidden'
  const text = doing?.text.trim() ?? ''
  return (
    <article className="qa-card">
      <header>
        {x.thumb ? <img src={publicUrl(x.thumb)} alt="" width={44} height={44} loading="lazy" /> : <i />}
        <span>
          <b>{x.product}</b>
          {team && <small>{x.shop}</small>}
        </span>
        {hidden ? <em>Masquée</em> : x.reported_at && <em>Signalée</em>}
      </header>
      <p className="qa-q">{x.question}</p>
      <small className="qa-muted">
        {x.author}, {dateTime(x.created_at)}
      </small>
      {x.answer && doing?.what !== 'answer' && (
        <div className="qa-a">
          <b>{x.answer_by}</b>
          <p>{x.answer}</p>
          {x.answered_at && <small>{dateTime(x.answered_at)}</small>}
        </div>
      )}
      {hidden && x.hidden_reason && <small className="qa-muted">Motif : {x.hidden_reason}</small>}
      {doing?.what === 'report' ? (
        <p>L’équipe BurkiBuy vérifie la question et la masque si elle est déplacée.</p>
      ) : (
        doing && (
          <label>
            {doing.what === 'answer' ? 'Votre réponse, visible de tous. Les numéros et les liens sont masqués.' : 'Motif'}
            <textarea rows={doing.what === 'answer' ? 5 : 2} maxLength={doing.what === 'answer' ? 500 : 200} value={doing.text} onChange={(e) => set({ ...doing, text: e.target.value })} />
          </label>
        )
      )}
      <div className="qa-acts">
        {doing ? (
          <>
            <button type="button" onClick={() => set(null)}>
              Annuler
            </button>
            {doing.what === 'answer' && x.answer && (
              <button type="button" disabled={busy} onClick={() => run(() => answerQuestion(x.id, ''), 'Réponse retirée.')}>
                Retirer la réponse
              </button>
            )}
            <button
              type="button"
              className="is-main"
              disabled={busy || (doing.what !== 'report' && !text)}
              onClick={() =>
                doing.what === 'answer'
                  ? run(() => answerQuestion(x.id, text), 'Réponse en ligne.')
                  : doing.what === 'report'
                    ? run(() => reportQuestion(x.id), 'Question signalée à l’équipe.')
                    : run(() => setQuestionVisible(x.id, false, text), 'Question masquée.')
              }
            >
              {doing.what === 'answer' ? 'Publier la réponse' : doing.what === 'report' ? 'Signaler la question' : 'Masquer la question'}
            </button>
          </>
        ) : (
          <>
            {team ? (
              hidden ? (
                <button type="button" disabled={busy} onClick={() => run(() => setQuestionVisible(x.id, true), 'Question remise en ligne.')}>
                  Remettre en ligne
                </button>
              ) : (
                <button type="button" onClick={() => open({ id: x.id, what: 'hide', text: '' })}>
                  Masquer
                </button>
              )
            ) : x.reported_at ? (
              <small className="qa-muted">Signalée à l’équipe</small>
            ) : (
              <button type="button" onClick={() => open({ id: x.id, what: 'report', text: '' })}>
                Signaler
              </button>
            )}
            {!hidden && (
              <button type="button" className="is-main" onClick={() => open({ id: x.id, what: 'answer', text: x.answer ?? '' })}>
                {x.answer ? 'Modifier la réponse' : 'Répondre'}
              </button>
            )}
          </>
        )}
      </div>
    </article>
  )
}
