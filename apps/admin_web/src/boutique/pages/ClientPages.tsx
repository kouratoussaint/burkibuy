import { QuestionInbox } from '../../features/questions/QuestionInbox'
import { useMutation, useQuery } from '@tanstack/react-query'
import { useDeferredValue, useState } from 'react'
import { Link } from 'react-router'
import { useSite } from '../../site/context'
import { dateTime, decimal, money, plural } from '../../site/format'
import { Dialog, Empty, Failed, Loading, Notice, Stars } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { initialsOf } from '../../ui/format'
import { KEY } from '../api'
import { type CustomerSort, getCustomers, getReviews, replyReview, type ReviewFilter, type ShopReviews, useRefreshShop } from '../options'
import { Box, Head, Pill, Tabs, Thumb } from '../parts'

/** Avis reçus sur mes articles, avec la réponse (maquette L4-12). */
export function ReviewsPage() {
  usePageTitle('Avis')
  const [filter, setFilter] = useState<ReviewFilter>('unanswered')
  const [reply, setReply] = useState<ShopReviews['items'][number] | null>(null)
  const q = useQuery({ queryKey: [KEY, 'reviews', filter], queryFn: () => getReviews(filter), placeholderData: (x) => x })
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  if (!q.data) return <Loading cards={3} />
  const { counts, items, rating, can_reply } = q.data
  return (
    <>
      <Head title="Avis" />
      {counts.all === 0 ? (
        <Empty icon="star" title="Pas encore d’avis" text="Vos clients peuvent noter un article une fois leur commande reçue." />
      ) : (
        <>
          <Box>
            <div className="b-rate">
              <strong>{rating == null ? '' : decimal(rating)}</strong>
              <span>
                <Stars value={rating ?? 0} size={18} />
                <small>{plural(counts.all, 'avis', 'avis')} sur vos articles</small>
              </span>
            </div>
          </Box>
          <Tabs
            label="Avis"
            value={filter}
            onChange={setFilter}
            tabs={[
              { id: 'unanswered', label: 'Sans réponse', count: counts.unanswered },
              { id: 'all', label: 'Tous', count: counts.all },
              { id: 'low', label: 'Notes basses', count: counts.low },
              { id: 'photos', label: 'Avec photo', count: counts.photos },
            ]}
          />
          {items.length === 0 ? (
            <p className="s-muted">{filter === 'unanswered' ? 'Vous avez répondu à tous les avis.' : 'Aucun avis ici.'}</p>
          ) : (
            <Box>
              <ul className="b-rows">
                {items.map((r) => (
                  <li key={r.id} className="b-review">
                    <Thumb path={r.thumb} size={52} />
                    <span>
                      <Stars value={r.rating} size={15} />
                      <b>{r.product}</b>
                      {r.comment && <p>{r.comment}</p>}
                      <small>
                        {r.author}, {dateTime(r.created_at)}
                      </small>
                      {r.reply ? (
                        <span className="b-reply">
                          <b>{r.reply_from === 'burkibuy' ? 'BurkiBuy' : 'Votre réponse'}</b>
                          <p>{r.reply}</p>
                          {r.reply_from !== 'burkibuy' && can_reply && (
                            <button type="button" className="s-textbtn" onClick={() => setReply(r)}>
                              Modifier
                            </button>
                          )}
                        </span>
                      ) : (
                        can_reply && (
                          <button type="button" className="s-textbtn" onClick={() => setReply(r)}>
                            Répondre
                          </button>
                        )
                      )}
                    </span>
                  </li>
                ))}
              </ul>
            </Box>
          )}
        </>
      )}
      {reply && <ReplyDialog r={reply} onClose={() => setReply(null)} />}
    </>
  )
}
function ReplyDialog({ r, onClose }: { r: ShopReviews['items'][number]; onClose: () => void }) {
  const { notify } = useSite()
  const refresh = useRefreshShop()
  const [text, setText] = useState(r.reply ?? '')
  const save = useMutation({
    mutationFn: () => replyReview(r.id, text.trim() || null),
    onSuccess: async () => {
      notify(text.trim() ? 'Réponse en ligne.' : 'Réponse retirée.')
      await refresh()
      onClose()
    },
  })
  return (
    <Dialog title={`Répondre à ${r.author}`} onClose={onClose}>
      {r.comment && <p className="s-muted">« {r.comment} »</p>}
      <label className="s-field">
        Votre réponse, visible par tous
        <textarea rows={5} maxLength={500} value={text} onChange={(e) => setText(e.target.value)} />
      </label>
      {save.isError && <Notice>{save.error.message}</Notice>}
      <div className="s-actions">
        <button type="button" className="s-btn s-btn--soft" onClick={onClose}>
          Retour
        </button>
        <button type="button" className="s-btn" disabled={save.isPending || (!text.trim() && !r.reply)} onClick={() => save.mutate()}>
          {save.isPending ? 'Envoi…' : 'Publier la réponse'}
        </button>
      </div>
    </Dialog>
  )
}

