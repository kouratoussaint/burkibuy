import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { money } from '../../ui/format'
import { cashOverview, type CashPerson, dayTotals, recordHandover, voidHandover } from './cashApi'

const today = () => new Date().toISOString().slice(0, 10)
const at = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })

/** Paiements › Caisse (lot C4) : espèces détenues, remises à la boutique, clôture du jour. */
export function CashTab() {
  const queryClient = useQueryClient()
  const [day, setDay] = useState(today)
  const [handover, setHandover] = useState<{ person: CashPerson; amount: number; note: string } | null>(null)
  const [voiding, setVoiding] = useState<{ id: string; reason: string } | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const data = useQuery({ queryKey: ['cash', day], queryFn: () => cashOverview(day) })
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['cash'] })
  const save = useMutation({
    mutationFn: () => recordHandover(handover!.person.user_id, handover!.amount, handover!.note),
    onSuccess: async () => {
      setMessage(`Remise de ${money(handover!.amount)} enregistrée pour ${handover!.person.name ?? 'ce membre'}.`)
      setHandover(null)
      await refresh()
    },
  })
  const cancel = useMutation({
    mutationFn: () => voidHandover(voiding!.id, voiding!.reason),
    onSuccess: async () => {
      setVoiding(null)
      setMessage('Remise annulée.')
      await refresh()
    },
  })

  if (data.error) {
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {data.error.message}
      </p>
    )
  }
  const o = data.data
  if (!o) return <p className="mm-muted">Chargement…</p>
  const totals = dayTotals(o.people)

  return (
    <div className="mm-stack">
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      <div className="mm-tile mm-stack">
        <div className="pr-head">
          <h2>Espèces détenues et clôture du jour</h2>
          <span className="v3-toolbar">
            <label className="mm-field cash-day">
              <span className="v3-sr">Jour</span>
              <input
                className="mm-input"
                type="date"
                aria-label="Jour de la clôture"
                value={day}
                max={today()}
                onChange={(e) => setDay(e.target.value || today())}
              />
            </label>
            <ExportMenu
              load={() => ({
                title: 'Clôture de caisse',
                subtitle: new Date(day).toLocaleDateString('fr-FR', { dateStyle: 'long' }),
                filename: exportName('cloture-caisse'),
                totals: true,
                rows: o.people,
                columns: [
                  { header: 'Membre', value: (p) => p.name ?? '', width: 22 },
                  { header: 'Espèces du jour', value: (p) => p.day_cash_fcfa, money: true },
                  { header: 'Mobile du jour', value: (p) => p.day_mobile_fcfa, money: true },
                  { header: 'Remis du jour', value: (p) => p.day_handed_fcfa, money: true },
                  { header: 'Détenu', value: (p) => p.held_fcfa, money: true },
                ],
              })}
            />
          </span>
        </div>
        <p className="mm-muted">
          Détenu = espèces encaissées − remises enregistrées. Les paiements Orange Money et Moov Money arrivent
          directement sur les comptes de la boutique.
        </p>
        <table className="cash-table">
          <thead>
            <tr>
              <th>Membre</th>
              <th>Espèces du jour</th>
              <th>Mobile du jour</th>
              <th>Remis du jour</th>
              <th>Détenu</th>
              {o.can_manage && <th aria-label="Actions" />}
            </tr>
          </thead>
          <tbody>
            {o.people.map((p) => (
              <tr key={p.user_id}>
                <td>{p.name ?? 'Sans nom'}</td>
                <td>{money(p.day_cash_fcfa)}</td>
                <td>{money(p.day_mobile_fcfa)}</td>
                <td>{money(p.day_handed_fcfa)}</td>
                <td>
                  <b className={p.held_fcfa > 0 ? 'cash-held' : undefined}>{money(p.held_fcfa)}</b>
                </td>
                {o.can_manage && (
                  <td>
                    {p.held_fcfa > 0 && (
                      <button
                        type="button"
                        className="mm-button mm-button--secondary"
                        onClick={() => setHandover({ person: p, amount: p.held_fcfa, note: '' })}
                      >
                        Remise
                      </button>
                    )}
                  </td>
                )}
              </tr>
            ))}
            {o.people.length === 0 && (
              <tr>
                <td colSpan={6} className="mm-muted">
                  Aucun encaissement pour le moment.
                </td>
              </tr>
            )}
          </tbody>
          {o.people.length > 1 && (
            <tfoot>
              <tr>
                <th>Total</th>
                <th>{money(totals.cash)}</th>
                <th>{money(totals.mobile)}</th>
                <th>{money(totals.handed)}</th>
                <th>{money(totals.held)}</th>
                {o.can_manage && <th />}
              </tr>
            </tfoot>
          )}
        </table>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Remises récentes</h2>
        <ul className="pr-list">
          {o.handovers.map((h) => (
            <li key={h.id}>
              <span className="v3-grow">
                <b>{money(h.amount_fcfa)}</b> · {h.from_name ?? 'Membre'}
                <small>
                  {at(h.created_at)}
                  {h.received_by_name ? ` · reçu par ${h.received_by_name}` : ''}
                  {h.note ? ` · ${h.note}` : ''}
                  {h.voided ? ` · annulée : ${h.void_reason ?? ''}` : ''}
                </small>
              </span>
              {o.can_manage && !h.voided && (
                <button
                  type="button"
                  className="mm-button mm-button--ghost"
                  onClick={() => setVoiding({ id: h.id, reason: '' })}
                >
                  Annuler
                </button>
              )}
            </li>
          ))}
          {o.handovers.length === 0 && <li className="mm-muted">Aucune remise enregistrée.</li>}
        </ul>
      </div>

      {handover && (
        <div className="mm-dialog-backdrop" role="presentation" onClick={() => setHandover(null)}>
          <form
            className="mm-dialog mm-stack"
            role="dialog"
            aria-modal="true"
            aria-labelledby="cash-handover-title"
            onClick={(e) => e.stopPropagation()}
            onSubmit={(e) => {
              e.preventDefault()
              if (handover.amount > 0) save.mutate()
            }}
          >
            <h2 id="cash-handover-title">Remise d’espèces · {handover.person.name ?? 'Membre'}</h2>
            <p className="mm-muted">Détient {money(handover.person.held_fcfa)}.</p>
            <label className="mm-field">
              <span>Montant remis (FCFA)</span>
              <input
                className="mm-input"
                type="number"
                min={1}
                max={handover.person.held_fcfa}
                value={handover.amount || ''}
                onChange={(e) => setHandover({ ...handover, amount: Number(e.target.value) || 0 })}
              />
            </label>
            <label className="mm-field">
              <span>Note (facultatif)</span>
              <input
                className="mm-input"
                maxLength={200}
                value={handover.note}
                onChange={(e) => setHandover({ ...handover, note: e.target.value })}
              />
            </label>
            {save.error && (
              <p className="mm-banner mm-banner--error" role="alert">
                {save.error.message}
              </p>
            )}
            <div className="mm-dialog__actions">
              <button type="button" className="mm-button mm-button--secondary" onClick={() => setHandover(null)}>
                Annuler
              </button>
              <button type="submit" className="mm-button" disabled={save.isPending || handover.amount <= 0}>
                Enregistrer la remise
              </button>
            </div>
          </form>
        </div>
      )}

      {voiding && (
        <div className="mm-dialog-backdrop" role="presentation" onClick={() => setVoiding(null)}>
          <form
            className="mm-dialog mm-stack"
            role="dialog"
            aria-modal="true"
            aria-labelledby="cash-void-title"
            onClick={(e) => e.stopPropagation()}
            onSubmit={(e) => {
              e.preventDefault()
              cancel.mutate()
            }}
          >
            <h2 id="cash-void-title">Annuler la remise</h2>
            <label className="mm-field">
              <span>Motif</span>
              <input
                className="mm-input"
                maxLength={200}
                value={voiding.reason}
                onChange={(e) => setVoiding({ ...voiding, reason: e.target.value })}
              />
            </label>
            {cancel.error && (
              <p className="mm-banner mm-banner--error" role="alert">
                {cancel.error.message}
              </p>
            )}
            <div className="mm-dialog__actions">
              <button type="button" className="mm-button mm-button--secondary" onClick={() => setVoiding(null)}>
                Retour
              </button>
              <button
                type="submit"
                className="mm-button"
                disabled={cancel.isPending || voiding.reason.trim().length < 3}
              >
                Annuler la remise
              </button>
            </div>
          </form>
        </div>
      )}
    </div>
  )
}
