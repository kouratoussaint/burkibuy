import Ajv2020 from 'ajv/dist/2020'
import { describe, expect, it } from 'vitest'
import schema from '../../../../packages/creation_schema/creation-document.schema.json'

/**
 * Contrat partagé (ADR-003, ADR-012) : le même JSON Schema est validé côté TypeScript
 * (ici) et côté Dart (packages/mm_design_engine), sur les mêmes exemples.
 */
const fixtures = import.meta.glob<unknown>('../../../../packages/creation_schema/fixtures/*.json', {
  eager: true,
  import: 'default',
})
const validate = new Ajv2020({ allErrors: true }).compile(schema)

describe('document de création v1 (JSON Schema)', () => {
  const entries = Object.entries(fixtures)
  it('trouve les exemples', () => expect(entries.length).toBeGreaterThanOrEqual(4))
  for (const [path, doc] of entries) {
    const file = path.split('/').pop() ?? path
    const expected = file.startsWith('valide')
    it(`${file} est ${expected ? 'accepté' : 'refusé'}`, () => {
      expect(validate(doc), JSON.stringify(validate.errors)).toBe(expected)
    })
  }
})
