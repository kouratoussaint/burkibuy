import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { rpc, SiteError } from '../../site/api'
import { cities, useSite } from '../../site/context'
import { localPhone, toE164 } from '../../site/format'
import { Notice } from '../../site/parts'
import { SiteIcon, type SiteIconName } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { rememberSpace } from '../../app/space'
import { KEY, sendImage, useMarketInfo } from '../api'
import { useShop } from '../BoutiqueLayout'
import { AccountSettings, HoursSettings, NoticeSettings, OrderSettings } from './OptionSettings'
import { rate, shopChanges } from '../logic'
import { Box, Confirm, Field, Head, Line, Logo, PickImage, Switch } from '../parts'

const SECTIONS: { id: string; label: string; icon: SiteIconName; tone: string }[] = [
  { id: '', label: 'Ma boutique', icon: 'shop', tone: 'ok' },
  { id: 'horaires', label: 'Horaires et pause', icon: 'clock', tone: 'info' },
  { id: 'commandes', label: 'Commandes et stock', icon: 'box', tone: 'info' },
  { id: 'retours', label: 'Livraison et retours', icon: 'truck', tone: 'info' },
  { id: 'compte', label: 'Compte de retrait', icon: 'wallet', tone: 'ok' },
  { id: 'notifications', label: 'Notifications', icon: 'bell', tone: 'note' },
]

/** Réglages de la boutique, une rubrique à la fois (maquette L4-21). */
export function ShopSettingsPage() {
  const { section = '' } = useParams()
  usePageTitle('Réglages de la boutique')
  return (
    <>
      <Head title="Réglages" />
      <div className="b-sets">
        <nav aria-label="Réglages" className="b-box b-sets__nav">
          {SECTIONS.map((x) => (
            <Link key={x.id} to={`/ma-boutique/reglages${x.id && `/${x.id}`}`} aria-current={x.id === section ? 'page' : undefined}>
              <span className={`b-mvt b-mvt--${x.tone}`}>
                <SiteIcon name={x.icon} size={19} />
              </span>
              {x.label}
            </Link>
          ))}
        </nav>
        <div className="s-stack">
          {section === 'horaires' ? (
            <HoursSettings />
          ) : section === 'commandes' ? (
            <OrderSettings />
          ) : section === 'compte' ? (
            <AccountSettings />
          ) : section === 'notifications' ? (
            <NoticeSettings />
          ) : (
            <Identity delivery={section === 'retours'} />
          )}
        </div>
      </div>
    </>
  )
}

