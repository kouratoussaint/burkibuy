import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { type ReactNode, useState } from 'react'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import { Icon } from '../../ui/Icon'
import { useDialog } from '../../ui/list/useDialog'
import { SettingRow, Toggle, UnitInput } from '../../ui/SettingRow'
import { ALERT_ROLES, type AlertRole, type Guide, GUIDE_PARTS, type GuidePart, type GuidePartId, NOTICE_COLORS, NOTICE_LINKS, type NoticeColor, type NoticeLink, type ServiceDay, TEAM_ALERTS } from './newSettings'
import type { ShopSettings } from './settingsApi'
import { Segmented, SettingGroup } from './SettingsSections'

type Props = { form: ShopSettings; set: (patch: Partial<ShopSettings>) => void }

/** Carte avec un interrupteur ou un lien à droite du titre. */
export function Group({ title, right, children }: { title: string; right?: ReactNode; children: ReactNode }) {
  return (
    <section className="set-card" aria-label={title}>
      <div className="set-card__head">
        <h2>{title}</h2>
        {right}
      </div>
      {children}
    </section>
  )
}

const dayLabel = (iso: string) => iso.split('-').reverse().join('/')

/** Livraison offerte, commande minimum, heures de service et jours fériés (lot 5, maquette L5-1). */
export function DeliveryRules({ form, set }: Props) {
  const [adding, setAdding] = useState<{ date: string; name: string } | null>(null)
  const cities = form.freeCities.length ? form.freeCities.join(', ') : 'Toutes les villes'
  const row = (label: string, d: ServiceDay, put: (d: ServiceDay) => void) => (
    <div className="set-day">
      <Toggle label={label} checked={d.on} onChange={(on) => put({ ...d, on })} />
      <b>{label}</b>
      {d.on ? (
        <span>
          <input type="time" className="mm-input" aria-label={`${label}, début`} value={d.from} onChange={(e) => put({ ...d, from: e.target.value })} />à
          <input type="time" className="mm-input" aria-label={`${label}, fin`} value={d.to} onChange={(e) => put({ ...d, to: e.target.value })} />
        </span>
      ) : (
        <small>Pas de livraison</small>
      )}
    </div>
  )
  const open = form.week.on || form.saturday.on || form.sunday.on
  return (
    <>
      <Group title="Livraison offerte" right={<Toggle label="Livraison offerte" checked={form.freeEnabled} onChange={(v) => set({ freeEnabled: v })} />}>
        <SettingRow label="Dès un achat de" hint="Compté boutique par boutique, après réduction">
          <UnitInput label="Livraison offerte dès" unit="F" value={form.freeMin} onChange={(v) => set({ freeMin: v })} />
        </SettingRow>
        <SettingRow label="Villes" hint={form.freeCities.length ? 'Les autres villes gardent leurs frais' : 'Aucune ville cochée : offerte partout'}>
          <details className="set-pick">
            <summary>
              <span>{cities}</span>
              <Icon name="chev" size={16} />
            </summary>
            <div>
              {form.cities.map((c) => (
                <label key={c}>
                  <input
                    type="checkbox"
                    checked={form.freeCities.includes(c)}
                    onChange={(e) => set({ freeCities: e.target.checked ? form.cities.filter((x) => x === c || form.freeCities.includes(x)) : form.freeCities.filter((x) => x !== c) })}
                  />
                  {c}
                </label>
              ))}
            </div>
          </details>
        </SettingRow>
        <SettingRow label="Qui paie le livreur" hint="Le livreur reçoit toujours ses frais">
          <Segmented
            name="free-payer"
            label="Qui paie le livreur"
            value={form.freePayer}
            options={[
              ['platform', 'BurkiBuy'],
              ['shop', 'La boutique'],
            ]}
            onChange={(freePayer) => set({ freePayer })}
          />
        </SettingRow>
      </Group>
      <SettingGroup title="Commande minimum">
        <SettingRow label="Montant minimum par boutique" hint="0 : pas de minimum">
          <UnitInput label="Montant minimum par boutique" unit="F" value={form.minShop} onChange={(v) => set({ minShop: v })} />
        </SettingRow>
      </SettingGroup>
      <SettingGroup title="Heures de service">
        {row('Lundi à vendredi', form.week, (week) => set({ week }))}
        {row('Samedi', form.saturday, (saturday) => set({ saturday }))}
        {row('Dimanche', form.sunday, (sunday) => set({ sunday }))}
        <p className="set-tip">
          <Icon name="clock" size={19} />
          {open ? 'Les délais annoncés aux clients ne comptent que ces heures.' : 'Aucun jour choisi : les délais comptent toutes les heures.'}
        </p>
      </SettingGroup>
      <Group
        title="Jours fériés"
        right={
          <button type="button" className="v3-link" onClick={() => setAdding({ date: '', name: '' })}>
            Ajouter un jour
          </button>
        }
      >
        {form.holidays.length === 0 && !adding && <p className="set-note">Aucun jour férié.</p>}
        {form.holidays.map((h) => (
          <SettingRow key={`${h.date}${h.name}`} label={h.name || dayLabel(h.date)} hint={h.name ? dayLabel(h.date) : undefined}>
            <button type="button" className="ls-act" title="Retirer" aria-label={`Retirer ${h.name || dayLabel(h.date)}`} onClick={() => set({ holidays: form.holidays.filter((x) => x !== h) })}>
              <Icon name="x" size={18} />
            </button>
          </SettingRow>
        ))}
        {adding && (
          <div className="set-add">
            <input type="date" className="mm-input" aria-label="Date du jour férié" value={adding.date} onChange={(e) => setAdding({ ...adding, date: e.target.value })} />
            <input className="mm-input" aria-label="Nom du jour férié" placeholder="Ex. Tabaski" maxLength={60} value={adding.name} onChange={(e) => setAdding({ ...adding, name: e.target.value })} />
            <button
              type="button"
              className="v3-btn v3-btn--sm"
              disabled={!adding.date}
              onClick={() => {
                set({ holidays: [...form.holidays.filter((h) => h.date !== adding.date), adding].sort((a, b) => a.date.localeCompare(b.date)) })
                setAdding(null)
              }}
            >
              Ajouter
            </button>
          </div>
        )}
      </Group>
    </>
  )
}

