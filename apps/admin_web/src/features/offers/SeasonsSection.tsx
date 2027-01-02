import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { dateTime } from '../../ui/format'
import { deleteSeason, inviteSeason, listSeasons, saveSeason, type Season } from './offersApi'

const STATES = { off: ['Coupée', 'ended'], planned: ['À venir', 'scheduled'], open: ['En cours', 'active'], ended: ['Terminée', 'ended'] } as const
/** Le Burkina Faso est à l'heure UTC : le jour affiché est celui enregistré. */
const day = (iso: string) => iso.slice(0, 10)
type Draft = { id?: string; name: string; message: string; from: string; to: string; active: boolean }

/** Ventes de saison : prêtes d'avance, ouvertes une par une. */
export function SeasonsSection() {
  const client = useQueryClient()
  const q = useQuery({ queryKey: ['seasons'], queryFn: listSeasons })
  const [draft, setDraft] = useState<Draft | null>(null)
  const [asking, setAsking] = useState<{ id: string; what: 'invite' | 'delete' } | null>(null)
  const [done, setDone] = useState<string | null>(null)
  const act = useMutation({
    mutationFn: async (run: () => Promise<string>) => run(),
    onSuccess: async (text) => {
      setDraft(null)
      setAsking(null)
      setDone(text)
      await client.invalidateQueries({ queryKey: ['seasons'] })
    },
  })
  const open = (d: Draft | null) => {
    act.reset()
    setDone(null)
    setAsking(null)
    setDraft(d)
  }
  const edit = (s: Season) => open({ id: s.id, name: s.name, message: s.message, from: day(s.starts_at), to: day(s.ends_at), active: s.active })
  const set = (p: Partial<Draft>) => setDraft((d) => d && { ...d, ...p })
  return (
    <div className="mm-tile mm-stack">
      <div className="pr-head">
        <h2>Ventes de saison</h2>
        {!draft && (
          <button type="button" className="mm-button" onClick={() => open({ name: '', message: '', from: '', to: '', active: false })}>
            + Nouvelle vente
          </button>
        )}
      </div>
      <p className="mm-muted">
        Vérifiez les dates avant d’ouvrir : la Tabaski suit la lune. Une vente s’affiche sur l’accueil quand elle est ouverte, commencée, et qu’au moins un article y est en promotion.
      </p>
      {done && (
        <p className="mm-banner mm-banner--success" role="status">
          {done}
        </p>
      )}
      {act.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {act.error.message}
        </p>
      )}
      {draft && (
        <form
          className="pr-form mm-stack"
          onSubmit={(e) => {
            e.preventDefault()
            act.mutate(async () => {
              await saveSeason({ id: draft.id, name: draft.name.trim(), message: draft.message.trim(), starts_at: `${draft.from}T00:00:00Z`, ends_at: `${draft.to}T23:59:00Z`, active: draft.active })
              return 'Vente enregistrée.'
            })
          }}
        >
          <label className="mm-field">
            <span>Nom de la vente</span>
            <input className="mm-input" required minLength={3} maxLength={40} value={draft.name} onChange={(e) => set({ name: e.target.value })} />
          </label>
          <label className="mm-field">
            <span>Phrase sous le nom (facultatif)</span>
            <input className="mm-input" maxLength={120} value={draft.message} onChange={(e) => set({ message: e.target.value })} />
          </label>
          <div className="mm-row">
            <label className="mm-field">
              <span>Premier jour</span>
              <input className="mm-input" type="date" required value={draft.from} onChange={(e) => set({ from: e.target.value })} />
            </label>
            <label className="mm-field">
              <span>Dernier jour</span>
              <input className="mm-input" type="date" required value={draft.to} onChange={(e) => set({ to: e.target.value })} />
            </label>
          </div>
          <label className="no-check">
            <input type="checkbox" checked={draft.active} onChange={(e) => set({ active: e.target.checked })} />
            Ouvrir la vente aux vendeurs, puis aux clients à partir du premier jour
          </label>
          <div className="mm-dialog__actions">
            <button type="button" className="mm-button mm-button--secondary" onClick={() => open(null)}>
              Annuler
            </button>
            <button type="submit" className="mm-button" disabled={act.isPending}>
              Enregistrer la vente
            </button>
          </div>
        </form>
      )}
      <ul className="pr-list pr-list--wrap">
        {q.data?.map((s) => (
          <li key={s.id}>
            <span className="v3-grow">
              <b>{s.name}</b>
              <small>
                Du {dateTime(s.starts_at)} au {dateTime(s.ends_at)}
                {s.products > 0 && `, ${s.products} article${s.products > 1 ? 's' : ''} de ${s.shops} boutique${s.shops > 1 ? 's' : ''}`}
                {s.invited_at && ', vendeurs invités'}
              </small>
              {asking?.id === s.id && <small>{asking.what === 'invite' ? 'Chaque boutique ouverte reçoit une notification, une seule fois.' : 'Les promotions des articles continuent jusqu’à leur fin.'}</small>}
            </span>
            <span className={`pr-state pr-state--${STATES[s.state][1]}`}>{STATES[s.state][0]}</span>
            {asking?.id === s.id ? (
              <>
                <button type="button" className="mm-button mm-button--ghost" onClick={() => setAsking(null)}>
                  Annuler
                </button>
                <button
                  type="button"
                  className="mm-button"
                  disabled={act.isPending}
                  onClick={() =>
                    act.mutate(async () => {
                      if (asking.what === 'delete') {
                        await deleteSeason(s.id)
                        return 'Vente supprimée.'
                      }
                      const n = await inviteSeason(s.id)
                      return `${n} vendeur${n > 1 ? 's' : ''} prévenu${n > 1 ? 's' : ''}.`
                    })
                  }
                >
                  {asking.what === 'invite' ? 'Inviter' : 'Supprimer'}
                </button>
              </>
            ) : (
              <>
                {s.active && s.state !== 'ended' && !s.invited_at && (
                  <button type="button" className="mm-button mm-button--ghost" onClick={() => setAsking({ id: s.id, what: 'invite' })}>
                    Inviter les vendeurs
                  </button>
                )}
                <button type="button" className="mm-button mm-button--ghost" onClick={() => edit(s)}>
                  Modifier
                </button>
                <button type="button" className="mm-button mm-button--ghost" aria-label={`Supprimer ${s.name}`} onClick={() => setAsking({ id: s.id, what: 'delete' })}>
                  Supprimer
                </button>
              </>
            )}
          </li>
        ))}
        {q.data?.length === 0 && <li className="mm-muted">Aucune vente préparée.</li>}
      </ul>
    </div>
  )
}
