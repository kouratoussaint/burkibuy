-- =============================================================================
-- Équipe de BurkiBuy : invitation par e-mail et droits par rôle réglables dans la console (B20, 25/12/2026).
--  * Une personne est invitée par e-mail avec ses rôles ; elle accepte avec un compte dont l'adresse est confirmée.
--  * Chaque droit (pièces, suspension, commission, etc.) se donne à n'importe quel rôle ; on peut créer d'autres rôles.
-- Règle de S1 (F2) gardée : hors super administrateur, on ne donne que des droits que l'on a.
-- =============================================================================
insert into private.setting_specs (key, kind, is_public, label) values
  ('team.invitation_days', 'integer', false, 'Durée d''une invitation dans l''équipe (jours)')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values ('team.invitation_days', '7', false)
on conflict (key) do nothing;

create table public.team_invitations (
  id         uuid primary key default gen_random_uuid(),
  email      text not null unique check (email = lower(btrim(email)) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
                                         and char_length(email) <= 200),
  role_codes text[] not null check (cardinality(role_codes) between 1 and 10),
  invited_by uuid references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.team_invitations enable row level security;
revoke all on public.team_invitations from anon, authenticated;

create or replace function private.team_invitation_valid(p_created_at timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select p_created_at > now() - make_interval(days => greatest(private.setting_int('team.invitation_days', 7), 1)) $$;
revoke all on function private.team_invitation_valid(timestamptz) from public, anon, authenticated;

-- L'utilisateur donné, actif, peut-il donner ces rôles ? (gestion de l'équipe, et chaque droit de chaque rôle)
create or replace function private.can_grant_roles(p_user uuid, p_role_codes text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with mine as (
    select distinct rp.permission_code as code
    from public.user_roles ur
    join public.role_permissions rp on rp.role_id = ur.role_id
    join public.profiles p on p.id = ur.user_id and p.status = 'active'
    where ur.user_id = p_user
  ), super as (
    select exists (select 1 from public.user_roles ur join public.roles r on r.id = ur.role_id and r.code = 'super_admin'
                   join public.profiles p on p.id = ur.user_id and p.status = 'active' where ur.user_id = p_user) as yes
  )
  select exists (select 1 from mine where code = 'users.manage')
    and not exists (select 1 from unnest(p_role_codes) c where not exists (select 1 from public.roles r where r.code = c and r.active))
    and ((select yes from super)
         or (not 'super_admin' = any (p_role_codes)
             and not exists (select 1 from public.roles r join public.role_permissions rp on rp.role_id = r.id
                             where r.code = any (p_role_codes) and rp.permission_code not in (select code from mine))));
$$;
revoke all on function private.can_grant_roles(uuid, text[]) from public, anon, authenticated;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('team.invitation', 'account', 'client', 'Rejoignez l''équipe BurkiBuy', 'Vous êtes invité(e) dans l''équipe BurkiBuy. Répondez depuis Compte.',
   'Vous êtes invité(e) dans l''équipe BurkiBuy.', 'Invitation dans l''équipe de BurkiBuy (B20)')
on conflict (code) do nothing;

create or replace function public.invite_team_member(p_email text, p_role_codes text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_user uuid;
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(v_email) > 200 then
    raise exception 'Adresse e-mail invalide.' using errcode = '22023';
  end if;
  if coalesce(cardinality(p_role_codes), 0) = 0 then
    raise exception 'Choisissez au moins un rôle.' using errcode = '22023';
  end if;
  if not private.can_grant_roles(auth.uid(), p_role_codes) then
    raise exception 'Vous ne pouvez donner que des rôles actifs dont vous avez tous les droits.' using errcode = '42501';
  end if;
  select u.id into v_user from auth.users u where lower(u.email) = v_email and u.email_confirmed_at is not null;
  if exists (select 1 from public.user_roles where user_id = v_user) then
    raise exception 'Cette personne fait déjà partie de l''équipe : modifiez ses rôles.' using errcode = '22023';
  end if;
  insert into public.team_invitations (email, role_codes, invited_by) values (v_email, p_role_codes, auth.uid())
  on conflict (email) do update set role_codes = excluded.role_codes, invited_by = excluded.invited_by, created_at = now();
  insert into private.audit_logs (actor_id, action, entity, after)
  values (auth.uid(), 'invite', 'public.user_roles', jsonb_build_object('roles', p_role_codes));
  perform private.notify(v_user, 'team.invitation', '{}', '{}');
end;
$$;

create or replace function public.admin_team_invitations()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'email', email, 'roles', role_codes, 'created_at', created_at,
            'expired', not private.team_invitation_valid(created_at)) order by created_at desc), '[]')
          from public.team_invitations);
end;
$$;

