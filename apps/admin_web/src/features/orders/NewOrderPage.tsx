import { Pill } from '../../ui/ui'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useNavigate } from 'react-router'
import { useSession } from '../../app/session-context'
import { money } from '../../ui/format'
import { listCities } from '../pricing/pricingApi'
import { ArticlePicker, type PickedArticle } from './ArticlePicker'
import { LoyaltyPicker } from './LoyaltyPicker'
import { getLoyaltyConfig, pointsFor } from '../settings/loyalty'
import { METHOD_LABELS, type PaymentMethod, SELECTABLE_METHODS } from '../payments/paymentsApi'
import {
  CHANNEL_LABELS,
  type Channel,
  createOrder,
  deliveryFee,
  findCustomer,
  type FoundCustomer,
  type NewOrderInput,
  newOrderProblem,
  newOrderTotals,
  normalizePhone,
  quoteLine,
  unitOf,
} from './newOrderApi'

const EMPTY: NewOrderInput = {
  phone: '',
  lastName: '',
  firstName: '',
  email: '',
  customerId: null,
  lines: [],
  fulfillment: 'pickup',
  city: '',
  district: '',
  landmark: '',
  deliveryFee: null,
  note: '',
  channel: 'whatsapp',
  confirm: true,
  paymentAmount: 0,
  paymentMethod: 'cash',
  loyalty: null,
}

