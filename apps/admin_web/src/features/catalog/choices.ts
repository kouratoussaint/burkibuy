/**
 * Choix du client et caractéristiques selon le type de produit (B72, maquettes V6 validées le 27/12/2026).
 * Partagé par « Ma boutique », la console et la fiche du site. Mêmes règles que l'application.
 */
import { z } from 'zod'

export const choiceValueSchema = z.union([
  z.string().transform((value) => ({ value, hex: null as string | null })),
  z.object({ value: z.string(), hex: z.string().nullable().optional() }).transform((v) => ({ value: v.value, hex: v.hex ?? null })),
])
export const choiceSchema = z.object({
  name: z.string(),
  color: z.boolean().optional().default(false),
  price: z.boolean().optional().default(false),
  values: z.array(choiceValueSchema).default([]),
})
export const comboPriceSchema = z.object({ values: z.array(z.string()), price: z.number().nullable(), available: z.boolean().default(true) })
export const featureSchema = z.object({ name: z.string(), value: z.string() })
export const templateSchema = z.object({
  inherited_from: z.string().nullable().optional().default(null),
  choices: z.array(choiceSchema).default([]),
  features: z
    .array(z.object({ name: z.string(), list: z.boolean().default(false), required: z.boolean().default(false), values: z.array(choiceValueSchema).default([]) }))
    .default([])
    .transform((l) => l.map((f) => ({ ...f, values: f.values.map((v) => v.value) }))),
})

export type ChoiceValue = z.infer<typeof choiceValueSchema>
export type Choice = z.infer<typeof choiceSchema>
export type ComboPrice = z.infer<typeof comboPriceSchema>
export type Feature = z.infer<typeof featureSchema>
export type TypeTemplate = z.infer<typeof templateSchema>
export type TemplateFeature = TypeTemplate['features'][number]
export const EMPTY_TEMPLATE: TypeTemplate = { inherited_from: null, choices: [], features: [] }

const lc = (s: string) => s.toLowerCase()
export const comboKey = (values: string[]) => values.map(lc).join('|')

/** Toutes les combinaisons des valeurs (dans l'ordre). */
export function combinations(lists: string[][]): string[][] {
  return lists.reduce<string[][]>((out, l) => out.flatMap((c) => l.map((v) => [...c, v])), [[]])
}

// ---------------------------------------------------------------------------- saisie (vendeur, console)
export interface ChoiceDraft {
  name: string
  color: boolean
  price: boolean
  offered: ChoiceValue[]
  picked: string[]
}
export interface ChoicesState {
  drafts: ChoiceDraft[]
  prices: Record<string, string>
  off: string[]
  features: Feature[]
}

export function stateFromOptions(o: { choices?: Choice[]; prices?: ComboPrice[]; features?: Feature[] } | null): ChoicesState {
  return {
    drafts: (o?.choices ?? []).map((c) => ({ name: c.name, color: c.color, price: c.price, offered: [...c.values], picked: c.values.map((v) => v.value) })),
    prices: Object.fromEntries((o?.prices ?? []).map((p) => [comboKey(p.values), p.price == null ? '' : String(p.price)])),
    off: (o?.prices ?? []).filter((p) => !p.available).map((p) => comboKey(p.values)),
    features: [...(o?.features ?? [])],
  }
}

const isPicked = (d: ChoiceDraft, v: string) => d.picked.some((p) => lc(p) === lc(v))

/** Modèle du type : valeurs ajoutées aux choix présents, choix absents ajoutés sans valeur cochée.
 *  [replace] (nouvel article) : retire les choix sans valeur cochée qui ne sont plus dans le modèle. */
export function applyTemplate(s: ChoicesState, t: TypeTemplate, replace: boolean): ChoicesState {
  const drafts = (replace ? s.drafts.filter((d) => d.picked.length > 0 || t.choices.some((c) => lc(c.name) === lc(d.name))) : s.drafts).map((d) => ({ ...d, offered: [...d.offered] }))
  for (const c of t.choices) {
    const d = drafts.find((x) => lc(x.name) === lc(c.name))
    if (!d) {
      drafts.push({ name: c.name, color: c.color, price: c.price, offered: [...c.values], picked: [] })
      continue
    }
    for (const v of c.values) if (!d.offered.some((o) => lc(o.value) === lc(v.value))) d.offered.push(v)
    if (d.picked.length === 0) d.price = c.price
  }
  return { ...s, drafts }
}

