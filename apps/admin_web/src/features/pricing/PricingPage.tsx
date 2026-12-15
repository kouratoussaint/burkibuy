import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { listProductOptions } from '../catalog/api'
import { listTechniques } from '../personalization/zonesApi'
import {
  addRule,
  createDraft,
  deleteDraft,
  deleteRule,
  describeRule,
  ELEMENT_TYPES,
  listRules,
  listCities,
  listRuleSets,
  MEASURES,
  publishRuleSet,
  RULE_KINDS,
  SET_STATUS,
  updateRuleSet,
  type Rule,
  type RuleInput,
  type RuleKind,
  type RuleSet,
} from './pricingApi'

/**
 * Tarification (lot 6.1) : grilles versionnées. Un brouillon se modifie (pricing.manage) puis se
 * publie (pricing.publish) ; la grille active précédente est retirée ; une grille publiée est figée.
 */
export function PricingPage() {
  const { permissions } = useSession()
  const canManage = permissions.has('pricing.manage')
  const canPublish = permissions.has('pricing.publish')
  const queryClient = useQueryClient()
  const sets = useQuery({ queryKey: ['pricing', 'sets'], queryFn: listRuleSets })
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const list = sets.data ?? []
  const selected = list.find((s) => s.id === selectedId) ?? list.find((s) => s.status === 'active') ?? list[0] ?? null
  const active = list.find((s) => s.status === 'active')
  const invalidate = () => queryClient.invalidateQueries({ queryKey: ['pricing'] })
  const create = useMutation({
    mutationFn: () => createDraft(selected?.id ?? null),
    onSuccess: async (id) => {
      await invalidate()
      setSelectedId(id)
    },
  })

  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Tarification</h1>
        {canManage && (
          <button type="button" className="mm-button" disabled={create.isPending} onClick={() => create.mutate()}>
            + Nouvelle version
          </button>
        )}
      </header>
      {active?.is_sample && (
        <p className="mm-banner mm-banner--warning" role="alert">
          La grille active (v{active.version_no}) contient des <strong>tarifs fictifs</strong> : à remplacer par les tarifs de
          la boutique avant toute vente.
        </p>
      )}
      {!active && !sets.isPending && (
        <p className="mm-banner mm-banner--warning" role="alert">
          Aucune grille publiée : les prix ne peuvent pas être calculés.
        </p>
      )}
      {create.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {create.error.message}
        </p>
      )}
      <div className="mm-tile mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Version</th>
              <th>Nom</th>
              <th>Statut</th>
              <th>En vigueur depuis</th>
            </tr>
          </thead>
          <tbody>
            {list.map((s) => (
              <tr key={s.id} aria-selected={s.id === selected?.id} onClick={() => setSelectedId(s.id)} style={{ cursor: 'pointer' }}>
                <td>v{s.version_no}</td>
                <td>
                  {s.name} {s.is_sample && <span className="mm-badge mm-badge--error">Tarifs fictifs</span>}
                </td>
                <td>
                  <span className={s.status === 'active' ? 'mm-badge mm-badge--success' : 'mm-badge'}>{SET_STATUS[s.status]}</span>
                </td>
                <td>{s.effective_from ? new Date(s.effective_from).toLocaleString('fr-FR') : '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {selected && (
        <RuleSetDetail key={selected.id} set={selected} canManage={canManage} canPublish={canPublish} onChanged={invalidate} onDeleted={() => setSelectedId(null)} />
      )}
    </section>
  )
}

