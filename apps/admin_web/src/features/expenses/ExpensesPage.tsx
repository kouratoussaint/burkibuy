import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { exportExcel, exportName, exportPdf } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { Icon } from '../../ui/Icon'
import { ImageViewer } from '../../ui/ImageViewer'
import { Card, CardTitle, Chip, PayMethod } from '../../ui/ui'
import { iso } from '../dashboard/dashboardApi'
import { financeDocUrl, uploadFinanceDoc } from '../purchases/purchasesApi'
import { fcfa, periodRange, rangeLabel } from '../stats/statsApi'
import {
  cancelExpense,
  EXPENSE_METHODS,
  listExpenseCategories,
  listExpenses,
  saveExpense,
  saveExpenseCategories,
  type Expense,
  type ExpenseCategory,
  type ExpenseMethod,
} from './expensesApi'

const PERIODS = { calendar: 'Ce mois', lastmonth: 'Mois dernier', year: 'Cette année' } as const
type PeriodKey = keyof typeof PERIODS | 'custom'
const shortDate = (s: string) =>
  new Date(`${s}T12:00:00`).toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit' })

/** Pilotage › Dépenses (P2-B, C9 ; maquette P2B-W-Depenses). Permission « Dépenses ». */
export function ExpensesPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('expenses.manage')
  const queryClient = useQueryClient()
  const [period, setPeriod] = useState<PeriodKey>('calendar')
  const [custom, setCustom] = useState<[string, string]>(() => periodRange('calendar'))
  const [category, setCategory] = useState('')
  const [method, setMethod] = useState<ExpenseMethod | ''>('')
  const [editing, setEditing] = useState<Expense | null>(null)
  const [cancelling, setCancelling] = useState<Expense | null>(null)
  const [cats, setCats] = useState(false)
  const [from, to] = period === 'custom' ? custom : periodRange(period)
  const categories = useQuery({ queryKey: ['expense_categories'], queryFn: listExpenseCategories, enabled: allowed })
  const list = useQuery({
    queryKey: ['expenses', from, to, category, method],
    queryFn: () => listExpenses({ from, to, categoryId: category || null, method: method || null }),
    enabled: allowed,
  })
  if (!allowed)
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Dépenses ».
      </p>
    )
  const d = list.data
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['expenses'] })
  const spec = () => ({
    title: 'Dépenses',
    subtitle: rangeLabel(from, to),
    filename: exportName('depenses'),
    columns: [
      { header: 'Date', value: (r: Expense) => new Date(`${r.spent_on}T12:00:00`).toLocaleDateString('fr-FR') },
      { header: 'Catégorie', value: (r: Expense) => r.category, width: 24 },
      { header: 'Libellé', value: (r: Expense) => r.note ?? '', width: 34 },
      { header: 'Moyen', value: (r: Expense) => EXPENSE_METHODS[r.method] },
      { header: 'Montant', value: (r: Expense) => r.amount_fcfa, money: true },
      { header: 'Saisie par', value: (r: Expense) => r.created_by_name ?? '' },
    ],
    rows: (d?.items ?? []).filter((r) => !r.cancelled_at),
    totals: true,
  })
  const max = Math.max(1, ...(d?.by_category ?? []).map((x) => x.amount_fcfa))
  return (
    <section className="v3-page ex-page">
      <div className="v3-toolbar">
        <h1 className="v3-sr">Dépenses</h1>
        <span className="v3-grow" />
        <button type="button" className="v3-btn" onClick={() => setCats(true)}>
          <Icon name="list" size={16} /> Catégories
        </button>
        {d && (
          <ExportMenu
            items={[
              { tag: 'XLS', label: 'Excel (.xlsx)', hint: 'Dépenses de la période', run: () => exportExcel(spec()) },
              { tag: 'PDF', label: 'PDF', hint: 'Dépenses de la période', run: () => exportPdf(spec()) },
            ]}
          />
        )}
      </div>
      <div className="ex-grid">
        <Card>
          <div className="ex-filters">
            {(Object.keys(PERIODS) as (keyof typeof PERIODS)[]).map((k) => (
              <Chip key={k} active={period === k} onClick={() => setPeriod(k)}>
                {PERIODS[k]}
              </Chip>
            ))}
            <Chip active={period === 'custom'} onClick={() => setPeriod('custom')}>
              Dates…
            </Chip>
            <span className="v3-grow" />
            <select
              className="v3-select"
              aria-label="Catégorie"
              value={category}
              onChange={(e) => setCategory(e.target.value)}
            >
              <option value="">Toutes les catégories</option>
              {categories.data?.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
            <select
              className="v3-select"
              aria-label="Moyen"
              value={method}
              onChange={(e) => setMethod(e.target.value as ExpenseMethod | '')}
            >
              <option value="">Tous les moyens</option>
              {(Object.keys(EXPENSE_METHODS) as ExpenseMethod[]).map((m) => (
                <option key={m} value={m}>
                  {EXPENSE_METHODS[m]}
                </option>
              ))}
            </select>
          </div>
          {period === 'custom' && (
            <div className="ex-filters">
              <label className="v3-field v3-field--inline">
                Du
                <input
                  className="v3-select"
                  type="date"
                  value={custom[0]}
                  max={custom[1]}
                  onChange={(e) => e.target.value && setCustom([e.target.value, custom[1]])}
                />
              </label>
              <label className="v3-field v3-field--inline">
                Au
                <input
                  className="v3-select"
                  type="date"
                  value={custom[1]}
                  min={custom[0]}
                  onChange={(e) => e.target.value && setCustom([custom[0], e.target.value])}
                />
              </label>
            </div>
          )}
          {list.error && (
            <p className="mm-banner mm-banner--error" role="alert">
              {list.error.message}
            </p>
          )}
          {d && d.items.length === 0 && <p className="v3-hint">Aucune dépense sur la période.</p>}
          {d && d.items.length > 0 && (
            <table className="st-table ex-table">
              <thead>
                <tr>
                  <th>Date</th>
                  <th>Catégorie</th>
                  <th>Libellé</th>
                  <th>Moyen</th>
                  <th>Montant</th>
                  <th>Saisie par</th>
                  <th>
                    <span className="v3-sr">Actions</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {d.items.map((r) => (
                  <tr key={r.id} className={r.cancelled_at ? 'ex-cancelled' : undefined}>
                    <td>{r.cancelled_at ? <s>{shortDate(r.spent_on)}</s> : shortDate(r.spent_on)}</td>
                    <td>{r.cancelled_at ? <s>{r.category}</s> : <b>{r.category}</b>}</td>
                    <td>
                      {r.cancelled_at ? <s>{r.note ?? '—'}</s> : (r.note ?? '—')}
                      {r.cancelled_at && (
                        <small className="ex-reason">
                          Annulée{r.cancelled_by_name ? ` par ${r.cancelled_by_name}` : ''} : {r.cancel_reason}
                        </small>
                      )}
                    </td>
                    <td>
                      <PayMethod method={r.method === 'transfer' ? 'other' : r.method} />
                    </td>
                    <td>{r.cancelled_at ? <s>{fcfa(r.amount_fcfa)}</s> : <b>{fcfa(r.amount_fcfa)}</b>}</td>
                    <td>{r.created_by_name ?? '—'}</td>
                    <td className="ex-actions">
                      {r.proof_path && <ProofLink path={r.proof_path} />}
                      {!r.cancelled_at && (
                        <>
                          <button
                            type="button"
                            className="v3-iconbtn"
                            aria-label={`Modifier la dépense du ${shortDate(r.spent_on)}`}
                            onClick={() => setEditing(r)}
                          >
                            <Icon name="edit" size={15} />
                          </button>
                          <button
                            type="button"
                            className="v3-iconbtn"
                            aria-label={`Annuler la dépense du ${shortDate(r.spent_on)}`}
                            onClick={() => setCancelling(r)}
                          >
                            <Icon name="x" size={15} />
                          </button>
                        </>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </Card>
        <div className="ex-side">
          {d && (
            <Card>
              <CardTitle icon="wallet">{rangeLabel(from, to)}</CardTitle>
              <b className="ex-total">{fcfa(d.total_fcfa)}</b>
              <p className="v3-hint">
                {d.count} dépense{d.count > 1 ? 's' : ''}
                {d.cancelled > 0 &&
                  ` · ${d.cancelled} annulée${d.cancelled > 1 ? 's' : ''} (non comptée${d.cancelled > 1 ? 's' : ''})`}
              </p>
              {d.by_category.map((x) => (
                <div key={x.name} className="st-bar">
                  <span className="st-bar__row">
                    <span className="v3-grow">{x.name}</span>
                    <span className="st-bar__val">
                      <b>{fcfa(x.amount_fcfa)}</b>
                      <small>{Math.round((x.amount_fcfa / Math.max(1, d.total_fcfa)) * 100)} %</small>
                    </span>
                  </span>
                  <span className="st-bar__track">
                    <span
                      className="st-bar__fill st-bar__fill--dark"
                      style={{ width: `${Math.max(2, (x.amount_fcfa / max) * 100)}%` }}
                    />
                  </span>
                </div>
              ))}
            </Card>
          )}
          <ExpenseForm
            key={editing?.id ?? 'new'}
            categories={categories.data ?? []}
            editing={editing}
            onDone={() => {
              setEditing(null)
              void refresh()
            }}
          />
        </div>
      </div>
      <p className="v3-hint">
        Une dépense ne se supprime pas : « Annuler » avec un motif, elle reste visible, barrée, hors des totaux. Chaque
        saisie, modification ou annulation va au journal des opérations.
      </p>
      {cancelling && (
        <CancelDialog
          expense={cancelling}
          onClose={() => setCancelling(null)}
          onDone={() => {
            setCancelling(null)
            void refresh()
          }}
        />
      )}
      {cats && categories.data && <CategoriesDialog initial={categories.data} onClose={() => setCats(false)} />}
    </section>
  )
}

function ExpenseForm({
  categories,
  editing,
  onDone,
}: {
  categories: ExpenseCategory[]
  editing: Expense | null
  onDone: () => void
}) {
  const active = categories.filter((c) => c.active || c.id === editing?.category_id)
  const [date, setDate] = useState(() => editing?.spent_on ?? iso(new Date()))
  const [amount, setAmount] = useState(editing ? String(editing.amount_fcfa) : '')
  const [categoryId, setCategoryId] = useState(editing?.category_id ?? '')
  const [method, setMethod] = useState<ExpenseMethod>(editing?.method ?? 'cash')
  const [note, setNote] = useState(editing?.note ?? '')
  const [file, setFile] = useState<File | null>(null)
  const [done, setDone] = useState(false)
  const n = Number(amount)
  const valid = Number.isInteger(n) && n > 0 && !!date && !!(categoryId || active[0])
  const save = useMutation({
    mutationFn: async () => {
      const proof = file ? await uploadFinanceDoc('expenses', file) : (editing?.proof_path ?? null)
      return saveExpense({
        id: editing?.id ?? null,
        spentOn: date,
        amount: n,
        categoryId: categoryId || active[0]!.id,
        method,
        note,
        proofPath: proof,
      })
    },
    onSuccess: () => {
      setDone(true)
      if (!editing) {
        setAmount('')
        setNote('')
        setFile(null)
      }
      onDone()
    },
  })
  return (
    <Card>
      <CardTitle icon={editing ? 'edit' : 'plus'}>{editing ? 'Modifier la dépense' : 'Nouvelle dépense'}</CardTitle>
      <form
        className="mm-stack ex-form"
        onSubmit={(e) => {
          e.preventDefault()
          if (valid) save.mutate()
        }}
      >
        <div className="sg-grid2">
          <label className="mm-field">
            <span>Date</span>
            <input type="date" required value={date} onChange={(e) => setDate(e.target.value)} />
          </label>
          <label className="mm-field">
            <span>Montant (FCFA)</span>
            <input
              type="number"
              inputMode="numeric"
              min={1}
              required
              value={amount}
              onChange={(e) => {
                setAmount(e.target.value)
                setDone(false)
              }}
            />
          </label>
        </div>
        <label className="mm-field">
          <span>Catégorie</span>
          <select value={categoryId || active[0]?.id || ''} onChange={(e) => setCategoryId(e.target.value)}>
            {active.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
        <fieldset className="ex-methods">
          <legend>Moyen</legend>
          {(Object.keys(EXPENSE_METHODS) as ExpenseMethod[]).map((m) => (
            <label key={m} className={method === m ? 'is-on' : ''}>
              <input
                type="radio"
                name="expense-method"
                className="v3-sr"
                checked={method === m}
                onChange={() => setMethod(m)}
              />
              {m === 'transfer' ? <Icon name="wallet" size={16} /> : <PayMethod method={m} size={20} />}
              {m === 'orange_money' ? 'Orange' : m === 'moov_money' ? 'Moov' : EXPENSE_METHODS[m]}
            </label>
          ))}
        </fieldset>
        <label className="mm-field">
          <span>Note (facultatif)</span>
          <input maxLength={200} value={note} onChange={(e) => setNote(e.target.value)} />
        </label>
        <label className="rc-photo">
          <Icon name="img" size={18} />
          <span className="v3-grow">
            {file
              ? file.name
              : editing?.proof_path
                ? 'Justificatif joint (remplacer)'
                : 'Justificatif (photo, facultatif)'}
          </span>
          <b>{file ? 'Changer' : 'Ajouter'}</b>
          <input
            type="file"
            accept="image/jpeg,image/png,image/webp"
            className="v3-sr"
            onChange={(e) => setFile(e.target.files?.[0] ?? null)}
          />
        </label>
        {save.error && (
          <p className="mm-banner mm-banner--error" role="alert">
            {save.error.message}
          </p>
        )}
        {done && !save.isPending && (
          <p className="mm-muted" role="status">
            Dépense enregistrée.
          </p>
        )}
        <div className="pc-actions">
          {editing && (
            <button type="button" className="v3-btn v3-btn--sm" onClick={onDone}>
              Annuler la modification
            </button>
          )}
          <button type="submit" className="v3-btn v3-btn--primary" disabled={!valid || save.isPending}>
            <Icon name="check" size={16} />
            {save.isPending ? 'Enregistrement…' : 'Enregistrer la dépense'}
          </button>
        </div>
      </form>
    </Card>
  )
}

function ProofLink({ path }: { path: string }) {
  const [src, setSrc] = useState<string | null>(null)
  const [err, setErr] = useState(false)
  return (
    <>
      <button
        type="button"
        className="v3-iconbtn"
        aria-label={err ? 'Justificatif introuvable' : 'Voir le justificatif'}
        onClick={async () => {
          try {
            setSrc(await financeDocUrl(path))
          } catch {
            setErr(true)
          }
        }}
      >
        <Icon name="img" size={15} />
      </button>
      {src && <ImageViewer src={src} alt="Justificatif de la dépense" onClose={() => setSrc(null)} />}
    </>
  )
}

function CancelDialog({ expense, onClose, onDone }: { expense: Expense; onClose: () => void; onDone: () => void }) {
  const [reason, setReason] = useState('')
  const m = useMutation({ mutationFn: () => cancelExpense(expense.id, reason), onSuccess: onDone })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="cancel-expense-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          if (reason.trim()) m.mutate()
        }}
      >
        <h2 id="cancel-expense-title">Annuler la dépense</h2>
        <p className="mm-muted">
          {expense.category} · {fcfa(expense.amount_fcfa)} du {shortDate(expense.spent_on)}. Elle reste visible, barrée,
          hors des totaux.
        </p>
        <label className="mm-field">
          <span>Motif</span>
          <input required autoFocus maxLength={200} value={reason} onChange={(e) => setReason(e.target.value)} />
        </label>
        {m.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {m.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Retour
          </button>
          <button type="submit" className="mm-button" disabled={!reason.trim() || m.isPending}>
            Annuler la dépense
          </button>
        </div>
      </form>
    </div>
  )
}

/** Catégories de dépenses modifiables (D101) : renommer, ajouter, retirer ; une catégorie utilisée est désactivée. */
function CategoriesDialog({ initial, onClose }: { initial: ExpenseCategory[]; onClose: () => void }) {
  const queryClient = useQueryClient()
  const [items, setItems] = useState(
    initial.map((c) => ({ id: c.id as string | null, name: c.name, active: c.active, used: c.used })),
  )
  const m = useMutation({
    mutationFn: () =>
      saveExpenseCategories(
        items.filter((i) => i.name.trim()).map(({ id, name, active }) => ({ id, name: name.trim(), active })),
      ),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['expense_categories'] })
      onClose()
    },
  })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="exp-cats-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          m.mutate()
        }}
      >
        <h2 id="exp-cats-title">Catégories de dépenses</h2>
        {items.map((c, i) => (
          <div key={c.id ?? `new-${i}`} className="ex-cat">
            <input
              aria-label={`Catégorie ${i + 1}`}
              maxLength={40}
              value={c.name}
              onChange={(e) => setItems(items.map((x, j) => (j === i ? { ...x, name: e.target.value } : x)))}
            />
            <label className="mm-checkbox">
              <input
                type="checkbox"
                checked={c.active}
                onChange={(e) => setItems(items.map((x, j) => (j === i ? { ...x, active: e.target.checked } : x)))}
              />
              Proposée
            </label>
            <button
              type="button"
              className="v3-iconbtn"
              aria-label={`Retirer ${c.name}`}
              title={c.used ? 'Utilisée : elle sera désactivée' : 'Retirer'}
              onClick={() => setItems(items.filter((_, j) => j !== i))}
            >
              <Icon name="trash" size={15} />
            </button>
          </div>
        ))}
        <button
          type="button"
          className="v3-btn v3-btn--sm"
          onClick={() => setItems([...items, { id: null, name: '', active: true, used: false }])}
        >
          <Icon name="plus" size={15} /> Ajouter une catégorie
        </button>
        <p className="v3-hint">Une catégorie déjà utilisée n’est pas supprimée : elle n’est plus proposée.</p>
        {m.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {m.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={m.isPending}>
            Enregistrer
          </button>
        </div>
      </form>
    </div>
  )
}
