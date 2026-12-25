-- Écrans « Équipe et rôles » (B20) : la durée d'une invitation est montrée à la personne qui invite, et l'écran
-- sait si elle est Administrateur (seul un Administrateur donne ce rôle).
create or replace function public.admin_roles()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.has_permission('roles.manage') or private.has_permission('users.manage')) then
    raise exception 'Permission roles.manage requise.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'can_edit', private.has_permission('roles.manage'),
    'is_admin', private.is_super_admin(),
    'invitation_days', greatest(private.setting_int('team.invitation_days', 7), 1),
    'permissions', (select jsonb_agg(jsonb_build_object('code', p.code, 'module', p.module, 'description', p.description,
                      'mine', private.has_permission(p.code)) order by p.module, p.code) from public.permissions p),
    'roles', (select jsonb_agg(jsonb_build_object('code', r.code, 'name', r.name, 'description', r.description, 'active', r.active,
                'is_system', r.is_system, 'locked', r.code = 'super_admin',
                'members', (select count(*) from public.user_roles ur where ur.role_id = r.id),
                'permissions', (select coalesce(jsonb_agg(rp.permission_code order by rp.permission_code), '[]')
                                from public.role_permissions rp where rp.role_id = r.id))
                order by r.active desc, r.is_system desc, r.name) from public.roles r));
end;
$$;
revoke all on function public.admin_roles() from public, anon;
grant execute on function public.admin_roles() to authenticated;
