import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Icon } from '../../ui/Icon'
import { deleteCustomerNote, getCustomerNotes, saveCustomerNote } from './notesApi'

const at = (v: string) =>
  new Date(v).toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })
const initials = (n: string) =>
  n
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((w) => w[0]?.toUpperCase())
    .join('')

/** Fiche client › Notes de l'équipe (C14, maquette P2A-W-Client validée le 17/12/2026). */
export function CustomerNotes({ userId }: { userId: string }) {
  const queryClient = useQueryClient()
  const key = ['customer-notes', userId]
  const q = useQuery({ queryKey: key, queryFn: () => getCustomerNotes(userId) })
  const [draft, setDraft] = useState('')
  const [editing, setEditing] = useState<{ id: string; body: string } | null>(null)
  const refresh = async () => {
    await queryClient.invalidateQueries({ queryKey: key })
    await queryClient.invalidateQueries({ queryKey: ['customer', userId] })
  }
  const add = useMutation({
    mutationFn: () => saveCustomerNote(userId, draft),
    onSuccess: async () => {
      setDraft('')
      await refresh()
    },
  })
  const edit = useMutation({
    mutationFn: (e: { id: string; body: string }) => saveCustomerNote(userId, e.body, e.id),
    onSuccess: async () => {
      setEditing(null)
      await refresh()
    },
  })
  const remove = useMutation({ mutationFn: (id: string) => deleteCustomerNote(id), onSuccess: refresh })
  const error = add.error ?? edit.error ?? remove.error

  if (q.isError) return <p className="mm-muted">{q.error.message}</p>
  const d = q.data
  if (!d) return null
  return (
    <section className="cn-card mm-stack" aria-label="Notes de l’équipe">
      <div className="me-head">
        <h3 className="fi-h">
          <Icon name="doc" size={16} /> Notes de l’équipe
        </h3>
        <span className="ec-pill">{d.items.length}</span>
      </div>
      <p className="cn-private">
        <Icon name="lock" size={14} /> Visible de l’équipe seulement, jamais par le client.
      </p>
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      <ul className="cn-list">
        {d.items.map((n) => (
          <li key={n.id} className="cn-note">
            <span className="cn-avatar" aria-hidden="true">
              {initials(n.author)}
            </span>
            <div className="cn-body">
              <div className="cn-meta">
                <b>{n.author}</b>
                <span className="mm-muted">
                  {n.role ? `${n.role} · ` : ''}
                  {at(n.created_at)}
                  {n.updated_at !== n.created_at ? ' · modifiée' : ''}
                </span>
                {n.can_edit && editing?.id !== n.id && (
                  <span className="cn-actions">
                    <button type="button" className="me-link" onClick={() => setEditing({ id: n.id, body: n.body })}>
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="me-link cn-danger"
                      disabled={remove.isPending}
                      onClick={() => {
                        if (window.confirm('Supprimer cette note ?')) remove.mutate(n.id)
                      }}
                    >
                      Supprimer
                    </button>
                  </span>
                )}
              </div>
              {editing?.id === n.id ? (
                <div className="mm-stack">
                  <textarea
                    className="mm-input"
                    rows={3}
                    maxLength={500}
                    aria-label="Modifier la note"
                    value={editing.body}
                    onChange={(e) => setEditing({ id: n.id, body: e.target.value })}
                  />
                  <div className="mm-row">
                    <button
                      type="button"
                      className="mm-button"
                      disabled={edit.isPending || !editing.body.trim()}
                      onClick={() => edit.mutate(editing)}
                    >
                      Enregistrer
                    </button>
                    <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(null)}>
                      Annuler
                    </button>
                  </div>
                </div>
              ) : (
                <p className="cn-text">{n.body}</p>
              )}
            </div>
          </li>
        ))}
      </ul>
      {d.can_add && (
        <div className="mm-stack">
          <textarea
            className="mm-input"
            rows={3}
            maxLength={500}
            aria-label="Nouvelle note"
            placeholder="Ajouter une note (préférence, incident, arrangement)…"
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
          />
          <div className="cn-foot">
            <span className="mm-muted">{draft.length} / 500</span>
            <button
              type="button"
              className="mm-button"
              disabled={add.isPending || !draft.trim()}
              onClick={() => add.mutate()}
            >
              <Icon name="plus" size={16} /> Ajouter la note
            </button>
          </div>
        </div>
      )}
    </section>
  )
}
