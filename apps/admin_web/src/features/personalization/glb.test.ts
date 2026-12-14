import { describe, expect, it } from 'vitest'
import { inspectGlb, layoutError } from './glb'
import { makeGlb, validGltf } from './glbFixture'

const layout = {
  default_face: 'front',
  texture: [2048, 1024],
  faces: {
    front: { uv: [0, 0, 0.5, 1], mm: [520, 700], center: [0.5, 0.35] },
    back: { uv: [0.5, 0, 1, 1], mm: [520, 700], center: [0.5, 0.3] },
  },
}

describe('contrôle d’un fichier GLB (lot 5.5)', () => {
  it('modèle conforme : triangles comptés, pas d’erreur, faces non décrites', () => {
    const r = inspectGlb(makeGlb(validGltf(1200)))
    expect(r.errors).toEqual([])
    expect(r.triangles).toBe(1200)
    expect(r.materials).toContain('impression')
    expect(r.layout).toBeNull()
  })

  it('pas un GLB', () => {
    expect(inspectGlb(new TextEncoder().encode('bonjour, ceci est un texte').buffer).errors[0]).toMatch(/pas un fichier GLB/)
  })

  it('sans matériau « impression » : refusé', () => {
    const g = { ...validGltf(), materials: [{ name: 'tissu' }] }
    expect(inspectGlb(makeGlb(g)).errors.join()).toMatch(/« impression »/)
  })

  it('surface imprimable sans UV : refusée', () => {
    const g = validGltf()
    g.meshes[0]!.primitives[0]!.attributes = { POSITION: 1 } as never
    expect(inspectGlb(makeGlb(g)).errors.join()).toMatch(/coordonnées de texture/)
  })

  it('trop détaillé : refusé au-delà de 100 000 triangles, averti au-delà de 30 000', () => {
    expect(inspectGlb(makeGlb(validGltf(120_000))).errors.join()).toMatch(/trop détaillé/)
    const r = inspectGlb(makeGlb(validGltf(40_000)))
    expect(r.errors).toEqual([])
    expect(r.warnings.join()).toMatch(/30 000/)
  })

  it('faces décrites par le fichier (extras « monmood ») : reprises si valides', () => {
    expect(inspectGlb(makeGlb(validGltf(1000, layout))).layout).toEqual(layout)
    const bad = { ...layout, faces: { front: { ...layout.faces.front, uv: [0, 0, 1.2, 1] } } }
    expect(inspectGlb(makeGlb(validGltf(1000, bad))).errors.join()).toMatch(/uv/)
  })

  it('mêmes règles que la base pour la disposition', () => {
    expect(layoutError(layout)).toBeNull()
    expect(layoutError({ ...layout, default_face: 'left' })).toMatch(/face principale/)
    expect(layoutError({ ...layout, faces: { ...layout.faces, haut: layout.faces.front } })).toMatch(/inconnue/)
    expect(layoutError({ ...layout, texture: [10, 10] })).toMatch(/texture/)
  })
})