create or replace function public.cancel_team_invitation(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;
  delete from public.team_invitations where id = p_id;
end;
$$;

-- L'invitation reçue par la personne connectée (null s'il n'y en a pas).
create or replace function public.my_team_invitation()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('id', i.id, 'created_at', i.created_at,
           'roles', (select jsonb_agg(r.name order by r.name) from public.roles r where r.code = any (i.role_codes)))
  from public.team_invitations i
  join auth.users u on u.id = (select auth.uid()) and lower(u.email) = i.email and u.email_confirmed_at is not null
  where private.team_invitation_valid(i.created_at);
$$;

create or replace function public.answer_team_invitation(p_id uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inv public.team_invitations;
begin
  select i.* into v_inv from public.team_invitations i
  join auth.users u on u.id = auth.uid() and lower(u.email) = i.email and u.email_confirmed_at is not null
  where i.id = p_id and private.team_invitation_valid(i.created_at)
  for update of i;
  if not found then
    raise exception 'Invitation introuvable ou expirée.' using errcode = 'P0002';
  end if;
  if coalesce(p_accept, false) then
    -- Les droits de la personne qui a invité sont revérifiés au moment de l'acceptation.
    if not private.can_grant_roles(v_inv.invited_by, v_inv.role_codes) then
      raise exception 'Cette invitation n''est plus valable : demandez-en une nouvelle.' using errcode = '42501';
    end if;
    insert into public.user_roles (user_id, role_id, granted_by)
    select auth.uid(), r.id, v_inv.invited_by from public.roles r where r.code = any (v_inv.role_codes) and r.active
    on conflict (user_id, role_id) do nothing;
  end if;
  delete from public.team_invitations where id = v_inv.id;
end;
$$;

-- -----------------------------------------------------------------------------
-- Rôles : liste avec leurs droits, création et modification
-- -----------------------------------------------------------------------------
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

-- p_code vide : nouveau rôle, créé sans aucun droit (ils se donnent ensuite avec set_role_permissions).
create or replace function public.admin_save_role(p_code text, p_name text, p_description text default null, p_active boolean default true)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text := btrim(coalesce(p_name, ''));
  v_code text := p_code;
  v_role public.roles;
begin
  if not private.has_permission('roles.manage') then
    raise exception 'Permission roles.manage requise.' using errcode = '42501';
  end if;
  if char_length(v_name) not between 2 and 40 or char_length(coalesce(p_description, '')) > 200 then
    raise exception 'Nom de 2 à 40 caractères, description de 200 caractères au plus.' using errcode = '22023';
  end if;
  if exists (select 1 from public.roles where lower(name) = lower(v_name) and code is distinct from v_code) then
    raise exception 'Un rôle porte déjà ce nom.' using errcode = '22023';
  end if;
  if v_code is null then
    v_code := left(regexp_replace(replace(private.fold_text(v_name), ' ', '_'), '[^a-z_]', '', 'g'), 40);
    if v_code !~ '[a-z]' or exists (select 1 from public.roles where code = v_code) then
      raise exception 'Choisissez un autre nom pour ce rôle.' using errcode = '22023';
    end if;
    insert into public.roles (code, name, description, is_system, active)
    values (v_code, v_name, nullif(btrim(p_description), ''), false, coalesce(p_active, true));
    return v_code;
  end if;
  select * into v_role from public.roles where code = v_code for update;
  if not found then
    raise exception 'Rôle inconnu.' using errcode = 'P0002';
  end if;
  if v_code = 'super_admin' then
    raise exception 'Le rôle Administrateur ne se modifie pas.' using errcode = '22023';
  end if;
  if v_role.active and not coalesce(p_active, true) and exists (select 1 from public.user_roles where role_id = v_role.id) then
    raise exception 'Ce rôle est encore donné à des personnes : retirez-le d''abord.' using errcode = '22023';
  end if;
  update public.roles set name = v_name, description = nullif(btrim(p_description), ''), active = coalesce(p_active, true)
  where id = v_role.id;
  return v_code;
end;
$$;

-- Menu de la console : signalements ouverts et demandes de badge.
create or replace function public.console_header()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'name', private.person_name(auth.uid()),
    'roles', (select coalesce(jsonb_agg(r.name order by r.name), '[]') from public.user_roles ur
              join public.roles r on r.id = ur.role_id and r.active
              where ur.user_id = auth.uid()),
    'returns_open', case when private.has_permission('orders.manage')
                         then (select count(*) from public.return_requests where status = 'pending') end,
    'reports_open', case when private.has_permission('shops.read')
                         then (select count(*) from public.shop_reports where status = 'open') end,
    'badges_pending', case when private.has_permission('shops.verify')
                           then (select count(*) from public.shop_badge_requests where status = 'pending') end
  );
end;
$$;

do $$
declare
  f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname in ('invite_team_member', 'admin_team_invitations', 'cancel_team_invitation',
             'my_team_invitation', 'answer_team_invitation', 'admin_roles', 'admin_save_role', 'console_header') loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end;
$$;
