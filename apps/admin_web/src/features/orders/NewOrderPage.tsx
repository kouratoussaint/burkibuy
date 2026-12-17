import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useNavigate } from 'react-router'
import { useSession } from '../../app/session-context'
import { money } from '../../ui/format'
import { listProductOptions, listVariants } from '../catalog/api'
import { listCities } from '../pricing/pricingApi'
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
} from './newOrderApi'

const EMPTY: NewOrderInput = {
  phone: '',
  lastName: '',
  firstName: '',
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
  const [pick, setPick] = useState({ productId: '', color: '', size: '', quantity: 1 })
  const [lineError, setLineError] = useState<string | null>(null)
  const [tried, setTried] = useState(false)

  const products = useQuery({ queryKey: ['catalog', 'product-options'], queryFn: listProductOptions, enabled: allowed })
  const variants = useQuery({
    queryKey: ['catalog', 'variants', pick.productId],
    queryFn: () => listVariants(pick.productId),
    enabled: allowed && pick.productId !== '',
  })
  const cities = useQuery({ queryKey: ['cities'], queryFn: listCities, enabled: allowed })

  const live = (variants.data ?? []).filter((v) => !v.archived_at && v.availability === 'available')
  const colors = [...new Set(live.map((v) => v.color_name ?? ''))]
  const sizes = [...new Set(live.filter((v) => (v.color_name ?? '') === pick.color).map((v) => v.size ?? ''))]
  const variant = live.find((v) => (v.color_name ?? '') === pick.color && (v.size ?? '') === pick.size)

  const lookup = useMutation({
    mutationFn: (phone: string) => findCustomer(phone),
    onSuccess: (c) => {
      setFound(c)
      set({ customerId: c?.id ?? null })
    },
  })
  const addLine = useMutation({
    mutationFn: async () => {
      if (!variant) throw new Error('Choisissez la couleur et la taille.')
      const same = form.lines.find((l) => l.variantId === variant.id)
      const quantity = (same?.quantity ?? 0) + pick.quantity
      const total = await quoteLine(pick.productId, variant.id, quantity)
      return { same, quantity, total }
    },
    onSuccess: ({ same, quantity, total }) => {
      const name = products.data?.find((p) => p.id === pick.productId)?.name ?? 'Article'
      const line = {
        key: variant!.id,
        productId: pick.productId,
        productName: name,
        variantId: variant!.id,
        color: variant!.color_name,
        size: variant!.size,
        quantity,
        totalFcfa: total,
      }
      set({ lines: same ? form.lines.map((l) => (l.key === same.key ? line : l)) : [...form.lines, line] })
      setPick({ productId: pick.productId, color: '', size: '', quantity: 1 })
      setLineError(null)
    },
    onError: (e) => setLineError(e instanceof Error ? e.message : String(e)),
  })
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

  const totals = newOrderTotals(form)
  const problem = newOrderProblem(form)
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
                    set({ phone: e.target.value, customerId: null })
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
                {found.is_guest ? ' · sans compte' : ''}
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
            <div className="no-pick">
              <label className="mm-field">
                <span>Article</span>
                <select
                  className="mm-input"
                  value={pick.productId}
                  onChange={(e) => setPick({ productId: e.target.value, color: '', size: '', quantity: 1 })}
                >
                  <option value="">Choisir…</option>
                  {(products.data ?? [])
                    .filter((p) => p.status === 'published')
                    .map((p) => (
                      <option key={p.id} value={p.id}>
                        {p.name}
                      </option>
                    ))}
                </select>
              </label>
              <label className="mm-field">
                <span>Couleur</span>
                <select
                  className="mm-input"
                  value={pick.color}
                  disabled={!pick.productId}
                  onChange={(e) => setPick({ ...pick, color: e.target.value, size: '' })}
                >
                  <option value="">Choisir…</option>
                  {colors.map((c) => (
                    <option key={c} value={c}>
                      {c || 'Unique'}
                    </option>
                  ))}
                </select>
              </label>
              <label className="mm-field">
                <span>Taille</span>
                <select
                  className="mm-input"
                  value={pick.size}
                  disabled={!pick.productId}
                  onChange={(e) => setPick({ ...pick, size: e.target.value })}
                >
                  <option value="">Choisir…</option>
                  {sizes.map((s) => (
                    <option key={s} value={s}>
                      {s || 'Unique'}
                    </option>
                  ))}
                </select>
              </label>
              <label className="mm-field no-qty">
                <span>Quantité</span>
                <input
                  className="mm-input"
                  type="number"
                  min={1}
                  max={99}
                  value={pick.quantity}
                  onChange={(e) => setPick({ ...pick, quantity: Math.max(1, Number(e.target.value) || 1) })}
                />
              </label>
              <button
                type="button"
                className="mm-button"
                disabled={!variant || addLine.isPending}
                onClick={() => addLine.mutate()}
              >
                Ajouter
              </button>
            </div>
            {lineError && (
              <p className="mm-banner mm-banner--error" role="alert">
                {lineError}
              </p>
            )}
          </div>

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
                <dt>Livraison</dt>
                <dd>{form.deliveryFee == null ? 'à indiquer' : money(totals.fee)}</dd>
              </>
            )}
            <dt className="no-totals__total">Total</dt>
            <dd className="no-totals__total">{money(totals.total)}</dd>
          </dl>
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
