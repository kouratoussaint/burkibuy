import { describe, expect, it, vi } from 'vitest'
import { buildPrintPdf, layout, phone, printFileName, SLIP_MAX_ROWS, type PrintOrder } from './printDocs'

vi.mock('../../lib/exporter', async (orig) => ({
  ...(await orig<typeof import('../../lib/exporter')>()),
  logo: () => Promise.reject(new Error('pas de logo en test')),
}))

const order = (n: number, items = 2, o: Partial<PrintOrder> = {}): PrintOrder => ({
  id: `o${n}`,
  number: `BB-0001${String(n).padStart(2, '0')}`,
  created_at: '2026-12-17T09:41:00Z',
  status: 'approved',
  customer: 'Zongo Awa',
  phone: '+22670000001',
  fulfillment: 'delivery',
  city: 'Ouagadougou',
  district: 'Gounghin',
  landmark: 'Secteur 8, près du marché, portail bleu',
  note: 'Appeler avant de passer, svp.',
  team_notes: ['Préfère être livrée après 17 h.'],
  items: Array.from({ length: items }, (_, i) => ({
    product: `T-shirt ${i + 1}`,
    color: 'Noir',
    size: 'M',
    quantity: 1,
  })),
  total_fcfa: 9000,
  paid_fcfa: 0,
  balance_fcfa: 9000,
  courier: 'Ali S.',
  ...o,
})

describe('Bons et étiquettes (P2-C)', () => {
  it('deux bons par page ; une commande à beaucoup d’articles prend une page ; quatre étiquettes par page', () => {
    const l = layout([order(1), order(2), order(3, SLIP_MAX_ROWS + 1), order(4), order(5)], 'both')
    expect(l.slipPages.map((p) => p.map((o) => o.id))).toEqual([['o1', 'o2'], ['o3'], ['o4', 'o5']])
    expect(l.labelPages.map((p) => p.length)).toEqual([4, 1])
    expect(layout([order(1)], 'labels').slipPages).toEqual([])
    expect(layout([order(1)], 'slips').labelPages).toEqual([])
  })

  it('WhatsApp lisible', () => {
    expect(phone('+22670000001')).toBe('+226 70 00 00 01')
    expect(phone('+33612345678')).toBe('+33612345678')
  })

  it('noms de fichiers', () => {
    expect(printFileName('slips', [order(1)])).toBe('burkibuy-bons-BB-000101')
    expect(printFileName('labels', [order(1), order(2)])).toBe('burkibuy-etiquettes-2-commandes')
  })

  it('PDF A4 construit (bons puis étiquettes)', async () => {
    const orders = [
      order(31),
      order(29, 3, { paid_fcfa: 16000, balance_fcfa: 0, total_fcfa: 16000, note: null, team_notes: [] }),
      order(30, 1, { fulfillment: 'pickup', city: null, district: null, landmark: null, courier: null }),
    ]
    const blob = await buildPrintPdf(orders, 'both')
    const text = new TextDecoder('latin1').decode(await blob.arrayBuffer())
    expect(text.slice(0, 5)).toBe('%PDF-')
    expect((text.match(/\/Type \/Page\b/g) ?? []).length).toBe(3)
  })
})
