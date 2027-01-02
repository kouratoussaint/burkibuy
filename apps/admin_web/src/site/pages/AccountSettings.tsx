import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { type ReactNode, useState } from 'react'
import { Link } from 'react-router'
import { PaymentLogo } from '../../components/PaymentLogo'
import { recoveryRedirect } from '../../features/auth/recovery'
import { LEGAL_PATHS } from '../../features/legal/legalPaths'
import { supabase } from '../../lib/supabase'
import { Toggle } from '../../ui/SettingRow'
import { getPreferences, getTastes, type PayChoice, type Profile, rpc, savePreferences, saveProfile, SiteError } from '../api'
import { cities, mobileMoney, useProfile, useSite } from '../context'
import { localPhone, toE164 } from '../format'
import { Dialog, Failed, Loading, Notice, Section } from '../parts'

const NOTICES: { key: string; label: string; hint?: string }[] = [
  { key: 'orders', label: 'Suivi de mes commandes', hint: 'Confirmée, en route, livrée' },
  { key: 'payments', label: 'Paiements et rappels' },
  { key: 'promotions', label: 'Promotions', hint: 'Une à deux par semaine au plus' },
  { key: 'favorites', label: 'Mes favoris', hint: 'Baisse de prix, retour en stock' },
  { key: 'reopen', label: 'Réouverture d’une boutique' },
  { key: 'points', label: 'Points de fidélité' },
]
const SEXES = [
  ['female', 'Femme'],
  ['male', 'Homme'],
  ['', 'Ne pas préciser'],
] as const
type Notices = Record<string, unknown>
type Editing = 'name' | 'phone' | 'gender' | 'password' | 'payment' | 'city' | 'notices' | 'tastes'

function Row({ label, value, action = 'Modifier', onEdit }: { label: string; value: string; action?: string; onEdit?: () => void }) {
  return (
    <div className="s-set">
      <span>{label}</span>
      <span>{value}</span>
      {onEdit && (
        <button type="button" className="s-textbtn" aria-label={`${action} : ${label}`} onClick={onEdit}>
          {action}
        </button>
      )}
    </div>
  )
}

