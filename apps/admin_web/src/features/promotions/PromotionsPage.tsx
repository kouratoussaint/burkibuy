import { SeasonSelect } from '../offers/SeasonSelect'
import { seasonStart } from '../offers/seasonStart'
import { SeasonsSection } from '../offers/SeasonsSection'
import { CategoryOptions } from '../catalog/CategoryOptions'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { money } from '../../ui/format'
import { listCategories, listProductOptions } from '../catalog/api'
import {
  type CodeDraft,
  codeProblem,
  codeToDraft,
  createPromotion,
  type DiscountKind,
  discountLabel,
  endPromotion,
  listCodes,
  listPromotions,
  NEW_CODE,
  NEW_PROMOTION,
  type PromotionDraft,
  promotionProblem,
  saveCode,
} from './promotionsApi'

const STATE_LABELS = { active: 'En cours', scheduled: 'Programmée', ended: 'Terminée' } as const
const when = (v: string | null) =>
  v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : null
const period = (a: string | null, b: string | null) =>
  a || b
    ? [when(a) ? `du ${when(a)}` : null, when(b) ? `au ${when(b)}` : null].filter(Boolean).join(' ')
    : 'Sans date de fin'

function KindValue({
  kind,
  value,
  onChange,
}: {
  kind: DiscountKind
  value: number
  onChange: (kind: DiscountKind, value: number) => void
}) {
  return (
    <div className="mm-row">
      <label className="mm-field">
        <span>Réduction</span>
        <select className="mm-input" value={kind} onChange={(e) => onChange(e.target.value as DiscountKind, value)}>
          <option value="percent">Pourcentage</option>
          <option value="amount">Montant (FCFA)</option>
        </select>
      </label>
      <label className="mm-field">
        <span>{kind === 'percent' ? 'Pourcentage (%)' : 'Montant (FCFA)'}</span>
        <input
          className="mm-input"
          type="number"
          min={1}
          max={kind === 'percent' ? 90 : undefined}
          value={value || ''}
          onChange={(e) => onChange(kind, Number(e.target.value) || 0)}
        />
      </label>
    </div>
  )
}

function Dates({
  startsAt,
  endsAt,
  onChange,
}: {
  startsAt: string
  endsAt: string
  onChange: (startsAt: string, endsAt: string) => void
}) {
  return (
    <div className="mm-row">
      <label className="mm-field">
        <span>Début (facultatif)</span>
        <input
          className="mm-input"
          type="datetime-local"
          value={startsAt}
          onChange={(e) => onChange(e.target.value, endsAt)}
        />
      </label>
      <label className="mm-field">
        <span>Fin (facultative)</span>
        <input
          className="mm-input"
          type="datetime-local"
          value={endsAt}
          onChange={(e) => onChange(startsAt, e.target.value)}
        />
      </label>
    </div>
  )
}

