import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Navigate, useNavigate } from 'react-router'
import { parseFcfa } from '../../features/catalog/api'
import { rpc, SiteError } from '../../site/api'
import { useSite } from '../../site/context'
import { localPhone, money, toE164 } from '../../site/format'
import { Dialog, Failed, Loading, Notice } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { getMoney, KEY, type Money, removeImages, sendImage, WALLETS, type Wallet } from '../api'
import { useShop } from '../BoutiqueLayout'
import { Box, DocSlot, Field, Head, Line, Two } from '../parts'

const BACK = { to: '/ma-boutique/argent', label: 'Mon argent' }

export function PayoutPage() {
  usePageTitle('Demander un versement')
  const query = useQuery({ queryKey: [KEY, 'money'], queryFn: getMoney })
  if (query.isPending) return <Loading cards={2} />
  if (query.isError) return <Failed error={query.error} retry={() => void query.refetch()} />
  const m = query.data
  if (m.payout || m.available_fcfa < m.min_amount_fcfa || m.available_fcfa <= 0) return <Navigate to="/ma-boutique/argent" replace />
  return m.identity_needed ? <Identity /> : <Request m={m} />
}

/** Une seule fois, avant le premier versement : recto et verso de la pièce d'identité. */
function Identity() {
  const shop = useShop()
  const queryClient = useQueryClient()
  const [front, setFront] = useState<File | null>(null)
  const [back, setBack] = useState<File | null>(null)
  const send = useMutation({
    mutationFn: async () => {
      if (!front || !back) throw new SiteError('Ajoutez le recto et le verso.')
      const sent: string[] = []
      try {
        sent.push(await sendImage('shop-documents', shop.id, front, 2200))
        sent.push(await sendImage('shop-documents', shop.id, back, 2200))
        await rpc('save_shop_identity', { p_front: sent[0], p_back: sent[1] })
      } catch (e) {
        if (sent.length) await removeImages('shop-documents', sent)
        throw e
      }
    },
    onSuccess: () => queryClient.invalidateQueries({ queryKey: [KEY, 'money'] }),
  })
  return (
    <>
      <Head title="Votre premier versement" back={BACK} />
      <Two
        main={
          <Box title="Votre pièce d’identité">
            <div className="b-docs">
              <DocSlot label="Recto" file={front} onPick={setFront} />
              <DocSlot label="Verso" file={back} onPick={setBack} />
            </div>
            <small>Photo nette, bords visibles, sans reflet.</small>
            {send.isError && <Notice>{send.error.message}</Notice>}
            <button type="button" className="s-btn s-btn--yellow b-go" disabled={send.isPending} onClick={() => send.mutate()}>
              {send.isPending ? 'Envoi…' : 'Continuer'}
            </button>
          </Box>
        }
        side={
          <section className="b-wallet">
            <span>
              <SiteIcon name="lock" size={22} />
              Une seule fois
            </span>
            <p>Votre pièce d’identité protège votre argent. BurkiBuy la contrôle avant d’envoyer l’argent. Seules les personnes chargées du contrôle peuvent l’ouvrir.</p>
          </section>
        }
      />
    </>
  )
}

