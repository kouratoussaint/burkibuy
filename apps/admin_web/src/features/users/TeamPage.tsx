import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { type FormEvent, useState } from 'react'
import { useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { dateTime } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { Avatar, Card, Pill } from '../../ui/ui'
import { type AdminUser, displayName, listUsers, PAGE_SIZE, setProfileStatus, setUserRoles } from './api'
import { RightsTab } from './RightsTab'
import {
  cancelInvitation,
  canGrant,
  fetchInvitations,
  fetchTeamRoles,
  type Invitation,
  inviteMember,
  type TeamRole,
  type TeamRoles,
} from './teamApi'

/** Équipe et rôles (maquettes V1-W-Equipe et V1-W-Droits validées le 25/12/2026). */
export function TeamPage() {
  const { permissions } = useSession()
  const [params, setParams] = useSearchParams()
  const people = permissions.has('users.manage')
  const rights = permissions.has('roles.manage')
  const roles = useQuery({ queryKey: ['team', 'roles'], queryFn: fetchTeamRoles, enabled: people || rights })
  if (!people && !rights) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande le droit « Équipe » ou « Rôles et droits ».
      </p>
    )
  }
  const tab = !people || params.get('onglet') === 'droits' ? 'droits' : 'personnes'
  return (
    <div className="v3-page">
      <div className="v3-tabs tm-tabs" role="tablist" aria-label="Équipe et rôles">
        {people && (
          <button
            type="button"
            role="tab"
            aria-selected={tab === 'personnes'}
            className={`v3-tab${tab === 'personnes' ? ' is-on' : ''}`}
            onClick={() => setParams({}, { replace: true })}
          >
            Personnes
          </button>
        )}
        <button
          type="button"
          role="tab"
          aria-selected={tab === 'droits'}
          className={`v3-tab${tab === 'droits' ? ' is-on' : ''}`}
          onClick={() => setParams({ onglet: 'droits' }, { replace: true })}
        >
          Rôles et droits
        </button>
      </div>
      {roles.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {roles.error.message}
        </p>
      )}
      {roles.isPending && <p>Chargement…</p>}
      {roles.data && (tab === 'droits' ? <RightsTab data={roles.data} /> : <PeopleTab data={roles.data} />)}
    </div>
  )
}

/** Ce qui est arrivé à l'e-mail d'invitation (rien quand l'envoi par e-mail est coupé). */
const mailLabel: Record<string, string> = {
  sent: 'E-mail envoyé',
  pending: 'E-mail en cours d’envoi',
  failed: 'E-mail non envoyé : prévenez la personne',
}

const roleNames = (data: TeamRoles, codes: string[]) =>
  codes.map((c) => data.roles.find((r) => r.code === c)?.name ?? c).join(', ')

