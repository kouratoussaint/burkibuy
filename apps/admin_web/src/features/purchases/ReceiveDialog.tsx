import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { Icon } from '../../ui/Icon'
import { fcfa } from '../stats/statsApi'
import {
  getProductCosts,
  listSuppliers,
  receiveStock,
  saveSupplier,
  uploadFinanceDoc,
  weightedCost,
} from './purchasesApi'

/**
 * Réception de marchandise (P2-B, C10 ; maquette P2B-W-Reception) : fournisseur, quantité, coût unitaire
 * (« Statistiques financières »), n° et photo de facture ; aperçu du nouveau prix d'achat (coût moyen pondéré).
 */
export function ReceiveDialog({
  row,
  onClose,
  onSaved,
}: {
  row: { product_id: string; product_name: string; on_hand: number; reserved: number; available: number }
  onClose: () => void
  onSaved?: (message: string) => void
}) {
  const { permissions } = useSession()
  const finance = permissions.has('stats.finance')
  const queryClient = useQueryClient()
  const suppliers = useQuery({ queryKey: ['suppliers', ''], queryFn: () => listSuppliers() })
  const costs = useQuery({
    queryKey: ['product_costs', row.product_id],
    queryFn: () => getProductCosts(row.product_id),
    enabled: finance,
  })
  const [supplierId, setSupplierId] = useState('')
  const [newSupplier, setNewSupplier] = useState<string | null>(null)
  const [qty, setQty] = useState('')
  const [unit, setUnit] = useState('')
  const [invoice, setInvoice] = useState('')
  const [file, setFile] = useState<File | null>(null)
  const q = Number(qty)
  const u = unit.trim() === '' ? null : Number(unit)
  const validQty = qty.trim() !== '' && Number.isInteger(q) && q > 0 && q <= 100000
  const validUnit = u == null || (Number.isInteger(u) && u >= 0)
  const before = costs.data?.cost_fcfa ?? null
  const preview = finance && validQty && u != null && validUnit ? weightedCost(row.on_hand, before, q, u) : null

  const save = useMutation({
    mutationFn: async () => {
      let sid: string | null = supplierId || null
      if (newSupplier != null && newSupplier.trim()) sid = await saveSupplier({ name: newSupplier.trim() })
      const path = file ? await uploadFinanceDoc('invoices', file) : null
      await receiveStock({
        productId: row.product_id,
        quantity: q,
        supplierId: sid,
        unitCost: finance ? u : null,
        invoiceRef: invoice.trim(),
        invoicePath: path,
      })
    },
    onSuccess: async () => {
      await Promise.all(
        ['stock', 'catalog', 'suppliers', 'product_costs', 'purchases'].map((k) =>
          queryClient.invalidateQueries({ queryKey: [k] }),
        ),
      )
      onSaved?.(`${row.product_name} : ${q} pièce${q > 1 ? 's' : ''} ajoutée${q > 1 ? 's' : ''}.`)
      onClose()
    },
  })

  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack rc-dialog"
        role="dialog"
        aria-modal="true"
        aria-labelledby="receive-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          if (validQty && validUnit) save.mutate()
        }}
      >
        <div className="rc-head">
          <h2 id="receive-title">Réception de marchandise</h2>
          <button type="button" className="v3-iconbtn" aria-label="Fermer" onClick={onClose}>
            <Icon name="x" size={18} />
          </button>
        </div>
        <div className="rc-product">
          <span className="st-thumb">
            <Icon name="shirt" size={18} />
          </span>
          <div>
            <b>{row.product_name}</b>
            <small className="v3-hint">
              En stock : {row.on_hand}
              {finance && before != null && ` · prix d’achat actuel ${fcfa(before)}`}
            </small>
          </div>
        </div>
        <div className="rc-grid">
          <label className="mm-field">
            <span>Fournisseur</span>
            {newSupplier == null ? (
              <select value={supplierId} onChange={(e) => setSupplierId(e.target.value)}>
                <option value="">Sans fournisseur</option>
                {suppliers.data?.items.map((s) => (
                  <option key={s.id} value={s.id}>
                    {s.name}
                  </option>
                ))}
              </select>
            ) : (
              <input
                autoFocus
                maxLength={80}
                placeholder="Nom du nouveau fournisseur"
                value={newSupplier}
                onChange={(e) => setNewSupplier(e.target.value)}
              />
            )}
            {suppliers.data?.can_manage !== false && (
              <button
                type="button"
                className="rc-link"
                onClick={() => {
                  setNewSupplier(newSupplier == null ? '' : null)
                  setSupplierId('')
                }}
              >
                {newSupplier == null ? '+ Nouveau fournisseur' : 'Choisir dans la liste'}
              </button>
            )}
          </label>
          <label className="mm-field">
            <span>N° de facture ou de bon (facultatif)</span>
            <input maxLength={60} value={invoice} onChange={(e) => setInvoice(e.target.value)} />
          </label>
          <label className="mm-field">
            <span>Quantité reçue</span>
            <input
              type="number"
              inputMode="numeric"
              min={1}
              step={1}
              required
              autoFocus={newSupplier == null}
              value={qty}
              onChange={(e) => setQty(e.target.value)}
            />
          </label>
          {finance && (
            <label className="mm-field">
              <span>Coût unitaire (FCFA)</span>
              <input type="number" inputMode="numeric" min={0} value={unit} onChange={(e) => setUnit(e.target.value)} />
              {validQty && u != null && validUnit && <small className="v3-hint">Total : {fcfa(q * u)}</small>}
            </label>
          )}
        </div>
        <label className="rc-photo">
          <Icon name="img" size={18} />
          <span className="v3-grow">{file ? file.name : 'Photo de la facture (facultatif)'}</span>
          <b>{file ? 'Changer' : 'Ajouter'}</b>
          <input
            type="file"
            accept="image/jpeg,image/png,image/webp"
            className="v3-sr"
            onChange={(e) => setFile(e.target.files?.[0] ?? null)}
          />
        </label>
        {preview != null && (
          <div className="rc-cump" role="status">
            <div>
              <b>Nouveau prix d’achat : {fcfa(preview)}</b>
              <span className="v3-pill v3-pill--ok">coût moyen pondéré</span>
            </div>
            <small>
              {before == null || row.on_hand <= 0
                ? `Premier coût connu : ${fcfa(u)}`
                : `(${row.on_hand} × ${fcfa(before)} + ${q} × ${fcfa(u)}) ÷ ${row.on_hand + q} = ${fcfa(preview)}`}{' '}
              · stock après réception : {Math.max(0, row.on_hand) + q}
            </small>
          </div>
        )}
        <p className="v3-hint">
          {finance
            ? 'Sans coût unitaire, la réception ajoute le stock et le prix d’achat ne change pas.'
            : 'Le coût unitaire n’apparaît qu’avec « Statistiques financières » : la réception ajoute le stock sans coût.'}
        </p>
        {save.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {save.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={!validQty || !validUnit || save.isPending}>
            {save.isPending ? 'Enregistrement…' : 'Enregistrer la réception'}
          </button>
        </div>
      </form>
    </div>
  )
}
