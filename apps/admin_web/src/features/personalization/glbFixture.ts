/** Fichier GLB minimal pour les tests : en-tête + bloc JSON (aucune donnée binaire nécessaire). */
export function makeGlb(gltf: object): ArrayBuffer {
  let json = new TextEncoder().encode(JSON.stringify(gltf))
  const padded = new Uint8Array(Math.ceil(json.length / 4) * 4).fill(0x20)
  padded.set(json)
  json = padded
  const buffer = new ArrayBuffer(20 + json.length)
  const view = new DataView(buffer)
  view.setUint32(0, 0x46546c67, true)
  view.setUint32(4, 2, true)
  view.setUint32(8, buffer.byteLength, true)
  view.setUint32(12, json.length, true)
  view.setUint32(16, 0x4e4f534a, true)
  new Uint8Array(buffer, 20).set(json)
  return buffer
}

/** Modèle conforme : matériau « impression » avec UV, `triangles` triangles indexés. */
export function validGltf(triangles = 1000, extras?: object, uvRange: [number[], number[]] = [[0, 0], [1, 1]]) {
  return {
    asset: { version: '2.0', ...(extras ? { extras: { burkibuy: extras } } : {}) },
    materials: [{ name: 'impression' }, { name: 'interieur' }],
    accessors: [{ count: triangles * 3 }, { count: 500 }, { count: 500, min: uvRange[0], max: uvRange[1] }],
    meshes: [{ primitives: [{ attributes: { POSITION: 1, TEXCOORD_0: 2 }, indices: 0, material: 0 }] }],
  }
}
