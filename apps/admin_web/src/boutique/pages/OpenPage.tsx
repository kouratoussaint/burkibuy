import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { Link, Navigate, useNavigate } from 'react-router'
import { LEGAL_PATHS } from '../../features/legal/legalPaths'
import { rpc, SiteError } from '../../site/api'
import { cities, setting, useProfile, useSite, whatsappUrl } from '../../site/context'
import { localPhone, money, toE164 } from '../../site/format'
import { Empty, Loading, Notice } from '../../site/parts'
import { SiteIcon, type SiteIconName } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { KEY, sendImage, useMarketInfo, useMyShop } from '../api'
import '../boutique.css'
import { rate } from '../logic'
import { Box, Choices, Field, PickImage, Switch, Two } from '../parts'

/** Ouvrir ma boutique (WEB-V-Ouvrir) : dans le site, avec ou sans compte. */
export function OpenShopPage() {
  usePageTitle('Ouvrir ma boutique')
  const { session, member, menu } = useSite()
  const shop = useMyShop()
  const info = useMarketInfo(Boolean(session)).data
  if (member && shop.data) return <Navigate to="/ma-boutique" replace />
  if (member && shop.isPending) return <Loading cards={2} />
  const opened = info?.open_enabled ?? setting(menu, 'marketplace.open_enabled', true)
  const adv: [SiteIconName, string, string][] = [
    ['shop', 'Ouverture gratuite', 'Votre boutique est ouverte tout de suite.'],
    ['shirt', 'Vos articles en vente', 'Dès que vous les publiez.'],
    ...(info?.commission_rate != null ? ([['wallet', `${rate(info.commission_rate)} par vente`, 'Rien à payer tant que vous ne vendez pas.']] as [SiteIconName, string, string][]) : []),
    ...(info ? ([['clock', `Retrait envoyé en ${info.payout_delay_hours} h au plus`, `À partir de ${money(info.payout_min_fcfa)}.`]] as [SiteIconName, string, string][]) : []),
  ]
  const side = (
    <section className="b-adv">
      <h2>Vendez dans tout le Burkina Faso</h2>
      <ul>
        {adv.map(([icon, t, s]) => (
          <li key={t}>
            <span>
              <SiteIcon name={icon} size={22} />
            </span>
            <span>
              <b>{t}</b>
              {s}
            </span>
          </li>
        ))}
      </ul>
    </section>
  )
  return (
    <>
      <h1 className="s-title">Ouvrir ma boutique</h1>
      {!opened ? (
        <Empty icon="shop" title="Les ouvertures sont fermées pour le moment" text="Écrivez-nous pour être prévenu de la reprise.">
          <a className="s-btn" target="_blank" rel="noreferrer" href={whatsappUrl(menu, 'Bonjour, je veux ouvrir une boutique sur BurkiBuy.')}>
            Écrire à BurkiBuy
          </a>
        </Empty>
      ) : (
        <Two
          main={
            member ? (
              <OpenForm pickup={info?.pickup_enabled ?? true} />
            ) : (
              <Empty icon="user" title="D’abord, votre compte" text="Le même compte sert à acheter et à vendre.">
                <Link className="s-btn" to="/connexion?creer=1&suite=/ma-boutique/ouvrir">
                  Créer un compte
                </Link>
                <Link className="s-btn s-btn--line" to="/connexion?suite=/ma-boutique/ouvrir">
                  Se connecter
                </Link>
              </Empty>
            )
          }
          side={side}
        />
      )}
    </>
  )
}