/** Bandeau d'information et mode maintenance (lot 5, maquettes L5-2 et L5-3). */
export function NoticeSettings({ form, set, closed }: Props & { closed: boolean }) {
  const n = form.notice
  const m = form.maintenance
  const [confirm, setConfirm] = useState(false)
  const color = NOTICE_COLORS[n.color]
  const put = (patch: Partial<typeof n>) => set({ notice: { ...n, ...patch } })
  return (
    <>
      <Group title="Bandeau d’information" right={<Toggle label="Bandeau d’information" checked={n.on} onChange={(on) => put({ on })} />}>
        <div className="set-form">
          <label className="mm-field">
            <span>Texte</span>
            <textarea className="mm-input" rows={3} maxLength={160} value={n.text} onChange={(e) => put({ text: e.target.value })} />
          </label>
          <div className="set-two">
            <label className="mm-field">
              <span>Affiché du</span>
              <input type="datetime-local" className="mm-input" value={n.from} onChange={(e) => put({ from: e.target.value })} />
            </label>
            <label className="mm-field">
              <span>Au</span>
              <input type="datetime-local" className="mm-input" value={n.to} onChange={(e) => put({ to: e.target.value })} />
            </label>
          </div>
          <div className="set-two">
            <fieldset className="set-colors">
              <legend>Couleur</legend>
              {(Object.keys(NOTICE_COLORS) as NoticeColor[]).map((c) => (
                <label key={c} title={NOTICE_COLORS[c].label} style={{ background: NOTICE_COLORS[c].bg }}>
                  <input type="radio" name="notice-color" aria-label={NOTICE_COLORS[c].label} checked={n.color === c} onChange={() => put({ color: c })} />
                </label>
              ))}
            </fieldset>
            <label className="mm-field">
              <span>Ouvre (facultatif)</span>
              <select className="mm-input" value={n.link} onChange={(e) => put({ link: e.target.value as NoticeLink })}>
                {(Object.keys(NOTICE_LINKS) as NoticeLink[]).map((l) => (
                  <option key={l} value={l}>
                    {NOTICE_LINKS[l]}
                  </option>
                ))}
              </select>
            </label>
          </div>
          <div>
            <b className="set-label">Aperçu</b>
            <p className="set-notice" style={{ background: color.bg, color: color.ink }}>
              <span>{n.text.trim() || 'Votre message'}</span>
              <Icon name="x" size={18} />
            </p>
          </div>
        </div>
      </Group>
      <Group
        title="Mode maintenance"
        right={<Toggle label="Mode maintenance" checked={m.on} onChange={(on) => (on && !closed ? setConfirm(true) : set({ maintenance: { ...m, on } }))} />}
      >
        <div className="set-form">
          <label className="mm-field">
            <span>Message aux clients</span>
            <textarea className="mm-input" rows={3} maxLength={300} value={m.message} onChange={(e) => set({ maintenance: { ...m, message: e.target.value } })} />
          </label>
          <label className="mm-field">
            <span>Retour prévu</span>
            <input type="datetime-local" className="mm-input" value={m.until} onChange={(e) => set({ maintenance: { ...m, until: e.target.value } })} />
          </label>
          <p className="set-tip">
            <Icon name="lock" size={20} />
            Les clients voient cette page et ne peuvent plus commander. L’équipe garde la console, les vendeurs gardent leurs commandes en cours.
          </p>
        </div>
      </Group>
      {confirm && (
        <CloseDialog
          form={form}
          onClose={() => setConfirm(false)}
          onDone={() => {
            set({ maintenance: { ...m, on: true } })
            setConfirm(false)
          }}
        />
      )}
    </>
  )
}

