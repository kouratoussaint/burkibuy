import { useState } from 'react'
import { AUTO_SIZES } from './api'
import { builderDrafts, cleanColors, comboKey, normalizeHex, type BuilderColor, type BuilderState } from './helpers'

/**
 * Tailles, couleurs et stock initial d'un article (D72) : tailles à cocher (ou ajoutées à la main), couleurs nommées
 * avec leur teinte, puis une quantité par combinaison. Sans la permission « Stock », la grille des quantités est
 * masquée (les variantes se créent à 0).
 */
export function VariantBuilder({
  value,
  onChange,
  canStock,
}: {
  value: BuilderState
  onChange: (next: BuilderState) => void
  canStock: boolean
}) {
  const [custom, setCustom] = useState('')
  const [same, setSame] = useState('')
  const { sizes, colors, quantities } = value
  const set = (patch: Partial<BuilderState>) => onChange({ ...value, ...patch })
  const allSizes = [...AUTO_SIZES, ...sizes.filter((s) => !(AUTO_SIZES as readonly string[]).includes(s))]
  const toggleSize = (s: string) =>
    set({
      sizes: sizes.includes(s) ? sizes.filter((x) => x !== s) : allSizes.filter((x) => x === s || sizes.includes(x)),
    })
  const addCustom = () => {
    const s = custom.trim().toUpperCase()
    if (s && s.length <= 20 && !sizes.includes(s)) set({ sizes: [...sizes, s] })
    setCustom('')
  }
  const named = cleanColors(colors)
  const rows: (BuilderColor | null)[] = named.length ? named : [null]
  const cols: (string | null)[] = sizes.length ? sizes : [null]
  const drafts = builderDrafts(value)
  const units = drafts.reduce((a, d) => a + d.quantity, 0)
  const setQty = (key: string, raw: string) => {
    const n = Number(raw.replace(/\D/g, ''))
    set({ quantities: { ...quantities, [key]: Number.isFinite(n) ? Math.min(n, 100000) : 0 } })
  }

  return (
    <div className="mm-stack vb">
      <fieldset className="vb__group">
        <legend>Tailles</legend>
        <div className="vb__chips" role="group" aria-label="Tailles">
          {allSizes.map((s) => (
            <button
              key={s}
              type="button"
              className={`vb__chip${sizes.includes(s) ? ' is-on' : ''}`}
              aria-pressed={sizes.includes(s)}
              onClick={() => toggleSize(s)}
            >
              {s}
            </button>
          ))}
          <button
            type="button"
            className="vb__link"
            onClick={() => set({ sizes: sizes.length === AUTO_SIZES.length ? [] : [...AUTO_SIZES] })}
          >
            {sizes.length === AUTO_SIZES.length ? 'Aucune' : 'Toutes'}
          </button>
        </div>
        <div className="vb__inline">
          <input
            className="mm-input"
            placeholder="Autre taille (ex. 38, Unique)"
            maxLength={20}
            value={custom}
            aria-label="Autre taille"
            onChange={(e) => setCustom(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter') {
                e.preventDefault()
                addCustom()
              }
            }}
          />
          <button type="button" className="mm-button mm-button--secondary" onClick={addCustom}>
            Ajouter
          </button>
        </div>
        <small className="mm-muted">Aucune taille cochée : article sans taille (sac, accessoire…).</small>
      </fieldset>

      <fieldset className="vb__group">
        <legend>Couleurs disponibles</legend>
        {colors.map((c, i) => (
          <div key={i} className="vb__color">
            <input
              type="color"
              aria-label={`Teinte de la couleur ${i + 1}`}
              value={normalizeHex(c.hex) ?? '#111827'}
              onChange={(e) => set({ colors: colors.map((x, j) => (j === i ? { ...x, hex: e.target.value } : x)) })}
            />
            <input
              className="mm-input"
              placeholder="Nom de la couleur (ex. Noir)"
              maxLength={40}
              aria-label={`Nom de la couleur ${i + 1}`}
              value={c.name}
              onChange={(e) => set({ colors: colors.map((x, j) => (j === i ? { ...x, name: e.target.value } : x)) })}
            />
            <button
              type="button"
              className="mm-button mm-button--ghost"
              aria-label={`Retirer la couleur ${c.name || i + 1}`}
              onClick={() => set({ colors: colors.filter((_, j) => j !== i) })}
            >
              ✕
            </button>
          </div>
        ))}
        <div>
          <button
            type="button"
            className="mm-button mm-button--secondary"
            onClick={() => set({ colors: [...colors, { name: '', hex: '#FFFFFF' }] })}
          >
            + Ajouter une couleur
          </button>
        </div>
        <small className="mm-muted">Aucune couleur nommée : article d’une seule couleur.</small>
      </fieldset>

      <fieldset className="vb__group">
        <legend>
          {canStock ? 'Quantité en stock' : 'Variantes'} ({drafts.length} variante{drafts.length > 1 ? 's' : ''}
          {canStock ? `, ${units} pièce${units > 1 ? 's' : ''}` : ''})
        </legend>
        {canStock && drafts.length > 1 && (
          <div className="vb__inline">
            <input
              className="mm-input vb__qty"
              inputMode="numeric"
              placeholder="Qté"
              aria-label="Même quantité partout"
              value={same}
              onChange={(e) => setSame(e.target.value.replace(/\D/g, ''))}
            />
            <button
              type="button"
              className="mm-button mm-button--secondary"
              disabled={!same}
              onClick={() =>
                set({
                  quantities: Object.fromEntries(
                    drafts.map((d) => [comboKey(d.size, d.color_name), Math.min(Number(same), 100000)]),
                  ),
                })
              }
            >
              Même quantité partout
            </button>
          </div>
        )}
        {canStock ? (
          <div className="mm-table-wrap">
            <table className="mm-table vb__grid">
              <thead>
                <tr>
                  <th>Couleur</th>
                  {cols.map((s) => (
                    <th key={s ?? 'u'} className="mm-num">
                      {s ?? 'Quantité'}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {rows.map((c) => (
                  <tr key={c?.name ?? 'u'}>
                    <th scope="row">
                      {c ? (
                        <>
                          <span className="mm-swatch" style={{ background: normalizeHex(c.hex) ?? undefined }} />
                          {c.name}
                        </>
                      ) : (
                        'Unique'
                      )}
                    </th>
                    {cols.map((s) => {
                      const key = comboKey(s, c?.name ?? null)
                      return (
                        <td key={key} className="mm-num">
                          <input
                            className="mm-input vb__qty"
                            inputMode="numeric"
                            aria-label={`Quantité ${[c?.name, s].filter(Boolean).join(' ') || 'de l’article'}`}
                            value={quantities[key] ? String(quantities[key]) : ''}
                            placeholder="0"
                            onChange={(e) => setQty(key, e.target.value)}
                          />
                        </td>
                      )
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <p className="mm-muted">
            Les quantités se saisissent dans Stock (permission « Stock » requise). Les variantes seront créées à 0.
          </p>
        )}
      </fieldset>
    </div>
  )
}
