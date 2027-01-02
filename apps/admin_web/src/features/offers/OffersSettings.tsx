import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { money } from '../../ui/format'
import { SettingRow, Toggle, UnitInput } from '../../ui/SettingRow'
import { Group } from '../settings/NewSettings'
import type { Offers } from '../settings/newSettings'
import type { ShopSettings } from '../settings/settingsApi'
import '../daily/daily.css'
import { getOffersResults } from './offersApi'

/** Offres aux clients : bon de bienvenue, parrainage, points de visite, panier oublié. Ce qui coûte est coupé au départ. */
export function OffersSettings({ form, set }: { form: ShopSettings; set: (patch: Partial<ShopSettings>) => void }) {
  const [results, setResults] = useState(false)
  const o = form.offers
  if (!o) return null
  const put = <K extends keyof Offers>(k: K, patch: Partial<Offers[K]>) => set({ offers: { ...o, [k]: { ...o[k], ...patch } } })
  return (
    <>
      <Group title="Bon de bienvenue" right={<Toggle label="Bon de bienvenue" checked={o.welcome.on} onChange={(on) => put('welcome', { on })} />}>
        <SettingRow label="Montant du bon" hint="Pour la première commande d’un nouveau client">
          <UnitInput label="Montant du bon" unit="F" value={o.welcome.amount} onChange={(amount) => put('welcome', { amount })} />
        </SettingRow>
        <SettingRow label="Achat minimum du bon" hint="Au moins deux fois le bon">
          <UnitInput label="Achat minimum du bon" unit="F" value={o.welcome.min} onChange={(min) => put('welcome', { min })} />
        </SettingRow>
        <SettingRow label="Durée du bon">
          <UnitInput label="Durée du bon" unit="jours" value={o.welcome.days} onChange={(days) => put('welcome', { days })} />
        </SettingRow>
      </Group>
      <Group title="Parrainage" right={<Toggle label="Parrainage" checked={o.referral.on} onChange={(on) => put('referral', { on })} />}>
        <SettingRow label="Bon du parrain" hint="Après la première commande livrée du filleul et le délai de retour">
          <UnitInput label="Bon du parrain" unit="F" value={o.referral.referrer} onChange={(referrer) => put('referral', { referrer })} />
        </SettingRow>
        <SettingRow label="Bon du filleul" hint="0 : rien pour lui">
          <UnitInput label="Bon du filleul" unit="F" value={o.referral.referred} onChange={(referred) => put('referral', { referred })} />
        </SettingRow>
        <SettingRow label="Achat minimum du filleul" hint="Pour récompenser, puis pour utiliser les bons">
          <UnitInput label="Achat minimum du filleul" unit="F" value={o.referral.min} onChange={(min) => put('referral', { min })} />
        </SettingRow>
        <SettingRow label="Durée des bons de parrainage">
          <UnitInput label="Durée des bons de parrainage" unit="jours" value={o.referral.days} onChange={(days) => put('referral', { days })} />
        </SettingRow>
        <SettingRow label="Récompenses par parrain et par mois">
          <UnitInput label="Récompenses par parrain et par mois" value={o.referral.monthly} onChange={(monthly) => put('referral', { monthly })} />
        </SettingRow>
      </Group>
      <Group title="Points de visite" right={<Toggle label="Points de visite" checked={o.visits.on} onChange={(on) => put('visits', { on })} />}>
        <SettingRow label="Points par visite" hint="Une fois par jour dans l’application">
          <UnitInput label="Points par visite" unit="pts" value={o.visits.points} onChange={(points) => put('visits', { points })} />
        </SettingRow>
        <SettingRow label="Points de visite par mois, au plus">
          <UnitInput label="Points de visite par mois, au plus" unit="pts" value={o.visits.monthly} onChange={(monthly) => put('visits', { monthly })} />
        </SettingRow>
        {!form.loyalty.enabled && <p className="set-note">Le programme de fidélité est fermé : aucun point ne sera donné.</p>}
      </Group>
      <Group title="Rappel de panier oublié" right={<Toggle label="Rappel de panier oublié" checked={o.cart.on} onChange={(on) => put('cart', { on })} />}>
        <SettingRow label="Rappeler après" hint="Une notification, une seule fois par panier">
          <UnitInput label="Rappeler après" unit="h" value={o.cart.hours} onChange={(hours) => put('cart', { hours })} />
        </SettingRow>
        <p className="set-note">BurkiBuy paie les bons et les points : le vendeur reçoit son montant entier.</p>
        <div className="dy-acts">
          <button type="button" className="v3-btn v3-btn--sm" aria-expanded={results} onClick={() => setResults(!results)}>
            {results ? 'Masquer les résultats' : 'Voir les résultats des offres'}
          </button>
        </div>
        {results && <Results />}
      </Group>
    </>
  )
}

function Results() {
  const q = useQuery({ queryKey: ['offers', 'results'], queryFn: () => getOffersResults(30) })
  if (q.isError) {
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {q.error.message}
      </p>
    )
  }
  const r = q.data
  if (!r) return <p>Chargement…</p>
  const bon = (label: string, v: (typeof r.vouchers)['welcome']): [string, string, string] => [label, `${v.used} sur ${v.given}`, `${money(v.cost_fcfa)} de bons pour ${money(v.sales_fcfa)} commandés`]
  return (
    <div className="dy">
      <b>30 derniers jours</b>
      <dl>
        {[
          bon('Bons de bienvenue utilisés', r.vouchers.welcome),
          bon('Bons des parrains utilisés', r.vouchers.referrer),
          bon('Bons des filleuls utilisés', r.vouchers.referred),
          ['Inscrits avec un code', String(r.joined), `${r.rewarded} récompensé${r.rewarded > 1 ? 's' : ''}`],
          ['Points de visite donnés', String(r.visit_points), `${r.visitors} personne${r.visitors > 1 ? 's' : ''}`],
          ['Paniers oubliés rappelés', String(r.carts), `${r.cart_orders} commande${r.cart_orders > 1 ? 's' : ''} dans les 48 heures`],
        ].map(([label, value, hint]) => (
          <div key={label}>
            <dt>
              {label}
              <small>{hint}</small>
            </dt>
            <dd>{value}</dd>
          </div>
        ))}
      </dl>
    </div>
  )
}
