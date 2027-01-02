import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { askQuestion, deleteQuestion, getQuestions, type Question } from '../features/questions/questionsApi'
import '../features/questions/questions.css'
import { useSite } from './context'
import { dateTime, plural } from './format'
import { Dialog, Notice } from './parts'

/** Questions sur un article et réponses de la boutique (maquette QA-1). */
export function ProductQuestions({ id, mine }: { id: string; mine: boolean }) {
  const { needAccount, notify, session } = useSite()
  const client = useQueryClient()
  const [all, setAll] = useState(false)
  const [text, setText] = useState<string | null>(null)
  const key = ['site', 'questions', id]
  const q = useQuery({ queryKey: [...key, all, session?.user.id], queryFn: () => getQuestions(id, all ? 50 : 3), placeholderData: (x) => x })
  const refresh = () => client.invalidateQueries({ queryKey: key })
  const ask = useMutation({
    mutationFn: (t: string) => askQuestion(id, t),
    onSuccess: async () => {
      setText(null)
      notify('Question envoyée. Vous serez prévenu de la réponse.')
      await refresh()
    },
  })
  const remove = useMutation({ mutationFn: deleteQuestion, onSettled: refresh })
  const d = q.data
  if (!d?.enabled || (mine && d.count === 0)) return null
  const item = (x: Question, waiting = false) => (
    <div key={x.id} className="qa-item">
      <b className="qa-q">{x.question}</b>
      <small className="qa-muted">{waiting ? 'En attente de réponse, vous seul la voyez.' : `${x.author}, ${dateTime(x.created_at)}`}</small>
      {waiting && (
        <button type="button" className="s-textbtn" disabled={remove.isPending} onClick={() => remove.mutate(x.id)}>
          Supprimer ma question
        </button>
      )}
      {x.answer && (
        <div className="qa-a">
          <b>{x.answer_by}</b>
          <p>{x.answer}</p>
          {x.answered_at && <small className="qa-muted">{dateTime(x.answered_at)}</small>}
        </div>
      )}
    </div>
  )
  return (
    <section className="s-box" id="questions">
      <h2 className="s-h3">Questions{d.count > 0 && ` (${d.count})`}</h2>
      {d.count === 0 && d.mine.length === 0 && <p className="s-muted">Une précision à demander ? La boutique vous répond ici.</p>}
      {d.mine.map((x) => item(x, true))}
      {d.items.map((x) => item(x))}
      <div className="s-actions">
        {!all && d.count > d.items.length && (
          <button type="button" className="s-btn s-btn--soft" onClick={() => setAll(true)}>
            Voir les {plural(d.count, 'question')}
          </button>
        )}
        {!mine && (
          <button
            type="button"
            className="s-btn s-btn--line"
            onClick={() => {
              if (needAccount('Connectez-vous pour poser votre question et recevoir la réponse.')) setText('')
            }}
          >
            Poser une question
          </button>
        )}
      </div>
      {text != null && (
        <Dialog title="Votre question" onClose={() => setText(null)}>
          <form
            className="s-stack"
            onSubmit={(e) => {
              e.preventDefault()
              ask.mutate(text.trim())
            }}
          >
            <label className="s-field">
              Question
              <textarea rows={5} maxLength={300} placeholder="Ex. Est-ce que la taille 42 est disponible ?" value={text} onChange={(e) => setText(e.target.value)} />
            </label>
            <small className="s-muted">Tout le monde verra la question et la réponse. Les numéros et les liens sont masqués.</small>
            {ask.isError && <Notice>{ask.error.message}</Notice>}
            <button type="submit" className="s-btn" disabled={ask.isPending || text.trim().length < 3}>
              Envoyer
            </button>
          </form>
        </Dialog>
      )}
    </section>
  )
}