/** Questions posées sur mes articles (maquette QA-2). */
export function ShopQuestionsPage() {
  usePageTitle('Questions des clients')
  return (
    <>
      <Head title="Questions des clients" />
      <QuestionInbox team={false} />
    </>
  )
}

/** Mes clients : prénom, ville et achats. Jamais de numéro (maquette L4-14). */
export function ShopCustomersPage() {
  usePageTitle('Mes clients')
  const [text, setText] = useState('')
  const [sort, setSort] = useState<CustomerSort>('amount')
  const search = useDeferredValue(text.trim())
  const q = useQuery({ queryKey: [KEY, 'customers', search, sort], queryFn: () => getCustomers(search, sort), placeholderData: (x) => x })
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  if (!q.data) return <Loading cards={3} />
  const d = q.data
  const download = () => {
    const cell = (v: string | number) => `"${String(v).replaceAll('"', '""')}"`
    const rows = [['Client', 'Ville', 'Commandes', 'Achats (F)', 'Dernière commande'], ...d.items.map((c) => [c.name, c.city ?? '', c.orders, c.spent_fcfa, dateTime(c.last_at)])]
    const a = document.createElement('a')
    a.href = URL.createObjectURL(new Blob([`\ufeff${rows.map((r) => r.map(cell).join(';')).join('\r\n')}`], { type: 'text/csv' }))
    a.download = 'mes-clients.csv'
    a.click()
    setTimeout(() => URL.revokeObjectURL(a.href), 1000)
  }
  return (
    <>
      <Head title="Mes clients">
        {d.items.length > 0 && (
          <button type="button" className="s-btn s-btn--soft" onClick={download}>
            <SiteIcon name="download" size={18} />
            Exporter
          </button>
        )}
      </Head>
      {d.total === 0 && !search ? (
        <Empty icon="users" title="Pas encore de client" text="Vos clients apparaissent ici dès leur première commande.">
          <Link to="/ma-boutique/partager" className="s-btn">
            Partager ma boutique
          </Link>
        </Empty>
      ) : (
        <>
          <div className="b-three">
            {(
              [
                ['Clients', d.total],
                ['Déjà revenus', d.returning],
                ['Panier moyen', money(d.basket_fcfa)],
              ] as const
            ).map(([l, v]) => (
              <Box key={l}>
                <strong className="b-big">{v}</strong>
                <span className="s-muted">{l}</span>
              </Box>
            ))}
          </div>
          <div className="b-filters">
            <label className="b-search">
              <SiteIcon name="search" size={19} />
              <input type="search" placeholder="Prénom ou ville" aria-label="Chercher un client" value={text} onChange={(e) => setText(e.target.value)} />
            </label>
            <select className="s-input" aria-label="Trier" value={sort} onChange={(e) => setSort(e.target.value as CustomerSort)}>
              <option value="amount">Meilleurs acheteurs</option>
              <option value="recent">Les plus récents</option>
              <option value="orders">Le plus de commandes</option>
            </select>
          </div>
          <Box>
            {d.items.length === 0 ? (
              <p className="s-muted">Aucun client ne correspond.</p>
            ) : (
              <ul className="b-rows">
                {d.items.map((c, i) => (
                  <li key={i}>
                    <span className="b-face" aria-hidden="true">
                      {initialsOf(c.name)}
                    </span>
                    <span>
                      <b>
                        {c.name} {c.loyal && <Pill tone="ok">Fidèle</Pill>}
                      </b>
                      <small>{[c.city, plural(c.orders, 'commande'), `la dernière le ${dateTime(c.last_at)}`].filter(Boolean).join(', ')}</small>
                    </span>
                    <span className="is-num">
                      <b>{money(c.spent_fcfa)}</b>
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </Box>
          <p className="s-muted">Le numéro d’un client apparaît seulement dans sa commande, pour la livraison.</p>
        </>
      )}
    </>
  )
}
