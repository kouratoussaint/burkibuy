import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link } from 'react-router'
import { enterReferral, getMyOffers, getSeason, type Voucher } from '../features/offers/offersApi'
import { readLocal, useSite, writeLocal } from './context'
import { dateOnly, money, plural } from './format'
import { Cards, Countdown, Empty, Failed, Loading, Notice, Section } from './parts'
import { SiteIcon } from './SiteIcon'
import { usePageTitle } from './usePageTitle'

const SPONSOR = 'bb.parrain'
/** Code reçu dans un lien : gardé jusqu'à l'inscription. */
export const keepReferral = (code: string | null) => code && writeLocal(SPONSOR, code.slice(0, 20).toUpperCase())

export function useMyOffers() {
  const { session, member } = useSite()
  return useQuery({ queryKey: ['site', 'offers', session?.user.id], queryFn: getMyOffers, enabled: member, staleTime: 60_000 })
}

export function VoucherCard({ v, onUse, busy }: { v: Voucher; onUse?: () => void; busy?: boolean }) {
  return (
    <div className="s-voucher">
      <SiteIcon name="gift" size={24} />
      <span>
        <b>{money(v.amount)} offerts</b>
        <small>
          Dès {money(v.min)} d’achat, jusqu’au {dateOnly(v.ends_at)}
        </small>
      </span>
      {onUse && (
        <button type="button" disabled={busy} onClick={onUse}>
          Utiliser
        </button>
      )}
    </div>
  )
}

/** Compte › Bons et parrainage. */
export function MyOffersSection() {
  const { notify } = useSite()
  const client = useQueryClient()
  const q = useMyOffers()
  const [code, setCode] = useState(() => readLocal(SPONSOR) ?? '')
  const enter = useMutation({
    mutationFn: async () => {
      if (!(await enterReferral(code.trim()))) throw new Error('Code inconnu. Vérifiez-le avec votre proche.')
    },
    onSuccess: async () => {
      writeLocal(SPONSOR, '')
      notify('Code enregistré.')
      await client.invalidateQueries({ queryKey: ['site', 'offers'] })
    },
  })
  if (q.isPending) return <Loading cards={2} />
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  const { vouchers, referral: r, visits } = q.data
  const link = r && `https://burkibuy.com/app/compte/offres?code=${r.code}`
  const send = async () => {
    const text = `Achetez et vendez en toute sérénité sur BurkiBuy. Mon code de parrainage : ${r!.code}`
    try {
      if (navigator.share) return await navigator.share({ text, url: link! })
      await navigator.clipboard.writeText(`${text}\n${link}`)
      notify('Message copié : collez-le à vos proches.')
    } catch {
      // Partage annulé.
    }
  }
  return (
    <>
      <Section title="Mes bons" icon="gift">
        {vouchers.length === 0 ? <p className="s-muted">Aucun bon pour le moment.</p> : vouchers.map((v) => <VoucherCard key={v.code} v={v} />)}
        {vouchers.length > 0 && <p className="s-muted">Votre bon se pose sur la commande, dans le récapitulatif.</p>}
      </Section>
      {r && (
        <Section title="Parrainage" icon="users">
          <p>
            Donnez votre code à un proche : {[r.referrer > 0 && `${money(r.referrer)} pour vous`, r.referred > 0 && `${money(r.referred)} pour lui`].filter(Boolean).join(' et ')}, en bons d’achat, après sa première commande livrée de{' '}
            {money(r.min)} ou plus et la fin du délai de retour.
          </p>
          <strong className="s-refcode">{r.code}</strong>
          <button type="button" className="s-btn" onClick={() => void send()}>
            <SiteIcon name="share" />
            Envoyer mon code
          </button>
          <p className="s-muted">
            {r.joined === 0 ? 'Personne n’a encore utilisé votre code.' : `${plural(r.joined, 'inscrit')}, ${plural(r.rewarded, 'récompensé')}`}
            {r.entered && '. Vous avez utilisé le code d’un proche.'}
          </p>
          {r.can_enter && (
            <form
              className="s-stack"
              onSubmit={(e) => {
                e.preventDefault()
                enter.mutate()
              }}
            >
              <label className="s-field">
                Un proche vous a donné son code ?
                <input maxLength={20} value={code} onChange={(e) => setCode(e.target.value.toUpperCase())} />
              </label>
              {enter.isError && <Notice>{enter.error.message}</Notice>}
              <button type="submit" className="s-btn s-btn--line" disabled={enter.isPending || code.trim().length < 3}>
                Valider le code
              </button>
            </form>
          )}
        </Section>
      )}
      {visits && (
        <Section title="Points de visite" icon="star">
          <p>
            Ouvrez l’application BurkiBuy chaque jour : {plural(visits.points, 'point')} par visite, {visits.monthly} par mois au plus. {visits.month} gagné{visits.month > 1 ? 's' : ''} ce mois-ci.
          </p>
        </Section>
      )}
    </>
  )
}

const useSeason = (items: boolean) => {
  const { city } = useSite()
  return useQuery({ queryKey: ['site', 'season', items, items ? city : ''], queryFn: () => getSeason(items, city), staleTime: 300_000 })
}

/** Accueil : bandeau de la vente de saison en cours ; rien sinon. */
export function SeasonStrip() {
  const s = useSeason(false).data
  if (!s) return null
  return (
    <Link to="/vente-de-saison" className="s-season">
      <span>
        <b>{s.name}</b>
        {s.message}
      </span>
      <Countdown until={s.ends_at} />
      <SiteIcon name="chev" size={18} />
    </Link>
  )
}

export function SeasonPage() {
  const q = useSeason(true)
  usePageTitle(q.data?.name ?? 'Vente de saison')
  if (q.isPending) return <Loading />
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  if (!q.data) {
    return (
      <Empty icon="tag" title="Aucune vente en ce moment" text="La prochaine s’affichera sur l’accueil.">
        <Link to="/recherche?promo=1" className="s-btn">
          Voir les promos
        </Link>
      </Empty>
    )
  }
  return (
    <>
      <div className="s-season s-season--page">
        <h1>
          <b>{q.data.name}</b>
          {q.data.message}
        </h1>
        <Countdown until={q.data.ends_at} />
      </div>
      <Cards items={q.data.items ?? []} />
    </>
  )
}
