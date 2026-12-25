import { describe, expect, it } from 'vitest'
import { closeNames, fitWithin, normalizeHex, slugify, suggestSku, treeOrder } from './helpers'

describe('catalogue : utilitaires', () => {
  it('fabrique une adresse web sans accents ni apostrophes', () => {
    expect(slugify('T-shirt Coton Bio')).toBe('t-shirt-coton-bio')
    expect(slugify("  Sac d'été — Édition Faso ! ")).toBe('sac-dete-edition-faso')
  })

  it('propose un SKU en majuscules à partir du produit, de la taille et de la couleur', () => {
    expect(suggestSku('t-shirt-coton-bio', 'M', 'Blanc cassé')).toBe('T-SHIRT-COTON-BIO-M-BLANC-CASSE')
    expect(suggestSku('mug-blanc', null, '')).toBe('MUG-BLANC')
  })

  it('normalise les codes couleur', () => {
    expect(normalizeHex('#ff7a00')).toBe('#FF7A00')
    expect(normalizeHex('10b981')).toBe('#10B981')
    expect(normalizeHex('rouge')).toBeNull()
  })

  it('réduit les grandes photos en gardant les proportions', () => {
    expect(fitWithin(4000, 3000, 1600)).toEqual({ width: 1600, height: 1200 })
    expect(fitWithin(1000, 2000, 1600)).toEqual({ width: 800, height: 1600 })
    expect(fitWithin(800, 600, 1600)).toEqual({ width: 800, height: 600 })
  })
})

describe('catégories et marques', () => {
  it('range chaque type sous sa catégorie', () => {
    const list = [
      { id: 'b', parent_id: null },
      { id: 'a1', parent_id: 'a' },
      { id: 'a', parent_id: null },
      { id: 'x', parent_id: 'disparue' },
    ]
    expect(treeOrder(list).map((r) => `${r.item.id}${r.depth}`)).toEqual(['b0', 'a0', 'a11', 'x0'])
  })
  it('repère les noms de marque proches', () => {
    const list = [{ name: 'Adidas' }, { name: 'Faso Danfani' }, { name: 'Itel' }]
    expect(closeNames('addidas', list)).toEqual([{ name: 'Adidas' }])
    expect(closeNames('FasoDanfani', list)).toEqual([{ name: 'Faso Danfani' }])
    expect(closeNames('Nokia', list)).toEqual([])
    expect(closeNames('', list)).toEqual([])
  })
})