/** Commandes › Nouvelle commande (lot C1) : vente reçue par WhatsApp, par téléphone ou en boutique. */
export function NewOrderPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('orders.manage')
  const canPay = permissions.has('payments.record')
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [form, setForm] = useState<NewOrderInput>(EMPTY)
  const set = (patch: Partial<NewOrderInput>) => setForm((f) => ({ ...f, ...patch }))
  const [found, setFound] = useState<FoundCustomer | null | undefined>(undefined)
  const [tried, setTried] = useState(false)

  const cities = useQuery({ queryKey: ['cities'], queryFn: listCities, enabled: allowed })
  const loyaltyConfig = useQuery({ queryKey: ['loyalty-config'], queryFn: getLoyaltyConfig, enabled: allowed })

  const lookup = useMutation({
    mutationFn: (phone: string) => findCustomer(phone),
    onSuccess: (c) => {
      setFound(c)
      set({ customerId: c?.id ?? null, loyalty: null })
    },
  })
  const addLine = async (a: PickedArticle) => {
    const same = form.lines.find((l) => l.variantId === a.variantId)
    const quantity = (same?.quantity ?? 0) + a.quantity
    const totalFcfa = await quoteLine(a.productId, a.variantId, quantity)
    const line = { ...a, key: a.variantId, quantity, totalFcfa }
    setForm((f) => ({
      ...f,
      lines: same ? f.lines.map((l) => (l.key === same.key ? line : l)) : [...f.lines, line],
    }))
  }
  const save = useMutation({
    mutationFn: () => createOrder(form),
    onSuccess: async (o) => {
      await queryClient.invalidateQueries({ queryKey: ['orders'] })
      await queryClient.invalidateQueries({ queryKey: ['console_overview'] })
      void navigate(`/commandes/${o.id}`)
    },
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Gérer les commandes ».
      </p>
    )
  }

  const cfg = loyaltyConfig.data ?? null
  const totals = newOrderTotals(form, cfg)
  const balance = found?.loyalty_balance ?? 0
  const customerName = found ? [found.last_name, found.first_name].filter(Boolean).join(' ') || 'Le client' : ''
  const willEarn =
    cfg?.enabled && found ? pointsFor(cfg, totals.items - totals.points, found.orders_count + 1).total : 0
  const paidTooMuch = form.paymentAmount > totals.total - totals.fee
  const problem = newOrderProblem(form) ?? (paidTooMuch ? 'Le montant payé dépasse le prix des articles : la livraison se paie en espèces au livreur.' : null)
  const onPhoneBlur = () => {
    const phone = normalizePhone(form.phone)
    if (phone) lookup.mutate(phone)
    else {
      setFound(undefined)
      set({ customerId: null })
    }
  }
  const pickCity = async (city: string) => {
    set({ city })
    if (city) set({ city, deliveryFee: await deliveryFee(city) })
  }

  return (
    <section className="v3-page no-page">
      <div className="v3-toolbar">
        <Link to="/commandes" className="v3-btn v3-btn--sm v3-btn-link">
          ← Commandes
        </Link>
        <h1 className="no-title">Nouvelle commande</h1>
      </div>
      <div className="no-grid">
        <div className="no-main">
          <div className="mm-tile mm-stack">
            <h2>Client</h2>
            <div className="mm-row">
              <label className="mm-field">
                <span>WhatsApp du client</span>
                <input
                  className="mm-input"
                  inputMode="tel"
                  placeholder="70 00 00 00"
                  value={form.phone}
                  onChange={(e) => {
                    set({ phone: e.target.value, customerId: null, loyalty: null })
                    setFound(undefined)
                  }}
                  onBlur={onPhoneBlur}
                />
              </label>
              <label className="mm-field">
                <span>Reçue par</span>
                <select
                  className="mm-input"
                  value={form.channel}
                  onChange={(e) => set({ channel: e.target.value as Channel })}
                >
                  {(Object.keys(CHANNEL_LABELS) as Channel[]).map((c) => (
                    <option key={c} value={c}>
                      {CHANNEL_LABELS[c]}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            {found ? (
              <p className="no-known" role="status">
                Client connu :{' '}
                <strong>{[found.last_name, found.first_name].filter(Boolean).join(' ') || 'sans nom'}</strong>
                {' · '}
                {found.orders_count} commande{found.orders_count > 1 ? 's' : ''}
                {found.is_guest ? ' · sans compte' : ''}{' '}
                {cfg?.enabled && <Pill tone="info" icon="star">{balance.toLocaleString('fr-FR')} points</Pill>}
                {found.email && <span className="no-email"> · e-mail : {found.email}</span>}
              </p>
            ) : (
              <>
                {found === null && <p className="mm-muted">Nouveau client : une fiche sera créée avec ce numéro.</p>}
                <div className="mm-row">
                  <label className="mm-field">
                    <span>Nom</span>
                    <input
                      className="mm-input"
                      value={form.lastName}
                      onChange={(e) => set({ lastName: e.target.value })}
                    />
                  </label>
                  <label className="mm-field">
                    <span>Prénom</span>
                    <input
                      className="mm-input"
                      value={form.firstName}
                      onChange={(e) => set({ firstName: e.target.value })}
                    />
                  </label>
                </div>
              </>
            )}
            {!found?.email && (
              <label className="mm-field">
                <span>E-mail (facultatif)</span>
                <input
                  className="mm-input"
                  type="email"
                  value={form.email}
                  placeholder="client@exemple.com"
                  onChange={(e) => set({ email: e.target.value })}
                />
                <small className="mm-muted">
                  Le client recevra les e-mails de sa commande. Les promotions restent coupées.
                </small>
              </label>
            )}
          </div>

          <div className="mm-tile mm-stack">
            <h2>Articles</h2>
            {form.lines.length > 0 && (
              <ul className="no-lines">
                {form.lines.map((l) => (
                  <li key={l.key}>
                    <span className="no-lines__name">
                      <strong>{l.productName}</strong>
                      <span className="mm-muted">
                        {[l.color, l.size, `× ${l.quantity}`].filter(Boolean).join(' · ')}
                      </span>
                    </span>
                    <span>{money(l.totalFcfa)}</span>
                    <button
                      type="button"
                      className="mm-button mm-button--ghost"
                      aria-label={`Retirer ${l.productName}`}
                      onClick={() => set({ lines: form.lines.filter((x) => x.key !== l.key) })}
                    >
                      Retirer
                    </button>
                  </li>
                ))}
              </ul>
            )}
            <ArticlePicker onAdd={addLine} />
          </div>

          {cfg?.enabled && found && form.lines.length > 0 && (
            <LoyaltyPicker
              config={cfg}
              available={balance}
              customer={customerName}
              lines={form.lines.map((l) => ({
                variantId: l.variantId,
                name: l.productName,
                detail: [l.color, l.size].filter(Boolean).join(' · '),
                unit: unitOf(l),
              }))}
              value={
                form.loyalty && form.lines.some((l) => l.variantId === form.loyalty!.variantId) ? form.loyalty : null
              }
              onChange={(loyalty) => set({ loyalty })}
            />
          )}
          <div className="mm-tile mm-stack">
            <h2>Remise</h2>
            <div className="mm-row" role="radiogroup" aria-label="Mode de remise">
              <label className="no-radio">
                <input
                  type="radio"
                  name="fulfillment"
                  checked={form.fulfillment === 'pickup'}
                  onChange={() => set({ fulfillment: 'pickup' })}
                />
                Retrait en boutique
              </label>
              <label className="no-radio">
                <input
                  type="radio"
                  name="fulfillment"
                  checked={form.fulfillment === 'delivery'}
                  onChange={() => set({ fulfillment: 'delivery' })}
                />
                Livraison
              </label>
            </div>
            {form.fulfillment === 'delivery' && (
              <>
                <div className="mm-row">
                  <label className="mm-field">
                    <span>Ville</span>
                    <select className="mm-input" value={form.city} onChange={(e) => void pickCity(e.target.value)}>
                      <option value="">Choisir…</option>
                      {(cities.data ?? []).map((c) => (
                        <option key={c} value={c}>
                          {c}
                        </option>
                      ))}
                    </select>
                  </label>
                  <label className="mm-field">
                    <span>Frais de livraison (FCFA)</span>
                    <input
                      className="mm-input"
                      type="number"
                      min={0}
                      value={form.deliveryFee ?? ''}
                      onChange={(e) => set({ deliveryFee: e.target.value === '' ? null : Number(e.target.value) })}
                    />
                  </label>
                </div>
                <div className="mm-row">
                  <label className="mm-field">
                    <span>Quartier</span>
                    <input
                      className="mm-input"
                      value={form.district}
                      onChange={(e) => set({ district: e.target.value })}
                    />
                  </label>
                  <label className="mm-field">
                    <span>Repère</span>
                    <input
                      className="mm-input"
                      value={form.landmark}
                      onChange={(e) => set({ landmark: e.target.value })}
                    />
                  </label>
                </div>
              </>
            )}
            <label className="mm-field">
              <span>Note sur la commande</span>
              <textarea
                className="mm-input"
                rows={2}
                maxLength={500}
                value={form.note}
                onChange={(e) => set({ note: e.target.value })}
              />
            </label>
          </div>
        </div>

        <aside className="mm-tile mm-stack no-summary">
          <h2>Récapitulatif</h2>
          <dl className="no-totals">
            <dt>Articles</dt>
            <dd>{money(totals.items)}</dd>
            {form.fulfillment === 'delivery' && (
              <>
                <dt>Livraison, au livreur</dt>
                <dd>{form.deliveryFee == null ? 'à indiquer' : money(totals.fee)}</dd>
              </>
            )}
            {totals.points > 0 && (
              <>
                <dt>Points ({form.loyalty?.points})</dt>
                <dd className="no-totals__minus">−{money(totals.points)}</dd>
              </>
            )}
            <dt className="no-totals__total">Total</dt>
            <dd className="no-totals__total">{money(totals.total)}</dd>
          </dl>
          {willEarn > 0 && (
            <p className="no-earn">
              Rapportera <b>{willEarn} points</b> au client une fois{' '}
              {form.fulfillment === 'pickup' ? 'retirée' : 'livrée'} et payée.
            </p>
          )}
          <label className="no-check">
            <input type="checkbox" checked={form.confirm} onChange={(e) => set({ confirm: e.target.checked })} />
            Confirmer la commande tout de suite
          </label>
          {canPay && (
            <div className="mm-row">
              <label className="mm-field">
                <span>Déjà payé (FCFA)</span>
                <input
                  className="mm-input"
                  type="number"
                  min={0}
                  value={form.paymentAmount || ''}
                  placeholder="0"
                  onChange={(e) => set({ paymentAmount: Number(e.target.value) || 0 })}
                />
              </label>
              <label className="mm-field">
                <span>Moyen</span>
                <select
                  className="mm-input"
                  value={form.paymentMethod}
                  onChange={(e) => set({ paymentMethod: e.target.value as PaymentMethod })}
                >
                  {SELECTABLE_METHODS.map((m) => (
                    <option key={m} value={m}>
                      {METHOD_LABELS[m]}
                    </option>
                  ))}
                </select>
              </label>
            </div>
          )}
          {tried && problem && (
            <p className="mm-banner mm-banner--error" role="alert">
              {problem}
            </p>
          )}
          {save.error && (
            <p className="mm-banner mm-banner--error" role="alert">
              {save.error.message}
            </p>
          )}
          <button
            type="button"
            className="mm-button"
            disabled={save.isPending}
            onClick={() => {
              setTried(true)
              if (!problem) save.mutate()
            }}
          >
            {save.isPending ? 'Création…' : 'Créer la commande'}
          </button>
          <p className="mm-muted">
            Prix et stock vérifiés par le serveur, comme pour une commande passée dans l’application.
          </p>
        </aside>
      </div>
    </section>
  )
}
