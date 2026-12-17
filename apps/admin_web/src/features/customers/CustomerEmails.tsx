import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Icon } from '../../ui/Icon'
import { emailStatus, getCustomerEmails, setCustomerEmail } from '../settings/clientEmailApi'

const at = (v: string) =>
  new Date(v).toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })

/** Fiche client › E-mails : adresse, choix du client, e-mails envoyés (D96, maquette EC-W-Client). */
export function CustomerEmails({ userId }: { userId: string }) {
  const queryClient = useQueryClient()
  const key = ['customer-emails', userId]
  const q = useQuery({ queryKey: key, queryFn: () => getCustomerEmails(userId) })
  const [editing, setEditing] = useState<string | null>(null)
  const save = useMutation({
    mutationFn: (email: string) => setCustomerEmail(userId, email),
    onSuccess: async () => {
      setEditing(null)
      await queryClient.invalidateQueries({ queryKey: key })
    },
  })

  if (q.isError) return <p className="mm-muted">{q.error.message}</p>
  const d = q.data
  if (!d) return null
  if (!d.email && d.items.length === 0 && !d.can_edit) return null

  return (
    <section className="mm-stack" aria-label="E-mails">
      <div className="me-head">
        <h3 className="fi-h">
          <Icon name="msg" size={16} /> E-mails
        </h3>
        {d.can_edit && editing === null && (
          <button type="button" className="me-link" onClick={() => setEditing(d.email ?? '')}>
            {d.email ? 'Modifier l’adresse' : 'Ajouter une adresse'}
          </button>
        )}
      </div>
      {editing !== null ? (
        <div className="mm-row">
          <label className="mm-field">
            <span>E-mail du client (facultatif)</span>
            <input className="mm-input" type="email" value={editing} onChange={(e) => setEditing(e.target.value)} />
          </label>
          <div className="mm-row">
            <button type="button" className="mm-button" disabled={save.isPending} onClick={() => save.mutate(editing)}>
              Enregistrer
            </button>
            <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(null)}>
              Annuler
            </button>
          </div>
        </div>
      ) : (
        <p className="ec-legend">
          {d.email ? (
            <>
              {d.email}{' '}
              <span className="ec-pill ec-pill--ok">{d.source === 'compte' ? 'compte' : 'donnée par le client'}</span>
            </>
          ) : (
            <span className="mm-muted">Pas d’adresse e-mail.</span>
          )}
          {d.email && (
            <>
              {' '}
              · Commandes : <b>{d.orders ? 'oui' : 'non'}</b> · Promotions : <b>{d.promotions ? 'oui' : 'non'}</b>
            </>
          )}
        </p>
      )}
      {save.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      {d.items.length > 0 && (
        <table className="ec-mails">
          <thead>
            <tr>
              <th>Date</th>
              <th>Objet</th>
              <th style={{ textAlign: 'right' }}>État</th>
            </tr>
          </thead>
          <tbody>
            {d.items.map((i) => {
              const st = emailStatus(i)
              return (
                <tr key={i.id}>
                  <td className="mm-muted">{at(i.sent_at ?? i.created_at)}</td>
                  <td>{i.subject ?? i.label}</td>
                  <td>
                    <span className={`ec-pill ec-pill--${st.tone}`}>{st.text}</span>
                  </td>
                </tr>
              )
            })}
          </tbody>
        </table>
      )}
      <p className="mm-muted">
        L’équipe ne peut pas activer les promotions à la place du client : c’est son choix (Profil › Notifications ou
        lien des e-mails).
      </p>
    </section>
  )
}