function RuleSetDetail(props: { set: RuleSet; canManage: boolean; canPublish: boolean; onChanged: () => Promise<unknown>; onDeleted: () => void }) {
  const { set } = props
  const draft = set.status === 'draft'
  const editable = draft && props.canManage
  const rules = useQuery({ queryKey: ['pricing', 'rules', set.id], queryFn: () => listRules(set.id) })
  const products = useQuery({ queryKey: ['catalog', 'product-options'], queryFn: listProductOptions })
  const techniques = useQuery({ queryKey: ['techniques'], queryFn: listTechniques, staleTime: 10 * 60_000 })
  const cities = useQuery({ queryKey: ['address', 'cities'], queryFn: listCities, staleTime: 10 * 60_000 })
  const names = {
    products: new Map((products.data ?? []).map((p) => [p.id, p.name])),
    techniques: new Map((techniques.data ?? []).map((t) => [t.code, t.name])),
  }
  const [name, setName] = useState(set.name)
  const [notes, setNotes] = useState(set.notes ?? '')
  const [sample, setSample] = useState(set.is_sample)
  const [message, setMessage] = useState<string | null>(null)
  const done = (m: string) => async () => {
    setMessage(m)
    await props.onChanged()
  }
  const saveInfo = useMutation({ mutationFn: () => updateRuleSet(set.id, { name: name.trim(), notes: notes.trim() || null, is_sample: sample }), onSuccess: done('Grille enregistrée.') })
  const publish = useMutation({ mutationFn: () => publishRuleSet(set.id), onSuccess: done(`Version ${set.version_no} publiée : elle s’applique aux nouveaux devis.`) })
  const remove = useMutation({
    mutationFn: () => deleteDraft(set.id),
    onSuccess: async () => {
      await props.onChanged()
      props.onDeleted()
    },
  })
  const removeRule = useMutation({ mutationFn: deleteRule, onSuccess: () => rules.refetch() })
  const error = saveInfo.error ?? publish.error ?? remove.error ?? removeRule.error

  const byKind = new Map<RuleKind, Rule[]>()
  for (const r of rules.data ?? []) byKind.set(r.kind, [...(byKind.get(r.kind) ?? []), r])

  return (
    <div className="mm-tile mm-stack">
      <h2 className="mm-tile__title">
        Version {set.version_no} · {SET_STATUS[set.status]}
      </h2>
      {!draft && <p className="mm-muted">Grille publiée : elle ne se modifie plus. Créez une nouvelle version pour changer les tarifs.</p>}
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {editable && (
        <div className="mm-grid-2">
          <label className="mm-field">
            <span>Nom de la grille</span>
            <input className="mm-input" maxLength={80} value={name} onChange={(e) => setName(e.target.value)} />
          </label>
          <label className="mm-field">
            <span>Notes</span>
            <input className="mm-input" maxLength={500} value={notes} onChange={(e) => setNotes(e.target.value)} />
          </label>
          <label>
            <input type="checkbox" checked={sample} onChange={(e) => setSample(e.target.checked)} /> Tarifs fictifs (grille d’essai)
          </label>
          <button type="button" className="mm-button mm-button--secondary" disabled={!name.trim() || saveInfo.isPending} onClick={() => saveInfo.mutate()}>
            Enregistrer la grille
          </button>
        </div>
      )}
      {set.notes && !editable && <p className="mm-muted">{set.notes}</p>}

      {(Object.keys(RULE_KINDS) as RuleKind[]).map((kind) => (
        <div key={kind}>
          <h3>{RULE_KINDS[kind]}</h3>
          {(byKind.get(kind) ?? []).length === 0 ? (
            <p className="mm-muted">Aucune règle.</p>
          ) : (
            <ul>
              {byKind.get(kind)!.map((r) => (
                <li key={r.id}>
                  {describeRule(r, names)}{' '}
                  {editable && (
                    <button type="button" className="mm-link" aria-label={`Supprimer : ${describeRule(r, names)}`} onClick={() => removeRule.mutate(r.id)}>
                      Supprimer
                    </button>
                  )}
                </li>
              ))}
            </ul>
          )}
        </div>
      ))}

      {editable && (
        <RuleForm
          ruleSetId={set.id}
          products={products.data ?? []}
          techniques={techniques.data ?? []}
          cities={cities.data ?? []}
          nextPosition={(rules.data?.length ?? 0) + 1}
          onAdded={() => rules.refetch()}
        />
      )}

      <div className="mm-action-bar">
        {editable && (
          <button type="button" className="mm-button mm-button--ghost" disabled={remove.isPending} onClick={() => remove.mutate()}>
            Supprimer ce brouillon
          </button>
        )}
        {draft && props.canPublish && (
          <button type="button" className="mm-button" disabled={publish.isPending} onClick={() => publish.mutate()}>
            Publier la version {set.version_no}
          </button>
        )}
      </div>
    </div>
  )
}

const empty = (ruleSetId: string, kind: RuleKind): RuleInput => ({
  rule_set_id: ruleSetId,
  kind,
  product_id: null,
  variant_id: null,
  technique_code: null,
  zone_code: null,
  element_type: null,
  city: null,
  amount_fcfa: null,
  rate_fcfa_per_cm2: null,
  measure: null,
  min_quantity: null,
  discount_percent: null,
})

