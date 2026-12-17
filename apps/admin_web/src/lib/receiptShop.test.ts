import { describe, expect, it } from 'vitest'
import { receiptShopLines } from './exporter'

describe('En-tête du reçu (lot F2)', () => {
  it('seuls les champs renseignés apparaissent', () => {
    expect(receiptShopLines({ name: 'MON MOOD.', whatsapp: '+22667402044' })).toEqual([
      'MON MOOD. · WhatsApp +22667402044',
    ])
    expect(
      receiptShopLines({ name: 'MON MOOD.', city: 'Ouagadougou', address: 'Gounghin', rccm: 'BF-1', ifu: '00X' }),
    ).toEqual(['MON MOOD.', 'Gounghin · Ouagadougou', 'RCCM BF-1 · IFU 00X'])
  })
})