/** Guide de démarrage de l'application (maquette DG-9) : le couper en tout ou en partie, ses textes, le remontrer. */
export function GuideSettings({ form, set }: Props) {
  const [editing, setEditing] = useState<GuidePartId | null>(null)
  const [asking, setAsking] = useState(false)
  const g = form.guide
  if (!g) return null
  const put = (id: GuidePartId, patch: Partial<GuidePart>) => set({ guide: { ...g, [id]: { ...g[id], ...patch } } as Guide })
  return (
    <>
      <Group title="Guide de démarrage" right={<Toggle label="Guide de démarrage" checked={g.on} onChange={(on) => set({ guide: { ...g, on } })} />}>
        {GUIDE_PARTS.map((p) => (
          <div key={p.id}>
            <SettingRow label={p.label} hint={p.hint}>
              <button
                type="button"
                className="ls-act"
                title="Modifier les textes"
                aria-label={`Modifier les textes : ${p.label}`}
                aria-expanded={editing === p.id}
                onClick={() => setEditing(editing === p.id ? null : p.id)}
              >
                <Icon name="edit" size={18} />
              </button>
              <Toggle label={p.label} checked={g[p.id].on} onChange={(on) => put(p.id, { on })} />
            </SettingRow>
            {editing === p.id && <GuideTexts id={p.id} names={p.items} part={g[p.id]} put={(patch) => put(p.id, patch)} />}
          </div>
        ))}
        <SettingRow label="Montrer de nouveau à tout le monde" hint="Une fois, à la prochaine ouverture de l’application">
          <button type="button" className="v3-btn v3-btn--sm" onClick={() => setAsking(true)}>
            Montrer
          </button>
        </SettingRow>
        <p className="set-tip set-guide__tip">
          <Icon name="eye" size={19} />
          Affiché une fois à la première ouverture. Chacun peut le passer, puis le revoir depuis Compte.
        </p>
      </Group>
      {asking && <ShowAgainDialog onClose={() => setAsking(false)} />}
    </>
  )
}

