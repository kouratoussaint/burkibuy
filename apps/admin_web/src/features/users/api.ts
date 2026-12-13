import { z } from 'zod'
import { supabase } from '../../lib/supabase'

export const adminUserSchema = z.object({
  user_id: z.uuid(),
  email: z.string().nullable(),
  first_name: z.string().nullable(),
  last_name: z.string().nullable(),
  whatsapp_e164: z.string().nullable(),
  status: z.enum(['active', 'suspended']),
  roles: z.array(z.string()),
  created_at: z.string(),
  total_count: z.coerce.number(),
})
export type AdminUser = z.infer<typeof adminUserSchema>

export const roleSchema = z.object({ code: z.string(), name: z.string(), description: z.string().nullable() })
export type Role = z.infer<typeof roleSchema>

export const PAGE_SIZE = 25

export async function listUsers(params: { search: string; staffOnly: boolean; page: number }) {
  const { data, error } = await supabase.rpc('admin_list_users', {
    p_search: params.search || null,
    p_staff_only: params.staffOnly,
    p_limit: PAGE_SIZE,
    p_offset: params.page * PAGE_SIZE,
  })
  if (error) throw new Error(toFrench(error))
  const rows = z.array(adminUserSchema).parse(data ?? [])
  return { rows, total: rows[0]?.total_count ?? 0 }
}

export async function listRoles(): Promise<Role[]> {
  const { data, error } = await supabase.from('roles').select('code, name, description').order('name')
  if (error) throw new Error(toFrench(error))
  return z.array(roleSchema).parse(data ?? [])
}

export async function setUserRoles(userId: string, roleCodes: string[]) {
  const { error } = await supabase.rpc('set_user_roles', { p_user_id: userId, p_role_codes: roleCodes })
  if (error) throw new Error(toFrench(error))
}

export async function setProfileStatus(userId: string, status: 'active' | 'suspended') {
  const { error } = await supabase.rpc('set_profile_status', { p_user_id: userId, p_status: status })
  if (error) throw new Error(toFrench(error))
}

/**
 * Messages présentés à l'utilisateur. Les RPC lèvent des messages métier en
 * français (codes 22023 et P0002) ; les autres erreurs restent génériques.
 */
export function toFrench(error: { code?: string; message: string }): string {
  if (error.code === '42501') return "Vous n'avez pas la permission d'effectuer cette action."
  if (error.code === '22023' || error.code === 'P0002') return error.message
  return 'Une erreur est survenue. Vérifiez votre connexion et réessayez.'
}

export function displayName(u: Pick<AdminUser, 'first_name' | 'last_name' | 'email'>): string {
  const name = [u.first_name, u.last_name].filter(Boolean).join(' ')
  return name || u.email || '—'
}