export const activeDrafts = (s: ChoicesState) => s.drafts.filter((d) => d.picked.length > 0)
export const pickedValues = (d: ChoiceDraft) => d.offered.filter((v) => isPicked(d, v.value))
export const combinationCount = (s: ChoicesState) => activeDrafts(s).reduce((n, d) => n * d.picked.length, 1)

/** Combinaisons des choix qui changent le prix. */
export function priceCombos(s: ChoicesState): string[][] {
  const p = activeDrafts(s).filter((d) => d.price)
  return p.length ? combinations(p.map((d) => pickedValues(d).map((v) => v.value))) : []
}

export function toggleValue(s: ChoicesState, i: number, value: string): ChoicesState {
  return {
    ...s,
    drafts: s.drafts.map((d, k) => (k !== i ? d : { ...d, picked: isPicked(d, value) ? d.picked.filter((p) => lc(p) !== lc(value)) : [...d.picked, value] })),
  }
}

/** Valeurs saisies en une fois, séparées par un point-virgule (B98) : sans vide ni doublon. Même règle que l'application. */
export function splitValues(text: string): string[] {
  const out: string[] = []
  for (const part of text.split(';')) {
    const v = part.replace(/[·|]/g, '').trim()
    if (v && !out.some((o) => lc(o) === lc(v))) out.push(v)
  }
  return out
}

export function addValue(s: ChoicesState, i: number, v: ChoiceValue): ChoicesState {
  const value = v.value.replace(/[·|]/g, '').trim()
  if (!value) return s
  return {
    ...s,
    drafts: s.drafts.map((d, k) =>
      k !== i ? d : { ...d, offered: d.offered.some((o) => lc(o.value) === lc(value)) ? d.offered : [...d.offered, { value, hex: d.color ? v.hex : null }], picked: isPicked(d, value) ? d.picked : [...d.picked, value] },
    ),
  }
}

/** Valeur saisie en FCFA ; null si vide ou invalide. */
const fcfa = (s: string | undefined) => {
  const d = (s ?? '').replace(/[\s.,\u202f]/g, '')
  return /^\d{1,9}$/.test(d) ? Number(d) : null
}

export function choicesForSave(s: ChoicesState): { choices: Choice[]; prices: ComboPrice[] } {
  return {
    choices: activeDrafts(s).map((d) => ({ name: d.name, color: d.color, price: d.price, values: pickedValues(d) })),
    prices: priceCombos(s).map((c) => ({ values: c, price: fcfa(s.prices[comboKey(c)]), available: !s.off.includes(comboKey(c)) })),
  }
}

export const featureValue = (s: ChoicesState, name: string) => s.features.find((f) => lc(f.name) === lc(name))?.value.trim() ?? ''
export function setFeature(s: ChoicesState, name: string, value: string): ChoicesState {
  const others = s.features.filter((f) => lc(f.name) !== lc(name))
  return { ...s, features: [...others, { name, value }] }
}
/** Caractéristiques saisies hors du modèle (articles d'avant, autre type). */
export const extraFeatures = (s: ChoicesState, t: TypeTemplate) => s.features.filter((f) => !t.features.some((x) => lc(x.name) === lc(f.name))).map((f) => f.name)

export function featuresForSave(s: ChoicesState, t: TypeTemplate): Feature[] {
  const names = [...t.features.map((f) => f.name), ...extraFeatures(s, t)]
  return names.flatMap((name) => (featureValue(s, name) ? [{ name, value: featureValue(s, name) }] : []))
}
export const missingRequired = (s: ChoicesState, t: TypeTemplate) => t.features.find((f) => f.required && !featureValue(s, f.name))?.name ?? null

/** Première erreur de saisie des choix, ou null. */
export function choicesError(s: ChoicesState, t: TypeTemplate): string | null {
  const missing = missingRequired(s, t)
  if (missing) return `Indiquez « ${missing} » : obligatoire pour ce type de produit.`
  if (combinationCount(s) > 300) return 'Trop de combinaisons : 300 au plus. Retirez des valeurs.'
  if (priceCombos(s).some((c) => (s.prices[comboKey(c)] ?? '').trim() && fcfa(s.prices[comboKey(c)]) == null)) return 'Prix selon le choix : des chiffres seulement.'
  return null
}

