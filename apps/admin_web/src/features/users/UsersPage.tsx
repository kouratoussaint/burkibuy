import { Avatar } from '../../ui/ui'
import { roleTone } from '../../ui/format'
import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { useSession } from '../../app/session-context'
import {
  displayName,
  listRoles,
  listUsers,
  PAGE_SIZE,
  setProfileStatus,
  setUserRoles,
  type AdminUser,
  type Role,
} from './api'

/** Écran « Utilisateurs & Rôles » (maquettes 04 et 05, ADM-12). Permission users.manage. */
export function UsersPage() {
  const [searchInput, setSearchInput] = useState('')
  const [search, setSearch] = useState('')
  const [staffOnly, setStaffOnly] = useState(true)
  const [page, setPage] = useState(0)
  const [editing, setEditing] = useState<AdminUser | null>(null)

  // Recherche différée : évite une requête par frappe sur réseau lent.
  useEffect(() => {
    const t = setTimeout(() => {
      setSearch(searchInput.trim())
      setPage(0)
    }, 350)
    return () => clearTimeout(t)
  }, [searchInput])

  const users = useQuery({
    queryKey: ['admin_users', search, staffOnly, page],
    queryFn: () => listUsers({ search, staffOnly, page }),
    placeholderData: keepPreviousData,
  })
  const roles = useQuery({ queryKey: ['roles'], queryFn: listRoles, staleTime: 5 * 60_000 })
  const pages = Math.max(1, Math.ceil((users.data?.total ?? 0) / PAGE_SIZE))

  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Utilisateurs & Rôles</h1>
      </header>

      <div className="mm-tile mm-toolbar">
        <input
          type="search"
          className="mm-input"
          placeholder="Rechercher un utilisateur…"
          aria-label="Rechercher un utilisateur"
          value={searchInput}
          onChange={(e) => setSearchInput(e.target.value)}
        />
        <label className="mm-checkbox">
          <input type="checkbox" checked={staffOnly} onChange={(e) => setStaffOnly(e.target.checked)} />
          Équipe uniquement
        </label>
      </div>

      {users.isError && (
        <p role="alert" className="mm-banner mm-banner--error">
          {users.error.message}
        </p>
      )}

      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Utilisateur</th>
              <th>Rôles</th>
              <th>Statut</th>
              <th aria-label="Actions" />
            </tr>
          </thead>
          <tbody>
            {users.isPending && (
              <tr>
                <td colSpan={4}>Chargement…</td>
              </tr>
            )}
            {users.data?.rows.length === 0 && (
              <tr>
                <td colSpan={4}>Aucun utilisateur ne correspond.</td>
              </tr>
            )}
            {users.data?.rows.map((u) => (
              <tr key={u.user_id}>
                <td>
                  <span className="v3-cell-person">
                    <Avatar name={displayName(u)} size={34} />
                    <span>
                      <strong>{displayName(u)}</strong>
                      <span className="mm-muted mm-block">{u.email}</span>
                    </span>
                  </span>
                </td>
                <td>
                  {u.roles.length === 0 ? (
                    <span className="mm-muted">Client</span>
                  ) : (
                    u.roles.map((code) => (
                      <span key={code} className={`v3-role v3-role--${roleTone(code)}`}>
                        {roles.data?.find((r) => r.code === code)?.name ?? code}
                      </span>
                    ))
                  )}
                </td>
                <td>
                  <span className={u.status === 'active' ? 'mm-badge mm-badge--success' : 'mm-badge mm-badge--error'}>
                    {u.status === 'active' ? 'Actif' : 'Suspendu'}
                  </span>
                </td>
                <td>
                  <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(u)}>
                    Modifier
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <nav className="mm-pagination" aria-label="Pagination">
        <button
          type="button"
          className="mm-button mm-button--ghost"
          disabled={page === 0}
          onClick={() => setPage(page - 1)}
        >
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

      {editing && roles.data && <EditUserDialog user={editing} roles={roles.data} onClose={() => setEditing(null)} />}
    </section>
  )
}

function EditUserDialog({ user, roles, onClose }: { user: AdminUser; roles: Role[]; onClose: () => void }) {
  const queryClient = useQueryClient()
  const { session } = useSession()
  const [selected, setSelected] = useState<Set<string>>(new Set(user.roles))
  const isSelf = session?.user.id === user.user_id

  const saveRoles = useMutation({
    mutationFn: () => setUserRoles(user.user_id, [...selected].sort()),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['admin_users'] })
      await queryClient.invalidateQueries({ queryKey: ['my_permissions'] })
      onClose()
    },
  })
  const toggleStatus = useMutation({
    mutationFn: () => setProfileStatus(user.user_id, user.status === 'active' ? 'suspended' : 'active'),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['admin_users'] })
      onClose()
    },
  })
  const error = saveRoles.error ?? toggleStatus.error

  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <div
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="edit-user-title"
        onClick={(e) => e.stopPropagation()}
      >
        <h2 id="edit-user-title">{displayName(user)}</h2>
        <p className="mm-muted">{user.email}</p>
        <fieldset className="mm-stack">
          <legend>Rôles (cumulables)</legend>
          {roles.map((r) => (
            <label key={r.code} className="mm-checkbox">
              <input
                type="checkbox"
                checked={selected.has(r.code)}
                onChange={(e) => {
                  const next = new Set(selected)
                  if (e.target.checked) next.add(r.code)
                  else next.delete(r.code)
                  setSelected(next)
                }}
              />
              <span>
                <strong>{r.name}</strong>
                {r.description && <span className="mm-muted"> — {r.description}</span>}
              </span>
            </label>
          ))}
        </fieldset>
        {error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          {!isSelf && (
            <button
              type="button"
              className="mm-button mm-button--danger"
              disabled={toggleStatus.isPending}
              onClick={() => toggleStatus.mutate()}
            >
              {user.status === 'active' ? 'Suspendre le compte' : 'Réactiver le compte'}
            </button>
          )}
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="button" className="mm-button" disabled={saveRoles.isPending} onClick={() => saveRoles.mutate()}>
            {saveRoles.isPending ? 'Enregistrement…' : 'Enregistrer'}
          </button>
        </div>
      </div>
    </div>
  )
}
