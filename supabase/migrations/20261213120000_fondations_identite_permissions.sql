-- =============================================================================
-- MON MOOD. — Jalon 2 : fondations, identité, rôles, permissions, audit, RLS
-- ADR-001 (logique en base), ADR-002 (RBAC lu par RLS et RPC).
-- Principes : refus par défaut, écritures sensibles uniquement par RPC,
-- fonctions SECURITY DEFINER avec search_path vide et noms qualifiés.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Schéma privé (non exposé par l'API) et utilitaires
-- -----------------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public;
-- Les politiques RLS appellent des fonctions de ce schéma : usage autorisé,
-- mais aucune table de ce schéma n'est accessible aux rôles clients.
grant usage on schema private to anon, authenticated, service_role;

create or replace function private.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. Journal d'audit (ajout seul) et clés d'idempotence
-- -----------------------------------------------------------------------------
create table private.audit_logs (
  id          bigint generated always as identity primary key,
  actor_id    uuid,
  action      text        not null,
  entity      text        not null,
  entity_id   text,
  before      jsonb,
  after       jsonb,
  created_at  timestamptz not null default now()
);
create index audit_logs_entity_idx on private.audit_logs (entity, entity_id, created_at desc);
create index audit_logs_actor_idx  on private.audit_logs (actor_id, created_at desc);
revoke all on private.audit_logs from public, anon, authenticated;

-- Empêche toute modification ou suppression d'une ligne d'audit, y compris par erreur.
create or replace function private.forbid_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Le journal d''audit est en ajout seul.' using errcode = '42501';
end;
$$;

create trigger audit_logs_append_only
  before update or delete on private.audit_logs
  for each row execute function private.forbid_change();

create table private.idempotency_keys (
  user_id     uuid        not null,
  operation   text        not null,
  key         uuid        not null,
  response    jsonb,
  created_at  timestamptz not null default now(),
  primary key (user_id, operation, key)
);
revoke all on private.idempotency_keys from public, anon, authenticated;

-- Trigger générique d'audit : enregistre l'auteur (auth.uid()) et l'état avant/après.
create or replace function private.audit_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id text;
begin
  v_id := coalesce(
    to_jsonb(new) ->> 'id', to_jsonb(old) ->> 'id',
    to_jsonb(new) ->> 'key', to_jsonb(old) ->> 'key',
    concat_ws(':', coalesce(to_jsonb(new), to_jsonb(old)) ->> 'user_id',
                   coalesce(to_jsonb(new), to_jsonb(old)) ->> 'role_id',
                   coalesce(to_jsonb(new), to_jsonb(old)) ->> 'permission_code')
  );
  insert into private.audit_logs (actor_id, action, entity, entity_id, before, after)
  values (
    auth.uid(),
    lower(tg_op),
    tg_table_schema || '.' || tg_table_name,
    v_id,
    case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
    case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end
  );
  return coalesce(new, old);
end;
$$;

-- -----------------------------------------------------------------------------
-- 3. Rôles et permissions (ADR-002)
-- -----------------------------------------------------------------------------
create table public.permissions (
  code        text primary key check (code ~ '^[a-z_]+\.[a-z_]+$'),
  module      text not null,
  description text not null
);

create table public.roles (
  id          uuid primary key default gen_random_uuid(),
  code        text not null unique check (code ~ '^[a-z_]+$'),
  name        text not null,
  description text,
  is_system   boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create trigger roles_updated_at before update on public.roles
  for each row execute function private.set_updated_at();

create table public.role_permissions (
  role_id         uuid not null references public.roles (id) on delete cascade,
  permission_code text not null references public.permissions (code) on delete cascade,
  primary key (role_id, permission_code)
);
create index role_permissions_perm_idx on public.role_permissions (permission_code);

create table public.user_roles (
  user_id    uuid not null references auth.users (id) on delete cascade,
  role_id    uuid not null references public.roles (id) on delete restrict,
  granted_by uuid references auth.users (id) on delete set null,
  granted_at timestamptz not null default now(),
  primary key (user_id, role_id)
);
create index user_roles_role_idx on public.user_roles (role_id);

-- -----------------------------------------------------------------------------
-- 4. Profils et adresses
-- -----------------------------------------------------------------------------
create type public.profile_status as enum ('active', 'suspended');

create table public.profiles (
  id                   uuid primary key references auth.users (id) on delete cascade,
  first_name           text check (char_length(first_name) between 1 and 80),
  last_name            text check (char_length(last_name) between 1 and 80),
  -- Numéro WhatsApp au format international E.164 (ex. +22670000000).
  whatsapp_e164        text check (whatsapp_e164 ~ '^\+[1-9][0-9]{7,14}$'),
  avatar_path          text,
  status               public.profile_status not null default 'active',
  profile_completed_at timestamptz,
  terms_version        text,
  terms_accepted_at    timestamptz,
  preferences          jsonb not null default '{}'::jsonb
                       check (jsonb_typeof(preferences) = 'object'),
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);
create trigger profiles_updated_at before update on public.profiles
  for each row execute function private.set_updated_at();

-- Le profil est « complété » dès que nom, prénom et WhatsApp sont renseignés.
create or replace function private.profile_completion()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.first_name is not null and new.last_name is not null and new.whatsapp_e164 is not null then
    new.profile_completed_at := coalesce(new.profile_completed_at, now());
  else
    new.profile_completed_at := null;
  end if;
  return new;
end;
$$;
create trigger profiles_completion before insert or update on public.profiles
  for each row execute function private.profile_completion();

-- Format d'adresse validé (M9) : ville, quartier, secteur, repère.
create table public.addresses (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  label       text check (char_length(label) <= 60),
  city        text not null check (char_length(city) between 1 and 80),
  district    text check (char_length(district) <= 80),   -- quartier
  sector      text check (char_length(sector) <= 40),     -- secteur
  landmark    text check (char_length(landmark) <= 200),  -- repère
  phone       text check (phone ~ '^\+[1-9][0-9]{7,14}$'),
  is_default  boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index addresses_user_idx on public.addresses (user_id);
create unique index addresses_one_default_idx on public.addresses (user_id) where is_default;
create trigger addresses_updated_at before update on public.addresses
  for each row execute function private.set_updated_at();

-- -----------------------------------------------------------------------------
-- 5. Paramètres de la plateforme
-- -----------------------------------------------------------------------------
create table public.app_settings (
  key        text primary key check (key ~ '^[a-z0-9_.]+$'),
  value      jsonb not null,
  is_public  boolean not null default false,
  updated_by uuid references auth.users (id) on delete set null,
  updated_at timestamptz not null default now()
);
create trigger app_settings_updated_at before update on public.app_settings
  for each row execute function private.set_updated_at();

-- -----------------------------------------------------------------------------
-- 6. Fonctions d'autorisation (lues par RLS et RPC)
-- -----------------------------------------------------------------------------
-- Vrai si l'utilisateur courant, actif, possède la permission via l'un de ses rôles.
create or replace function private.has_permission(p_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_roles ur
    join public.role_permissions rp on rp.role_id = ur.role_id
    join public.profiles p on p.id = ur.user_id
    where ur.user_id = (select auth.uid())
      and rp.permission_code = p_code
      and p.status = 'active'
  );
$$;

-- Vrai si l'utilisateur courant, actif, possède au moins un rôle d'équipe.
create or replace function private.is_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where ur.user_id = (select auth.uid())
      and p.status = 'active'
  );
$$;

revoke all on function private.has_permission(text) from public;
revoke all on function private.is_staff() from public;
grant execute on function private.has_permission(text) to authenticated, service_role;
grant execute on function private.is_staff() to authenticated, service_role;

-- -----------------------------------------------------------------------------
-- 7. Création automatique du profil à l'inscription
-- -----------------------------------------------------------------------------
-- La version des CGU acceptées est transmise dans les métadonnées d'inscription.
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_terms text := nullif(new.raw_user_meta_data ->> 'terms_version', '');
begin
  insert into public.profiles (id, terms_version, terms_accepted_at)
  values (new.id, v_terms, case when v_terms is not null then now() end)
  on conflict (id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();

-- -----------------------------------------------------------------------------
-- 8. Audit des tables sensibles
-- -----------------------------------------------------------------------------
create trigger audit_user_roles after insert or update or delete on public.user_roles
  for each row execute function private.audit_row();
create trigger audit_role_permissions after insert or update or delete on public.role_permissions
  for each row execute function private.audit_row();
create trigger audit_roles after insert or update or delete on public.roles
  for each row execute function private.audit_row();
create trigger audit_app_settings after insert or update or delete on public.app_settings
  for each row execute function private.audit_row();
create trigger audit_profiles_status after update of status on public.profiles
  for each row when (old.status is distinct from new.status)
  execute function private.audit_row();

-- -----------------------------------------------------------------------------
-- 9. Privilèges et RLS (refus par défaut)
-- -----------------------------------------------------------------------------
alter table public.permissions      enable row level security;
alter table public.roles            enable row level security;
alter table public.role_permissions enable row level security;
alter table public.user_roles       enable row level security;
alter table public.profiles         enable row level security;
alter table public.addresses        enable row level security;
alter table public.app_settings     enable row level security;

-- Aucune écriture directe sur le référentiel des droits : uniquement par RPC.
revoke insert, update, delete, truncate on public.permissions, public.roles,
  public.role_permissions, public.user_roles from anon, authenticated;
-- Les visiteurs non connectés n'ont accès à aucune de ces tables.
revoke all on public.permissions, public.roles, public.role_permissions, public.user_roles,
  public.profiles, public.addresses from anon;
revoke insert, update, delete, truncate on public.app_settings from anon;

-- Profil : le client ne modifie que ses champs personnels, jamais statut ni CGU.
revoke insert, update, delete, truncate on public.profiles from authenticated;
grant update (first_name, last_name, whatsapp_e164, avatar_path, preferences)
  on public.profiles to authenticated;

-- Paramètres : seules la clé et la valeur sont modifiables, par settings.manage.
revoke insert, update, delete, truncate on public.app_settings from authenticated;
grant update (value) on public.app_settings to authenticated;

-- permissions / roles / role_permissions : lisibles par l'équipe.
create policy "permissions: lecture équipe" on public.permissions
  for select to authenticated using ((select private.is_staff()));
create policy "roles: lecture équipe" on public.roles
  for select to authenticated using ((select private.is_staff()));
create policy "role_permissions: lecture équipe" on public.role_permissions
  for select to authenticated using ((select private.is_staff()));

-- user_roles : chacun voit ses rôles ; users.manage voit tout.
create policy "user_roles: lecture propre ou users.manage" on public.user_roles
  for select to authenticated
  using (user_id = (select auth.uid()) or (select private.has_permission('users.manage')));

-- profiles : lecture de son profil, ou customers.read / users.manage.
create policy "profiles: lecture propre ou équipe" on public.profiles
  for select to authenticated
  using (
    id = (select auth.uid())
    or (select private.has_permission('customers.read'))
    or (select private.has_permission('users.manage'))
  );
create policy "profiles: mise à jour propre" on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- addresses : le client gère les siennes ; l'équipe autorisée les lit.
create policy "addresses: lecture propre ou customers.read" on public.addresses
  for select to authenticated
  using (user_id = (select auth.uid()) or (select private.has_permission('customers.read')));
create policy "addresses: création propre" on public.addresses
  for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy "addresses: mise à jour propre" on public.addresses
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
create policy "addresses: suppression propre" on public.addresses
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- app_settings : clés publiques lisibles par tous ; le reste par settings.manage.
create policy "app_settings: lecture publique (visiteur)" on public.app_settings
  for select to anon
  using (is_public);
create policy "app_settings: lecture publique ou settings.manage" on public.app_settings
  for select to authenticated
  using (is_public or (select private.has_permission('settings.manage')));
create policy "app_settings: mise à jour settings.manage" on public.app_settings
  for update to authenticated
  using ((select private.has_permission('settings.manage')))
  with check ((select private.has_permission('settings.manage')));

-- -----------------------------------------------------------------------------
-- 10. Fonctions RPC
-- -----------------------------------------------------------------------------
-- Permissions de l'utilisateur courant (pour adapter l'interface ; la sécurité reste serveur).
create or replace function public.my_permissions()
returns setof text
language sql
stable
security definer
set search_path = ''
as $$
  select distinct rp.permission_code
  from public.user_roles ur
  join public.role_permissions rp on rp.role_id = ur.role_id
  join public.profiles p on p.id = ur.user_id
  where ur.user_id = (select auth.uid())
    and p.status = 'active'
  order by 1;
$$;

-- Attribue exactement la liste de rôles donnée à un utilisateur.
create or replace function public.set_user_roles(p_user_id uuid, p_role_codes text[])
returns setof text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor      uuid := auth.uid();
  v_codes      text[] := coalesce(p_role_codes, '{}');
  v_unknown    text;
  v_super_id   uuid;
  v_had_super  boolean;
  v_gets_super boolean;
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;

  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Utilisateur inconnu.' using errcode = 'P0002';
  end if;

  select c into v_unknown
  from unnest(v_codes) as c
  where c not in (select code from public.roles)
  limit 1;
  if v_unknown is not null then
    raise exception 'Rôle inconnu : %', v_unknown using errcode = '22023';
  end if;

  select id into v_super_id from public.roles where code = 'super_admin';
  v_had_super  := exists (select 1 from public.user_roles where user_id = p_user_id and role_id = v_super_id);
  v_gets_super := 'super_admin' = any (v_codes);

  -- Seul un super administrateur peut accorder ou retirer le rôle super_admin.
  if v_had_super is distinct from v_gets_super then
    if not exists (select 1 from public.user_roles where user_id = v_actor and role_id = v_super_id) then
      raise exception 'Seul un super administrateur peut modifier ce rôle.' using errcode = '42501';
    end if;
  end if;

  -- La plateforme garde toujours au moins un super administrateur actif.
  if v_had_super and not v_gets_super and not exists (
    select 1
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where ur.role_id = v_super_id and ur.user_id <> p_user_id and p.status = 'active'
  ) then
    raise exception 'Impossible de retirer le dernier super administrateur.' using errcode = '22023';
  end if;

  delete from public.user_roles ur
  using public.roles r
  where ur.role_id = r.id and ur.user_id = p_user_id and r.code <> all (v_codes);

  insert into public.user_roles (user_id, role_id, granted_by)
  select p_user_id, r.id, v_actor
  from public.roles r
  where r.code = any (v_codes)
  on conflict (user_id, role_id) do nothing;

  return query
    select r.code from public.user_roles ur join public.roles r on r.id = ur.role_id
    where ur.user_id = p_user_id order by r.code;
end;
$$;

-- Remplace la liste des permissions d'un rôle (sauf super_admin, qui les a toutes).
create or replace function public.set_role_permissions(p_role_code text, p_permission_codes text[])
returns setof text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role_id uuid;
  v_codes   text[] := coalesce(p_permission_codes, '{}');
  v_unknown text;
begin
  if not private.has_permission('roles.manage') then
    raise exception 'Permission roles.manage requise.' using errcode = '42501';
  end if;

  if p_role_code = 'super_admin' then
    raise exception 'Le rôle super_admin possède toutes les permissions et ne se modifie pas.' using errcode = '22023';
  end if;

  select id into v_role_id from public.roles where code = p_role_code;
  if v_role_id is null then
    raise exception 'Rôle inconnu : %', p_role_code using errcode = 'P0002';
  end if;

  select c into v_unknown
  from unnest(v_codes) as c
  where c not in (select code from public.permissions)
  limit 1;
  if v_unknown is not null then
    raise exception 'Permission inconnue : %', v_unknown using errcode = '22023';
  end if;

  delete from public.role_permissions
  where role_id = v_role_id and permission_code <> all (v_codes);

  insert into public.role_permissions (role_id, permission_code)
  select v_role_id, c from unnest(v_codes) as c
  on conflict do nothing;

  return query
    select permission_code from public.role_permissions where role_id = v_role_id order by 1;
end;
$$;

-- Suspend ou réactive un compte (un compte suspendu perd toutes ses permissions).
create or replace function public.set_profile_status(p_user_id uuid, p_status public.profile_status)
returns public.profile_status
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('customers.manage') then
    raise exception 'Permission customers.manage requise.' using errcode = '42501';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'Impossible de modifier son propre statut.' using errcode = '22023';
  end if;
  -- Un compte d'équipe ne se suspend que par users.manage.
  if p_status = 'suspended'
     and exists (select 1 from public.user_roles where user_id = p_user_id)
     and not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise pour suspendre un membre de l''équipe.' using errcode = '42501';
  end if;

  update public.profiles set status = p_status where id = p_user_id;
  if not found then
    raise exception 'Utilisateur inconnu.' using errcode = 'P0002';
  end if;
  return p_status;
end;
$$;

-- Liste paginée des comptes pour l'écran « Utilisateurs & rôles ».
create or replace function public.admin_list_users(
  p_search text default null,
  p_staff_only boolean default false,
  p_limit integer default 25,
  p_offset integer default 0
)
returns table (
  user_id     uuid,
  email       text,
  first_name  text,
  last_name   text,
  whatsapp_e164 text,
  status      public.profile_status,
  roles       text[],
  created_at  timestamptz,
  total_count bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_search text := nullif(trim(p_search), '');
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;

  return query
    with base as (
      select
        u.id as user_id,
        u.email::text as email,
        p.first_name,
        p.last_name,
        p.whatsapp_e164,
        p.status,
        coalesce(array_agg(r.code order by r.code) filter (where r.code is not null), '{}') as roles,
        p.created_at
      from public.profiles p
      join auth.users u on u.id = p.id
      left join public.user_roles ur on ur.user_id = p.id
      left join public.roles r on r.id = ur.role_id
      where v_search is null
         or u.email::text ilike '%' || v_search || '%'
         or coalesce(p.first_name, '') ilike '%' || v_search || '%'
         or coalesce(p.last_name, '') ilike '%' || v_search || '%'
         or coalesce(p.whatsapp_e164, '') ilike '%' || v_search || '%'
      group by u.id, u.email, p.id
    )
    select b.*, count(*) over () as total_count
    from base b
    where not p_staff_only or cardinality(b.roles) > 0
    order by b.created_at desc
    limit least(greatest(coalesce(p_limit, 25), 1), 100)
    offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

-- Exécution réservée aux utilisateurs connectés.
revoke all on function public.my_permissions() from public, anon;
revoke all on function public.set_user_roles(uuid, text[]) from public, anon;
revoke all on function public.set_role_permissions(text, text[]) from public, anon;
revoke all on function public.set_profile_status(uuid, public.profile_status) from public, anon;
revoke all on function public.admin_list_users(text, boolean, integer, integer) from public, anon;
grant execute on function public.my_permissions() to authenticated;
grant execute on function public.set_user_roles(uuid, text[]) to authenticated;
grant execute on function public.set_role_permissions(text, text[]) to authenticated;
grant execute on function public.set_profile_status(uuid, public.profile_status) to authenticated;
grant execute on function public.admin_list_users(text, boolean, integer, integer) to authenticated;

-- Fonctions internes : jamais appelables par les clients.
revoke all on function private.audit_row() from public, anon, authenticated;
revoke all on function private.handle_new_user() from public, anon, authenticated;
revoke all on function private.forbid_change() from public, anon, authenticated;
revoke all on function private.profile_completion() from public, anon, authenticated;
revoke all on function private.set_updated_at() from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 11. Premier super administrateur
-- -----------------------------------------------------------------------------
-- À exécuter une seule fois depuis l'éditeur SQL du projet (rôle postgres),
-- après l'inscription du compte concerné. Non exposé aux clients.
create or replace function private.bootstrap_super_admin(p_email text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid;
  v_role_id uuid;
begin
  if exists (
    select 1 from public.user_roles ur join public.roles r on r.id = ur.role_id
    where r.code = 'super_admin'
  ) then
    raise exception 'Un super administrateur existe déjà : utiliser set_user_roles.' using errcode = '22023';
  end if;

  select id into v_user_id from auth.users where lower(email) = lower(p_email);
  if v_user_id is null then
    raise exception 'Aucun compte pour cet e-mail.' using errcode = 'P0002';
  end if;

  select id into v_role_id from public.roles where code = 'super_admin';
  insert into public.user_roles (user_id, role_id) values (v_user_id, v_role_id);
  return v_user_id;
end;
$$;
revoke all on function private.bootstrap_super_admin(text) from public, anon, authenticated;
