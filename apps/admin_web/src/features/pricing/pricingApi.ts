import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Grilles tarifaires versionnées (lot 6.1, ADR-008). Lecture : pricing.read ou pricing.manage ;
 * brouillons : pricing.manage ; publication : pricing.publish (RPC). Une grille publiée est figée.
 */
export const RULE_KINDS = {
  base_price: 'Prix de base de l’article',
  surface: 'Impression à la surface',
  zone_fee: 'Forfait par zone imprimée',
  technique_setup: 'Préparation (par technique, une fois par ligne)',
  content_fee: 'Supplément selon le contenu',
  quantity_tier: 'Remise par quantité',
  minimum_charge: 'Montant minimal d’une ligne',
  delivery: 'Livraison',
} as const
export type RuleKind = keyof typeof RULE_KINDS
export const SET_STATUS = { draft: 'Brouillon', active: 'Active', retired: 'Retirée' } as const
export const ELEMENT_TYPES = { text: 'Texte', image: 'Image', shape: 'Forme' } as const
export const MEASURES = { zone: 'Zone entière', design: 'Boîte englobante de la création' } as const

const num = z.union([z.number(), z.string()]).transform(Number)

export const ruleSetSchema = z.object({
  id: z.uuid(),
  version_no: z.number(),
  name: z.string(),
  is_sample: z.boolean(),
  status: z.enum(['draft', 'active', 'retired']),
  effective_from: z.string().nullable(),
  notes: z.string().nullable(),
})
export type RuleSet = z.infer<typeof ruleSetSchema>

export const ruleSchema = z.object({
  id: z.uuid(),
  rule_set_id: z.uuid(),
  kind: z.enum(['base_price', 'surface', 'zone_fee', 'technique_setup', 'content_fee', 'quantity_tier', 'minimum_charge', 'delivery']),
  product_id: z.uuid().nullable(),
  variant_id: z.uuid().nullable(),
  technique_code: z.string().nullable(),
  zone_code: z.string().nullable(),
  element_type: z.enum(['text', 'image', 'shape']).nullable(),
  city: z.string().nullable(),
  amount_fcfa: z.number().nullable(),
  rate_fcfa_per_cm2: num.nullable(),
  measure: z.enum(['zone', 'design']).nullable(),
  min_quantity: z.number().nullable(),
  discount_percent: num.nullable(),
  position: z.number(),
})
export type Rule = z.infer<typeof ruleSchema>
export type RuleInput = Omit<Rule, 'id' | 'position'>

function fail(error: { code?: string; message: string } | null): asserts error is null {
  if (error) throw new Error(toFrench(error))
}

export async function listRuleSets(): Promise<RuleSet[]> {
  const { data, error } = await supabase
    .from('pricing_rule_sets')
    .select('id, version_no, name, is_sample, status, effective_from, notes')
    .order('version_no', { ascending: false })
  fail(error)
  return z.array(ruleSetSchema).parse(data ?? [])
}

export async function listRules(ruleSetId: string): Promise<Rule[]> {
  const { data, error } = await supabase
    .from('pricing_rules')
    .select(
      'id, rule_set_id, kind, product_id, variant_id, technique_code, zone_code, element_type, city, amount_fcfa, rate_fcfa_per_cm2, measure, min_quantity, discount_percent, position',
    )
    .eq('rule_set_id', ruleSetId)
    .order('position')
  fail(error)
  return z.array(ruleSchema).parse(data ?? [])
}

export async function createDraft(from: string | null, name?: string): Promise<string> {
  const { data, error } = await supabase.rpc('create_pricing_draft', { p_from: from, p_name: name ?? null })
  fail(error)
  return z.uuid().parse(data)
}

export async function publishRuleSet(id: string) {
  const { error } = await supabase.rpc('publish_pricing_rule_set', { p_id: id })
  fail(error)
}

export async function updateRuleSet(id: string, patch: { name: string; notes: string | null; is_sample: boolean }) {
  const { error } = await supabase.from('pricing_rule_sets').update(patch).eq('id', id)
  fail(error)
}

export async function deleteDraft(id: string) {
  const { error } = await supabase.from('pricing_rule_sets').delete().eq('id', id)
  fail(error)
}

export async function addRule(rule: RuleInput, position: number) {
  const { error } = await supabase.from('pricing_rules').insert({ ...rule, position })
  fail(error)
}

export async function deleteRule(id: string) {
  const { error } = await supabase.from('pricing_rules').delete().eq('id', id)
  fail(error)
}

const fcfa = (n: number) => `${n.toLocaleString('fr-FR')} FCFA`

/** Phrase lisible d'une règle (mêmes libellés qu'Android). */
export function describeRule(r: Rule, names: { products: Map<string, string>; techniques: Map<string, string> }): string {
  const scope = [
    r.product_id ? names.products.get(r.product_id) ?? 'produit' : null,
    r.technique_code ? names.techniques.get(r.technique_code) ?? r.technique_code : null,
    r.zone_code ? `zone « ${r.zone_code} »` : null,
  ].filter(Boolean)
  const where = scope.length ? ` (${scope.join(', ')})` : ' (tous)'
  switch (r.kind) {
    case 'base_price':
      return `${fcfa(r.amount_fcfa ?? 0)} par article${where}`
    case 'surface':
      return `${(r.rate_fcfa_per_cm2 ?? 0).toLocaleString('fr-FR')} FCFA par cm² et par article, mesure : ${MEASURES[r.measure ?? 'zone'].toLowerCase()}${where}`
    case 'zone_fee':
      return `${fcfa(r.amount_fcfa ?? 0)} par zone imprimée et par article${where}`
    case 'technique_setup':
      return `${fcfa(r.amount_fcfa ?? 0)} une fois par ligne${where}`
    case 'content_fee':
      return `${fcfa(r.amount_fcfa ?? 0)} par zone contenant : ${ELEMENT_TYPES[r.element_type ?? 'text'].toLowerCase()}${where}`
    case 'quantity_tier':
      return `−${(r.discount_percent ?? 0).toLocaleString('fr-FR')} % à partir de ${r.min_quantity} articles`
    case 'minimum_charge':
      return `Ligne d’au moins ${fcfa(r.amount_fcfa ?? 0)}${where}`
    case 'delivery':
      return `${fcfa(r.amount_fcfa ?? 0)}${r.city ? ` (${r.city})` : ' (par défaut)'}`
  }
}

/** Villes proposées dans les adresses (paramètre public `address.cities`) : frais de livraison par ville. */
export async function listCities(): Promise<string[]> {
  const { data, error } = await supabase.from('app_settings').select('value').eq('key', 'address.cities').maybeSingle()
  if (error) throw new Error(toFrench(error))
  const parsed = z.array(z.string()).safeParse(data?.value)
  return parsed.success ? parsed.data : []
}
