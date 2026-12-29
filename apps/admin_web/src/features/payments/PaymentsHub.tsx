import { useSearchParams } from 'react-router'
import { CapturesPage } from '../v2/CapturesPage'
import { Chip } from '../../ui/ui'
import { CashTab } from '../cash/CashTab'
import { PaymentsPage } from './PaymentsPage'

/**
 * Encaissements et caisse (lot C2, 29/12/2026) : le journal des encaissements et la caisse. Les captures à vérifier
 * ont leur propre entrée du menu (`/captures`). Journal : payments.record ou payments.void ; caisse : chacun son
 * solde, le gérant (payments.void) tous et les remises.
 */
export function PaymentsHub() {
  const [params, setParams] = useSearchParams()
  const tab = params.get('onglet') === 'caisse' ? 'caisse' : 'journal'

  return (
    <section className="v3-page">
      <h1 className="v3-sr">Encaissements et caisse</h1>
      <div className="v3-toolbar" role="tablist" aria-label="Encaissements et caisse">
        <Chip active={tab === 'journal'} onClick={() => setParams({})}>
          Journal des encaissements
        </Chip>
        <Chip active={tab === 'caisse'} onClick={() => setParams({ onglet: 'caisse' })}>
          Caisse et remises
        </Chip>
      </div>
      {tab === 'caisse' ? <CashTab /> : <PaymentsPage />}
    </section>
  )
}

/** Captures à vérifier (lot C2) : entrée à part du menu, avec son compteur. */
export function CapturesEntry() {
  return (
    <section className="v3-page">
      <h1 className="v3-sr">Captures à vérifier</h1>
      <CapturesPage />
    </section>
  )
}
