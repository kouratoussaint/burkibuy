import { useQuery } from '@tanstack/react-query'
import { ConfirmDialog } from '../../ui/list/List'
import { deletePreview } from './api'

/** Confirmation (maquette L2-5) : ce qui sera effacé, ce qui sera seulement archivé. */
export function RemoveDialog({ list, busy, error, onConfirm, onClose }: { list: { id: string; name: string }[]; busy: boolean; error: Error | null; onConfirm: () => void; onClose: () => void }) {
  const ids = list.map((p) => p.id)
  const q = useQuery({ queryKey: ['delete-preview', ids], queryFn: () => deletePreview(ids), staleTime: 0, gcTime: 0 })
  const d = q.data
  const only = d && d.deleted === 0 && d.archived > 0
  return (
    <ConfirmDialog
      title={list.length === 1 ? `Supprimer « ${list[0]!.name} » ?` : `Supprimer ${list.length} articles ?`}
      confirm={only ? 'Archiver' : 'Supprimer'}
      danger
      busy={busy}
      disabled={!d || d.deleted + d.archived === 0}
      error={error ?? q.error}
      onConfirm={onConfirm}
      onClose={onClose}
    >
      {!d && !q.error && <p>Vérification…</p>}
      {d && d.deleted > 0 && <p>{d.deleted > 1 ? `${d.deleted} articles jamais vendus seront supprimés` : '1 article jamais vendu sera supprimé'}. C’est définitif.</p>}
      {d && d.archived > 0 && (
        <p className="ls-note">
          {d.archived > 1 ? `${d.archived} articles déjà vendus ou achetés seront ` : '1 article déjà vendu ou acheté sera '}
          <b>archivé{d.archived > 1 ? 's' : ''}</b> : {d.archived > 1 ? 'leurs' : 'ses'} commandes en ont besoin.
        </p>
      )}
      {d && d.kept > 0 && <p>{d.kept > 1 ? `${d.kept} articles retirés par BurkiBuy restent` : '1 article retiré par BurkiBuy reste'} dans la liste.</p>}
    </ConfirmDialog>
  )
}
