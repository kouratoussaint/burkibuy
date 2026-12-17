import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { Icon } from '../../ui/Icon'
import {
  buildPrintPdf,
  getOrdersToPrepare,
  getPrintOrders,
  layout,
  markPreparing,
  openPdf,
  printFileName,
  type PrintKind,
} from './printDocs'

const KINDS: { kind: PrintKind; title: string; sub: (n: number, slips: number, labels: number) => string }[] = [
  {
    kind: 'slips',
    title: 'Bons de préparation',
    sub: (_n, s) =>
      `2 bons par page A4 · ${s} page${s > 1 ? 's' : ''} · articles, taille, couleur, quantité, case « Prêt »`,
  },
  {
    kind: 'labels',
    title: 'Étiquettes de livraison',
    sub: (_n, _s, l) =>
      `4 étiquettes par page A4 · ${l} page${l > 1 ? 's' : ''} · numéro en grand, client, quartier, reste à encaisser`,
  },
  { kind: 'both', title: 'Les deux', sub: () => 'Bons puis étiquettes, dans le même fichier' },
]

/**
 * Impression en PDF (P2-C, maquette P2C-W-Commandes) : commandes choisies, ou « toutes les commandes à préparer »
 * quand `ids` est null. Options : notes de l'équipe, passage de « Confirmée » à « En préparation ».
 */
export function PrintDialog({
  ids,
  initial = 'slips',
  onClose,
  onDone,
}: {
  ids: string[] | null
  initial?: PrintKind
  onClose: () => void
  onDone?: (message: string) => void
}) {
  const { permissions } = useSession()
  const canManage = permissions.has('orders.manage')
  const queryClient = useQueryClient()
  const [kind, setKind] = useState<PrintKind>(initial)
  const [notes, setNotes] = useState(true)
  const [prepare, setPrepare] = useState(false)
  const n = ids?.length ?? null
  const est = (k: PrintKind) => {
    const c = n ?? 0
    return { s: Math.max(1, Math.ceil(c / 2)), l: Math.max(1, Math.ceil(c / 4)), k }
  }
  const run = useMutation({
    mutationFn: async () => {
      const list = ids ?? (await getOrdersToPrepare())
      if (list.length === 0) throw new Error('Aucune commande à préparer pour l’instant.')
      const orders = await getPrintOrders(list, notes)
      const blob = await buildPrintPdf(orders, kind)
      openPdf(blob, printFileName(kind, orders))
      const moved = prepare && canManage ? await markPreparing(list) : 0
      if (moved > 0) await queryClient.invalidateQueries({ queryKey: ['orders'] })
      const pages = layout(orders, kind)
      return (
        `PDF prêt : ${orders.length} commande${orders.length > 1 ? 's' : ''}, ` +
        `${pages.slipPages.length + pages.labelPages.length} page${pages.slipPages.length + pages.labelPages.length > 1 ? 's' : ''} A4.` +
        (moved > 0 ? ` ${moved} passée${moved > 1 ? 's' : ''} à « En préparation ».` : '')
      )
    },
    onSuccess: (m) => {
      onDone?.(m)
      onClose()
    },
  })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack pr-dialog"
        role="dialog"
        aria-modal="true"
        aria-labelledby="print-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          run.mutate()
        }}
      >
        <div className="rc-head">
          <h2 id="print-title">
            <Icon name="print" size={20} />{' '}
            {n == null ? 'Imprimer les commandes à préparer' : `Imprimer ${n} commande${n > 1 ? 's' : ''}`}
          </h2>
          <button type="button" className="v3-iconbtn" aria-label="Fermer" onClick={onClose}>
            <Icon name="x" size={18} />
          </button>
        </div>
        <p className="v3-hint">
          Fichier PDF pour une imprimante de bureau A4 : à imprimer, ou à enregistrer et partager.
          {n == null && ' Commandes à l’étape « Confirmée », les plus anciennes d’abord.'}
        </p>
        <div className="pr-kinds" role="radiogroup" aria-label="Document">
          {KINDS.map((k) => {
            const e = est(k.kind)
            return (
              <label key={k.kind} className={`pr-kind${kind === k.kind ? ' is-on' : ''}`}>
                <input
                  type="radio"
                  name="print-kind"
                  className="v3-sr"
                  checked={kind === k.kind}
                  onChange={() => setKind(k.kind)}
                />
                <span className="pr-radio" aria-hidden="true" />
                <span>
                  <b>{k.title}</b>
                  <small>
                    {n == null && k.kind !== 'both'
                      ? k.sub(0, 0, 0).replace(/ · \d+ pages? ·/, ' ·')
                      : k.sub(n ?? 0, e.s, e.l)}
                  </small>
                </span>
              </label>
            )
          })}
        </div>
        <label className="mm-checkbox">
          <input type="checkbox" checked={notes} onChange={(e) => setNotes(e.target.checked)} />
          Ajouter les notes de l’équipe sur le client
        </label>
        {canManage && (
          <label className="mm-checkbox">
            <input type="checkbox" checked={prepare} onChange={(e) => setPrepare(e.target.checked)} />
            Passer les commandes « Confirmée » à « En préparation »
          </label>
        )}
        {run.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {run.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={run.isPending}>
            <Icon name="print" size={16} /> {run.isPending ? 'Préparation…' : 'Créer le PDF'}
          </button>
        </div>
      </form>
    </div>
  )
}
