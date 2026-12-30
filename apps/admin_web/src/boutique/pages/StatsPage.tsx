import { usePageTitle } from '../../site/usePageTitle'
import { CitiesBox, Figures, OrdersBox, QualityBox, TopBox, WatchBox } from '../figures'
import { Head } from '../parts'

/** « Mes statistiques » du vendeur (maquettes V2-A-Statistiques et V2-W-MaBoutique). */
export function SellerStatsPage() {
  usePageTitle('Mes statistiques')
  return (
    <>
      <Head title="Mes statistiques" />
      <Figures title="Mes chiffres">
        {(s) => (
          <div className="b-trio">
            <TopBox s={s} />
            <QualityBox s={s} />
            <CitiesBox s={s} />
            <OrdersBox s={s} />
            <WatchBox s={s} />
          </div>
        )}
      </Figures>
    </>
  )
}
