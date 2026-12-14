import { describe, expect, it } from 'vitest'
import shared from '../../../../../packages/creation_schema/models_3d.json'
import { MODELS_3D } from './models3dApi'

describe('modèles 3D provisoires (lot 5.4)', () => {
  it('même liste et même ordre que packages/creation_schema/models_3d.json', () => {
    expect(MODELS_3D.map((m) => ({ key: m.key, name: m.name }))).toEqual(shared.models.map((m) => ({ key: m.key, name: m.name })))
  })
})