function Request({ m }: { m: Money }) {
  const { notify } = useSite()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [text, setText] = useState(String(m.available_fcfa))
  const [accounts, setAccounts] = useState<Partial<Record<Wallet, { phone: string; holder: string }>>>(() => Object.fromEntries(m.accounts.map((a) => [a.method, { phone: a.phone, holder: a.holder }])))
  const [method, setMethod] = useState<Wallet>(m.accounts[0]?.method ?? 'orange_money')
  const [editing, setEditing] = useState<Wallet | null>(null)
  const amount = parseFcfa(text)
  const send = useMutation({
    mutationFn: async () => {
      if (!amount || amount < m.min_amount_fcfa || amount > m.available_fcfa) throw new SiteError(`Demandez entre ${money(m.min_amount_fcfa)} et ${money(m.available_fcfa)}.`)
      const a = accounts[method]
      if (!a) throw new SiteError('Ajoutez le numéro où recevoir l’argent.')
      await rpc('request_shop_payout', { p_amount_fcfa: amount, p_method: method, p_phone: a.phone, p_holder: a.holder })
    },
    onSuccess: async () => {
      notify('Demande envoyée.')
      await navigate('/ma-boutique/argent')
      return queryClient.invalidateQueries({ queryKey: [KEY] })
    },
  })
  return (
    <>
      <Head title="Demander un versement" back={BACK} />
      <Two
        main={
          <>
            <Box title="Montant">
              <div className="b-inline b-inline--end">
                <Field label="Montant demandé" suffix="F" hint={`Entre ${money(m.min_amount_fcfa)} et ${money(m.available_fcfa)}`}>
                  {(id) => <input id={id} inputMode="numeric" value={text} onChange={(e) => setText(e.target.value)} />}
                </Field>
                <button type="button" className="s-btn s-btn--soft" onClick={() => setText(String(m.available_fcfa))}>
                  Tout demander
                </button>
              </div>
            </Box>
            <Box title="Recevoir sur">
              <div className="b-choices b-choices--row" role="radiogroup" aria-label="Recevoir sur">
                {(Object.keys(WALLETS) as Wallet[]).map((w) => {
                  const a = accounts[w]
                  return (
                    <div key={w} className={w === method ? 'b-account is-on' : 'b-account'}>
                      <label>
                        <input type="radio" name="compte" checked={w === method} onChange={() => (a ? setMethod(w) : setEditing(w))} />
                        <span>
                          <b>{WALLETS[w]}</b>
                          {a ? localPhone(a.phone) : 'Ajouter un numéro'}
                          <small>{a ? `Au nom de ${a.holder}` : 'Le même nom que sur votre pièce d’identité'}</small>
                        </span>
                      </label>
                      <button type="button" className="b-ibtn" aria-label={a ? `Changer le numéro ${WALLETS[w]}` : `Ajouter un numéro ${WALLETS[w]}`} onClick={() => setEditing(w)}>
                        <SiteIcon name={a ? 'edit' : 'plus'} size={19} />
                      </button>
                    </div>
                  )
                })}
              </div>
            </Box>
            <Notice kind="wait">Vérifiez le numéro : l’argent y est envoyé directement.</Notice>
          </>
        }
        side={
          <Box title="Récapitulatif">
            <Line label="Montant demandé" value={amount && !Number.isNaN(amount) ? money(amount) : '…'} />
            <Line label="Frais de l’opérateur" value="À votre charge" />
            <hr />
            <p className="b-note">
              <SiteIcon name="clock" />
              <span>
                Versé en <strong>{m.delay_hours} h au plus</strong>
              </span>
            </p>
            {send.isError && <Notice>{send.error.message}</Notice>}
            <button type="button" className="s-btn s-btn--yellow" disabled={send.isPending} onClick={() => send.mutate()}>
              {send.isPending ? 'Envoi…' : 'Envoyer la demande'}
            </button>
          </Box>
        }
      />
      {editing && (
        <Account
          wallet={editing}
          value={accounts[editing] ?? null}
          onClose={() => setEditing(null)}
          onSave={(a) => {
            setAccounts({ ...accounts, [editing]: a })
            setMethod(editing)
            setEditing(null)
          }}
        />
      )}
    </>
  )
}

function Account({ wallet, value, onSave, onClose }: { wallet: Wallet; value: { phone: string; holder: string } | null; onSave: (a: { phone: string; holder: string }) => void; onClose: () => void }) {
  const [phone, setPhone] = useState(value ? localPhone(value.phone) : '')
  const [holder, setHolder] = useState(value?.holder ?? '')
  const [error, setError] = useState<string | null>(null)
  return (
    <Dialog title={WALLETS[wallet]} onClose={onClose}>
      <form
        className="s-stack"
        onSubmit={(e) => {
          e.preventDefault()
          const p = toE164(phone)
          if (!p) return setError('Numéro invalide : 8 chiffres attendus.')
          if (holder.trim().length < 2) return setError('Indiquez le nom du compte.')
          onSave({ phone: p, holder: holder.trim() })
        }}
      >
        <label className="s-field">
          Numéro
          <input inputMode="tel" autoComplete="tel-national" placeholder="70 00 00 00" value={phone} onChange={(e) => setPhone(e.target.value)} />
        </label>
        <label className="s-field">
          Nom du compte
          <input maxLength={80} value={holder} onChange={(e) => setHolder(e.target.value)} />
          <small>Le même que sur votre pièce d’identité</small>
        </label>
        {error && <Notice>{error}</Notice>}
        <button type="submit" className="s-btn">
          Valider
        </button>
      </form>
    </Dialog>
  )
}
