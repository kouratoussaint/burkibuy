import { pdfMoney, tableData, type ExportSpec } from './exporter'

type Row = { n: string; total: number; paid: number }
const spec = (rows: Row[]): ExportSpec<Row> => ({
  title: 'Commandes',
  filename: 'x',
  totals: true,
  rows,
  columns: [
    { header: 'Commande', value: (r) => r.n },
    { header: 'Total', value: (r) => r.total, money: true },
    { header: 'Payé', value: (r) => r.paid, money: true },
  ],
})

describe('Exports Excel / PDF', () => {
  it('ajoute une ligne de total sur les montants', () => {
    expect(
      tableData(
        spec([
          { n: 'MM-1', total: 9000, paid: 6000 },
          { n: 'MM-2', total: 5500, paid: 0 },
        ]),
      ),
    ).toEqual([
      ['MM-1', 9000, 6000],
      ['MM-2', 5500, 0],
      ['Total', 14500, 6000],
    ])
  })

  it('pas de total sur une liste vide', () => {
    expect(tableData(spec([]))).toEqual([])
  })

  it('montants du PDF avec des espaces simples', () => {
    expect(pdfMoney(1948000)).toBe('1 948 000 F')
  })
})
