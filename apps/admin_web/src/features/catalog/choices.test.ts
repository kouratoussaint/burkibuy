import { describe, expect, it } from 'vitest'
import {
  applyTemplate,
  choiceAvailable,
  choiceList,
  choicePrice,
  choicesError,
  choicesForSave,
  defaultSelection,
  EMPTY_TEMPLATE,
  missingChoice,
  pickChoice,
  priceCombos,
  setFeature,
  splitValues,
  stateFromOptions,
  templateSchema,
  toggleValue,
  variantFor,
  type ChoosableVariant,
} from './choices'

const v = (id: string, storage: string, ram: string, price: number, available = true): ChoosableVariant => ({
  id,
  available,
  price,
  size: `${storage} · ${ram}`,
  color: 'Noir',
  hex: '#111827',
  options: [
    { name: 'Stockage', value: storage },
    { name: 'RAM', value: ram },
    { name: 'Couleur', value: 'Noir', color: true, hex: '#111827' },
  ],
})
const variants = [v('v1', '256 Go', '8 Go', 250000, false), v('v2', '256 Go', '12 Go', 250000), v('v3', '512 Go', '8 Go', 300000), v('v4', '512 Go', '12 Go', 340000)]
const template = templateSchema.parse({
  choices: [
    { name: 'Stockage', price: true, values: ['256 Go', '512 Go'] },
    { name: 'RAM', price: true, values: ['8 Go', '12 Go'] },
    { name: 'Couleur', color: true, values: [{ value: 'Noir', hex: '#111827' }] },
  ],
  features: [{ name: 'État', list: true, required: true, values: ['Neuf', 'Occasion'] }],
})

describe('Choix du client (B72)', () => {
  it('fiche : sélection, disponibilité, prix et combinaison', () => {
    const choices = choiceList(undefined, variants)
    expect(choices.map((c) => c.name)).toEqual(['Stockage', 'RAM', 'Couleur'])
    const sel = defaultSelection(choices, variants, {})
    expect(sel).toEqual({ couleur: 'Noir' })
    expect(missingChoice(choices, sel)?.name).toBe('Stockage')
    expect(choiceAvailable(variants, 'RAM', '8 Go', { stockage: '256 Go' })).toBe(false)
    expect(choicePrice(variants, 'RAM', '12 Go', { stockage: '512 Go' })).toBe(340000)
    expect(variantFor(variants, { stockage: '512 Go', ram: '8 Go', couleur: 'Noir' })?.id).toBe('v3')
    expect(pickChoice(choices, variants, { stockage: '512 Go', ram: '8 Go', couleur: 'Noir' }, choices[0]!, '256 Go')).toEqual({ stockage: '256 Go', couleur: 'Noir', ram: '12 Go' })
  })

  it('article d’avant : Taille et Couleur déduites', () => {
    const old: ChoosableVariant[] = [
      { id: 'a', available: true, price: 5000, size: 'M', color: 'Blanc', hex: '#FFFFFF' },
      { id: 'b', available: true, price: 5500, size: 'L', color: 'Blanc', hex: '#FFFFFF' },
    ]
    expect(choiceList([], old).map((c) => `${c.name}:${c.values.length}`)).toEqual(['Taille:2', 'Couleur:1'])
    expect(variantFor(old, { taille: 'L', couleur: 'Blanc' })?.id).toBe('b')
  })

  it('saisie : modèle appliqué, combinaisons de prix, caractéristique obligatoire', () => {
    let s = applyTemplate(stateFromOptions(null), template, true)
    expect(s.drafts.map((d) => d.name)).toEqual(['Stockage', 'RAM', 'Couleur'])
    s = toggleValue(s, 0, '512 Go')
    s = toggleValue(toggleValue(s, 1, '8 Go'), 1, '12 Go')
    s = toggleValue(s, 2, 'Noir')
    expect(priceCombos(s)).toEqual([
      ['512 Go', '8 Go'],
      ['512 Go', '12 Go'],
    ])
    s = { ...s, prices: { '512 go|12 go': '340 000' }, off: ['512 go|8 go'] }
    expect(choicesError(s, template)).toBe('Indiquez « État » : obligatoire pour ce type de produit.')
    s = setFeature(s, 'État', 'Neuf')
    expect(choicesError(s, template)).toBeNull()
    expect(choicesForSave(s).prices).toEqual([
      { values: ['512 Go', '8 Go'], price: null, available: false },
      { values: ['512 Go', '12 Go'], price: 340000, available: true },
    ])
    // Autre type sans modèle : les choix sans valeur cochée disparaissent, les autres restent.
    const other = applyTemplate(toggleValue(s, 0, '512 Go'), EMPTY_TEMPLATE, true)
    expect(other.drafts.map((d) => d.name)).toEqual(['RAM', 'Couleur'])
  })

  it('valeurs séparées par un point-virgule, virgule et tiret gardés', () => {
    expect(splitValues('S ; M;L ;; l ; ')).toEqual(['S', 'M', 'L'])
    expect(splitValues('1,5 L ; USB-C')).toEqual(['1,5 L', 'USB-C'])
  })
})
