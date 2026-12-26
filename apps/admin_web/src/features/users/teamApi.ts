import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Équipe et rôles (B20, lot V1) : invitations et droits. Tout est contrôlé par la base. */
async function call(name: string, args?: Record<string, unknown>): Promise<unknown> {
  const { data, error } = await supabase.rpc(name, args)
  if (error) throw new Error(toFrench(error))
  return data
}

const roleSchema = z.object({
  code: z.string(),
  name: z.string(),
  description: z.string().nullable(),
  active: z.boolean(),
  /** Administrateur : tous les droits, ne se modifie pas. */
  locked: z.boolean(),
  members: z.number(),
  permissions: z.array(z.string()),
})
export type TeamRole = z.infer<typeof roleSchema>

const rolesSchema = z.object({
  can_edit: z.boolean(),
  is_admin: z.boolean(),
  invitation_days: z.number(),
  permissions: z.array(z.object({ code: z.string(), description: z.string(), mine: z.boolean() })),
  roles: z.array(roleSchema),
})
export type TeamRoles = z.infer<typeof rolesSchema>
export const fetchTeamRoles = async () => rolesSchema.parse(await call('admin_roles'))

const invitationSchema = z.object({
  id: z.string(),
  email: z.string(),
  roles: z.array(z.string()),
  created_at: z.string(),
  expired: z.boolean(),
  /** E-mail d'invitation : pending, sent, failed ; null quand l'envoi par e-mail est coupé. */
  email_status: z.string().nullable().optional(),
})
export type Invitation = z.infer<typeof invitationSchema>
export const fetchInvitations = async () => z.array(invitationSchema).parse(await call('admin_team_invitations'))
export const inviteMember = (email: string, roles: string[]) =>
  call('invite_team_member', { p_email: email, p_role_codes: roles })
export const cancelInvitation = (id: string) => call('cancel_team_invitation', { p_id: id })

export const saveRole = async (role: { code: string | null; name: string; description: string; active: boolean }) =>
  z.string().parse(
    await call('admin_save_role', {
      p_code: role.code,
      p_name: role.name,
      p_description: role.description.trim() || null,
      p_active: role.active,
    }),
  )
export const saveRights = (code: string, permissions: string[]) =>
  call('set_role_permissions', { p_role_code: code, p_permission_codes: permissions })

/** On ne donne qu'un rôle dont on a tous les droits (règle S1, vérifiée aussi par la base). */
export function canGrant(data: TeamRoles, role: TeamRole): boolean {
  if (data.is_admin) return true
  const mine = new Set(data.permissions.filter((p) => p.mine).map((p) => p.code))
  return !role.locked && role.permissions.every((p) => mine.has(p))
}

export interface RightGroup {
  title: string
  rights: [code: string, label: string][]
}
/** Droits rangés comme sur la maquette V1-W-Droits. */
export const RIGHT_GROUPS: RightGroup[] = [
  {
    title: 'Place de marché',
    rights: [
      ['shops.read', 'Voir les vendeurs et les signalements'],
      ['shops.manage', 'Retirer un article, suspendre une boutique'],
      ['shops.verify', 'Ouvrir les pièces, donner le badge'],
      ['shops.commission', 'Régler la commission'],
    ],
  },
  {
    title: 'Commandes et paiements',
    rights: [
      ['orders.read', 'Consulter les commandes'],
      ['orders.manage', 'Traiter les commandes'],
      ['orders.cancel', 'Annuler une commande'],
      ['payments.record', 'Enregistrer un encaissement'],
      ['payments.void', 'Annuler un encaissement'],
    ],
  },
  {
    title: 'Catalogue et stock',
    rights: [
      ['catalog.manage', 'Gérer les articles de BurkiBuy'],
      ['stock.read', 'Consulter le stock'],
      ['stock.manage', 'Modifier le stock'],
    ],
  },
  {
    title: 'Clients et livraisons',
    rights: [
      ['customers.read', 'Consulter les clients'],
      ['customers.manage', 'Suspendre un client'],
      ['deliveries.manage', 'Gérer les livraisons'],
    ],
  },
  {
    title: 'Chiffres',
    rights: [
      ['stats.read', 'Tableaux de bord'],
      ['stats.finance', 'Indicateurs financiers'],
      ['expenses.manage', 'Dépenses'],
    ],
  },
  {
    title: 'Administration',
    rights: [
      ['users.manage', 'Équipe'],
      ['roles.manage', 'Rôles et droits'],
      ['settings.manage', 'Paramètres'],
      ['audit.read', 'Journal des opérations'],
    ],
  },
]

/** Droits absents de la maquette (tarifs, notifications, exports, fabrication) : montrés à part, jamais cachés. */
export function otherRights(data: TeamRoles): RightGroup['rights'] {
  const known = new Set(RIGHT_GROUPS.flatMap((g) => g.rights.map(([code]) => code)))
  return data.permissions.filter((p) => !known.has(p.code)).map((p) => [p.code, p.description])
}