function PromotionsSection() {
  const queryClient = useQueryClient()
  const promotions = useQuery({ queryKey: ['promotions'], queryFn: listPromotions })
  const products = useQuery({ queryKey: ['catalog', 'product-options'], queryFn: listProductOptions })
  const categories = useQuery({ queryKey: ['catalog', 'categories'], queryFn: listCategories })
  const [draft, setDraft] = useState<PromotionDraft | null>(null)
  const [tried, setTried] = useState(false)
  const [message, setMessage] = useState<string | null>(null)
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['promotions'] })
  const create = useMutation({
    mutationFn: () => createPromotion(draft!),
    onSuccess: async (r) => {
      setDraft(null)
      setMessage(
        `Promotion appliquée à ${r.products} article${r.products > 1 ? 's' : ''}` +
          (r.skipped ? ` (${r.skipped} ignoré${r.skipped > 1 ? 's' : ''} : réduction plus forte que le prix).` : '.'),
      )
      await refresh()
    },
  })
  const end = useMutation({
    mutationFn: (id: string) => endPromotion(id),
    onSuccess: async () => {
      setMessage('Promotion terminée : les articles reviennent à leur prix normal.')
      await refresh()
    },
  })
  const problem = draft ? promotionProblem(draft) : null
  const set = (patch: Partial<PromotionDraft>) => setDraft((d) => (d ? { ...d, ...patch } : d))

  return (
    <div className="mm-tile mm-stack">
      <div className="pr-head">
        <h2>Promotions groupées</h2>
        {!draft && (
          <button
            type="button"
            className="mm-button"
            onClick={() => {
              setDraft(NEW_PROMOTION)
              setTried(false)
              setMessage(null)
            }}
          >
            + Nouvelle promotion
          </button>
        )}
      </div>
      <p className="mm-muted">
        Une réduction appliquée d’un coup à plusieurs articles ou à toute une catégorie : le prix promotionnel s’affiche
        avec l’ancien prix barré, pendant les dates choisies.
      </p>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {draft && (
        <div className="pr-form mm-stack">
          <label className="mm-field">
            <span>Nom</span>
            <input
              className="mm-input"
              value={draft.name}
              placeholder="Ex. : Soldes de fin d’année"
              onChange={(e) => set({ name: e.target.value })}
            />
          </label>
          <SeasonSelect
            className="mm-field"
            inputClass="mm-input"
            value={draft.seasonId}
            onChange={(s) => set(s ? { seasonId: s.id, name: draft.name || s.name, startsAt: seasonStart(s.starts_at), endsAt: s.ends_at.slice(0, 16) } : { seasonId: '' })}
          />
          <KindValue kind={draft.kind} value={draft.value} onChange={(kind, value) => set({ kind, value })} />
          <div className="mm-row" role="radiogroup" aria-label="Articles concernés">
            <label className="no-radio">
              <input type="radio" checked={draft.scope === 'products'} onChange={() => set({ scope: 'products' })} />
              Des articles
            </label>
            <label className="no-radio">
              <input type="radio" checked={draft.scope === 'category'} onChange={() => set({ scope: 'category' })} />
              Une catégorie
            </label>
          </div>
          {draft.scope === 'products' ? (
            <fieldset className="pr-products">
              <legend>Articles ({draft.productIds.length})</legend>
              {(products.data ?? [])
                .filter((p) => p.status !== 'archived')
                .map((p) => (
                  <label key={p.id} className="no-check">
                    <input
                      type="checkbox"
                      checked={draft.productIds.includes(p.id)}
                      onChange={(e) =>
                        set({
                          productIds: e.target.checked
                            ? [...draft.productIds, p.id]
                            : draft.productIds.filter((x) => x !== p.id),
                        })
                      }
                    />
                    {p.name}
                  </label>
                ))}
            </fieldset>
          ) : (
            <label className="mm-field">
              <span>Catégorie</span>
              <select
                className="mm-input"
                value={draft.categoryId}
                onChange={(e) => set({ categoryId: e.target.value })}
              >
                <option value="">Choisir…</option>
                <CategoryOptions list={categories.data} />
              </select>
            </label>
          )}
          <Dates
            startsAt={draft.startsAt}
            endsAt={draft.endsAt}
            onChange={(startsAt, endsAt) => set({ startsAt, endsAt })}
          />
          {tried && problem && (
            <p className="mm-banner mm-banner--error" role="alert">
              {problem}
            </p>
          )}
          {create.error && (
            <p className="mm-banner mm-banner--error" role="alert">
              {create.error.message}
            </p>
          )}
          <div className="mm-dialog__actions">
            <button type="button" className="mm-button mm-button--secondary" onClick={() => setDraft(null)}>
              Annuler
            </button>
            <button
              type="button"
              className="mm-button"
              disabled={create.isPending}
              onClick={() => {
                setTried(true)
                if (!problem) create.mutate()
              }}
            >
              Appliquer la promotion
            </button>
          </div>
        </div>
      )}
      <ul className="pr-list">
        {(promotions.data ?? []).map((p) => (
          <li key={p.id}>
            <span className="v3-grow">
              <b>{p.name}</b> · {discountLabel(p.kind, p.value)}
              <small>
                {p.category ? `Catégorie ${p.category}` : p.products.join(', ')} · {period(p.starts_at, p.ends_at)}
              </small>
            </span>
            <span className={`pr-state pr-state--${p.state}`}>{STATE_LABELS[p.state]}</span>
            {p.state !== 'ended' && (
              <button
                type="button"
                className="mm-button mm-button--ghost"
                disabled={end.isPending}
                onClick={() => end.mutate(p.id)}
              >
                Terminer
              </button>
            )}
          </li>
        ))}
        {promotions.data?.length === 0 && <li className="mm-muted">Aucune promotion pour le moment.</li>}
      </ul>
    </div>
  )
}

