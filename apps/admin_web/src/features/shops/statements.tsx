import { monthLabel } from '../../lib/statement'
import type { StatementMonth } from './shopsApi'
import { useStatementPdf } from './useStatementPdf'

const money = (n: number) => `${new Intl.NumberFormat('fr-FR').format(n).replace(/\s/g, '\u202f')}\u202fF`

/**
 * Liste des relevés mensuels : le mois en cours est « En cours », les mois terminés se téléchargent. Mêmes lignes
 * dans la console (fiche d'une boutique) et dans Ma boutique.
 */
export function StatementList({
  months,
  shopId,
  renderButton,
  renderPending,
}: {
  months: StatementMonth[]
  shopId: string | null
  renderButton: (props: { label: string; busy: boolean; onClick: () => void }) => React.ReactNode
  renderPending: () => React.ReactNode
}) {
  const { download, busyMonth, error } = useStatementPdf(shopId)
  return (
    <>
      <ul className="st-statements">
        {months.slice(0, 6).map((m) => {
          const label = monthLabel(m.month)
          return (
            <li key={m.month}>
              <span>
                <b>{label.charAt(0).toUpperCase() + label.slice(1)}</b>
                <small>{m.complete ? `${money(m.sales_fcfa)} de ventes` : 'En cours, prêt le 1er du mois prochain'}</small>
              </span>
              {m.complete
                ? renderButton({ label: `Télécharger le relevé de ${label}`, busy: busyMonth === m.month, onClick: () => download(m.month) })
                : renderPending()}
            </li>
          )
        })}
      </ul>
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
    </>
  )
}
