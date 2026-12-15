import { describe, expect, it } from 'vitest'
import { boxAt, centerOf, faceFor, layoutFor } from './zonePosition'

describe('position des zones (lot 5.6)', () => {
  const tshirt = layoutFor('tshirt', null)
  it('mêmes règles qu’Android : taille à l’échelle, zone gardée sur la face', () => {
    const face = faceFor(tshirt, 'front') // 720 × 720 mm
    expect(boxAt(face, 360, 144, 0.5, 0.8)).toEqual({ x: 0.25, y: 0.7, w: 0.5, h: 0.2 })
    const edge = boxAt(face, 360, 144, 0.05, 0.99)
    expect(edge.x).toBe(0)
    expect(edge.y + edge.h).toBeCloseTo(1)
    expect(centerOf(boxAt(face, 360, 144, 0.5, 0.8)).cy).toBeCloseTo(0.8)
  })
  it('face absente du modèle : face principale ; disposition du fichier prioritaire', () => {
    expect(faceFor(layoutFor('coque', null), 'front')).toEqual(layoutFor('coque', null).faces.back)
    const file = { default_face: 'front' as const, faces: { front: { uv: [0, 0, 1, 1], mm: [500, 700], center: [0.5, 0.4] } } }
    expect(faceFor(layoutFor('tshirt', file), 'front').mm).toEqual([500, 700])
  })
})
