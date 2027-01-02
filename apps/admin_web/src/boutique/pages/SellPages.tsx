import { SeasonSelect } from '../../features/offers/SeasonSelect'
import { joinSeason } from '../../features/offers/offersApi'
import { seasonStart } from '../../features/offers/seasonStart'
import { useMutation, useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { BannerArt } from '../../banners/BannerArt'
import { BannerEditor, BannerGallery } from '../../banners/BannerEditor'
import { type Design, readDesign, SELLER_TEMPLATES, TEMPLATES, toLocalInput, fromLocalInput, toSave } from '../../banners/design'
import { rpc, SiteError } from '../../site/api'
import { useSite } from '../../site/context'
import { dateTime, money, plural } from '../../site/format'
import { Dialog, Empty, Failed, Loading, Notice } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { getProducts, KEY } from '../api'
import { ShopBannerBox } from '../BannerBox'
import { useShop } from '../BoutiqueLayout'
import { type Code, createPromotion, endPromotion, findMine, getCodes, getPromotions, reduction, saveCode, suggestCode, useOptions, useRefreshShop } from '../options'
import { Box, Confirm, Field, Head, Pill, Switch, Thumb } from '../parts'

const whole = (v: string) => (/^\d+$/.test(v.replace(/\s/g, '')) ? Number(v.replace(/\s/g, '')) : null)

// ------------------------------------------------------------------------------------------------ Promotions (L4-11)

const PROMO_STATE = { active: ['En cours', 'ok'], scheduled: ['À venir', 'move'], ended: ['Terminée', 'off'] } as const

export function PromotionsPage() {
  usePageTitle('Promotions')
  const { notify } = useSite()
  const refresh = useRefreshShop()
  const [adding, setAdding] = useState(false)
  const [ending, setEnding] = useState<string | null>(null)
  const q = useQuery({ queryKey: [KEY, 'promotions'], queryFn: getPromotions })
  const end = useMutation({
    mutationFn: endPromotion,
    onSuccess: () => {
      setEnding(null)
      notify('Promotion arrêtée.')
      return refresh()
    },
  })
  if (adding) return <NewPromotion onClose={() => setAdding(false)} />
  return (
    <>
      <Head title="Promotions" sub="Baissez le prix de plusieurs articles en une fois, avec une date de fin.">
        <button type="button" className="s-btn s-btn--yellow" onClick={() => setAdding(true)}>
          <SiteIcon name="plus" size={19} />
          Nouvelle promotion
        </button>
      </Head>
      {q.isError ? (
        <Failed error={q.error} retry={() => void q.refetch()} />
      ) : !q.data ? (
        <Loading cards={2} />
      ) : q.data.length === 0 ? (
        <Empty icon="percent" title="Aucune promotion" text="Vos articles en promotion apparaissent aussi sur la page Promo de BurkiBuy." />
      ) : (
        <div className="b-cards">
          {q.data.map((p) => (
            <Box key={p.id}>
              <div className="b-cardtop">
                <strong className="b-big">{reduction(p.kind, p.value)}</strong>
                <Pill tone={PROMO_STATE[p.state][1]}>{PROMO_STATE[p.state][0]}</Pill>
              </div>
              <p className="s-muted">
                Du {dateTime(p.starts_at)}
                {p.ends_at && ` au ${dateTime(p.ends_at)}`}
              </p>
              <div className="b-minis">
                {p.products.slice(0, 6).map((x) => (
                  <Thumb key={x.id} path={x.thumb} size={46} />
                ))}
                {p.products.length > 6 && <b>+{p.products.length - 6}</b>}
              </div>
              <p>{plural(p.products.length, 'article')}</p>
              {p.state !== 'ended' && (
                <button type="button" className="s-textbtn is-bad" onClick={() => setEnding(p.id)}>
                  {p.state === 'scheduled' ? 'Annuler la promotion' : 'Arrêter la promotion'}
                </button>
              )}
            </Box>
          ))}
        </div>
      )}
      {ending && (
        <Confirm title="Arrêter la promotion ?" text="Les articles reprennent leur prix normal tout de suite." action="Arrêter" danger busy={end.isPending} onClose={() => setEnding(null)} onYes={() => end.mutate(ending)}>
          {end.isError && <Notice>{end.error.message}</Notice>}
        </Confirm>
      )}
    </>
  )
}

function NewPromotion({ onClose }: { onClose: () => void }) {
  const { notify } = useSite()
  const refresh = useRefreshShop()
  const [kind, setKind] = useState<'percent' | 'amount'>('percent')
  const [value, setValue] = useState('20')
  const [season, setSeason] = useState('')
  const [from, setFrom] = useState('')
  const [to, setTo] = useState(() => `${new Date(Date.now() + 7 * 86_400_000).toISOString().slice(0, 10)}T23:59`)
  const [picked, setPicked] = useState<string[]>([])
  const [text, setText] = useState('')
  const [category, setCategory] = useState('')
  const q = useQuery({ queryKey: [KEY, 'products', 'promo'], queryFn: () => getProducts('all', '', 'recent', 0, 200) })
  const items = (q.data?.items ?? []).filter((p) => p.price_fcfa != null && p.state !== 'withdrawn' && p.state !== 'archived')
  const categories = [...new Set(items.map((p) => p.category).filter((c): c is string => Boolean(c)))].sort((a, b) => a.localeCompare(b, 'fr'))
  const shown = items.filter((p) => (!category || p.category === category) && p.name.toLowerCase().includes(text.trim().toLowerCase()))
  const all = shown.length > 0 && shown.every((p) => picked.includes(p.id))
  const n = whole(value) ?? 0
  const save = useMutation({
    mutationFn: async () => {
      if (n < 1 || (kind === 'percent' && n > 90)) throw new SiteError(kind === 'percent' ? 'Réduction : de 1 à 90 %.' : 'Indiquez le montant de la réduction.')
      if (!to) throw new SiteError('Choisissez la date de fin.')
      const r = await createPromotion(kind, n, picked, fromLocalInput(from), fromLocalInput(to)!)
      if (season) await joinSeason(r.id, season)
    },
    onSuccess: async () => {
      notify(from ? 'Promotion programmée.' : 'Promotion en ligne.')
      await refresh()
      onClose()
    },
  })
  const after = (price: number) => (kind === 'percent' ? Math.round((price * (100 - n)) / 100) : price - n)
  return (
    <form
      className="s-stack b-form"
      onSubmit={(e) => {
        e.preventDefault()
        save.mutate()
      }}
    >
      <Head title="Nouvelle promotion">
        <span className="s-actions">
          <button type="button" className="s-btn s-btn--soft" onClick={onClose}>
            Retour
          </button>
          <button type="submit" className="s-btn s-btn--yellow" disabled={!picked.length || save.isPending}>
            {save.isPending ? 'Enregistrement…' : picked.length ? `Mettre ${plural(picked.length, 'article')} en promotion` : 'Choisissez des articles'}
          </button>
        </span>
      </Head>
      {save.isError && <Notice>{save.error.message}</Notice>}
      <Box title="Réduction">
        <SeasonSelect
          className="b-field"
          value={season}
          onChange={(s) => {
            setSeason(s?.id ?? '')
            if (!s) return
            setFrom(seasonStart(s.starts_at))
            setTo(s.ends_at.slice(0, 16))
          }}
        />
        <div className="b-fields b-fields--4">
          <Field label="En">
            {(id) => (
              <select id={id} value={kind} onChange={(e) => setKind(e.target.value as typeof kind)}>
                <option value="percent">Pourcentage</option>
                <option value="amount">Francs</option>
              </select>
            )}
          </Field>
          <Field label="Réduction" suffix={kind === 'percent' ? '%' : 'F'}>
            {(id) => <input id={id} inputMode="numeric" value={value} onChange={(e) => setValue(e.target.value)} />}
          </Field>
          <Field label="Début" hint="Vide : tout de suite">
            {(id) => <input id={id} type="datetime-local" value={from} onChange={(e) => setFrom(e.target.value)} />}
          </Field>
          <Field label="Fin">{(id) => <input id={id} type="datetime-local" required value={to} onChange={(e) => setTo(e.target.value)} />}</Field>
        </div>
      </Box>
      <Box title="Articles" more={<small>{picked.length ? plural(picked.length, 'choisi', 'choisis') : 'Aucun choisi'}</small>}>
        <div className="b-filters">
          <label className="b-search">
            <SiteIcon name="search" size={19} />
            <input type="search" placeholder="Chercher un article" aria-label="Chercher un article" value={text} onChange={(e) => setText(e.target.value)} />
          </label>
          <select className="s-input" aria-label="Catégorie" value={category} onChange={(e) => setCategory(e.target.value)}>
            <option value="">Toutes les catégories</option>
            {categories.map((c) => (
              <option key={c}>{c}</option>
            ))}
          </select>
        </div>
        {shown.length > 1 && (
          <button type="button" className="s-textbtn" onClick={() => setPicked(all ? picked.filter((id) => !shown.some((p) => p.id === id)) : [...new Set([...picked, ...shown.map((p) => p.id)])])}>
            {all ? 'Tout désélectionner' : `Sélectionner ces ${shown.length} articles`}
          </button>
        )}
        {q.isError ? (
          <Failed error={q.error} retry={() => void q.refetch()} />
        ) : !q.data ? (
          <Loading cards={3} />
        ) : (
          <ul className="b-pick">
            {shown.map((p) => {
              const on = picked.includes(p.id)
              return (
                <li key={p.id}>
                  <label>
                    <input type="checkbox" checked={on} onChange={() => setPicked(on ? picked.filter((x) => x !== p.id) : [...picked, p.id])} />
                    <Thumb path={p.thumb_path} size={48} />
                    <span>
                      <b>{p.name}</b>
                      <small>
                        {on && after(p.price_fcfa!) > 0 ? (
                          <>
                            <s>{money(p.price_fcfa)}</s> <strong>{money(after(p.price_fcfa!))}</strong>
                          </>
                        ) : (
                          money(p.price_fcfa)
                        )}
                      </small>
                    </span>
                  </label>
                </li>
              )
            })}
          </ul>
        )}
      </Box>
    </form>
  )
}

// ------------------------------------------------------------------------------------------------ Codes (L4-15)

export function CodesPage() {
  usePageTitle('Codes de réduction')
  const { notify } = useSite()
  const refresh = useRefreshShop()
  const [editing, setEditing] = useState<Partial<Code> | null>(null)
  const q = useQuery({ queryKey: [KEY, 'codes'], queryFn: getCodes })
  const toggle = useMutation({ mutationFn: (c: Code) => saveCode({ ...c, active: !c.active }), onSuccess: refresh, onError: (e) => notify(e.message) })
  return (
    <>
      <Head title="Codes de réduction" sub="Un code vaut seulement dans votre boutique. La réduction est à votre charge.">
        <button type="button" className="s-btn s-btn--yellow" onClick={() => setEditing({ kind: 'percent', value: 10, once_per_customer: true, active: true })}>
          <SiteIcon name="plus" size={19} />
          Nouveau code
        </button>
      </Head>
      {q.isError ? (
        <Failed error={q.error} retry={() => void q.refetch()} />
      ) : !q.data ? (
        <Loading cards={2} />
      ) : q.data.length === 0 ? (
        <Empty icon="ticket" title="Aucun code" text="Donnez un code à vos clients fidèles : ils le saisissent en validant leur commande." />
      ) : (
        <div className="b-cards">
          {q.data.map((c) => {
            const over = (c.ends_at != null && new Date(c.ends_at) <= new Date()) || (c.max_uses != null && c.uses >= c.max_uses)
            return (
              <Box key={c.id}>
                <div className="b-cardtop">
                  <strong className="b-big">{c.code}</strong>
                  <Pill tone={over ? 'off' : c.active ? 'ok' : 'wait'}>{over ? 'Terminé' : c.active ? 'Actif' : 'Coupé'}</Pill>
                </div>
                <p>
                  {reduction(c.kind, c.value)}
                  {(c.min_order_fcfa ?? 0) > 0 && ` dès ${money(c.min_order_fcfa)}`}
                </p>
                <p className="s-muted">
                  {plural(c.uses, 'utilisation')}
                  {c.max_uses != null && ` sur ${c.max_uses}`}
                  {c.discount_fcfa > 0 && `, ${money(c.discount_fcfa)} offerts`}
                  {c.ends_at && `. Jusqu’au ${dateTime(c.ends_at)}`}
                </p>
                <div className="s-actions">
                  <button
                    type="button"
                    className="s-btn s-btn--soft"
                    onClick={() =>
                      void navigator.clipboard.writeText(c.code).then(
                        () => notify('Code copié.'),
                        () => notify(`Votre code : ${c.code}`),
                      )
                    }
                  >
                    Copier
                  </button>
                  <button type="button" className="s-btn s-btn--soft" onClick={() => setEditing(c)}>
                    Modifier
                  </button>
                  {!over && (
                    <button type="button" className="s-btn s-btn--soft" disabled={toggle.isPending} onClick={() => toggle.mutate(c)}>
                      {c.active ? 'Couper' : 'Activer'}
                    </button>
                  )}
                </div>
              </Box>
            )
          })}
        </div>
      )}
      {editing && <CodeDialog code={editing} onClose={() => setEditing(null)} />}
    </>
  )
}

function CodeDialog({ code, onClose }: { code: Partial<Code>; onClose: () => void }) {
  const shop = useShop()
  const { notify } = useSite()
  const refresh = useRefreshShop()
  const [f, setF] = useState({
    code: code.code ?? '',
    kind: code.kind ?? 'percent',
    value: String(code.value ?? ''),
    min: code.min_order_fcfa ? String(code.min_order_fcfa) : '',
    uses: code.max_uses ? String(code.max_uses) : '',
    end: toLocalInput(code.ends_at),
    once: code.once_per_customer ?? true,
  })
  const set = (p: Partial<typeof f>) => setF((x) => ({ ...x, ...p }))
  const save = useMutation({
    mutationFn: () => {
      const value = whole(f.value)
      if (!value || (f.kind === 'percent' && value > 90)) throw new SiteError(f.kind === 'percent' ? 'Réduction : de 1 à 90 %.' : 'Indiquez le montant de la réduction.')
      return saveCode({
        id: code.id,
        code: f.code.trim().toUpperCase(),
        kind: f.kind,
        value,
        min_order_fcfa: whole(f.min) ?? 0,
        max_uses: whole(f.uses),
        once_per_customer: f.once,
        ends_at: fromLocalInput(f.end),
        active: code.active ?? true,
      })
    },
    onSuccess: async () => {
      notify(code.id ? 'Code enregistré.' : 'Code créé.')
      await refresh()
      onClose()
    },
  })
  return (
    <Dialog title={code.id ? `Code ${code.code}` : 'Nouveau code'} onClose={onClose}>
      <form
        className="s-stack b-form"
        onSubmit={(e) => {
          e.preventDefault()
          save.mutate()
        }}
      >
        <Field label="Code" hint="4 à 20 lettres, chiffres ou tirets" wide>
          {(id) => <input id={id} maxLength={20} autoComplete="off" value={f.code} onChange={(e) => set({ code: e.target.value.toUpperCase().replace(/[^A-Z0-9_-]/g, '') })} />}
        </Field>
        <button type="button" className="s-textbtn" onClick={() => set({ code: suggestCode(shop.name) })}>
          Proposer un code
        </button>
        <div className="b-fields">
          <Field label="En">
            {(id) => (
              <select id={id} value={f.kind} onChange={(e) => set({ kind: e.target.value as Code['kind'] })}>
                <option value="percent">Pourcentage</option>
                <option value="amount">Francs</option>
              </select>
            )}
          </Field>
          <Field label="Réduction" suffix={f.kind === 'percent' ? '%' : 'F'}>
            {(id) => <input id={id} inputMode="numeric" value={f.value} onChange={(e) => set({ value: e.target.value })} />}
          </Field>
          <Field label="Dès un achat de" suffix="F">
            {(id) => <input id={id} inputMode="numeric" value={f.min} onChange={(e) => set({ min: e.target.value })} />}
          </Field>
          <Field label="Utilisations au plus">{(id) => <input id={id} inputMode="numeric" placeholder="Sans limite" value={f.uses} onChange={(e) => set({ uses: e.target.value })} />}</Field>
          <Field label="Fin" hint="Vide : sans fin" wide>
            {(id) => <input id={id} type="datetime-local" value={f.end} onChange={(e) => set({ end: e.target.value })} />}
          </Field>
        </div>
        <Switch label="Une fois par client" checked={f.once} onChange={(once) => set({ once })} />
        <p className="s-muted">La réduction est à votre charge et la commission est calculée sur le prix réduit. Elle ne s’ajoute pas à une promotion : le client garde la plus forte des deux.</p>
        {save.isError && <Notice>{save.error.message}</Notice>}
        <button type="submit" className="s-btn" disabled={f.code.length < 4 || save.isPending}>
          {save.isPending ? 'Enregistrement…' : code.id ? 'Enregistrer' : 'Créer le code'}
        </button>
      </form>
    </Dialog>
  )
}

// ------------------------------------------------------------------------------------------------ Bannière (L4-17, L4-18)

export function ShopBannerPage() {
  usePageTitle('Ma bannière')
  const shop = useShop()
  const { notify } = useSite()
  const refresh = useRefreshShop()
  const options = useOptions()
  const [design, setDesign] = useState<Design | null>(null)
  const save = useMutation({
    mutationFn: (d: Design | null) => rpc('save_shop_banner', { p_design: d && toSave(d) }),
    onSuccess: async (_, d) => {
      notify(d ? 'Bannière en ligne.' : 'Bannière retirée.')
      setDesign(null)
      await refresh()
    },
  })
  if (design) {
    return (
      <>
        <Head title={`Bannière ${TEMPLATES[design.template].label}`} />
        <BannerEditor
          initial={design}
          find={findMine}
          source={shop.id}
          look="site"
          busy={save.isPending}
          error={save.error}
          onSave={(d) => save.mutate(d)}
          onBack={() => {
            save.reset()
            setDesign(null)
          }}
        />
      </>
    )
  }
  if (options.isError) return <Failed error={options.error} retry={() => void options.refetch()} />
  if (!options.data) return <Loading cards={3} />
  const now = readDesign(options.data.banner_view)
  return (
    <>
      <Head title="Ma bannière" sub="Visible en haut de votre boutique, sur téléphone et ordinateur." />
      {shop.banner_state !== 'on' ? (
        <Empty
          icon="img"
          title={shop.banner_state === 'verified_only' ? 'Réservée aux boutiques vérifiées' : 'Les bannières sont coupées pour le moment'}
          text={shop.banner_state === 'verified_only' ? 'Demandez la vérification pour afficher une bannière.' : 'La vôtre est gardée.'}
        />
      ) : (
        <>
          {now && (
            <Box title={`En ligne : ${TEMPLATES[now.template].label}`} more={now.ends_at ? <small>Jusqu’au {dateTime(now.ends_at)}</small> : undefined}>
              <div className="b-bannernow">
                <BannerArt design={now} />
              </div>
              {save.isError && <Notice>{save.error.message}</Notice>}
              <div className="s-actions">
                <button type="button" className="s-btn" onClick={() => setDesign(now)}>
                  Modifier
                </button>
                <button type="button" className="s-btn s-btn--danger" disabled={save.isPending} onClick={() => save.mutate(null)}>
                  Retirer
                </button>
              </div>
            </Box>
          )}
          <h2 className="b-h2">{now ? 'Choisir un autre modèle' : 'Choisir un modèle'}</h2>
          <BannerGallery templates={SELLER_TEMPLATES} find={findMine} source={shop.id} onPick={setDesign} />
          <ShopBannerBox shop={shop} title="Ma propre image" />
          {now && shop.banner_path && <p className="s-muted">Votre image reprend sa place quand le modèle est retiré ou terminé.</p>}
        </>
      )}
    </>
  )
}
