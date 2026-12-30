import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { PaymentLogo } from '../../components/PaymentLogo'
import { Toggle } from '../../ui/SettingRow'
import { getPreferences, type PayChoice, rpc, savePreferences } from '../api'
import { cities, mobileMoney, useAddresses, useSite } from '../context'
import { Failed, Loading, Notice, Section } from '../parts'

const NOTICES: { key: string; label: string; hint?: string }[] = [
  { key: 'orders', label: 'Suivi de mes commandes', hint: 'Confirmée, en route, livrée' },
  { key: 'payments', label: 'Paiements et rappels' },
  { key: 'promotions', label: 'Promotions', hint: 'Une à deux par semaine au plus' },
  { key: 'favorites', label: 'Mes favoris', hint: 'Baisse de prix, retour en stock' },
  { key: 'reopen', label: 'Réouverture d’une boutique' },
  { key: 'points', label: 'Points de fidélité' },
]
type Notices = Record<string, unknown>

/** Mes préférences (lot 5, maquette L5-8) : chaque choix est enregistré tout de suite. */
export function PreferencesPage() {
  const { menu, setCity, session, notify } = useSite()
  const queryClient = useQueryClient()
  const id = session?.user.id
  const prefs = useQuery({ queryKey: ['site', 'preferences', id], queryFn: getPreferences })
  const notices = useQuery({ queryKey: ['site', 'notice-choices', id], queryFn: () => rpc<Notices>('get_my_notification_preferences') })
  const addresses = useAddresses().data ?? []
  const save = useMutation({
    mutationFn: savePreferences,
    onSuccess: (p) => queryClient.setQueryData(['site', 'preferences', id], p),
    onError: (e) => notify(e.message),
  })
  const address = useMutation({
    mutationFn: (a: string) => rpc('set_default_address', { p_address_id: a }),
    onSuccess: () => {
      void queryClient.invalidateQueries({ queryKey: ['site', 'addresses'] })
      void queryClient.invalidateQueries({ queryKey: ['site', 'preferences'] })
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
  if (prefs.isPending || notices.isPending) return <Loading cards={2} />
  const failed = prefs.error ?? notices.error
  if (failed || !prefs.data || !notices.data) {
    return (
      <Failed
        error={failed ?? new Error('Préférences indisponibles.')}
        retry={() => {
          void prefs.refetch()
          void notices.refetch()
        }}
      />
    )
  }
  const p = prefs.data
  const choices: [PayChoice, string, string?][] = [
    ...mobileMoney(menu).map((m) => [m.code, m.label] as [PayChoice, string]),
    ['cod', 'À la livraison', 'si la boutique l’accepte'],
    ['ask', 'Me demander', 'à chaque commande'],
  ]
  return (
    <div className="s-prefs">
      <Section title="Achats" icon="wallet">
        <fieldset className="s-pays s-pays--grid">
          <legend>Paiement préféré</legend>
          {choices.map(([code, label, hint]) => (
            <label key={code} className={p.payment === code ? 'is-on' : undefined}>
              <input type="radio" name="paiement" checked={p.payment === code} onChange={() => save.mutate({ payment: code })} />
              {(code === 'orange_money' || code === 'moov_money') && <PaymentLogo method={code} size={28} />}
              <span>
                <b>{label}</b>
                {hint && <small>{hint}</small>}
              </span>
            </label>
          ))}
        </fieldset>
        <label className="s-field">
          Ville
          <select
            value={p.city ?? ''}
            onChange={(e) => {
              save.mutate({ city: e.target.value })
              if (e.target.value) setCity(e.target.value)
            }}
          >
            <option value="">Me demander</option>
            {cities(menu).map((c) => (
              <option key={c}>{c}</option>
            ))}
          </select>
        </label>
        {addresses.length > 0 && (
          <label className="s-field">
            Adresse
            <select value={p.address_id ?? ''} onChange={(e) => e.target.value && address.mutate(e.target.value)}>
              {!p.address_id && <option value="">Choisir une adresse</option>}
              {addresses.map((a) => (
                <option key={a.id} value={a.id}>
                  {[a.label, a.city, a.district].filter(Boolean).join(', ')}
                </option>
              ))}
            </select>
          </label>
        )}
        <Notice kind="info">Déjà choisis quand vous commandez. Vous pouvez changer à chaque commande.</Notice>
      </Section>
      <Section title="Notifications" icon="bell">
        {NOTICES.filter((n) => n.key !== 'points' || menu.loyalty).map((n) => (
          <div className="s-row" key={n.key}>
            <span>
              <b>{n.label}</b>
              {n.hint && <small>{n.hint}</small>}
            </span>
            <Toggle label={n.label} checked={notices.data[n.key] !== false} onChange={(v) => flip.mutate({ [n.key]: v })} />
          </div>
        ))}
        <p className="s-muted">La sécurité de votre compte est toujours notifiée.</p>
      </Section>
    </div>
  )
}
