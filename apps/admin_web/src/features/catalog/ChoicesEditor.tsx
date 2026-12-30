import { type KeyboardEvent, useId, useState } from 'react'
import {
  activeDrafts,
  addValue,
  type ChoicesState,
  comboKey,
  combinationCount,
  extraFeatures,
  featureValue,
  priceCombos,
  setFeature,
  splitValues,
  toggleValue,
  type TypeTemplate,
} from './choices'
import './choices.css'

/** Entrée dans un champ : valide sans envoyer le formulaire de la page (pas de formulaire imbriqué). */
function enter(e: KeyboardEvent<HTMLInputElement>, action: () => void) {
  if (e.key !== 'Enter') return
  e.preventDefault()
  action()
}

const PALETTE = ['#111827', '#FFFFFF', '#9CA3AF', '#C0C0C0', '#D4AF37', '#2563EB', '#DC2626', '#16A34A', '#EAB308', '#EC4899', '#7C3AED', '#92400E', '#E7D7B5']

const tooLong = (values: string[]) => values.some((v) => v.length > 40)
/** « S ; M ; L » et l'aperçu de ce qui sera ajouté (maquette L1-1, B98). */
function ValuesInput({ label, text, onText, onEnter, autoFocus }: { label: string; text: string; onText: (t: string) => void; onEnter: () => void; autoFocus?: boolean }) {
  const values = splitValues(text)
  return (
    <span className="ch-multi">
      <input aria-label={label} placeholder="Valeurs, séparées par ; (S ; M ; L)" autoFocus={autoFocus} value={text} onChange={(e) => onText(e.target.value)} onKeyDown={(e) => enter(e, onEnter)} />
      {tooLong(values) ? (
        <span className="ch-error">40 caractères au plus par valeur.</span>
      ) : (
        values.length > 1 && (
          <span className="ch-ready" aria-live="polite">
            {values.map((v) => (
              <span key={v}>{v}</span>
            ))}
          </span>
        )
      )}
    </span>
  )
}

