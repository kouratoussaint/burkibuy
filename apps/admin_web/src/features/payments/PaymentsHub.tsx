import { useQuery } from '@tanstack/react-query'
import { useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { CapturesPage } from '../v2/CapturesPage'
import { fetchOverview, count } from '../v2/v2Api'
import { Chip } from '../../ui/ui'
import { CashTab } from '../cash/CashTab'
import { PaymentsPage } from './PaymentsPage'

/**
 * Paiements (console Web v3) : les captures à vérifier et le journal des encaissements réunis sous une seule entrée
 * du menu. Chaque onglet garde sa permission : captures = payments.record ; journal = payments.record ou void ;
 * caisse (lot C4) = chacun son solde, le gérant (payments.void) tous et les remises.
 */
export function PaymentsHub() {
  const { permissions } = useSession()
  const [params, setParams] = useSearchParams()
  const canReview = permissions.has('payments.record')
  const asked = params.get('onglet')
  const tab = asked === 'caisse' ? 'caisse' : asked === 'journal' || !canReview ? 'journal' : 'captures'
  const overview = useQuery({ queryKey: ['console_overview'], queryFn: fetchOverview, enabled: canReview })
  const pending = count(overview.data, 'proofs')

  return (
    <section className="v3-page">
      <h1 className="v3-sr">Paiements</h1>
      <div className="v3-toolbar" role="tablist" aria-label="Paiements">
        {canReview && (
          <Chip active={tab === 'captures'} count={pending} onClick={() => setParams({})}>
            Captures à vérifier
          </Chip>
        )}
        <Chip active={tab === 'journal'} onClick={() => setParams({ onglet: 'journal' })}>
          Journal des encaissements
        </Chip>
        <Chip active={tab === 'caisse'} onClick={() => setParams({ onglet: 'caisse' })}>
          Caisse et remises
        </Chip>
      </div>
      {tab === 'captures' ? <CapturesPage /> : tab === 'caisse' ? <CashTab /> : <PaymentsPage />}
    </section>
  )
}