function OpenForm({ pickup }: { pickup: boolean }) {
  const { menu, notify } = useSite()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const profile = useProfile().data
  const [logo, setLogo] = useState<{ file: File; url: string } | null>(null)
  const [f, setF] = useState({ name: '', description: '', type: 'individual' as 'individual' | 'company', city: '', district: '', pickup: false, whatsapp: null as string | null, terms: false })
  const set = (p: Partial<typeof f>) => {
    setF((x) => ({ ...x, ...p }))
    if (open.isError) open.reset()
  }
  const whatsapp = f.whatsapp ?? localPhone(profile?.whatsapp_e164)
  useEffect(() => () => void (logo && URL.revokeObjectURL(logo.url)), [logo])
  const open = useMutation({
    mutationFn: async () => {
      const n = f.name.trim().length
      if (n < 2 || n > 60) throw new SiteError('Nom de la boutique : entre 2 et 60 caractères.')
      if (!f.city) throw new SiteError('Choisissez votre ville.')
      const phone = toE164(whatsapp)
      if (!phone) throw new SiteError('WhatsApp : saisissez les 8 chiffres.')
      if (!f.terms) throw new SiteError('Acceptez les conditions des vendeurs pour ouvrir votre boutique.')
      const id = await rpc<string>('open_shop', {
        p_name: f.name.trim(),
        p_seller_type: f.type,
        p_city: f.city,
        p_whatsapp: phone,
        p_accept_terms: true,
        p_district: f.district.trim() || null,
        p_description: f.description.trim() || null,
        p_pickup_enabled: pickup && f.pickup,
      })
      if (!logo) return true
      try {
        const path = await sendImage('catalog-public', `boutiques/${id}`, logo.file, 600)
        await rpc('update_shop', { p_shop_id: id, p_changes: { logo_path: path } })
        return true
      } catch {
        return false
      }
    },
    onSuccess: async (logoOk) => {
      notify(logoOk ? 'Votre boutique est ouverte.' : 'Boutique ouverte. Le logo n’a pas pu être envoyé : ajoutez-le dans les réglages.')
      await queryClient.invalidateQueries({ queryKey: [KEY] })
      void navigate('/ma-boutique')
    },
  })
  return (
    <form
      className="s-stack"
      onSubmit={(e) => {
        e.preventDefault()
        open.mutate()
      }}
    >
      <Box title="Votre boutique">
        <div className="b-logoline">
          <PickImage className="b-logopick" label="Logo de la boutique" onPick={(x) => setLogo({ file: x[0]!, url: URL.createObjectURL(x[0]!) })}>
            {logo ? <img src={logo.url} alt="" /> : <SiteIcon name="img" size={28} />}
          </PickImage>
          <span>
            <b>{logo ? 'Votre logo' : 'Ajouter un logo'}</b>
            <small>Facultatif, modifiable plus tard</small>
          </span>
        </div>
        <div className="b-fields">
          <Field label="Nom de la boutique" wide>
            {(id) => <input id={id} maxLength={60} placeholder="Ex. Awa Mode" value={f.name} onChange={(e) => set({ name: e.target.value })} />}
          </Field>
          <Field label="Présentation (facultatif)" wide>
            {(id) => <textarea id={id} rows={3} maxLength={500} placeholder="Ce que vous vendez, en quelques mots" value={f.description} onChange={(e) => set({ description: e.target.value })} />}
          </Field>
        </div>
        <Choices
          legend="Vous vendez en tant que"
          name="type"
          value={f.type}
          onChange={(type) => set({ type })}
          options={[
            { value: 'individual', label: 'Particulier', hint: 'En votre nom' },
            { value: 'company', label: 'Entreprise', hint: 'Avec RCCM ou IFU' },
          ]}
        />
      </Box>
      <Box title="Où vous trouver">
        <div className="b-fields">
          <Field label="Ville">
            {(id) => (
              <select id={id} value={f.city} onChange={(e) => set({ city: e.target.value })}>
                <option value="">Choisir une ville</option>
                {cities(menu).map((c) => (
                  <option key={c}>{c}</option>
                ))}
              </select>
            )}
          </Field>
          <Field label="Quartier et repère (facultatif)">
            {(id) => <input id={id} maxLength={120} placeholder="Ex. Belleville, près du marché" value={f.district} onChange={(e) => set({ district: e.target.value })} />}
          </Field>
        </div>
        {pickup && <Switch label="Retrait chez moi" hint="Les clients peuvent venir chercher leur commande." checked={f.pickup} onChange={(p) => set({ pickup: p })} />}
      </Box>
      <Box title="Votre contact">
        <div className="b-fields">
          <Field label="WhatsApp" hint="Réservé à BurkiBuy. Les clients ne voient pas ce numéro.">
            {(id) => <input id={id} inputMode="tel" placeholder="70 00 00 00" value={whatsapp} onChange={(e) => set({ whatsapp: e.target.value })} />}
          </Field>
        </div>
      </Box>
      <label className="s-check b-terms">
        <input type="checkbox" checked={f.terms} onChange={(e) => set({ terms: e.target.checked })} />
        <span>
          J’accepte les{' '}
          <Link to={LEGAL_PATHS.vendeurs} target="_blank">
            conditions des vendeurs
          </Link>
          .
        </span>
      </label>
      {open.isError && <Notice>{open.error.message}</Notice>}
      <button type="submit" className="s-btn s-btn--yellow b-go" disabled={open.isPending}>
        <SiteIcon name="shop" size={20} />
        {open.isPending ? 'Ouverture…' : 'Ouvrir ma boutique'}
      </button>
    </form>
  )
}