/** Textes d'une partie du guide, sous sa ligne. */
function GuideTexts({ id, names, part, put }: { id: GuidePartId; names: string[]; part: GuidePart; put: (p: Partial<GuidePart>) => void }) {
  const item = (n: number, patch: Partial<GuidePart['items'][number]>) => put({ items: part.items.map((x, i) => (i === n ? { ...x, ...patch } : x)) })
  return (
    <div className="set-guide">
      {id !== 'bubbles' && (
        <label className="mm-field">
          <span>Titre de la page</span>
          <input className="mm-input" maxLength={50} value={part.title} onChange={(e) => put({ title: e.target.value })} />
        </label>
      )}
      {part.items.map((x, n) => (
        <fieldset key={names[n]}>
          <legend>{names[n]}</legend>
          <input className="mm-input" aria-label={`${names[n]}, titre`} maxLength={40} value={x.title} onChange={(e) => item(n, { title: e.target.value })} />
          <textarea className="mm-input" rows={2} aria-label={`${names[n]}, texte`} maxLength={140} value={x.text} onChange={(e) => item(n, { text: e.target.value })} />
        </fieldset>
      ))}
      {id === 'protection' && (
        <>
          <fieldset>
            <legend>Avertissement</legend>
            <input className="mm-input" aria-label="Avertissement, titre" maxLength={50} value={part.warningTitle} onChange={(e) => put({ warningTitle: e.target.value })} />
            <textarea className="mm-input" rows={2} aria-label="Avertissement, texte" maxLength={200} value={part.warning} onChange={(e) => put({ warning: e.target.value })} />
          </fieldset>
          <p className="set-note">« {'{jours}'} » : le nombre de jours suit le réglage du délai de retour.</p>
        </>
      )}
    </div>
  )
}

function ShowAgainDialog({ onClose }: { onClose: () => void }) {
  const box = useDialog(onClose)
  const show = useMutation({
    mutationFn: async () => {
      const { error } = await supabase.rpc('admin_show_guide_again')
      if (error) throw new Error(toFrench(error))
    },
  })
  return (
    <div className="wn-back" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <section ref={box} role="dialog" aria-modal="true" aria-label="Montrer de nouveau le guide ?" tabIndex={-1} className="wn-mini set-close">
        <h2>{show.isSuccess ? 'C’est fait' : 'Montrer de nouveau le guide ?'}</h2>
        <p>{show.isSuccess ? 'Le guide sera montré à la prochaine ouverture de l’application.' : 'Chaque personne le verra une fois, à sa prochaine ouverture de l’application.'}</p>
        {show.isError && (
          <p className="mm-banner mm-banner--error" role="alert">
            {show.error.message}
          </p>
        )}
        <div className="set-close__acts">
          <button type="button" className="v3-btn" onClick={onClose}>
            {show.isSuccess ? 'Fermer' : 'Annuler'}
          </button>
          {!show.isSuccess && (
            <button type="button" className="v3-btn v3-btn--primary" disabled={show.isPending} onClick={() => show.mutate()}>
              Montrer
            </button>
          )}
        </div>
      </section>
    </div>
  )
}

