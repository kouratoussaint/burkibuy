import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { rpc, SiteError } from '../../site/api'
import { useSite } from '../../site/context'
import { Empty, Notice, Verified } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { KEY, type MyShop, removeImages, sendImage, useMarketInfo } from '../api'
import { useShop } from '../BoutiqueLayout'
import { Box, Choices, DocSlot, Field, Head, Logo, Two } from '../parts'

type Kind = 'id_front' | 'id_back' | 'rccm' | 'ifu'

export function BadgePage() {
  const shop = useShop()
  const open = useMarketInfo().data?.badge_enabled ?? true
  usePageTitle('Boutique vérifiée')
  return (
    <>
      <Head title="Boutique vérifiée" />
      {shop.verified ? (
        <Empty icon="verified" title="Votre boutique est vérifiée" text="Le badge est affiché près de son nom." />
      ) : shop.badge?.status === 'pending' ? (
        <Empty icon="clock" title="Documents en cours de contrôle" text="BurkiBuy vous prévient dès que c’est fait. Vous pouvez vendre en attendant." />
      ) : open ? (
        <Ask shop={shop} />
      ) : (
        <Empty icon="verified" title="Demandes fermées pour le moment" text="Vous pouvez vendre sans badge." />
      )}
    </>
  )
}

function Ask({ shop }: { shop: MyShop }) {
  const { notify } = useSite()
  const queryClient = useQueryClient()
  const [type, setType] = useState(shop.seller_type)
  const [docs, setDocs] = useState<Partial<Record<Kind, File>>>({})
  const [legal, setLegal] = useState('')
  const [rccm, setRccm] = useState('')
  const [ifu, setIfu] = useState('')
  const pick = (k: Kind) => (f: File) => setDocs((d) => ({ ...d, [k]: f }))
  const company = type === 'company'
  const send = useMutation({
    mutationFn: async () => {
      if (!company && !docs.id_front) throw new SiteError('Ajoutez la photo du recto de votre pièce d’identité.')
      if (company && !legal.trim()) throw new SiteError('Indiquez le nom de l’entreprise.')
      if (company && !((rccm.trim() && docs.rccm) || (ifu.trim() && docs.ifu))) throw new SiteError('Ajoutez le numéro et la photo du RCCM ou de l’IFU.')
      const kinds = (company ? ['rccm', 'ifu'] : ['id_front', 'id_back']) as Kind[]
      const sent: { kind: Kind; path: string }[] = []
      try {
        for (const kind of kinds) if (docs[kind]) sent.push({ kind, path: await sendImage('shop-documents', shop.id, docs[kind], 2200) })
        await rpc('request_shop_badge', {
          p_shop_id: shop.id,
          p_seller_type: type,
          p_documents: sent,
          p_legal_name: company ? legal.trim() : null,
          p_rccm: company && rccm.trim() ? rccm.trim() : null,
          p_ifu: company && ifu.trim() ? ifu.trim() : null,
        })
      } catch (e) {
        if (sent.length) await removeImages('shop-documents', sent.map((s) => s.path))
        throw e
      }
    },
    onSuccess: () => {
      notify('Demande envoyée. BurkiBuy contrôle vos documents.')
      return queryClient.invalidateQueries({ queryKey: [KEY, 'shop'] })
    },
  })
  return (
    <>
      {shop.badge?.status === 'rejected' && (
        <Notice>
          <b>Demande précédente refusée.</b> {shop.badge.reason ?? 'Envoyez de nouveaux documents.'}
        </Notice>
      )}
      <Two
        main={
          <>
            <Box>
              <Choices
                legend="Vous vendez en tant que"
                name="type"
                value={type}
                onChange={setType}
                options={[
                  { value: 'individual', label: 'Particulier', hint: 'Pièce d’identité' },
                  { value: 'company', label: 'Entreprise', hint: 'RCCM ou IFU' },
                ]}
              />
            </Box>
            <Box title={company ? 'Votre entreprise' : 'Votre pièce d’identité'}>
              {company ? (
                <>
                  <div className="b-fields">
                    <Field label="Nom de l’entreprise" wide>
                      {(id) => <input id={id} maxLength={160} value={legal} onChange={(e) => setLegal(e.target.value)} />}
                    </Field>
                    <Field label="Numéro RCCM">{(id) => <input id={id} maxLength={60} value={rccm} onChange={(e) => setRccm(e.target.value)} />}</Field>
                    <Field label="Numéro IFU">{(id) => <input id={id} maxLength={40} value={ifu} onChange={(e) => setIfu(e.target.value)} />}</Field>
                  </div>
                  <div className="b-docs">
                    <DocSlot label="Photo du RCCM" file={docs.rccm ?? null} onPick={pick('rccm')} />
                    <DocSlot label="Photo de l’IFU" file={docs.ifu ?? null} onPick={pick('ifu')} />
                  </div>
                  <small>Un seul des deux suffit : RCCM ou IFU.</small>
                </>
              ) : (
                <>
                  <div className="b-docs">
                    <DocSlot label="Recto" file={docs.id_front ?? null} onPick={pick('id_front')} />
                    <DocSlot label="Verso" file={docs.id_back ?? null} onPick={pick('id_back')} />
                  </div>
                  <small>Photo nette, bords visibles, sans reflet. Le nom doit être celui de votre compte.</small>
                </>
              )}
              {send.isError && <Notice>{send.error.message}</Notice>}
              <button type="button" className="s-btn s-btn--yellow b-go" disabled={send.isPending} onClick={() => send.mutate()}>
                {send.isPending ? 'Envoi…' : 'Envoyer ma demande'}
              </button>
            </Box>
          </>
        }
        side={
          <>
            <section className="b-wallet b-badge">
              <h2>Un badge près de votre nom</h2>
              <span>
                <Logo path={shop.logo_path} name={shop.name} size={42} />
                <b>{shop.name}</b>
                <Verified />
              </span>
              <p>BurkiBuy contrôle vos documents. Sans badge, vous pouvez vendre quand même.</p>
            </section>
            <Box>
              <p className="b-note">
                <SiteIcon name="lock" />
                <span>Vos documents restent privés. Seules les personnes de BurkiBuy chargées du contrôle peuvent les ouvrir.</span>
              </p>
            </Box>
          </>
        }
      />
    </>
  )
}
