import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link } from 'react-router'
import { useSession } from '../../app/session-context'
import { Icon } from '../../ui/Icon'
import { Card, CardTitle } from '../../ui/ui'
import { fcfa } from '../stats/statsApi'
import { getProductCosts, margin, saveProductCosts, type ProductCosts } from './purchasesApi'

const date = (iso: string) => new Date(iso).toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit' })

function FinanceBadge() {
  return (
    <span className="pc-badge">
      <Icon name="lock" size={12} /> Statistiques financières
    </span>
  )
}

/**
 * Fiche article › Prix d'achat et marge (P2-B, C8 ; maquette P2B-W-Article). Visible avec « Statistiques
 * financières » ; modifiable si l'on gère aussi le catalogue.
 */
export function ProductCostCard({ productId }: { productId: string }) {
  const { permissions } = useSession()
  const finance = permissions.has('stats.finance')
  const q = useQuery({
    queryKey: ['product_costs', productId],
    queryFn: () => getProductCosts(productId),
    enabled: finance,
  })
  if (!finance) return null
  if (q.error)
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {q.error.message}
      </p>
    )
  if (!q.data) return null
  return <CostEditor key={q.data.product_id} data={q.data} />
}

function CostEditor({ data }: { data: ProductCosts }) {
  const queryClient = useQueryClient()
  const [cost, setCost] = useState(data.cost_fcfa?.toString() ?? '')
  const [sizes, setSizes] = useState<Record<string, string>>(() =>
    Object.fromEntries(data.sizes.map((s) => [s.size, s.cost_fcfa?.toString() ?? ''])),
  )
  const [saved, setSaved] = useState(false)
  const costN = cost.trim() === '' ? null : Number(cost)
  const valid =
    (costN == null || (Number.isInteger(costN) && costN >= 0)) &&
    Object.values(sizes).every((v) => v.trim() === '' || /^\d{1,9}$/.test(v.trim()))
  const save = useMutation({
    mutationFn: () => saveProductCosts(data.product_id, costN, sizes),
    onSuccess: (d) => {
      queryClient.setQueryData(['product_costs', data.product_id], d)
      setSaved(true)
    },
  })
  const m = margin(data.price_fcfa, costN)
  const mp = margin(data.promo_price_fcfa, costN)
  const missing = data.sizes.filter((s) => (sizes[s.size] ?? '').trim() === '' && costN == null)
  return (
    <Card>
      <CardTitle icon="wallet" right={<FinanceBadge />}>
        Prix d’achat et marge
      </CardTitle>
      <div className="pc-head">
        <label className="mm-field">
          <span>Prix d’achat de l’article (FCFA)</span>
          <input
            type="number"
            min={0}
            inputMode="numeric"
            value={cost}
            disabled={!data.can_edit}
            onChange={(e) => {
              setCost(e.target.value)
              setSaved(false)
            }}
          />
          <small className="v3-hint">
            {data.receipts[0] && data.receipts[0].unit_cost_fcfa != null
              ? `Coût moyen pondéré, mis à jour à la réception du ${date(data.receipts[0].created_at)}`
              : 'Saisi à la main ; les réceptions le recalculent (coût moyen pondéré).'}
          </small>
        </label>
        <div className={`pc-margin${m ? ' pc-margin--ok' : ''}`}>
          <small>Marge sur {fcfa(data.price_fcfa)}</small>
          <b>{m ? `${fcfa(m.amount)} · ${m.pct} %` : '—'}</b>
        </div>
        {data.promo_price_fcfa != null && (
          <div className="pc-margin">
            <small>Marge sur le prix promo {fcfa(data.promo_price_fcfa)}</small>
            <b>{mp ? `${fcfa(mp.amount)} · ${mp.pct} %` : '—'}</b>
          </div>
        )}
      </div>
      {data.sizes.length > 0 && (
        <>
          <div className="pc-sizes__title">
            <b>Par taille</b>
            <small className="v3-hint">Vide = prix d’achat de l’article</small>
          </div>
          <table className="pc-sizes">
            <thead>
              <tr>
                <th>Taille</th>
                <th>Prix de vente</th>
                <th>Prix d’achat</th>
                <th>Marge</th>
                <th>%</th>
              </tr>
            </thead>
            <tbody>
              {data.sizes.map((s) => {
                const own = (sizes[s.size] ?? '').trim()
                const c = own === '' ? costN : Number(own)
                const sm = margin(s.price_fcfa, c)
                return (
                  <tr key={s.size}>
                    <th scope="row">{s.size}</th>
                    <td>{fcfa(s.price_fcfa)}</td>
                    <td>
                      <input
                        aria-label={`Prix d’achat ${s.size}`}
                        type="number"
                        min={0}
                        inputMode="numeric"
                        disabled={!data.can_edit}
                        placeholder={costN != null ? `${costN} (article)` : '—'}
                        value={sizes[s.size] ?? ''}
                        onChange={(e) => {
                          setSizes({ ...sizes, [s.size]: e.target.value })
                          setSaved(false)
                        }}
                      />
                    </td>
                    <td className={sm ? 'pc-pos' : 'v3-hint'}>{sm ? fcfa(sm.amount) : '—'}</td>
                    <td>{sm ? `${sm.pct} %` : <span className="v3-pill v3-pill--warn">coût inconnu</span>}</td>
                  </tr>
                )
              })}
            </tbody>
          </table>
        </>
      )}
      {(missing.length > 0 || costN == null) && (
        <p className="mm-banner mm-banner--warning pc-warn" role="status">
          {costN == null && missing.length === data.sizes.length
            ? 'Sans prix d’achat, '
            : `${missing.map((s) => s.size).join(', ')} : sans prix d’achat, `}
          les ventes sont signalées « coût inconnu » et sorties du calcul de la marge (jamais comptées à 0). Au premier
          prix saisi, les ventes passées sans coût le prennent.
        </p>
      )}
      {data.unknown_sold > 0 && (
        <p className="v3-hint">
          {data.unknown_sold} pièce{data.unknown_sold > 1 ? 's' : ''} vendue{data.unknown_sold > 1 ? 's' : ''} sans coût
          pour l’instant.
        </p>
      )}
      <p className="v3-hint">Les réceptions mettent à jour le prix de l’article, pas les prix par taille.</p>
      {save.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      {data.can_edit && (
        <div className="pc-actions">
          {saved && (
            <span className="mm-muted" role="status">
              Prix d’achat enregistré.
            </span>
          )}
          <button
            type="button"
            className="v3-btn v3-btn--primary v3-btn--sm"
            disabled={!valid || save.isPending}
            onClick={() => save.mutate()}
          >
            <Icon name="check" size={15} />
            {save.isPending ? 'Enregistrement…' : 'Enregistrer le prix d’achat'}
          </button>
        </div>
      )}
    </Card>
  )
}

/** Fiche article › Dernières réceptions et valeur du stock (maquette P2B-W-Article, colonne de droite). */
export function ProductReceiptsCard({ productId }: { productId: string }) {
  const { permissions } = useSession()
  const finance = permissions.has('stats.finance')
  const q = useQuery({
    queryKey: ['product_costs', productId],
    queryFn: () => getProductCosts(productId),
    enabled: finance,
  })
  if (!finance || !q.data) return null
  const d = q.data
  return (
    <Card>
      <CardTitle
        icon="clock"
        right={
          <Link className="v3-link" to={`/fournisseurs?article=${productId}`}>
            Historique des achats
          </Link>
        }
      >
        Dernières réceptions
      </CardTitle>
      {d.cost_fcfa != null && (
        <p className="v3-hint">
          Valeur du stock au prix d’achat : <b>{fcfa(d.on_hand * d.cost_fcfa)}</b> ({d.on_hand} × {fcfa(d.cost_fcfa)})
        </p>
      )}
      {d.receipts.length === 0 ? (
        <p className="v3-hint">Aucune réception enregistrée avec ce lot.</p>
      ) : (
        <table className="st-table pc-receipts">
          <thead>
            <tr>
              <th>Date</th>
              <th>Fournisseur</th>
              <th>Qté</th>
              <th>Coût unit.</th>
            </tr>
          </thead>
          <tbody>
            {d.receipts.map((r, i) => (
              <tr key={`${r.created_at}-${i}`}>
                <td>{date(r.created_at)}</td>
                <td>{r.supplier ?? '—'}</td>
                <td>+{r.quantity}</td>
                <td>{i === 0 ? <b>{fcfa(r.unit_cost_fcfa)}</b> : fcfa(r.unit_cost_fcfa)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <ul className="pf-rules pc-who">
        <li>
          <Icon name="check" size={15} /> Prix d’achat, marge, valeur du stock : permission « Statistiques financières »
        </li>
        <li>
          <Icon name="x" size={15} /> Sans elle, ces blocs n’apparaissent pas (Web et Android)
        </li>
        <li>
          <Icon name="check" size={15} /> Chaque changement de prix d’achat va au journal des opérations
        </li>
      </ul>
    </Card>
  )
}