/** « Le site et l'application ferment tout de suite » : confirmé en tapant FERMER. */
function CloseDialog({ form, onClose, onDone }: { form: ShopSettings; onClose: () => void; onDone: () => void }) {
  const box = useDialog(onClose)
  const [text, setText] = useState('')
  const carts = useQuery({
    queryKey: ['open-carts'],
    queryFn: async () => {
      const { data, error } = await supabase.rpc('admin_open_carts')
      if (error) throw new Error(toFrench(error))
      return data as number
    },
    staleTime: 0,
  })
  // Fermée tout de suite, sans attendre « Enregistrer » : c'est ce que dit la fenêtre.
  const queryClient = useQueryClient()
  const close = useMutation({
    mutationFn: async () => {
      const m = form.maintenance
      const { error } = await supabase.rpc('admin_update_settings', {
        p_values: { 'app.maintenance': { on: true, message: m.message.trim(), until: m.until ? `${m.until}:00Z` : null } },
      })
      if (error) throw new Error(toFrench(error))
    },
    onSuccess: () => {
      onDone()
      void queryClient.invalidateQueries({ queryKey: ['settings'] })
    },
  })
  const n = carts.data ?? 0
  return (
    <div className="wn-back" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <form
        ref={box as unknown as React.RefObject<HTMLFormElement>}
        role="dialog"
        aria-modal="true"
        aria-label="Passer en maintenance ?"
        tabIndex={-1}
        className="wn-mini set-close"
        onSubmit={(e) => {
          e.preventDefault()
          if (text.trim() === 'FERMER') close.mutate()
        }}
      >
        <h2>Passer en maintenance ?</h2>
        <p>Le site et l’application ferment tout de suite pour les clients.</p>
        {n > 0 && (
          <p className="set-close__carts">
            <Icon name="clock" size={18} />
            {n > 1 ? `${n} clients ont un panier en cours. Il est gardé.` : '1 client a un panier en cours. Il est gardé.'}
          </p>
        )}
        <label className="mm-field">
          <span>Tapez FERMER pour confirmer</span>
          <input className="mm-input" autoComplete="off" autoCapitalize="characters" value={text} onChange={(e) => setText(e.target.value)} />
        </label>
        {close.isError && (
          <p className="mm-banner mm-banner--error" role="alert">
            {close.error.message}
          </p>
        )}
        <div className="set-close__acts">
          <button type="button" className="v3-btn" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="v3-btn set-close__go" disabled={text.trim() !== 'FERMER' || close.isPending}>
            {close.isPending ? 'Fermeture…' : 'Fermer aux clients'}
          </button>
        </div>
      </form>
    </div>
  )
}

/** Qui reçoit quoi (lot 5, maquette L5-5). */
export function TeamAlertSettings({ form, set }: Props) {
  const roles = Object.keys(ALERT_ROLES) as AlertRole[]
  const hint: Record<string, string> = { order_late: `après ${form.lateHours} h`, payout_late: `après ${form.payoutHours} h` }
  const flip = (key: string, role: AlertRole, on: boolean) => {
    const now = form.alerts[key] ?? []
    set({ alerts: { ...form.alerts, [key]: on ? roles.filter((r) => r === role || now.includes(r)) : now.filter((r) => r !== role) } })
  }
  return (
    <>
      <section className="set-card" aria-label="Qui reçoit quoi">
        <div className="set-alerts">
          <table>
            <thead>
              <tr>
                <th scope="col">
                  <h2>Qui reçoit quoi</h2>
                </th>
                {roles.map((r) => (
                  <th key={r} scope="col">
                    {ALERT_ROLES[r].split('(')[0]}
                    {ALERT_ROLES[r].includes('(') && (
                      <>
                        <wbr />({ALERT_ROLES[r].split('(')[1]}
                      </>
                    )}
                  </th>
                ))}
              </tr>
            </thead>
            {TEAM_ALERTS.map((g) => (
              <tbody key={g.group}>
                <tr>
                  <th colSpan={5} scope="rowgroup" className="set-alerts__group">
                    {g.group}
                  </th>
                </tr>
                {g.items.map((a) => (
                  <tr key={a.key}>
                    <th scope="row">
                      {a.label}
                      {hint[a.key] && <small> {hint[a.key]}</small>}
                    </th>
                    {roles.map((r) => (
                      <td key={r}>
                        <label>
                          <input type="checkbox" aria-label={`${a.label}, ${ALERT_ROLES[r]}`} checked={(form.alerts[a.key] ?? []).includes(r)} onChange={(e) => flip(a.key, r, e.target.checked)} />
                        </label>
                      </td>
                    ))}
                  </tr>
                ))}
              </tbody>
            ))}
          </table>
        </div>
      </section>
      <SettingGroup title="Résumé du jour">
        <SettingRow label="Envoyer un résumé chaque soir" hint="Ventes, encaissé, ce qui reste à faire">
          <UnitInput label="Heure du résumé" unit="h" width={90} value={form.digestHour} onChange={(v) => set({ digestHour: v })} />
          <Toggle label="Envoyer un résumé chaque soir" checked={form.digestEnabled} onChange={(v) => set({ digestEnabled: v })} />
        </SettingRow>
      </SettingGroup>
      <p className="set-note">Chaque personne peut couper une alerte pour elle-même. Les alertes de sécurité partent toujours.</p>
    </>
  )
}
