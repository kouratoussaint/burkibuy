import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { getTypeTemplate, resetTypeTemplate, saveTypeTemplate, type Category } from './api'
import type { Choice, ChoiceValue, TemplateFeature, TypeTemplate } from './choices'

/** « Noir #111827, Blanc » ↔ valeurs ; la teinte n'est lue que pour un choix de couleurs. */
const valuesText = (l: ChoiceValue[]) => l.map((v) => (v.hex ? `${v.value} ${v.hex}` : v.value)).join(', ')
function parseValues(text: string, color: boolean): ChoiceValue[] {
  const out: ChoiceValue[] = []
  for (const part of text.split(',')) {
    const m = /^(.*?)\s*(#[0-9a-fA-F]{6})?$/.exec(part.trim())
    const value = (color ? (m?.[1] ?? '') : part).replace(/[·|]/g, '').trim()
    if (value && !out.some((v) => v.value.toLowerCase() === value.toLowerCase())) out.push({ value, hex: color && m?.[2] ? m[2].toUpperCase() : null })
  }
  return out
}

/** Console : choix et caractéristiques proposés aux vendeurs pour un type de produit (maquette V6-Console-Type). */
export function TemplateDialog({ category, parent, onClose }: { category: Category; parent: Category | null; onClose: () => void }) {
  const query = useQuery({ queryKey: ['catalog', 'template', category.id], queryFn: () => getTypeTemplate(category.id) })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <div className="mm-dialog mm-stack" role="dialog" aria-modal="true" aria-labelledby="template-title" onClick={(e) => e.stopPropagation()} style={{ maxWidth: 760 }}>
        <h2 id="template-title">{category.name} : choix et caractéristiques</h2>
        <p className="mm-muted">
          {parent ? `Type de produit de « ${parent.name} ». ` : ''}Ce modèle est proposé aux vendeurs quand ils créent un article de ce type. Le modifier ne change pas les articles déjà en vente.
        </p>
        {query.isPending && <p className="mm-muted">Chargement…</p>}
        {query.isError && (
          <p role="alert" className="mm-banner mm-banner--error">
            {query.error.message}
          </p>
        )}
        {query.data && <Form key={query.dataUpdatedAt} category={category} initial={query.data} onClose={onClose} />}
      </div>
    </div>
  )
}

interface ChoiceRow extends Omit<Choice, 'values'> {
  text: string
}
interface FeatureRow extends Omit<TemplateFeature, 'values'> {
  text: string
}