/** « Choix du client » d'un article (maquettes V6-Article-Telephone et V6-Article-Poids, B72). */
export function ChoicesEditor({ state, onChange, template, basePrice }: { state: ChoicesState; onChange: (s: ChoicesState) => void; template: TypeTemplate; basePrice: number | null }) {
  const [adding, setAdding] = useState(false)
  const [name, setName] = useState('')
  const [color, setColor] = useState(false)
  const [text, setText] = useState('')
  const values = color ? [] : splitValues(text)
  const active = activeDrafts(state)
  const combos = priceCombos(state)
  const count = combinationCount(state)
  const addChoice = () => {
    const n = name.trim()
    if (!n || tooLong(values) || state.drafts.some((d) => d.name.toLowerCase() === n.toLowerCase())) return
    onChange({ ...state, drafts: [...state.drafts, { name: n, color, price: false, offered: values.map((value) => ({ value, hex: null })), picked: values }] })
    setName('')
    setText('')
    setColor(false)
    setAdding(false)
  }
  return (
    <div className="ch">
      <p className="ch-hint">
        {template.choices.length
          ? 'Proposés pour ce type de produit. Gardez ceux qui servent, ajoutez une valeur avec « Autre ».'
          : state.drafts.length
            ? 'Cochez les valeurs que vous vendez.'
            : 'Aucun choix proposé pour ce type : l’article se vend tel quel.'}
      </p>
      {state.drafts.map((d, i) => (
        <Draft key={d.name} state={state} index={i} onChange={onChange} />
      ))}
      {adding ? (
        <div className="ch-inline ch-inline--new" role="group" aria-label="Nouveau choix">
          <input aria-label="Nom du choix" autoFocus maxLength={40} placeholder="Ex. Pointure, Contenance" value={name} onChange={(e) => setName(e.target.value)} onKeyDown={(e) => enter(e, addChoice)} />
          {!color && <ValuesInput label="Valeurs, séparées par ;" text={text} onText={setText} onEnter={addChoice} />}
          <label className="ch-check">
            <input type="checkbox" checked={color} onChange={(e) => setColor(e.target.checked)} /> Couleurs
          </label>
          <button type="button" className="ch-btn" onClick={addChoice}>
            {values.length > 1 ? `Ajouter les ${values.length}` : 'Ajouter'}
          </button>
          <button type="button" className="ch-btn ch-btn--plain" onClick={() => setAdding(false)}>
            Annuler
          </button>
        </div>
      ) : (
        <button type="button" className="ch-add" onClick={() => setAdding(true)}>
          + {state.drafts.length ? 'Ajouter un choix' : 'Ajouter un choix (taille, couleur, poids…)'}
        </button>
      )}
      {count > 300 && <p className="ch-error">{count} combinaisons : 300 au plus. Retirez des valeurs.</p>}
      {active.length > 0 && (
        <div className="ch-box" role="group" aria-label="Prix selon le choix">
          <b>Prix selon le choix</b>
          <span className="ch-label">Le prix change selon</span>
          <div className="ch-values">
            {active.map((d) => (
              <label key={d.name} className={d.price ? 'ch-val is-on' : 'ch-val'}>
                <input
                  type="checkbox"
                  className="ch-hidden"
                  checked={d.price}
                  onChange={(e) => onChange({ ...state, drafts: state.drafts.map((x) => (x === d ? { ...x, price: e.target.checked } : x)) })}
                />
                {d.name}
              </label>
            ))}
          </div>
          {combos.length === 0 ? (
            <p className="ch-hint">Un seul prix : celui de l’article.</p>
          ) : (
            <>
              <p className="ch-hint">Une ligne par combinaison. Laissé vide : prix de l’article. Décochez ce que vous n’avez pas.</p>
              {combos.map((c) => {
                const k = comboKey(c)
                const on = !state.off.includes(k)
                return (
                  <div key={k} className="ch-combo">
                    <span>{c.join(' + ')}</span>
                    <input
                      aria-label={`Prix ${c.join(' + ')}`}
                      inputMode="numeric"
                      disabled={!on}
                      placeholder={on ? (basePrice == null ? 'Prix' : `${basePrice} F`) : 'Indisponible'}
                      value={state.prices[k] ?? ''}
                      onChange={(e) => onChange({ ...state, prices: { ...state.prices, [k]: e.target.value } })}
                    />
                    <label className="ch-check">
                      <input type="checkbox" checked={on} onChange={(e) => onChange({ ...state, off: e.target.checked ? state.off.filter((x) => x !== k) : [...state.off, k] })} />
                      En vente
                    </label>
                  </div>
                )
              })}
            </>
          )}
        </div>
      )}
    </div>
  )
}