function PeopleTab({ data }: { data: TeamRoles }) {
  const queryClient = useQueryClient()
  const [page, setPage] = useState(0)
  const [editing, setEditing] = useState<AdminUser | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const users = useQuery({
    queryKey: ['team', 'people', page],
    queryFn: () => listUsers({ search: '', staffOnly: true, page }),
  })
  const invitations = useQuery({ queryKey: ['team', 'invitations'], queryFn: fetchInvitations })
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['team'] })
  const cancel = useMutation({
    mutationFn: (i: Invitation) => cancelInvitation(i.id),
    onSuccess: (_, i) => {
      setMessage(`Invitation de ${i.email} annulée.`)
      return refresh()
    },
  })
  const again = useMutation({
    mutationFn: (i: Invitation) => inviteMember(i.email, i.roles),
    onSuccess: (_, i) => {
      setMessage(`Nouvelle invitation pour ${i.email}.`)
      return refresh()
    },
  })
  const error = users.error ?? invitations.error ?? cancel.error ?? again.error
  const pages = Math.max(1, Math.ceil((users.data?.total ?? 0) / PAGE_SIZE))
  return (
    <>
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
      <div className="tm-grid">
        <Card className="sh-list tm-list">
          <table className="mm-table">
            <thead>
              <tr>
                <th>Personne</th>
                <th>Rôles</th>
                <th>État</th>
                <th aria-label="Actions" />
              </tr>
            </thead>
            <tbody>
              {users.isPending && (
                <tr>
                  <td colSpan={4}>Chargement…</td>
                </tr>
              )}
              {page === 0 &&
                invitations.data?.map((i) => (
                  <tr key={i.id}>
                    <td>
                      <span className="v3-cell-person">
                        <Avatar name={i.email} size={38} />
                        <span>
                          <strong>{i.email}</strong>
                          <span className="mm-muted mm-block">Invitation du {dateTime(i.created_at)}</span>
                          {mailLabel[i.email_status ?? ''] && <span className="mm-muted mm-block">{mailLabel[i.email_status ?? '']}</span>}
                        </span>
                      </span>
                    </td>
                    <td>{roleNames(data, i.roles)}</td>
                    <td>
                      {i.expired ? <Pill tone="mute">Invitation expirée</Pill> : <Pill tone="warn">Invitation envoyée</Pill>}
                    </td>
                    <td>
                      <span className="tm-actions">
                        {i.expired && (
                          <button type="button" className="v3-link" disabled={again.isPending} onClick={() => again.mutate(i)}>
                            Renvoyer
                          </button>
                        )}
                        <button
                          type="button"
                          className="v3-link"
                          disabled={cancel.isPending}
                          aria-label={`Annuler l’invitation de ${i.email}`}
                          onClick={() => cancel.mutate(i)}
                        >
                          Annuler
                        </button>
                      </span>
                    </td>
                  </tr>
                ))}
              {users.data?.rows.map((u) => (
                <tr key={u.user_id}>
                  <td>
                    <span className="v3-cell-person">
                      <Avatar name={displayName(u)} size={38} />
                      <span>
                        <strong>{displayName(u)}</strong>
                        <span className="mm-muted mm-block">{u.email}</span>
                      </span>
                    </span>
                  </td>
                  <td>{roleNames(data, u.roles)}</td>
                  <td>{u.status === 'active' ? <Pill tone="ok">Actif</Pill> : <Pill tone="bad">Suspendu</Pill>}</td>
                  <td>
                    <span className="tm-actions">
                      <button
                        type="button"
                        className="v3-link"
                        aria-label={`Modifier ${displayName(u)}`}
                        onClick={() => setEditing(u)}
                      >
                        Modifier
                      </button>
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {pages > 1 && (
            <nav className="mm-pagination" aria-label="Pagination">
              <button type="button" className="mm-button mm-button--ghost" disabled={page === 0} onClick={() => setPage(page - 1)}>
                Précédent
              </button>
              <span>
                Page {page + 1} / {pages}
              </span>
              <button
                type="button"
                className="mm-button mm-button--ghost"
                disabled={page + 1 >= pages}
                onClick={() => setPage(page + 1)}
              >
                Suivant
              </button>
            </nav>
          )}
        </Card>
        <InviteCard
          data={data}
          onSent={(email) => {
            setMessage(`Invitation enregistrée pour ${email}. Elle l’accepte dans l’application, page Compte.`)
            void refresh()
          }}
        />
      </div>
      {editing && (
        <EditDialog
          user={editing}
          data={data}
          onClose={(saved) => {
            setEditing(null)
            if (saved) {
              setMessage(saved)
              void refresh()
              void queryClient.invalidateQueries({ queryKey: ['my_permissions'] })
            }
          }}
        />
      )}
    </>
  )
}

function RoleChecks({
  data,
  selected,
  onChange,
}: {
  data: TeamRoles
  selected: Set<string>
  onChange: (next: Set<string>) => void
}) {
  const shown = data.roles.filter((r) => r.active || selected.has(r.code))
  const toggle = (r: TeamRole, on: boolean) => {
    const next = new Set(selected)
    if (on) next.add(r.code)
    else next.delete(r.code)
    onChange(next)
  }
  return (
    <fieldset className="tm-group">
      <legend>Rôles</legend>
      {shown.map((r) => {
        const allowed = canGrant(data, r)
        return (
          <label
            key={r.code}
            className={`mm-checkbox${allowed ? '' : ' is-off'}`}
            title={allowed ? (r.description ?? undefined) : 'Ce rôle a des droits que vous n’avez pas.'}
          >
            <input
              type="checkbox"
              checked={selected.has(r.code)}
              disabled={!allowed}
              onChange={(e) => toggle(r, e.target.checked)}
            />
            <span>{r.name}</span>
          </label>
        )
      })}
    </fieldset>
  )
}

function InviteCard({ data, onSent }: { data: TeamRoles; onSent: (email: string) => void }) {
  const [email, setEmail] = useState('')
  const [roles, setRoles] = useState<Set<string>>(new Set())
  const invite = useMutation({
    mutationFn: () => inviteMember(email.trim(), [...roles].sort()),
    onSuccess: () => {
      onSent(email.trim())
      setEmail('')
      setRoles(new Set())
    },
  })
  const submit = (e: FormEvent) => {
    e.preventDefault()
    invite.mutate()
  }
  return (
    <Card className="sh-panel">
      <h2>Inviter une personne</h2>
      <form className="sh-panel" onSubmit={submit}>
        <label className="v3-field">
          <span className="v3-field__label">Adresse e-mail</span>
          <input
            type="email"
            className="mm-input"
            placeholder="nom@exemple.bf"
            required
            value={email}
            onChange={(e) => setEmail(e.target.value)}
          />
        </label>
        <RoleChecks data={data} selected={roles} onChange={setRoles} />
        {invite.isError && (
          <p className="mm-banner mm-banner--error" role="alert">
            {invite.error.message}
          </p>
        )}
        <button
          type="submit"
          className="v3-btn v3-btn--primary"
          disabled={invite.isPending || roles.size === 0 || email.trim() === ''}
        >
          Envoyer l’invitation
        </button>
      </form>
      <p className="mm-muted">
        La personne accepte dans l’application, avec un compte à cette adresse. L’invitation dure {data.invitation_days} jour
        {data.invitation_days > 1 ? 's' : ''} (réglable). Prévenez-la : aucun e-mail ne part pour l’instant.
      </p>
    </Card>
  )
}

function EditDialog({ user, data, onClose }: { user: AdminUser; data: TeamRoles; onClose: (saved?: string) => void }) {
  const { session, permissions } = useSession()
  const [selected, setSelected] = useState<Set<string>>(new Set(user.roles))
  const isSelf = session?.user.id === user.user_id
  const name = displayName(user)
  const save = useMutation({
    mutationFn: () => setUserRoles(user.user_id, [...selected].sort()),
    onSuccess: () => onClose(selected.size === 0 ? `${name} ne fait plus partie de l’équipe.` : `Rôles de ${name} enregistrés.`),
  })
  const status = useMutation({
    mutationFn: () => setProfileStatus(user.user_id, user.status === 'active' ? 'suspended' : 'active'),
    onSuccess: () => onClose(user.status === 'active' ? `Compte de ${name} suspendu.` : `Compte de ${name} réactivé.`),
  })
  const error = save.error ?? status.error
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={() => onClose()}>
      <div
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="edit-user-title"
        onClick={(e) => e.stopPropagation()}
      >
        <h2 id="edit-user-title">{name}</h2>
        <p className="mm-muted">{user.email}</p>
        <RoleChecks data={data} selected={selected} onChange={setSelected} />
        {selected.size === 0 && (
          <p className="sh-alert">
            <Icon name="shield" />
            Sans rôle, cette personne quitte l’équipe. Son compte client reste ouvert.
          </p>
        )}
        {error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          {!isSelf && permissions.has('customers.manage') && (
            <button type="button" className="v3-btn sh-danger" disabled={status.isPending} onClick={() => status.mutate()}>
              {user.status === 'active' ? 'Suspendre le compte' : 'Réactiver le compte'}
            </button>
          )}
          <span className="mm-spacer" />
          <button type="button" className="v3-btn" onClick={() => onClose()}>
            Annuler
          </button>
          <button type="button" className="v3-btn v3-btn--primary" disabled={save.isPending} onClick={() => save.mutate()}>
            Enregistrer
          </button>
        </div>
      </div>
    </div>
  )
}