/** Réglages (maquette CB-10) : profil et préférences réunis ; chaque ligne s'ouvre pour être changée. */
export function AccountSettings() {
  const { menu, setCity, session, notify } = useSite()
  const queryClient = useQueryClient()
  const id = session?.user.id
  const [editing, setEditing] = useState<Editing | null>(null)
  const close = () => setEditing(null)
  const profile = useProfile()
  const prefs = useQuery({ queryKey: ['site', 'preferences', id], queryFn: getPreferences })
  const notices = useQuery({ queryKey: ['site', 'notice-choices', id], queryFn: () => rpc<Notices>('get_my_notification_preferences') })
  const tastes = useQuery({ queryKey: ['site', 'tastes', id], queryFn: getTastes })
  const changeTastes = useMutation({
    mutationFn: (on: boolean | 'clear') => (on === 'clear' ? rpc('clear_my_tastes') : rpc('set_my_tastes', { p_on: on })),
    onSuccess: async (_, on) => {
      if (on === 'clear') notify('Vos goûts sont effacés.')
      await Promise.all([tastes.refetch(), queryClient.invalidateQueries({ queryKey: ['site', 'feed'] }), queryClient.invalidateQueries({ queryKey: ['site', 'search'] })])
    },
    onError: (e) => notify(e.message),
  })
  const saveMe = useMutation({
    mutationFn: (p: Partial<Omit<Profile, 'id'>>) => saveProfile(id!, p),
    onSuccess: async () => {
      close()
      notify('Profil enregistré.')
      await queryClient.invalidateQueries({ queryKey: ['site', 'profile'] })
    },
  })
  const savePrefs = useMutation({
    mutationFn: savePreferences,
    onSuccess: (p) => {
      close()
      queryClient.setQueryData(['site', 'preferences', id], p)
    },
    onError: (e) => notify(e.message),
  })
  const flip = useMutation({
    mutationFn: (p: Record<string, boolean>) => rpc<Notices>('set_my_notification_preferences', { p_prefs: p }),
    onMutate: (p) => queryClient.setQueryData<Notices>(['site', 'notice-choices', id], (x) => ({ ...x, ...p })),
    onSuccess: (p) => queryClient.setQueryData(['site', 'notice-choices', id], p),
    onError: (e) => {
      notify(e.message)
      void notices.refetch()
    },
  })
  const link = useMutation({
    mutationFn: async () => {
      const { error } = await supabase.auth.resetPasswordForEmail(session!.user.email!, { redirectTo: recoveryRedirect() })
      if (error) throw new SiteError('L’envoi a échoué. Réessayez dans quelques minutes.')
    },
    onSuccess: () => {
      close()
      notify('Lien envoyé. Ouvrez votre boîte e-mail.')
    },
  })
  if (profile.isPending || prefs.isPending || notices.isPending) return <Loading cards={2} />
  const failed = profile.error ?? prefs.error ?? notices.error
  if (failed || !prefs.data || !notices.data) {
    return (
      <Failed
        error={failed ?? new Error('Réglages indisponibles.')}
        retry={() => {
          void profile.refetch()
          void prefs.refetch()
          void notices.refetch()
        }}
      />
    )
  }
  const me = profile.data
  const p = prefs.data
  const open = (e: Editing) => () => {
    saveMe.reset()
    link.reset()
    setEditing(e)
  }
  const kinds = NOTICES.filter((n) => n.key !== 'points' || menu.loyalty)
  const on = kinds.filter((n) => notices.data[n.key] !== false).length
  const choices: [PayChoice, string, string?][] = [
    ...mobileMoney(menu).map((m) => [m.code, m.label] as [PayChoice, string]),
    ['cod', 'À la livraison', 'si la boutique l’accepte'],
    ['ask', 'Me demander', 'à chaque commande'],
  ]
  const gender = me?.gender ?? ''
  const form = (title: string, fields: ReactNode, submit: (f: FormData) => void) => (
    <Dialog title={title} onClose={close}>
      <form
        className="s-stack"
        onSubmit={(e) => {
          e.preventDefault()
          submit(new FormData(e.currentTarget))
        }}
      >
        {fields}
        {saveMe.isError && <Notice>{saveMe.error.message}</Notice>}
        <button type="submit" className="s-btn" disabled={saveMe.isPending}>
          Enregistrer
        </button>
      </form>
    </Dialog>
  )
  const text = (f: FormData, k: string) => String(f.get(k) ?? '').trim() || null
  return (
    <>
      <h1 className="s-title">Réglages</h1>
      <Section title="Mon profil">
        <div>
          <Row label="Nom" value={[me?.last_name, me?.first_name].filter(Boolean).join(' ') || 'À compléter'} onEdit={open('name')} />
          <Row label="Numéro WhatsApp" value={me?.whatsapp_e164 ? `+226 ${localPhone(me.whatsapp_e164)}` : 'À compléter'} onEdit={open('phone')} />
          <Row label="Sexe" value={SEXES.find(([v]) => v === gender)?.[1] ?? 'Ne pas préciser'} onEdit={open('gender')} />
          <Row label="Adresse e-mail" value={session?.user.email ?? ''} />
          <Row label="Mot de passe" value="Caché" action="Changer" onEdit={open('password')} />
        </div>
      </Section>
      <Section title="Mes préférences">
        <div>
          <Row label="Paiement préféré" value={choices.find(([c]) => c === p.payment)?.[1] ?? 'Me demander'} onEdit={open('payment')} />
          <Row label="Ville" value={p.city ?? 'Me demander'} onEdit={open('city')} />
          <Row label="Notifications" value={`${on} sur ${kinds.length} activée${on > 1 ? 's' : ''}`} action="Choisir" onEdit={open('notices')} />
          {tastes.data?.open && <Row label="Articles selon mes goûts" value={tastes.data.on ? 'Oui' : 'Non'} action="Choisir" onEdit={open('tastes')} />}
        </div>
      </Section>
      <Link to={LEGAL_PATHS['suppression-compte']} className="s-textbtn s-textbtn--muted s-set__delete">
        Supprimer mon compte
      </Link>

      {editing === 'name' &&
        form(
          'Mon nom',
          <>
            <label className="s-field">
              Nom
              <input name="last" autoComplete="family-name" maxLength={60} defaultValue={me?.last_name ?? ''} />
            </label>
            <label className="s-field">
              Prénom
              <input name="first" autoComplete="given-name" maxLength={60} defaultValue={me?.first_name ?? ''} />
            </label>
          </>,
          (f) => saveMe.mutate({ last_name: text(f, 'last'), first_name: text(f, 'first') }),
        )}
      {editing === 'phone' && <PhoneDialog value={localPhone(me?.whatsapp_e164)} busy={saveMe.isPending} error={saveMe.error} onSave={(whatsapp_e164) => saveMe.mutate({ whatsapp_e164 })} onClose={close} />}
      {editing === 'gender' &&
        form(
          'Sexe (facultatif)',
          <fieldset className="s-pays">
            {SEXES.map(([v, label]) => (
              <label key={v}>
                <input type="radio" name="gender" value={v} defaultChecked={gender === v} />
                {label}
              </label>
            ))}
            <small className="s-muted">Sert seulement à nos statistiques, jamais montré aux vendeurs ni aux autres clients.</small>
          </fieldset>,
          (f) => saveMe.mutate({ gender: (text(f, 'gender') as Profile['gender']) ?? null }),
        )}
      {editing === 'password' && (
        <Dialog title="Changer mon mot de passe" onClose={close}>
          <div className="s-stack">
            <p>
              Nous envoyons un lien à <b>{session?.user.email}</b>. Ouvrez-le pour choisir votre nouveau mot de passe.
            </p>
            {link.isError && <Notice>{link.error.message}</Notice>}
            <button type="button" className="s-btn" disabled={link.isPending} onClick={() => link.mutate()}>
              Recevoir le lien
            </button>
          </div>
        </Dialog>
      )}
      {editing === 'payment' && (
        <Dialog title="Paiement préféré" onClose={close}>
          <fieldset className="s-pays" disabled={savePrefs.isPending}>
            {choices.map(([code, label, hint]) => (
              <label key={code} className={p.payment === code ? 'is-on' : undefined}>
                <input type="radio" name="paiement" checked={p.payment === code} onChange={() => savePrefs.mutate({ payment: code })} />
                {(code === 'orange_money' || code === 'moov_money') && <PaymentLogo method={code} size={28} />}
                <span>
                  <b>{label}</b>
                  {hint && <small>{hint}</small>}
                </span>
              </label>
            ))}
            <small className="s-muted">Déjà choisi quand vous commandez. Vous pouvez changer à chaque commande.</small>
          </fieldset>
        </Dialog>
      )}
      {editing === 'city' && (
        <Dialog title="Ma ville" onClose={close}>
          <label className="s-field">
            Ville de livraison
            <select
              value={p.city ?? ''}
              disabled={savePrefs.isPending}
              onChange={(e) => {
                savePrefs.mutate({ city: e.target.value })
                if (e.target.value) setCity(e.target.value)
              }}
            >
              <option value="">Me demander</option>
              {cities(menu).map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </label>
        </Dialog>
      )}
      {editing === 'tastes' && tastes.data && (
        <Dialog title="Articles selon mes goûts" onClose={close}>
          <div className="s-stack">
            <div className="s-row">
              <b>Montrer d’abord ce que j’aime</b>
              <Toggle label="Montrer d’abord ce que j’aime" checked={tastes.data.on} onChange={(on) => changeTastes.mutate(on)} />
            </div>
            <p>
              {!tastes.data.on
                ? 'Coupé : vos goûts sont effacés et ne sont plus gardés.'
                : tastes.data.names.length > 0
                  ? `En ce moment : ${tastes.data.names.join(', ')}.`
                  : 'Rien pour le moment. L’ordre des articles suivra ce que vous regardez.'}
            </p>
            {tastes.data.on && tastes.data.names.length > 0 && (
              <button type="button" className="s-btn s-btn--line" disabled={changeTastes.isPending} onClick={() => changeTastes.mutate('clear')}>
                Effacer mes goûts
              </button>
            )}
          </div>
        </Dialog>
      )}
      {editing === 'notices' && (
        <Dialog title="Notifications" onClose={close}>
          <div>
            {kinds.map((n) => (
              <div className="s-row" key={n.key}>
                <span>
                  <b>{n.label}</b>
                  {n.hint && <small>{n.hint}</small>}
                </span>
                <Toggle label={n.label} checked={notices.data[n.key] !== false} onChange={(v) => flip.mutate({ [n.key]: v })} />
              </div>
            ))}
            <p className="s-muted">La sécurité de votre compte est toujours notifiée.</p>
          </div>
        </Dialog>
      )}
    </>
  )
}

function PhoneDialog({ value, busy, error, onSave, onClose }: { value: string; busy: boolean; error: Error | null; onSave: (e164: string) => void; onClose: () => void }) {
  const [wrong, setWrong] = useState(false)
  return (
    <Dialog title="Numéro WhatsApp" onClose={onClose}>
      <form
        className="s-stack"
        onSubmit={(e) => {
          e.preventDefault()
          const phone = toE164(String(new FormData(e.currentTarget).get('phone') ?? ''))
          setWrong(!phone)
          if (phone) onSave(phone)
        }}
      >
        <label className="s-field">
          Numéro
          <input name="phone" type="tel" autoComplete="tel-national" placeholder="70 00 00 00" defaultValue={value} />
        </label>
        {wrong ? <Notice>Saisissez les 8 chiffres.</Notice> : error && <Notice>{error.message}</Notice>}
        <button type="submit" className="s-btn" disabled={busy}>
          Enregistrer
        </button>
      </form>
    </Dialog>
  )
}