function Form({ category, initial, onClose }: { category: Category; initial: TypeTemplate; onClose: () => void }) {
  const queryClient = useQueryClient()
  const [choices, setChoices] = useState<ChoiceRow[]>(() => initial.choices.map((c) => ({ name: c.name, color: c.color, price: c.price, text: valuesText(c.values) })))
  const [features, setFeatures] = useState<FeatureRow[]>(() => initial.features.map((f) => ({ name: f.name, list: f.list, required: f.required, text: f.values.join(', ') })))
  const done = async () => {
    await queryClient.invalidateQueries({ queryKey: ['catalog', 'template'] })
    onClose()
  }
  const save = useMutation({
    mutationFn: () =>
      saveTypeTemplate(category.id, {
        choices: choices.filter((c) => c.name.trim()).map((c) => ({ name: c.name.trim(), color: c.color, price: c.price, values: parseValues(c.text, c.color) })),
        features: features.filter((f) => f.name.trim()).map((f) => ({ name: f.name.trim(), list: f.list, required: f.required, values: f.list ? parseValues(f.text, false).map((v) => v.value) : [] })),
      }),
    onSuccess: done,
  })
  const reset = useMutation({ mutationFn: () => resetTypeTemplate(category.id), onSuccess: done })
  const setC = (i: number, patch: Partial<ChoiceRow>) => setChoices(choices.map((c, k) => (k === i ? { ...c, ...patch } : c)))
  const setF = (i: number, patch: Partial<FeatureRow>) => setFeatures(features.map((f, k) => (k === i ? { ...f, ...patch } : f)))
  return (
    <form
      className="mm-stack"
      onSubmit={(e) => {
        e.preventDefault()
        save.mutate()
      }}
    >
      {initial.inherited_from && <p className="mm-banner mm-banner--info">Modèle repris de « {initial.inherited_from} ». Enregistrer crée un modèle propre à ce type.</p>}
      <h3>Choix du client</h3>
      {choices.length === 0 && <p className="mm-muted">Aucun choix : l’article se vend tel quel.</p>}
      {choices.map((c, i) => (
        <fieldset key={i} className="mm-tile mm-stack" aria-label={`Choix ${c.name || i + 1}`}>
          <div className="mm-grid-2">
            <label className="mm-field">
              <span>Nom</span>
              <input maxLength={40} value={c.name} placeholder="Ex. Stockage, Pointure, Poids" onChange={(e) => setC(i, { name: e.target.value })} />
            </label>
            <label className="mm-field">
              <span>Valeurs proposées, séparées par des virgules{c.color ? ' (teinte facultative, ex. Noir #111827)' : ''}</span>
              <input value={c.text} onChange={(e) => setC(i, { text: e.target.value })} />
            </label>
          </div>
          <div className="mm-toolbar">
            <label>
              <input type="checkbox" checked={c.color} onChange={(e) => setC(i, { color: e.target.checked })} /> Couleurs avec pastille
            </label>
            <label>
              <input type="checkbox" checked={c.price} onChange={(e) => setC(i, { price: e.target.checked })} /> Change le prix
            </label>
            <span className="mm-spacer" />
            <button type="button" className="mm-button mm-button--ghost" onClick={() => setChoices(choices.filter((_, k) => k !== i))}>
              Retirer
            </button>
          </div>
        </fieldset>
      ))}
      <button type="button" className="mm-button mm-button--secondary" onClick={() => setChoices([...choices, { name: '', color: false, price: false, text: '' }])}>
        + Ajouter un choix
      </button>
      <p className="mm-muted">Le vendeur peut ajouter ses propres valeurs.</p>
      <h3>Caractéristiques</h3>
      {features.map((f, i) => (
        <fieldset key={i} className="mm-tile mm-stack" aria-label={`Caractéristique ${f.name || i + 1}`}>
          <div className="mm-grid-2">
            <label className="mm-field">
              <span>Nom</span>
              <input maxLength={40} value={f.name} placeholder="Ex. État, Garantie, Origine" onChange={(e) => setF(i, { name: e.target.value })} />
            </label>
            {f.list && (
              <label className="mm-field">
                <span>Valeurs, séparées par des virgules</span>
                <input value={f.text} onChange={(e) => setF(i, { text: e.target.value })} />
              </label>
            )}
          </div>
          <div className="mm-toolbar">
            <label>
              <input type="checkbox" checked={f.list} onChange={(e) => setF(i, { list: e.target.checked })} /> Choix dans une liste
            </label>
            <label>
              <input type="checkbox" checked={f.required} onChange={(e) => setF(i, { required: e.target.checked })} /> Obligatoire
            </label>
            <span className="mm-spacer" />
            <button type="button" className="mm-button mm-button--ghost" onClick={() => setFeatures(features.filter((_, k) => k !== i))}>
              Retirer
            </button>
          </div>
        </fieldset>
      ))}
      <button type="button" className="mm-button mm-button--secondary" onClick={() => setFeatures([...features, { name: '', list: false, required: false, text: '' }])}>
        + Ajouter une caractéristique
      </button>
      {(save.error ?? reset.error) && (
        <p role="alert" className="mm-banner mm-banner--error">
          {(save.error ?? reset.error)?.message}
        </p>
      )}
      <div className="mm-dialog__actions">
        {!initial.inherited_from && category.parent_id && (
          <button type="button" className="mm-button mm-button--ghost" disabled={reset.isPending} onClick={() => reset.mutate()}>
            Reprendre le modèle de la catégorie
          </button>
        )}
        <span className="mm-spacer" />
        <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
          Annuler
        </button>
        <button type="submit" className="mm-button" disabled={save.isPending}>
          {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
        </button>
      </div>
    </form>
  )
}