function Draft({ state, index, onChange }: { state: ChoicesState; index: number; onChange: (s: ChoicesState) => void }) {
  const d = state.drafts[index]!
  const [other, setOther] = useState(false)
  const [text, setText] = useState('')
  const [hex, setHex] = useState('#111827')
  const id = useId()
  const values = d.color ? [] : splitValues(text)
  // Une couleur à la fois, chacune avec sa teinte : la ligne reste ouverte. Sinon, toutes les valeurs d'un coup.
  const add = () => {
    if (d.color) onChange(addValue(state, index, { value: text.replace(/;/g, ''), hex: hex.toUpperCase() }))
    else {
      if (tooLong(values)) return
      onChange(values.reduce((s, value) => addValue(s, index, { value, hex: null }), state))
      setOther(false)
    }
    setText('')
  }
  return (
    <fieldset className="ch-draft" aria-labelledby={id}>
      <div className="ch-draft__head">
        <b id={id}>{d.name}</b>
        <button type="button" className="ch-remove" aria-label={`Retirer le choix ${d.name}`} onClick={() => onChange({ ...state, drafts: state.drafts.filter((_, k) => k !== index) })}>
          Retirer
        </button>
      </div>
      <div className="ch-values">
        {d.offered.map((v) => {
          const on = d.picked.some((p) => p.toLowerCase() === v.value.toLowerCase())
          return (
            <label key={v.value} className={on ? 'ch-val is-on' : 'ch-val'}>
              <input type="checkbox" className="ch-hidden" checked={on} onChange={() => onChange(toggleValue(state, index, v.value))} />
              {d.color && <i style={{ background: v.hex ?? 'transparent' }} />}
              {v.value}
            </label>
          )
        })}
        {!other && (
          <button type="button" className="ch-val ch-val--add" onClick={() => setOther(true)}>
            + Autre
          </button>
        )}
      </div>
      {other && (
        <div className="ch-inline">
          {d.color && (
            <span className="ch-palette">
              {PALETTE.map((h) => (
                <button key={h} type="button" aria-label={`Teinte ${h}`} aria-pressed={hex.toUpperCase() === h} style={{ background: h }} onClick={() => setHex(h)} />
              ))}
            </span>
          )}
          {d.color ? (
            <input aria-label={`Autre valeur pour ${d.name}`} placeholder="Nom de la couleur" autoFocus maxLength={40} value={text} onChange={(e) => setText(e.target.value)} onKeyDown={(e) => enter(e, add)} />
          ) : (
            <ValuesInput label={`Autre valeur pour ${d.name}`} autoFocus text={text} onText={setText} onEnter={add} />
          )}
          <button type="button" className="ch-btn" onClick={add}>
            {values.length > 1 ? `Ajouter les ${values.length}` : 'Ajouter'}
          </button>
          <button type="button" className="ch-btn ch-btn--plain" onClick={() => setOther(false)}>
            {d.color ? 'Terminer' : 'Annuler'}
          </button>
        </div>
      )}
    </fieldset>
  )
}

/** « Caractéristiques » de l'article : liste ou texte libre, obligatoires marquées d'un astérisque. */
export function FeaturesEditor({ state, onChange, template }: { state: ChoicesState; onChange: (s: ChoicesState) => void; template: TypeTemplate }) {
  const extras = extraFeatures(state, template)
  const id = useId()
  if (!template.features.length && !extras.length) return null
  const label = (name: string, required: boolean, htmlFor?: string) => (
    <label className="ch-label" htmlFor={htmlFor}>
      {name}
      {required ? <span className="ch-req"> *</span> : <span className="ch-opt"> (facultatif)</span>}
    </label>
  )
  return (
    <div className="ch">
      {template.features.map((f, i) =>
        f.list ? (
          <div key={f.name} className="ch-field" role="group" aria-label={f.name}>
            {label(f.name, f.required)}
            <div className="ch-values">
              {f.values.map((v) => (
                <label key={v} className={featureValue(state, f.name) === v ? 'ch-val is-on' : 'ch-val'}>
                  <input type="radio" className="ch-hidden" name={`${id}-${i}`} checked={featureValue(state, f.name) === v} onChange={() => onChange(setFeature(state, f.name, v))} />
                  {v}
                </label>
              ))}
            </div>
          </div>
        ) : (
          <div key={f.name} className="ch-field">
            {label(f.name, f.required, `${id}-${i}`)}
            <input id={`${id}-${i}`} maxLength={200} value={state.features.find((x) => x.name.toLowerCase() === f.name.toLowerCase())?.value ?? ''} onChange={(e) => onChange(setFeature(state, f.name, e.target.value))} />
          </div>
        ),
      )}
      {extras.map((n, i) => (
        <div key={n} className="ch-field">
          {label(n, false, `${id}-x${i}`)}
          <input id={`${id}-x${i}`} maxLength={200} value={state.features.find((x) => x.name === n)?.value ?? ''} onChange={(e) => onChange(setFeature(state, n, e.target.value))} />
        </div>
      ))}
      <p className="ch-hint">Affichées sur la fiche de l’article.</p>
    </div>
  )
}