function CodesSection() {
  const queryClient = useQueryClient()
  const codes = useQuery({ queryKey: ['promo-codes'], queryFn: listCodes })
  const [draft, setDraft] = useState<CodeDraft | null>(null)
  const [tried, setTried] = useState(false)
  const save = useMutation({
    mutationFn: () => saveCode(draft!),
    onSuccess: async () => {
      setDraft(null)
      await queryClient.invalidateQueries({ queryKey: ['promo-codes'] })
    },
  })
  const problem = draft ? codeProblem(draft) : null
  const set = (patch: Partial<CodeDraft>) => setDraft((d) => (d ? { ...d, ...patch } : d))

  return (
    <div className="mm-tile mm-stack">
      <div className="pr-head">
        <h2>Codes promo</h2>
        {!draft && (
          <button
            type="button"
            className="mm-button"
            onClick={() => {
              setDraft(NEW_CODE)
              setTried(false)
            }}
          >
            + Nouveau code
          </button>
        )}
      </div>
      <p className="mm-muted">
        Le client saisit le code au moment de commander ; la remise s’applique aux articles (hors livraison) et figure
        sur la commande et les reçus.
      </p>
      {draft && (
        <div className="pr-form mm-stack">
          <label className="mm-field">
            <span>Code</span>
            <input
              className="mm-input pr-code"
              value={draft.code}
              placeholder="TABASKI25"
              maxLength={20}
              onChange={(e) => set({ code: e.target.value.toUpperCase() })}
            />
          </label>
          <KindValue kind={draft.kind} value={draft.value} onChange={(kind, value) => set({ kind, value })} />
          <div className="mm-row">
            <label className="mm-field">
              <span>Montant minimum d’articles (FCFA)</span>
              <input
                className="mm-input"
                type="number"
                min={0}
                value={draft.minOrder || ''}
                placeholder="0"
                onChange={(e) => set({ minOrder: Number(e.target.value) || 0 })}
              />
            </label>
            <label className="mm-field">
              <span>Utilisations au total (vide : sans limite)</span>
              <input
                className="mm-input"
                type="number"
                min={0}
                value={draft.maxUses || ''}
                onChange={(e) => set({ maxUses: Number(e.target.value) || 0 })}
              />
            </label>
          </div>
          <label className="no-check">
            <input
              type="checkbox"
              checked={draft.oncePerCustomer}
              onChange={(e) => set({ oncePerCustomer: e.target.checked })}
            />
            Une seule fois par client
          </label>
          <Dates
            startsAt={draft.startsAt}
            endsAt={draft.endsAt}
            onChange={(startsAt, endsAt) => set({ startsAt, endsAt })}
          />
          <label className="no-check">
            <input type="checkbox" checked={draft.active} onChange={(e) => set({ active: e.target.checked })} />
            Code actif
          </label>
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
          <div className="mm-dialog__actions">
            <button type="button" className="mm-button mm-button--secondary" onClick={() => setDraft(null)}>
              Annuler
            </button>
            <button
              type="button"
              className="mm-button"
              disabled={save.isPending}
              onClick={() => {
                setTried(true)
                if (!problem) save.mutate()
              }}
            >
              Enregistrer le code
            </button>
          </div>
        </div>
      )}
      <ul className="pr-list">
        {(codes.data ?? []).map((c) => (
          <li key={c.id}>
            <span className="v3-grow">
              <b className="pr-code">{c.code}</b> · {discountLabel(c.kind, c.value)}
              <small>
                {c.min_order_fcfa > 0 ? `Dès ${money(c.min_order_fcfa)} · ` : ''}
                {c.uses} utilisation{c.uses > 1 ? 's' : ''}
                {c.max_uses ? ` sur ${c.max_uses}` : ''} · {money(c.discount_total_fcfa)} de remises ·{' '}
                {period(c.starts_at, c.ends_at)}
              </small>
            </span>
            <span className={`pr-state pr-state--${c.active ? 'active' : 'ended'}`}>
              {c.active ? 'Actif' : 'Désactivé'}
            </span>
            <button
              type="button"
              className="mm-button mm-button--ghost"
              onClick={() => {
                setDraft(codeToDraft(c))
                setTried(false)
              }}
            >
              Modifier
            </button>
          </li>
        ))}
        {codes.data?.length === 0 && <li className="mm-muted">Aucun code pour le moment.</li>}
      </ul>
    </div>
  )
}

/** Boutique › Promotions et codes (lot C3). */
export function PromotionsPage() {
  const { permissions } = useSession()
  if (!permissions.has('catalog.manage')) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Catalogue ».
      </p>
    )
  }
  return (
    <section className="v3-page no-page">
      <h1 className="no-title">Promotions et codes</h1>
      <div className="st-settings-grid">
        <PromotionsSection />
        <CodesSection />
        <SeasonsSection />
      </div>
    </section>
  )
}
