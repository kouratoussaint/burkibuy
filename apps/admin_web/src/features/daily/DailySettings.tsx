import { useMutation, useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { rpc } from '../../site/api'
import { money } from '../../ui/format'
import { SettingRow, Toggle } from '../../ui/SettingRow'
import { Group } from '../settings/NewSettings'
import { type Daily, DAILY_TOPICS, type DailyTopic, WEEK_DAYS } from '../settings/newSettings'
import type { ShopSettings } from '../settings/settingsApi'
import './daily.css'

interface Results {
  sent: number
  people: number
  opened: number
  orders: number
  sales_fcfa: number
  topics: { topic: DailyTopic; sent: number; opened: number; orders: number }[]
  muted: number
  slowed: number
}

/** Rendez-vous du jour (maquettes MK-3 et MK-4) : heure, sujet de chaque jour, essai, résultats. */
export function DailySettings({ form, set }: { form: ShopSettings; set: (patch: Partial<ShopSettings>) => void }) {
  const [results, setResults] = useState(false)
  const test = useMutation({ mutationFn: () => rpc<string>('admin_daily_test') })
  const d = form.daily
  if (!d) return null
  const put = (patch: Partial<Daily>) => set({ daily: { ...d, ...patch } })
  return (
    <Group title="Rendez-vous du jour" right={<Toggle label="Rendez-vous du jour" checked={d.on} onChange={(on) => put({ on })} />}>
      <SettingRow label="Heure d’envoi" hint="Entre 07:00 et 21:00, une notification par personne au plus">
        <input type="time" className="mm-input dy-time" min="07:00" max="21:00" aria-label="Heure d’envoi" value={d.time} onChange={(e) => put({ time: e.target.value })} />
      </SettingRow>
      {WEEK_DAYS.map((day, i) => (
        <SettingRow key={day} label={day}>
          <select className="mm-input" aria-label={`Sujet du ${day.toLowerCase()}`} value={d.week[i]} onChange={(e) => put({ week: d.week.map((t, n) => (n === i ? (e.target.value as DailyTopic) : t)) })}>
            {Object.entries(DAILY_TOPICS).map(([id, label]) => (
              <option key={id} value={id}>
                {label}
              </option>
            ))}
          </select>
        </SettingRow>
      ))}
      <SettingRow label="Rien sans vraie promo" hint="Coupé : un autre sujet remplace celui qui est vide">
        <Toggle label="Rien sans vraie promo" checked={d.strict} onChange={(strict) => put({ strict })} />
      </SettingRow>
      <SettingRow label="Ralentir si ignorée" hint="Après 7 envois non ouverts : une par semaine">
        <Toggle label="Ralentir si ignorée" checked={d.slow} onChange={(slow) => put({ slow })} />
      </SettingRow>
      <div className="dy-acts">
        <button type="button" className="v3-btn v3-btn--sm" disabled={test.isPending} onClick={() => test.mutate()}>
          M’envoyer un essai
        </button>
        <button type="button" className="v3-btn v3-btn--sm" aria-expanded={results} onClick={() => setResults(!results)}>
          {results ? 'Masquer les résultats' : 'Voir les résultats'}
        </button>
      </div>
      {test.isSuccess && <p role="status">Envoyé sur votre téléphone : {test.data}</p>}
      {test.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {test.error.message}
        </p>
      )}
      {results && <DailyResults />}
      <p className="set-note">Un jour d’annonce, l’annonce remplace le rendez-vous. Chacun peut couper les promotions dans ses notifications. L’équipe ne le reçoit pas.</p>
    </Group>
  )
}

function DailyResults() {
  const [days, setDays] = useState(7)
  const q = useQuery({ queryKey: ['daily', 'results', days], queryFn: () => rpc<Results>('admin_daily_results', { p_days: days }), placeholderData: (x) => x })
  const pct = (n: number, of: number) => `${of ? Math.round((100 * n) / of) : 0} %`
  const r = q.data
  return (
    <div className="dy">
      <label>
        Période
        <select className="mm-input" value={days} onChange={(e) => setDays(Number(e.target.value))}>
          {[7, 30, 90].map((n) => (
            <option key={n} value={n}>
              {n} jours
            </option>
          ))}
        </select>
      </label>
      {q.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {q.error.message}
        </p>
      )}
      {r && (
        <>
          <dl>
            {[
              ['Envoyées', r.sent, `À ${r.people} personne${r.people > 1 ? 's' : ''}`],
              ['Ouvertes', r.opened, pct(r.opened, r.sent)],
              ['Commandes', r.orders, 'Dans les 24 heures après l’ouverture'],
              ['Montant commandé', money(r.sales_fcfa), ''],
              ['Ont coupé les promotions', r.muted, ''],
              ['Ralenties à une par semaine', r.slowed, ''],
            ].map(([label, value, hint]) => (
              <div key={label}>
                <dt>
                  {label}
                  {hint && <small>{hint}</small>}
                </dt>
                <dd>{value}</dd>
              </div>
            ))}
          </dl>
          {r.topics.length === 0 && <p>Aucun envoi sur cette période.</p>}
          {r.topics.map((t) => (
            <div key={t.topic} className="dy-topic">
              <b>{DAILY_TOPICS[t.topic] ?? t.topic}</b>
              <small>
                {pct(t.opened, t.sent)} ouvertes, {t.orders} commande{t.orders > 1 ? 's' : ''}
              </small>
              <i>
                <span style={{ width: pct(t.opened, t.sent).replace(' ', '') }} />
              </i>
            </div>
          ))}
        </>
      )}
    </div>
  )
}