// ---------------------------------------------------------------------------- fiche du client
export interface VariantOption {
  name: string
  value: string
  hex?: string | null
  color?: boolean
}
export interface ChoosableVariant {
  id: string
  available: boolean
  price: number
  size: string | null
  color: string | null
  hex: string | null
  options?: VariantOption[]
}

/** Valeur d'une combinaison pour un choix ; articles d'avant B72 : taille et couleur. */
export function optionOf(v: ChoosableVariant, choice: string): string | null {
  const k = lc(choice)
  if (v.options?.length) return v.options.find((o) => lc(o.name) === k)?.value ?? null
  return k === 'taille' ? v.size : k === 'couleur' ? v.color : null
}

/** Choix proposés : ceux de l'article, sinon déduits des combinaisons. */
export function choiceList(choices: Choice[] | undefined, variants: ChoosableVariant[]): Choice[] {
  if (choices?.length) return choices
  const out: Choice[] = []
  const add = (name: string, value: string, hex: string | null, color: boolean) => {
    let c = out.find((x) => lc(x.name) === lc(name))
    if (!c) out.push((c = { name, color, price: false, values: [] }))
    if (!c.values.some((x) => lc(x.value) === lc(value))) c.values.push({ value, hex })
  }
  for (const v of variants) {
    if (v.options?.length) v.options.forEach((o) => add(o.name, o.value, o.hex ?? null, Boolean(o.color)))
    else {
      if (v.size) add('Taille', v.size, null, false)
      if (v.color) add('Couleur', v.color, v.hex, true)
    }
  }
  return out
}

export type Selection = Record<string, string>
const matches = (v: ChoosableVariant, sel: Selection, except?: string) => Object.entries(sel).every(([k, x]) => k === except || lc(optionOf(v, k) ?? '') === lc(x))

export function variantFor<V extends ChoosableVariant>(variants: V[], sel: Selection): V | null {
  return variants.find((v) => matches(v, sel)) ?? null
}
export function choiceAvailable(variants: ChoosableVariant[], choice: string, value: string, sel: Selection): boolean {
  const k = lc(choice)
  return variants.some((v) => v.available && lc(optionOf(v, k) ?? '') === lc(value) && matches(v, sel, k))
}
export function choicePrice(variants: ChoosableVariant[], choice: string, value: string, sel: Selection): number | null {
  const k = lc(choice)
  const prices = variants.filter((v) => v.available && lc(optionOf(v, k) ?? '') === lc(value) && matches(v, sel, k)).map((v) => v.price)
  return prices.length ? Math.min(...prices) : null
}

/** Choix à une seule valeur et première couleur disponible pris d'office ; [chosen] l'emporte. */
export function defaultSelection(choices: Choice[], variants: ChoosableVariant[], chosen: Selection): Selection {
  const out: Selection = {}
  let colorDone = false
  for (const c of choices) {
    const k = lc(c.name)
    if (c.values.length === 1) out[k] = c.values[0]!.value
    else if (c.color && !colorDone && !(k in chosen)) {
      const first = c.values.find((v) => choiceAvailable(variants, c.name, v.value, {}))
      if (first) out[k] = first.value
    }
    if (c.color) colorDone = true
  }
  return { ...out, ...chosen }
}
export const missingChoice = (choices: Choice[], sel: Selection) => choices.find((c) => !(lc(c.name) in sel)) ?? null

/** Nouvelle sélection après un choix : une autre valeur incompatible passe à la première valeur disponible. */
export function pickChoice(choices: Choice[], variants: ChoosableVariant[], sel: Selection, choice: Choice, value: string): Selection {
  const k = lc(choice.name)
  const next = { ...sel, [k]: value }
  if (variantFor(variants, next)?.available) return next
  const out: Selection = { [k]: value }
  for (const [key, v] of Object.entries(sel)) if (key !== k && choiceAvailable(variants, key, v, { [k]: value })) out[key] = v
  for (const c of choices) {
    const ck = lc(c.name)
    if (!(ck in sel) || ck in out) continue
    const v = c.values.find((x) => choiceAvailable(variants, c.name, x.value, out))
    if (v) out[ck] = v.value
  }
  return out
}
