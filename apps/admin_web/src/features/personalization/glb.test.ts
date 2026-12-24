import { describe, expect, it } from 'vitest'
import { creditLine, inspectGlb, layoutError } from './glb'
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

  it('beaucoup de triangles : simple avertissement au-delà de 175 000, jamais un refus', () => {
    const medium = inspectGlb(makeGlb(validGltf(120_000)))
    expect(medium.errors).toEqual([])
    expect(medium.warnings).toEqual([])
    const heavy = inspectGlb(makeGlb(validGltf(240_000)))
    expect(heavy.errors).toEqual([])
    expect(heavy.warnings.join()).toMatch(/175 000/)
  })

  it('UV hors de 0..1 (patron en millimètres) : refusé', () => {
    const r = inspectGlb(makeGlb(validGltf(1000, undefined, [[-255.8, -406], [255.8, 297.2]])))
    expect(r.errors.join()).toMatch(/hors de 0\.\.1/)
  })

  it('plusieurs matériaux « impression » : tous contrôlés', () => {
    const g = validGltf()
    g.materials = [{ name: 'impression' }, { name: 'impression' }]
    g.meshes.push({ primitives: [{ attributes: { POSITION: 1 } as never, indices: 0, material: 1 }] })
    expect(inspectGlb(makeGlb(g)).errors.join()).toMatch(/coordonnées de texture/)
  })

  it('faces décrites par le fichier (extras « burkibuy ») : reprises si valides', () => {
    expect(inspectGlb(makeGlb(validGltf(1000, layout))).layout).toEqual(layout)
    const bad = { ...layout, faces: { front: { ...layout.faces.front, uv: [0, 0, 1.2, 1] } } }
    expect(inspectGlb(makeGlb(validGltf(1000, bad))).errors.join()).toMatch(/uv/)
  })

  it('crédit lu dans le fichier (convention Sketchfab), même libellé qu’Android', () => {
    const g = validGltf()
    ;(g.asset as Record<string, unknown>).extras = {
      author: 'funlab117 (https://sketchfab.com/funlab117)',
      license: 'CC-BY-4.0 (http://creativecommons.org/licenses/by/4.0/)',
      title: 'T Shirt',
    }
    const r = inspectGlb(makeGlb(g))
    expect(r.credit).toEqual({ author: 'funlab117 (https://sketchfab.com/funlab117)', license: 'CC-BY-4.0 (http://creativecommons.org/licenses/by/4.0/)', title: 'T Shirt' })
    expect(creditLine(r.credit!)).toBe('« T Shirt » — funlab117 — licence CC-BY-4.0')
    expect(inspectGlb(makeGlb(validGltf())).credit).toBeNull()
  })

  it('mêmes règles que la base pour la disposition', () => {
    expect(layoutError(layout)).toBeNull()
    expect(layoutError({ ...layout, default_face: 'left' })).toMatch(/face principale/)
    expect(layoutError({ ...layout, faces: { ...layout.faces, haut: layout.faces.front } })).toMatch(/inconnue/)
    expect(layoutError({ ...layout, texture: [10, 10] })).toMatch(/texture/)
  })
})