/** Identité de la boutique, ou livraison et retours : le même enregistrement. */
function Identity({ delivery }: { delivery: boolean }) {
  const shop = useShop()
  const { menu, notify } = useSite()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const canPickup = useMarketInfo().data?.pickup_enabled ?? true
  const [f, setF] = useState({
    name: shop.name,
    description: shop.description ?? '',
    city: shop.city,
    district: shop.district ?? '',
    pickup: shop.pickup_enabled,
    whatsapp: localPhone(shop.whatsapp),
    days: shop.return_days == null ? '' : String(shop.return_days),
  })
  const [closing, setClosing] = useState(false)
  const [word, setWord] = useState('')
  const set = (p: Partial<typeof f>) => setF((x) => ({ ...x, ...p }))
  const list = cities(menu)

  const save = useMutation({
    mutationFn: async () => {
      const n = f.name.trim().length
      if (n < 2 || n > 60) throw new SiteError('Nom de la boutique : entre 2 et 60 caractères.')
      const whatsapp = toE164(f.whatsapp)
      if (!whatsapp) throw new SiteError('WhatsApp : saisissez les 8 chiffres.')
      const days = f.days.trim() ? Number(f.days) : null
      if (days != null && (!Number.isInteger(days) || days < shop.return_days_common || days > shop.return_days_max)) {
        throw new SiteError(`Délai de retour : entre ${shop.return_days_common} et ${shop.return_days_max} jours.`)
      }
      const changes = shopChanges(shop, { ...f, whatsapp, returnDays: days })
      if (Object.keys(changes).length) await rpc('update_shop', { p_shop_id: shop.id, p_changes: changes })
    },
    onSuccess: () => {
      notify('Boutique enregistrée.')
      return queryClient.invalidateQueries({ queryKey: [KEY, 'shop'] })
    },
  })
  const logo = useMutation({
    mutationFn: async (file: File) => {
      const path = await sendImage('catalog-public', `boutiques/${shop.id}`, file, 600)
      await rpc('update_shop', { p_shop_id: shop.id, p_changes: { logo_path: path } })
    },
    onSuccess: () => {
      notify('Logo changé.')
      return queryClient.invalidateQueries({ queryKey: [KEY, 'shop'] })
    },
    onError: (e) => notify(e.message),
  })
  const close = useMutation({
    mutationFn: () => rpc('close_my_shop', { p_shop_id: shop.id, p_confirmation: word.trim() }),
    onSuccess: async () => {
      notify('Votre boutique est fermée.')
      rememberSpace('site')
      await navigate('/')
      queryClient.removeQueries({ queryKey: [KEY] })
    },
  })
  return (
    <form
      className="s-stack b-form"
      onSubmit={(e) => {
        e.preventDefault()
        save.mutate()
      }}
    >
      {save.isError && <Notice>{save.error.message}</Notice>}
      {delivery ? (
        <Box title="Livraison et retours">
          {(canPickup || shop.pickup_enabled) && <Switch label="Retrait chez moi" hint="Les clients peuvent venir chercher leur commande." checked={f.pickup} onChange={(pickup) => set({ pickup })} />}
          {shop.cod_enabled != null && (
            <p className="b-note" data-testid="shop-cod-readonly">
              <SiteIcon name="cash" size={22} />
              <span>
                <b>Paiement à la livraison : {shop.cod_enabled ? 'accepté' : 'non accepté'}</b>
                {shop.cod_enabled ? 'Vos clients peuvent payer à la réception.' : 'Vos clients paient à la commande, par mobile money à BurkiBuy.'} Réglé par BurkiBuy.
              </span>
            </p>
          )}
          <Field label="Délai de retour (jours)" hint={`Entre ${shop.return_days_common} et ${shop.return_days_max} jours. Vide : ${shop.return_days_common} jours.`} wide>
            {(id) => <input id={id} inputMode="numeric" placeholder={String(shop.return_days_common)} value={f.days} onChange={(e) => set({ days: e.target.value })} />}
          </Field>
        </Box>
      ) : (
        <>
          <Box title="Votre boutique">
            <div className="b-logoline">
              <Logo path={shop.logo_path} name={shop.name} size={84} />
              <PickImage className="s-btn s-btn--soft" label="Logo de la boutique" disabled={logo.isPending} onPick={(x) => logo.mutate(x[0]!)}>
                <SiteIcon name="upload" size={19} />
                {logo.isPending ? 'Envoi…' : shop.logo_path ? 'Changer le logo' : 'Ajouter un logo'}
              </PickImage>
            </div>
            <div className="b-fields">
              <Field label="Nom de la boutique" wide>
                {(id) => <input id={id} maxLength={60} value={f.name} onChange={(e) => set({ name: e.target.value })} />}
              </Field>
              <Field label="Présentation" wide>
                {(id) => <textarea id={id} rows={5} maxLength={500} placeholder="Ce que vous vendez, en quelques mots" value={f.description} onChange={(e) => set({ description: e.target.value })} />}
              </Field>
              <Field label="Ville">
                {(id) => (
                  <select id={id} value={f.city} onChange={(e) => set({ city: e.target.value })}>
                    {(list.includes(shop.city) ? list : [shop.city, ...list]).map((c) => (
                      <option key={c}>{c}</option>
                    ))}
                  </select>
                )}
              </Field>
              <Field label="Quartier et repère">
                {(id) => <input id={id} maxLength={120} placeholder="Ex. Belleville, près du marché" value={f.district} onChange={(e) => set({ district: e.target.value })} />}
              </Field>
              <Field label="WhatsApp" hint="Réservé à BurkiBuy. Les clients ne voient pas ce numéro." wide>
                {(id) => <input id={id} inputMode="tel" value={f.whatsapp} onChange={(e) => set({ whatsapp: e.target.value })} />}
              </Field>
            </div>
            {shop.commission_rate != null && <Line label="Commission de BurkiBuy" value={rate(shop.commission_rate)} />}
            {shop.category_rates?.map((c) => <Line key={c.id} label={c.name} value={rate(c.rate)} />)}
          </Box>
        </>
      )}
      <button type="submit" className="s-btn" disabled={save.isPending}>
        {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
      </button>
      {!delivery && (
        <Box title="Fermer ma boutique">
          <p>Vos articles ne seront plus en vente. C’est définitif.</p>
          <button type="button" className="s-btn s-btn--danger b-go" onClick={() => setClosing(true)}>
            Fermer ma boutique
          </button>
        </Box>
      )}
      {closing && (
        <Confirm
          title="Fermer la boutique ?"
          text="Vos articles ne seront plus en vente, et vos documents et votre numéro seront effacés. C’est définitif."
          action="Fermer la boutique"
          danger
          busy={close.isPending}
          onClose={() => setClosing(false)}
          onYes={() => close.mutate()}
        >
          <label className="s-field">
            Tapez FERMER pour confirmer
            <input autoComplete="off" value={word} onChange={(e) => setWord(e.target.value)} />
          </label>
          {close.isError && <Notice>{close.error.message}</Notice>}
        </Confirm>
      )}
    </form>
  )
}
