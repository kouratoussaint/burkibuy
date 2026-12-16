import { useSession } from '../../app/session-context'
import { StocksTab } from './StocksTab'

/** Stock (console Web v3) : entrée de menu à part, ouverte aussi aux rôles qui n'ont que stock.read. */
export function StockPage() {
  const { permissions } = useSession()
  if (!permissions.has('stock.read')) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Stock ».
      </p>
    )
  }
  return (
    <section className="v3-page">
      <h1 className="v3-sr">Stock</h1>
      <StocksTab />
    </section>
  )
}
