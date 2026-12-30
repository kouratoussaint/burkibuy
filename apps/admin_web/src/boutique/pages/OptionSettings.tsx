import { useMutation } from '@tanstack/react-query'
import { type ReactNode, useState } from 'react'
import { PaymentLogo } from '../../components/PaymentLogo'
import { fromLocalInput } from '../../banners/design'
import { rpc, SiteError } from '../../site/api'
import { useSite } from '../../site/context'
import { dateOnly, dateTime, localPhone, plural, toE164 } from '../../site/format'
import { Dialog, Failed, Loading, Notice } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { WALLETS, type Wallet } from '../api'
import { type ClosedDay, DAYS, NOTICES, type Opening, type ShopOptions, updateOptions, useOptions, useRefreshShop } from '../options'
import { Box, Confirm, Field, Pill, Switch } from '../parts'

/** Attend les options, puis montre la rubrique : ses champs partent des valeurs enregistrées. */
function WithOptions({ children }: { children: (o: ShopOptions) => ReactNode }) {
  const q = useOptions()
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  return q.data ? children(q.data) : <Loading cards={2} />
}
function useSave(done: string) {
  const { notify } = useSite()
  const refresh = useRefreshShop()
  return useMutation({
    mutationFn: (changes: Partial<ShopOptions>) => updateOptions(changes),
    onSuccess: () => {
      notify(done)
      return refresh()
    },
  })
}
const SaveBar = ({ save, onSave }: { save: { isPending: boolean; error: Error | null }; onSave: () => void }) => (
  <>
    {save.error && <Notice>{save.error.message}</Notice>}
    <button type="button" className="s-btn" disabled={save.isPending} onClick={onSave}>
      {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
    </button>
  </>
)

// ------------------------------------------------------------------------------------------------ Pause et horaires

export const HoursSettings = () => <WithOptions>{(o) => <Hours o={o} />}</WithOptions>

const START: [string, string] = ['08:00', '18:00']
function Hours({ o }: { o: ShopOptions }) {
  const save = useSave('Horaires enregistrés.')
  const [week, setWeek] = useState<Opening>(() => o.opening ?? Object.fromEntries(DAYS.map((_, i) => [i + 1, i === 6 ? null : START])))
  const [closed, setClosed] = useState<ClosedDay[]>(o.closed_days)
  const [adding, setAdding] = useState(false)
  const set = (d: number, h: Opening[string]) => setWeek((w) => ({ ...w, [d]: h }))
  return (
    <>
      {o.enabled.pause && <Pause o={o} />}
      <Box title="Heures d’ouverture">
        {!o.opening && <p className="s-muted">Vous n’avez pas encore indiqué vos horaires : le délai pour confirmer court jour et nuit.</p>}
        <div className="b-week">
          {DAYS.map((name, i) => {
            const d = i + 1
            const h = week[d]
            return (
              <div key={name}>
                <Switch label={name} checked={Boolean(h)} onChange={(on) => set(d, on ? (o.opening?.[d] ?? START) : null)} />
                {h ? (
                  <span>
                    <input type="time" className="s-input" aria-label={`${name}, ouverture`} value={h[0]} onChange={(e) => set(d, [e.target.value, h[1]])} />
                    à
                    <input type="time" className="s-input" aria-label={`${name}, fermeture`} value={h[1]} onChange={(e) => set(d, [h[0], e.target.value])} />
                  </span>
                ) : (
                  <span className="s-muted">Fermé</span>
                )}
              </div>
            )
          })}
        </div>
        <p className="s-muted">Les clients peuvent commander à toute heure. Le délai pour confirmer s’arrête à la fermeture et repart à l’ouverture.</p>
      </Box>
      <Box
        title="Jours fermés"
        more={
          <button type="button" className="s-textbtn" onClick={() => setAdding(true)}>
            Ajouter un jour
          </button>
        }
      >
        {closed.length === 0 ? (
          <p className="s-muted">Aucun jour de fermeture prévu.</p>
        ) : (
          <ul className="b-rows">
            {closed.map((c) => (
              <li key={c.date}>
                <span>
                  <b>{c.label || 'Fermé'}</b>
                  <small>{dateOnly(c.date)}, toute la journée</small>
                </span>
                <button type="button" className="s-iconbtn" onClick={() => setClosed(closed.filter((x) => x.date !== c.date))}>
                  <SiteIcon name="x" label={`Retirer le ${dateOnly(c.date)}`} />
                </button>
              </li>
            ))}
          </ul>
        )}
      </Box>
      <SaveBar save={save} onSave={() => save.mutate({ opening: week, closed_days: closed })} />
      {adding && (
        <DayDialog
          onClose={() => setAdding(false)}
          onAdd={(c) => {
            setClosed([...closed.filter((x) => x.date !== c.date), c].sort((a, b) => a.date.localeCompare(b.date)))
            setAdding(false)
          }}
        />
      )}
    </>
  )
}
function DayDialog({ onAdd, onClose }: { onAdd: (c: ClosedDay) => void; onClose: () => void }) {
  const [date, setDate] = useState('')
  const [label, setLabel] = useState('')
  return (
    <Dialog title="Jour fermé" onClose={onClose}>
      <form
        className="s-stack b-form"
        onSubmit={(e) => {
          e.preventDefault()
          onAdd({ date, label: label.trim() || null })
        }}
      >
        <Field label="Date" wide>
          {(id) => <input id={id} type="date" required min={new Date().toISOString().slice(0, 10)} value={date} onChange={(e) => setDate(e.target.value)} />}
        </Field>
        <Field label="Nom (facultatif)" wide>
          {(id) => <input id={id} maxLength={40} placeholder="Ex. Nouvel An" value={label} onChange={(e) => setLabel(e.target.value)} />}
        </Field>
        <button type="submit" className="s-btn" disabled={!date}>
          Ajouter
        </button>
      </form>
    </Dialog>
  )
}

function Pause({ o }: { o: ShopOptions }) {
  const { notify } = useSite()
  const refresh = useRefreshShop()
  const [open, setOpen] = useState(false)
  const day = (n: number) => `${new Date(Date.now() + n * 86_400_000).toISOString().slice(0, 10)}T08:00`
  const [until, setUntil] = useState(() => day(1))
  const [message, setMessage] = useState('')
  const save = useMutation({
    mutationFn: async (at: string | null) => {
      if (at === '') throw new SiteError('Choisissez la date de retour.')
      return rpc('set_shop_pause', { p_until: at && fromLocalInput(at), p_message: at ? message.trim() || null : null })
    },
    onSuccess: async (_, at) => {
      notify(at ? 'Boutique en pause.' : 'Votre boutique est rouverte.')
      setOpen(false)
      await refresh()
    },
  })
  return (
    <Box title="Pause">
      <div className="b-pause">
        <span>
          <b>{o.paused_until ? `En pause jusqu’au ${dateTime(o.paused_until)}` : 'Mettre la boutique en pause'}</b>
          <small>{o.paused_until ? (o.pause_message ?? 'Personne ne peut commander.') : 'Vos articles restent visibles, les clients ne peuvent plus commander.'}</small>
        </span>
        <button type="button" className={o.paused_until ? 's-btn' : 's-btn s-btn--soft'} onClick={() => setOpen(true)}>
          {o.paused_until ? 'Rouvrir' : 'Mettre en pause'}
        </button>
      </div>
      {open && o.paused_until && (
        <Confirm title="Rouvrir la boutique ?" text="Les clients peuvent commander tout de suite. Ceux qui attendaient sont prévenus." action="Rouvrir" busy={save.isPending} onClose={() => setOpen(false)} onYes={() => save.mutate(null)}>
          {save.isError && <Notice>{save.error.message}</Notice>}
        </Confirm>
      )}
      {open && !o.paused_until && (
        <Dialog title="Mettre la boutique en pause" onClose={() => setOpen(false)}>
          <p>Vos articles restent visibles, mais les clients ne peuvent plus commander. Vos commandes en cours continuent.</p>
          <div className="s-chips">
            {([1, 7] as const)
              .filter((n) => n <= o.pause_max_days)
              .map((n) => (
                <button key={n} type="button" className="s-chip" aria-pressed={until === day(n)} onClick={() => setUntil(day(n))}>
                  {n === 1 ? 'Jusqu’à demain' : '7 jours'}
                </button>
              ))}
          </div>
          <label className="s-field">
            Retour le
            <input type="datetime-local" min={day(0)} max={day(o.pause_max_days)} value={until} onChange={(e) => setUntil(e.target.value)} />
          </label>
          <label className="s-field">
            Message aux clients (facultatif)
            <textarea rows={3} maxLength={140} placeholder="Ex. Fermé pour les fêtes, retour le 4 janvier." value={message} onChange={(e) => setMessage(e.target.value)} />
          </label>
          {save.isError && <Notice>{save.error.message}</Notice>}
          <div className="s-actions">
            <button type="button" className="s-btn s-btn--soft" onClick={() => setOpen(false)}>
              Retour
            </button>
            <button type="button" className="s-btn" disabled={save.isPending} onClick={() => save.mutate(until)}>
              {save.isPending ? 'Un instant…' : 'Mettre en pause'}
            </button>
          </div>
        </Dialog>
      )}
    </Box>
  )
}

// ------------------------------------------------------------------------------------------------ Commandes et stock

const THANKS = 'Merci pour votre achat. Dites-nous si tout va bien en laissant un avis.'
export const OrderSettings = () => <WithOptions>{(o) => <Orders o={o} />}</WithOptions>
function Orders({ o }: { o: ShopOptions }) {
  const save = useSave('Réglages enregistrés.')
  const [prep, setPrep] = useState(o.prep_days)
  const [low, setLow] = useState(String(o.low_stock_threshold))
  const [on, setOn] = useState(o.thanks_enabled)
  const [text, setText] = useState(o.thanks_message ?? '')
  return (
    <>
      <Box title="Préparation">
        <Field label="Délai pour préparer une commande" hint="Ajouté au délai de livraison affiché au client" wide>
          {(id) => (
            <select id={id} value={prep} onChange={(e) => setPrep(Number(e.target.value))}>
              {Array.from({ length: 16 }, (_, n) => (
                <option key={n} value={n}>
                  {n === 0 ? 'Le jour même' : plural(n, 'jour')}
                </option>
              ))}
            </select>
          )}
        </Field>
      </Box>
      <Box title="Stock">
        <Field label="M’alerter à partir de" hint="Vaut pour tous vos articles" suffix="en stock" wide>
          {(id) => <input id={id} inputMode="numeric" value={low} onChange={(e) => setLow(e.target.value.replace(/\D/g, '').slice(0, 4))} />}
        </Field>
      </Box>
      {o.enabled.thanks && (
        <Box title="Message de remerciement">
          <Switch
            label="Remercier le client"
            hint="Envoyé une fois sa commande remise"
            checked={on}
            onChange={(v) => {
              setOn(v)
              if (v && !text.trim()) setText(THANKS)
            }}
          />
          {on && (
            <Field label="Message" hint="Sans numéro ni lien." wide>
              {(id) => <textarea id={id} rows={4} maxLength={200} value={text} onChange={(e) => setText(e.target.value)} />}
            </Field>
          )}
        </Box>
      )}
      <SaveBar
        save={save}
        onSave={() => save.mutate({ prep_days: prep, low_stock_threshold: Number(low || 0), ...(o.enabled.thanks ? { thanks_enabled: on, thanks_message: text.trim() || null } : {}) })}
      />
    </>
  )
}

// ------------------------------------------------------------------------------------------------ Compte de retrait

export const AccountSettings = () => <WithOptions>{(o) => <Accounts o={o} />}</WithOptions>
function Accounts({ o }: { o: ShopOptions }) {
  const [editing, setEditing] = useState<Wallet | null>(null)
  return (
    <Box title="Compte de retrait">
      <ul className="b-rows">
        {(Object.keys(WALLETS) as Wallet[]).map((w) => {
          const a = o.accounts.find((x) => x.method === w)
          return (
            <li key={w}>
              <PaymentLogo method={w} size={42} />
              <span>
                <b>{WALLETS[w]}</b>
                <small>{a ? `${localPhone(a.phone)}, au nom de ${a.holder}` : 'Aucun numéro'}</small>
              </span>
              {a?.is_default && <Pill tone="ok">Par défaut</Pill>}
              <button type="button" className="s-btn s-btn--soft" aria-label={`${a ? 'Modifier' : 'Ajouter'} ${WALLETS[w]}`} onClick={() => setEditing(w)}>
                {a ? 'Modifier' : 'Ajouter'}
              </button>
            </li>
          )
        })}
      </ul>
      <p className="s-muted">Vous pouvez encore changer de compte au moment de demander un retrait.</p>
      {editing && <AccountDialog method={editing} o={o} onClose={() => setEditing(null)} />}
    </Box>
  )
}
function AccountDialog({ method, o, onClose }: { method: Wallet; o: ShopOptions; onClose: () => void }) {
  const { notify } = useSite()
  const refresh = useRefreshShop()
  const a = o.accounts.find((x) => x.method === method)
  const [phone, setPhone] = useState(a ? localPhone(a.phone) : '')
  const [holder, setHolder] = useState(a?.holder ?? '')
  const [main, setMain] = useState(a?.is_default ?? o.accounts.length === 0)
  const save = useMutation({
    mutationFn: () => {
      const p = toE164(phone)
      if (!p) throw new SiteError('Saisissez les 8 chiffres du numéro.')
      if (holder.trim().length < 2) throw new SiteError('Indiquez le nom du compte.')
      return rpc('save_shop_payout_account', { p_method: method, p_phone: p, p_holder: holder.trim(), p_default: main })
    },
    onSuccess: async () => {
      notify('Compte enregistré.')
      await refresh()
      onClose()
    },
  })
  return (
    <Dialog title={WALLETS[method]} onClose={onClose}>
      <form
        className="s-stack b-form"
        onSubmit={(e) => {
          e.preventDefault()
          save.mutate()
        }}
      >
        <Field label="Numéro" wide>
          {(id) => <input id={id} inputMode="tel" placeholder="70 00 00 00" value={phone} onChange={(e) => setPhone(e.target.value)} />}
        </Field>
        <Field label="Nom du compte" hint="Le même nom que sur votre pièce d’identité" wide>
          {(id) => <input id={id} maxLength={80} value={holder} onChange={(e) => setHolder(e.target.value)} />}
        </Field>
        <Switch label="Compte par défaut" hint="Proposé en premier à chaque retrait" checked={main} onChange={setMain} />
        {save.isError && <Notice>{save.error.message}</Notice>}
        <button type="submit" className="s-btn" disabled={save.isPending}>
          {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
        </button>
      </form>
    </Dialog>
  )
}

// ------------------------------------------------------------------------------------------------ Notifications

export const NoticeSettings = () => <WithOptions>{(o) => <Notices o={o} />}</WithOptions>
function Notices({ o }: { o: ShopOptions }) {
  const save = useSave('Notifications enregistrées.')
  const [muted, setMuted] = useState(o.muted)
  const change = (id: string, on: boolean) => {
    const next = on ? muted.filter((x) => x !== id) : [...muted, id]
    setMuted(next)
    save.mutate({ muted: next }, { onError: () => setMuted(muted) })
  }
  return (
    <>
      {(['Commandes', 'Boutique'] as const).map((g) => (
        <Box key={g} title={g}>
          {NOTICES.filter((n) => n.group === g).map((n) => (
            <Switch key={n.id} label={n.label} hint={n.hint} checked={!muted.includes(n.id)} onChange={(on) => change(n.id, on)} />
          ))}
        </Box>
      ))}
      {save.error && <Notice>{save.error.message}</Notice>}
      <p className="s-muted">Votre argent, vos retraits et la sécurité de votre compte sont toujours annoncés.</p>
    </>
  )
}
