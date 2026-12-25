import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Icon } from '../../ui/Icon'
import { Card, Pill } from '../../ui/ui'
import { otherRights, RIGHT_GROUPS, saveRights, saveRole, type TeamRole, type TeamRoles } from './teamApi'

/** Rôles et droits (maquette V1-W-Droits) : un rôle à gauche, ses droits à droite. */
export function RightsTab({ data }: { data: TeamRoles }) {
  const queryClient = useQueryClient()
  const [code, setCode] = useState<string | null>(null)
  // Changements pas encore enregistrés, gardés quand on passe d'un rôle à l'autre.
  const [drafts, setDrafts] = useState<Record<string, Set<string>>>({})
  const [dialog, setDialog] = useState<TeamRole | 'new' | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const role = data.roles.find((r) => r.code === code) ?? data.roles.find((r) => !r.locked) ?? data.roles[0]
  const refresh = async () => {
    await queryClient.invalidateQueries({ queryKey: ['team'] })
    await queryClient.invalidateQueries({ queryKey: ['my_permissions'] })
  }
  const save = useMutation({
    mutationFn: (v: { role: TeamRole; rights: string[] }) => saveRights(v.role.code, v.rights),
    onSuccess: async (_, v) => {
      setMessage(`Droits de « ${v.role.name} » enregistrés.`)
      await refresh()
      setDrafts(({ [v.role.code]: _done, ...rest }) => rest)
    },
  })
  if (!role) return null
  const draft = drafts[role.code]
  const rights = draft ?? new Set(role.permissions)
  const others = otherRights(data)
  const mine = new Map(data.permissions.map((p) => [p.code, p.mine]))

  const toggle = (right: string, on: boolean) => {
    const next = new Set(rights)
    if (on) next.add(right)
    else next.delete(right)
    const same = next.size === role.permissions.length && role.permissions.every((p) => next.has(p))
    setMessage(null)
    setDrafts(({ [role.code]: _old, ...rest }) => (same ? rest : { ...rest, [role.code]: next }))
  }
  const check = ([right, label]: [string, string]) => {
    const editable = data.can_edit && !role.locked && mine.get(right) === true
    return (
      <label key={right} className={`mm-checkbox${editable ? '' : ' is-off'}`}>
        <input
          type="checkbox"
          checked={role.locked || rights.has(right)}
          disabled={!editable}
          onChange={(e) => toggle(right, e.target.checked)}
        />
        <span>{label}</span>
      </label>
    )
  }
  return (
    <>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {save.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      <div className="tm-grid tm-grid--rights">
        <Card className="tm-roles">
          {data.roles.map((r) => (
            <button
              key={r.code}
              type="button"
              className={`tm-role${r.code === role.code ? ' is-on' : ''}`}
              aria-pressed={r.code === role.code}
              onClick={() => setCode(r.code)}
            >
              <span className="v3-grow">{r.name}</span>
              {drafts[r.code] ? <Pill tone="warn">Modifié</Pill> : <small>{r.active ? `${r.members} pers.` : 'Désactivé'}</small>}
            </button>
          ))}
          {data.can_edit && (
            <div className="tm-roles__foot">
              <button type="button" className="v3-btn" onClick={() => setDialog('new')}>
                <Icon name="plus" size={18} />
                Nouveau rôle
              </button>
            </div>
          )}
        </Card>
        <Card className="sh-panel">
          <div className="v3-row">
            <div className="v3-grow">
              <h2>{role.name}</h2>
              {role.description && <p className="mm-muted">{role.description}</p>}
            </div>
            {data.can_edit && !role.locked && (
              <button type="button" className="v3-btn" onClick={() => setDialog(role)}>
                Renommer
              </button>
            )}
          </div>
          <div className="tm-rights">
            {RIGHT_GROUPS.map((g) => (
              <fieldset key={g.title} className="tm-group">
                <legend>{g.title}</legend>
                {g.rights.map(check)}
              </fieldset>
            ))}
          </div>
          {others.length > 0 && (
            <details className="tm-more">
              <summary>Autres droits : tarifs, notifications, exports, fabrication ({others.length})</summary>
              <div className="tm-group">{others.map(check)}</div>
            </details>
          )}
          <div className="tm-foot">
            <p>
              {role.locked
                ? 'L’Administrateur a tous les droits. Ce rôle ne se modifie pas.'
                : data.can_edit
                  ? 'Vous ne pouvez donner que des droits que vous avez. L’Administrateur les a tous.'
                  : 'Changer les droits demande le droit « Rôles et droits ».'}
            </p>
            {data.can_edit && !role.locked && (
              <button
                type="button"
                className="v3-btn v3-btn--primary"
                disabled={!draft || save.isPending}
                onClick={() => draft && save.mutate({ role, rights: [...draft].sort() })}
              >
                Enregistrer les droits
              </button>
            )}
          </div>
        </Card>
      </div>
      {dialog && (
        <RoleDialog
          role={dialog === 'new' ? null : dialog}
          onClose={() => setDialog(null)}
          onSaved={(saved, name) => {
            setDialog(null)
            setCode(saved)
            setMessage(dialog === 'new' ? `Rôle « ${name} » créé. Cochez ses droits.` : `Rôle « ${name} » enregistré.`)
            void refresh()
          }}
        />
      )}
    </>
  )
}

function RoleDialog({
  role,
  onClose,
  onSaved,
}: {
  role: TeamRole | null
  onClose: () => void
  onSaved: (code: string, name: string) => void
}) {
  const [name, setName] = useState(role?.name ?? '')
  const [description, setDescription] = useState(role?.description ?? '')
  const [active, setActive] = useState(role?.active ?? true)
  const save = useMutation({
    mutationFn: () => saveRole({ code: role?.code ?? null, name: name.trim(), description, active }),
    onSuccess: (code) => onSaved(code, name.trim()),
  })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="role-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          save.mutate()
        }}
      >
        <h2 id="role-title">{role ? 'Renommer le rôle' : 'Nouveau rôle'}</h2>
        <label className="v3-field">
          <span className="v3-field__label">Nom</span>
          <input className="mm-input" minLength={2} maxLength={40} required value={name} onChange={(e) => setName(e.target.value)} />
        </label>
        <label className="v3-field">
          <span className="v3-field__label">Description (facultatif)</span>
          <input className="mm-input" maxLength={200} value={description} onChange={(e) => setDescription(e.target.value)} />
        </label>
        {role && (
          <label className="mm-checkbox">
            <input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} />
            <span>Rôle actif : il peut être donné à une personne</span>
          </label>
        )}
        {save.isError && (
          <p className="mm-banner mm-banner--error" role="alert">
            {save.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="v3-btn" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="v3-btn v3-btn--primary" disabled={save.isPending || name.trim().length < 2}>
            {role ? 'Enregistrer' : 'Créer le rôle'}
          </button>
        </div>
      </form>
    </div>
  )
}