function RuleForm(props: {
  ruleSetId: string
  products: { id: string; name: string }[]
  techniques: { code: string; name: string }[]
  cities: string[]
  nextPosition: number
  onAdded: () => void
}) {
  const [kind, setKind] = useState<RuleKind>('base_price')
  const [rule, setRule] = useState<RuleInput>(empty(props.ruleSetId, 'base_price'))
  const set = (patch: Partial<RuleInput>) => setRule((r) => ({ ...r, ...patch }))
  const add = useMutation({
    mutationFn: () => addRule(rule, props.nextPosition),
    onSuccess: () => {
      setRule(empty(props.ruleSetId, kind))
      props.onAdded()
    },
  })
  const needs = {
    amount: kind !== 'surface' && kind !== 'quantity_tier',
    product: ['base_price', 'surface', 'zone_fee', 'technique_setup', 'content_fee', 'minimum_charge'].includes(kind),
    technique: ['surface', 'zone_fee', 'technique_setup', 'content_fee'].includes(kind),
    zone: ['surface', 'zone_fee', 'content_fee'].includes(kind),
  }
  const int = (v: string) => (v === '' ? null : Math.round(Number(v)))
  const dec = (v: string) => (v === '' ? null : Number(v))

  return (
    <form
      className="mm-stack"
      onSubmit={(e) => {
        e.preventDefault()
        add.mutate()
      }}
    >
      <h3>Ajouter une règle</h3>
      {add.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {add.error.message}
        </p>
      )}
      <div className="mm-grid-2">
        <label className="mm-field">
          <span>Type de règle</span>
          <select
            className="mm-input"
            value={kind}
            onChange={(e) => {
              const k = e.target.value as RuleKind
              setKind(k)
              setRule(empty(props.ruleSetId, k))
            }}
          >
            {(Object.keys(RULE_KINDS) as RuleKind[]).map((k) => (
              <option key={k} value={k}>
                {RULE_KINDS[k]}
              </option>
            ))}
          </select>
        </label>
        {needs.amount && (
          <label className="mm-field">
            <span>Montant (FCFA)</span>
            <input className="mm-input" type="number" min={0} required value={rule.amount_fcfa ?? ''} onChange={(e) => set({ amount_fcfa: int(e.target.value) })} />
          </label>
        )}
        {kind === 'surface' && (
          <>
            <label className="mm-field">
              <span>FCFA par cm²</span>
              <input className="mm-input" type="number" min={0} step="any" required value={rule.rate_fcfa_per_cm2 ?? ''} onChange={(e) => set({ rate_fcfa_per_cm2: dec(e.target.value) })} />
            </label>
            <label className="mm-field">
              <span>Surface mesurée (M2)</span>
              <select className="mm-input" required value={rule.measure ?? ''} onChange={(e) => set({ measure: (e.target.value || null) as RuleInput['measure'] })}>
                <option value="">Choisir…</option>
                {Object.entries(MEASURES).map(([k, v]) => (
                  <option key={k} value={k}>
                    {v}
                  </option>
                ))}
              </select>
            </label>
          </>
        )}
        {kind === 'quantity_tier' && (
          <>
            <label className="mm-field">
              <span>À partir de (articles)</span>
              <input className="mm-input" type="number" min={1} required value={rule.min_quantity ?? ''} onChange={(e) => set({ min_quantity: int(e.target.value) })} />
            </label>
            <label className="mm-field">
              <span>Remise (%)</span>
              <input className="mm-input" type="number" min={0} max={90} step="any" required value={rule.discount_percent ?? ''} onChange={(e) => set({ discount_percent: dec(e.target.value) })} />
            </label>
          </>
        )}
        {kind === 'content_fee' && (
          <label className="mm-field">
            <span>Contenu (M4)</span>
            <select className="mm-input" required value={rule.element_type ?? ''} onChange={(e) => set({ element_type: (e.target.value || null) as RuleInput['element_type'] })}>
              <option value="">Choisir…</option>
              {Object.entries(ELEMENT_TYPES).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </label>
        )}
        {needs.product && (
          <label className="mm-field">
            <span>Article (vide : tous)</span>
            <select className="mm-input" value={rule.product_id ?? ''} onChange={(e) => set({ product_id: e.target.value || null })}>
              <option value="">Tous les articles</option>
              {props.products.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name}
                </option>
              ))}
            </select>
          </label>
        )}
        {needs.technique && (
          <label className="mm-field">
            <span>Technique{kind === 'technique_setup' ? '' : ' (vide : toutes)'}</span>
            <select className="mm-input" required={kind === 'technique_setup'} value={rule.technique_code ?? ''} onChange={(e) => set({ technique_code: e.target.value || null })}>
              <option value="">{kind === 'technique_setup' ? 'Choisir…' : 'Toutes'}</option>
              {props.techniques.map((t) => (
                <option key={t.code} value={t.code}>
                  {t.name}
                </option>
              ))}
            </select>
          </label>
        )}
        {needs.zone && (
          <label className="mm-field">
            <span>Code de zone (vide : toutes)</span>
            <input className="mm-input" maxLength={40} placeholder="ex. poitrine" value={rule.zone_code ?? ''} onChange={(e) => set({ zone_code: e.target.value.trim() || null })} />
          </label>
        )}
        {kind === 'delivery' && (
          <label className="mm-field" title="Les frais d’une ville priment ; les frais par défaut valent aussi pour « Autre localité ».">
            <span>Ville</span>
            <select className="mm-input" value={rule.city ?? ''} onChange={(e) => set({ city: e.target.value || null })}>
              <option value="">Toutes les autres villes (frais par défaut)</option>
              {props.cities.map((c) => (
                <option key={c} value={c}>
                  {c}
                </option>
              ))}
            </select>
          </label>
        )}
      </div>
      <button type="submit" className="mm-button mm-button--secondary" disabled={add.isPending}>
        Ajouter la règle
      </button>
    </form>
  )
}
