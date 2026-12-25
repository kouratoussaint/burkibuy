-- =============================================================================
-- Lot V1-A : boutiques des vendeurs et droits par boutique (décisions B5 à B19, 25/12/2026).
--  * Inscription libre : la boutique s'ouvre tout de suite, ses articles se publient sans vérification.
--  * Badge « Boutique vérifiée » après contrôle des pièces ; pièces gardées tant que la boutique est sur BurkiBuy.
--  * Équipe d'une boutique : rôles existants (D48), limités à cette boutique.
--  * Signalements, retrait d'un article interdit, suspension d'une boutique, commission par boutique.
-- Refus par défaut : les tables sensibles ne se lisent et ne s'écrivent que par les fonctions ci-dessous.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Permissions
-- -----------------------------------------------------------------------------
insert into public.permissions (code, module, description) values
  ('shops.read',    'boutiques', 'Consulter les boutiques des vendeurs et les signalements'),
  ('shops.manage',  'boutiques', 'Suspendre une boutique, traiter les signalements, régler la commission'),
  ('shops.verify',  'boutiques', 'Ouvrir les pièces des vendeurs et donner le badge')
on conflict (code) do nothing;
insert into public.role_permissions (role_id, permission_code)
select r.id, p from public.roles r, unnest(array['shops.read', 'shops.manage', 'shops.verify']) p
where r.code = 'super_admin'
on conflict do nothing;

-- Permissions qui ont un sens dans une boutique. Un rôle n'y donne jamais autre chose (clients, paramètres, etc.).
alter table public.permissions add column shop_scoped boolean not null default false;
update public.permissions set shop_scoped = true
where code in ('catalog.manage', 'stock.read', 'stock.manage', 'orders.read', 'orders.manage', 'orders.cancel',
               'deliveries.manage', 'payments.record', 'stats.read');

-- -----------------------------------------------------------------------------
-- 2. Boutiques
-- -----------------------------------------------------------------------------
create table public.shops (
  id             uuid primary key default gen_random_uuid(),
  owner_id       uuid references public.profiles (id) on delete set null,
  name           text not null check (char_length(name) between 2 and 60 and name = btrim(name)),
  description    text check (char_length(description) <= 500),
  seller_type    text not null check (seller_type in ('individual', 'company')),
  city           text not null check (char_length(city) between 1 and 80),
  district       text check (char_length(district) <= 200),
  logo_path      text check (logo_path ~ '^boutiques/[0-9a-f-]{36}/[A-Za-z0-9._-]+$'),
  pickup_enabled boolean not null default false,
  -- Délai de retour propre à la boutique ; vide = délai commun (returns.window_days).
  return_days    integer check (return_days between 1 and 90),
  status         text not null default 'open' check (status in ('open', 'suspended', 'closed')),
  verified_at    timestamptz,
  is_platform    boolean not null default false,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  check (owner_id is not null or is_platform or status = 'closed')
);
comment on table public.shops is 'Boutiques. Colonnes publiques lisibles si la boutique est ouverte ; écriture par RPC.';
create unique index shops_one_per_owner_idx on public.shops (owner_id) where status <> 'closed';
create unique index shops_name_idx on public.shops (lower(name)) where status <> 'closed';
create unique index shops_one_platform_idx on public.shops (is_platform) where is_platform;
create trigger shops_updated_at before update on public.shops
  for each row execute function private.set_updated_at();
create trigger audit_shops after insert or update or delete on public.shops
  for each row execute function private.audit_row();

-- Données jamais publiques. Taux vide = taux général.
create table public.shop_private (
  shop_id           uuid primary key references public.shops (id) on delete cascade,
  whatsapp_e164     text check (whatsapp_e164 ~ '^\+[1-9][0-9]{7,14}$'),
  terms_accepted_at timestamptz,
  commission_rate   numeric(5, 2) check (commission_rate between 0 and 100),
  suspended_reason  text check (char_length(suspended_reason) <= 300),
  updated_at        timestamptz not null default now()
);
create trigger shop_private_updated_at before update on public.shop_private
  for each row execute function private.set_updated_at();

create table public.shop_members (
  shop_id   uuid not null references public.shops (id) on delete cascade,
  user_id   uuid not null references public.profiles (id) on delete cascade,
  role_code text not null check (role_code in ('manager', 'vendeur', 'caissier', 'livraison')),
  added_by  uuid references auth.users (id) on delete set null,
  added_at  timestamptz not null default now(),
  primary key (shop_id, user_id)
);
create index shop_members_user_idx on public.shop_members (user_id);

-- Invitation par e-mail : la personne accepte elle-même, avec un compte dont l'adresse est confirmée.
create table public.shop_invitations (
  id         uuid primary key default gen_random_uuid(),
  shop_id    uuid not null references public.shops (id) on delete cascade,
  email      text not null check (email = lower(btrim(email)) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
                                  and char_length(email) <= 200),
  role_code  text not null check (role_code in ('manager', 'vendeur', 'caissier', 'livraison')),
  invited_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  unique (shop_id, email)
);
create index shop_invitations_email_idx on public.shop_invitations (email);

create table public.shop_badge_requests (
  id          uuid primary key default gen_random_uuid(),
  shop_id     uuid not null references public.shops (id) on delete cascade,
  seller_type text not null check (seller_type in ('individual', 'company')),
  legal_name  text check (char_length(legal_name) <= 160),
  rccm        text check (char_length(rccm) <= 60),
  ifu         text check (char_length(ifu) <= 40),
  status      text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  reason      text check (char_length(reason) <= 300),
  created_at  timestamptz not null default now(),
  decided_at  timestamptz,
  decided_by  uuid references auth.users (id) on delete set null,
  check ((status = 'pending') = (decided_at is null)),
  check (status <> 'rejected' or reason is not null)
);
create unique index shop_badge_one_pending_idx on public.shop_badge_requests (shop_id) where status = 'pending';

create table public.shop_documents (
  id         uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.shop_badge_requests (id) on delete cascade,
  kind       text not null check (kind in ('id_front', 'id_back', 'rccm', 'ifu')),
  path       text not null unique check (path ~ '^[0-9a-f-]{36}/[A-Za-z0-9._-]+$'),
  created_at timestamptz not null default now(),
  unique (request_id, kind)
);

create table public.shop_reports (
  id          uuid primary key default gen_random_uuid(),
  shop_id     uuid not null references public.shops (id) on delete cascade,
  product_id  uuid references public.products (id) on delete set null,
  reporter_id uuid references public.profiles (id) on delete set null,
  reason      text not null check (reason in ('forbidden', 'counterfeit', 'fraud', 'offensive', 'other')),
  details     text check (char_length(details) <= 500),
  status      text not null default 'open' check (status in ('open', 'dismissed', 'product_removed', 'shop_suspended')),
  created_at  timestamptz not null default now(),
  handled_at  timestamptz,
  handled_by  uuid references auth.users (id) on delete set null,
  check ((status = 'open') = (handled_at is null))
);
create unique index shop_reports_once_idx on public.shop_reports
  (reporter_id, shop_id, coalesce(product_id, '00000000-0000-0000-0000-000000000000')) where status = 'open';
create index shop_reports_open_idx on public.shop_reports (created_at) where status = 'open';

-- -----------------------------------------------------------------------------
-- 3. Boutique de BurkiBuy et rattachement des articles
-- -----------------------------------------------------------------------------
insert into public.shops (id, name, seller_type, city, pickup_enabled, is_platform, verified_at)
values ('00000000-0000-4000-8000-000000000001', 'BurkiBuy', 'company', 'Bobo-Dioulasso', true, true, now());
insert into public.shop_private (shop_id) values ('00000000-0000-4000-8000-000000000001');

alter table public.products
  add column shop_id uuid not null default '00000000-0000-4000-8000-000000000001' references public.shops (id) on delete restrict,
  add column withdrawn_at timestamptz,
  add column withdrawn_reason text check (char_length(withdrawn_reason) <= 300),
  add column hidden_by_shop boolean not null default false,
  add constraint products_withdrawn_complete check ((withdrawn_at is null) = (withdrawn_reason is null));
comment on column public.products.withdrawn_at is 'Article retiré par BurkiBuy (interdit) : ne se republie pas.';
comment on column public.products.hidden_by_shop is 'Était en ligne quand la boutique a été suspendue : revient en ligne à sa réouverture.';
create index products_shop_idx on public.products (shop_id, status, position);

-- Aucun article en ligne s'il a été retiré ou si sa boutique n'est pas ouverte, quel que soit le chemin d'écriture.
create or replace function private.products_shop_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and auth.uid() is not null and not private.has_permission('shops.manage')
     and (new.withdrawn_at is distinct from old.withdrawn_at or new.shop_id <> old.shop_id) then
    raise exception 'Seul BurkiBuy peut retirer un article ou le changer de boutique.' using errcode = '42501';
  end if;
  if new.status = 'published' then
    if new.withdrawn_at is not null then
      raise exception 'Cet article a été retiré par BurkiBuy : il ne peut pas être remis en ligne.' using errcode = '22023';
    end if;
    if (select s.status from public.shops s where s.id = new.shop_id) <> 'open' then
      raise exception 'Cette boutique n''est pas ouverte : ses articles ne peuvent pas être mis en ligne.' using errcode = '22023';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.products_shop_guard() from public, anon, authenticated;
create trigger products_shop_guard before insert or update of status, shop_id, withdrawn_at on public.products
  for each row execute function private.products_shop_guard();

-- -----------------------------------------------------------------------------
-- 4. Droits dans une boutique
-- -----------------------------------------------------------------------------
-- Le propriétaire a toutes les permissions de boutique, et « shop.manage » (équipe, pièces, réglages, fermeture),
-- qui ne se délègue pas. Un membre a celles de son rôle, réduites aux permissions de boutique.
create or replace function private.has_shop_permission(p_shop_id uuid, p_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.shops s
    join public.profiles me on me.id = (select auth.uid()) and me.status = 'active'
    where s.id = p_shop_id and s.status <> 'closed'
      and (
        (s.owner_id = me.id
         and (p_code = 'shop.manage'
              or exists (select 1 from public.permissions p where p.code = p_code and p.shop_scoped)))
        or exists (
          select 1
          from public.shop_members m
          join public.roles r on r.code = m.role_code and r.active
          join public.role_permissions rp on rp.role_id = r.id and rp.permission_code = p_code
          join public.permissions p on p.code = rp.permission_code and p.shop_scoped
          where m.shop_id = s.id and m.user_id = me.id)
      )
  );
$$;
revoke all on function private.has_shop_permission(uuid, text) from public, anon;
grant execute on function private.has_shop_permission(uuid, text) to authenticated;

create or replace function private.require_shop(p_shop_id uuid, p_code text)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_shop_permission(p_shop_id, p_code) then
    raise exception 'Vous n''avez pas ce droit dans cette boutique.' using errcode = '42501';
  end if;
end;
$$;
revoke all on function private.require_shop(uuid, text) from public, anon, authenticated;

create or replace function private.require_permission(p_code text)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission(p_code) then
    raise exception 'Permission refusée.' using errcode = '42501';
  end if;
end;
$$;
revoke all on function private.require_permission(text) from public, anon, authenticated;

-- Journal : sans donnée personnelle (ni numéro RCCM ou IFU, ni e-mail, ni chemin de fichier).
create or replace function private.log_shop(p_action text, p_shop_id uuid, p_after jsonb default null)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into private.audit_logs (actor_id, action, entity, entity_id, after)
  values (auth.uid(), p_action, 'public.shops', p_shop_id::text, p_after);
$$;
revoke all on function private.log_shop(text, uuid, jsonb) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 5. RLS et privilèges
-- -----------------------------------------------------------------------------
alter table public.shops               enable row level security;
alter table public.shop_private        enable row level security;
alter table public.shop_members        enable row level security;
alter table public.shop_invitations    enable row level security;
alter table public.shop_badge_requests enable row level security;
alter table public.shop_documents      enable row level security;
alter table public.shop_reports        enable row level security;
revoke all on public.shops, public.shop_private, public.shop_members, public.shop_invitations,
  public.shop_badge_requests, public.shop_documents, public.shop_reports from anon, authenticated;

-- Vitrine : boutiques ouvertes, sans le propriétaire.
grant select (id, name, description, city, district, logo_path, pickup_enabled, return_days, status, verified_at,
              is_platform, created_at) on public.shops to anon, authenticated;
create policy "shops: lecture publique des boutiques ouvertes" on public.shops
  for select to anon, authenticated using (status = 'open');

-- -----------------------------------------------------------------------------
-- 6. Fichiers : pièces (privées) et logos (publics)
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('shop-documents', 'shop-documents', false, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create or replace function private.shop_of_path(p_folder text)
returns uuid
language sql
immutable
set search_path = ''
as $$ select case when p_folder ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then p_folder::uuid end $$;
revoke all on function private.shop_of_path(text) from public, anon;
grant execute on function private.shop_of_path(text) to authenticated;

-- L'équipe ne lit une pièce que dans les 10 minutes qui suivent son ouverture, inscrite au journal.
create or replace function private.shop_document_opened(p_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.has_permission('shops.verify') and exists (
    select 1
    from public.shop_documents d
    join private.audit_logs a on a.entity = 'public.shop_documents' and a.entity_id = d.id::text
    where d.path = p_path and a.action = 'open' and a.actor_id = (select auth.uid())
      and a.created_at > now() - interval '10 minutes');
$$;
revoke all on function private.shop_document_opened(text) from public, anon;
grant execute on function private.shop_document_opened(text) to authenticated;

-- Une pièce déjà envoyée au contrôle ne se remplace ni ne se retire : on en envoie une autre.
create or replace function private.shop_document_is_used(p_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select exists (select 1 from public.shop_documents where path = p_path) $$;
revoke all on function private.shop_document_is_used(text) from public, anon;
grant execute on function private.shop_document_is_used(text) to authenticated;

create policy "shop-documents: dépôt par le propriétaire" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'shop-documents'
              and private.has_shop_permission(private.shop_of_path((storage.foldername(name))[1]), 'shop.manage'));
create policy "shop-documents: retrait avant envoi" on storage.objects
  for delete to authenticated
  using (bucket_id = 'shop-documents' and not private.shop_document_is_used(name)
         and private.has_shop_permission(private.shop_of_path((storage.foldername(name))[1]), 'shop.manage'));
create policy "shop-documents: lecture par le propriétaire ou le contrôle" on storage.objects
  for select to authenticated
  using (bucket_id = 'shop-documents'
         and (private.has_shop_permission(private.shop_of_path((storage.foldername(name))[1]), 'shop.manage')
              or private.shop_document_opened(name)));

create policy "catalog-public: logo de sa boutique" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'catalog-public' and (storage.foldername(name))[1] = 'boutiques'
              and private.has_shop_permission(private.shop_of_path((storage.foldername(name))[2]), 'shop.manage'));

-- Pièce ou logo qui ne sert plus : fichier effacé par la tâche serveur.
create or replace function private.shop_document_erased()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into private.pending_file_erasure (bucket, path) values ('shop-documents', old.path) on conflict do nothing;
  return old;
end;
$$;
revoke all on function private.shop_document_erased() from public, anon, authenticated;
create trigger shop_documents_erased after delete on public.shop_documents
  for each row execute function private.shop_document_erased();

create or replace function private.shop_logo_erased()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.logo_path is not null and old.logo_path is distinct from new.logo_path then
    insert into private.pending_file_erasure (bucket, path) values ('catalog-public', old.logo_path) on conflict do nothing;
  end if;
  return new;
end;
$$;
revoke all on function private.shop_logo_erased() from public, anon, authenticated;
create trigger shops_logo_erased after update of logo_path on public.shops
  for each row execute function private.shop_logo_erased();

-- -----------------------------------------------------------------------------
-- 7. Vendeur : ouvrir, modifier, fermer sa boutique
-- -----------------------------------------------------------------------------
create or replace function private.check_shop_name(p_name text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if char_length(v_name) not between 2 and 60 then
    raise exception 'Le nom de la boutique doit avoir entre 2 et 60 caractères.' using errcode = '22023';
  end if;
  if v_name ~* 'burki[^a-z]*buy' then
    raise exception 'Ce nom est réservé à BurkiBuy.' using errcode = '22023';
  end if;
  return v_name;
end;
$$;
revoke all on function private.check_shop_name(text) from public, anon, authenticated;

create or replace function public.open_shop(
  p_name text,
  p_seller_type text,
  p_city text,
  p_whatsapp text,
  p_accept_terms boolean,
  p_district text default null,
  p_description text default null,
  p_pickup_enabled boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_name text := private.check_shop_name(p_name);
begin
  if v_uid is null or private.is_guest() then
    raise exception 'Créez votre compte pour ouvrir une boutique.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'active') then
    raise exception 'Votre compte est suspendu.' using errcode = '42501';
  end if;
  if not coalesce(p_accept_terms, false) then
    raise exception 'Acceptez les conditions des vendeurs pour ouvrir votre boutique.' using errcode = '22023';
  end if;
  if p_seller_type is null or p_seller_type not in ('individual', 'company') then
    raise exception 'Choisissez particulier ou entreprise.' using errcode = '22023';
  end if;
  if coalesce(btrim(p_city), '') = '' then
    raise exception 'Indiquez votre ville.' using errcode = '22023';
  end if;
  if p_whatsapp is null or p_whatsapp !~ '^\+[1-9][0-9]{7,14}$' then
    raise exception 'Numéro WhatsApp invalide.' using errcode = '22023';
  end if;
  if exists (select 1 from public.shops where owner_id = v_uid and status <> 'closed') then
    raise exception 'Vous avez déjà une boutique.' using errcode = '23505';
  end if;
  if exists (select 1 from public.shops where lower(name) = lower(v_name) and status <> 'closed') then
    raise exception 'Une boutique porte déjà ce nom.' using errcode = '23505';
  end if;
  insert into public.shops (owner_id, name, seller_type, city, district, description, pickup_enabled)
  values (v_uid, v_name, p_seller_type, btrim(p_city), nullif(btrim(p_district), ''),
          nullif(btrim(p_description), ''), coalesce(p_pickup_enabled, false))
  returning id into v_id;
  insert into public.shop_private (shop_id, whatsapp_e164, terms_accepted_at) values (v_id, p_whatsapp, now());
  return v_id;
end;
$$;

-- Champs absents de p_changes : inchangés. Un délai de retour vide revient au délai commun.
create or replace function public.update_shop(p_shop_id uuid, p_changes jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop public.shops;
  v_min integer := private.setting_int('returns.window_days', 7);
  v_days integer;
  v_logo text;
begin
  perform private.require_shop(p_shop_id, 'shop.manage');
  if p_changes is null or jsonb_typeof(p_changes) <> 'object'
     or exists (select 1 from jsonb_object_keys(p_changes) k
                where k not in ('name', 'description', 'city', 'district', 'pickup_enabled', 'return_days', 'logo_path', 'whatsapp')) then
    raise exception 'Modification inconnue.' using errcode = '22023';
  end if;
  select * into v_shop from public.shops where id = p_shop_id for update;
  if p_changes ? 'name' then
    v_shop.name := private.check_shop_name(p_changes ->> 'name');
    if exists (select 1 from public.shops where lower(name) = lower(v_shop.name) and status <> 'closed' and id <> p_shop_id) then
      raise exception 'Une boutique porte déjà ce nom.' using errcode = '23505';
    end if;
  end if;
  if p_changes ? 'city' then
    if coalesce(btrim(p_changes ->> 'city'), '') = '' then
      raise exception 'Indiquez votre ville.' using errcode = '22023';
    end if;
    v_shop.city := btrim(p_changes ->> 'city');
  end if;
  if p_changes ? 'return_days' then
    v_days := (p_changes ->> 'return_days')::integer;
    if v_days is not null and (v_days < v_min or v_days > 90) then
      raise exception 'Le délai de retour doit être compris entre % et 90 jours.', v_min using errcode = '22023';
    end if;
    v_shop.return_days := v_days;
  end if;
  if p_changes ? 'logo_path' then
    v_logo := p_changes ->> 'logo_path';
    if v_logo is not null and (v_logo !~ ('^boutiques/' || p_shop_id::text || '/[A-Za-z0-9._-]+$')
       or not exists (select 1 from storage.objects o where o.bucket_id = 'catalog-public' and o.name = v_logo)) then
      raise exception 'Logo introuvable : envoyez-le de nouveau.' using errcode = '22023';
    end if;
    v_shop.logo_path := v_logo;
  end if;
  if p_changes ? 'whatsapp' then
    if coalesce(p_changes ->> 'whatsapp', '') !~ '^\+[1-9][0-9]{7,14}$' then
      raise exception 'Numéro WhatsApp invalide.' using errcode = '22023';
    end if;
    update public.shop_private set whatsapp_e164 = p_changes ->> 'whatsapp' where shop_id = p_shop_id;
  end if;
  update public.shops
  set name = v_shop.name,
      city = v_shop.city,
      return_days = v_shop.return_days,
      logo_path = v_shop.logo_path,
      description = case when p_changes ? 'description' then nullif(btrim(p_changes ->> 'description'), '') else description end,
      district = case when p_changes ? 'district' then nullif(btrim(p_changes ->> 'district'), '') else district end,
      pickup_enabled = case when p_changes ? 'pickup_enabled' then coalesce((p_changes ->> 'pickup_enabled')::boolean, false)
                            else pickup_enabled end
  where id = p_shop_id;
end;
$$;

-- Fermeture : articles archivés, équipe retirée, pièces et contact effacés (B17). Refusée s'il reste une commande en cours.
create or replace function private.close_shop(p_shop_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.order_items i
             join public.products p on p.id = i.product_id
             join public.orders o on o.id = i.order_id
             where p.shop_id = p_shop_id and private.order_is_open(o.status)) then
    raise exception 'Il reste des commandes en cours dans votre boutique : terminez-les avant de la fermer.'
      using errcode = '22023';
  end if;
  update public.products set status = 'archived', hidden_by_shop = false where shop_id = p_shop_id and status <> 'archived';
  delete from public.shop_badge_requests where shop_id = p_shop_id;
  delete from public.shop_members where shop_id = p_shop_id;
  delete from public.shop_invitations where shop_id = p_shop_id;
  update public.shop_private set whatsapp_e164 = null where shop_id = p_shop_id;
  update public.shops set status = 'closed', logo_path = null, verified_at = null where id = p_shop_id;
end;
$$;
revoke all on function private.close_shop(uuid) from public, anon, authenticated;

create or replace function public.close_my_shop(p_shop_id uuid, p_confirmation text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_shop(p_shop_id, 'shop.manage');
  if coalesce(btrim(p_confirmation), '') <> 'FERMER' then
    raise exception 'Tapez FERMER pour confirmer.' using errcode = '22023';
  end if;
  if (select status from public.shops where id = p_shop_id) = 'suspended' then
    raise exception 'Boutique suspendue : écrivez à BurkiBuy.' using errcode = '22023';
  end if;
  perform private.close_shop(p_shop_id);
end;
$$;

-- Compte supprimé : sa boutique ferme d'abord (la suppression est refusée s'il reste une commande en cours).
create or replace function private.close_shops_of_deleted_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  for v_id in select id from public.shops where owner_id = old.id and status <> 'closed' loop
    perform private.close_shop(v_id);
  end loop;
  return old;
end;
$$;
revoke all on function private.close_shops_of_deleted_profile() from public, anon, authenticated;
create trigger profiles_close_shops before delete on public.profiles
  for each row execute function private.close_shops_of_deleted_profile();

-- Mes boutiques : la mienne et celles où je travaille, avec mes droits.
create or replace function public.my_shops()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', s.id, 'name', s.name, 'description', s.description, 'seller_type', s.seller_type, 'city', s.city,
    'district', s.district, 'logo_path', s.logo_path, 'pickup_enabled', s.pickup_enabled, 'return_days', s.return_days,
    'status', s.status, 'verified', s.verified_at is not null, 'created_at', s.created_at,
    'role', case when s.owner_id = (select auth.uid()) then 'owner' else m.role_code end,
    'permissions', (select coalesce(jsonb_agg(c order by c), '[]')
                    from (select code as c from public.permissions where shop_scoped union all select 'shop.manage') x
                    where private.has_shop_permission(s.id, x.c)),
    'suspended_reason', case when s.status = 'suspended' then v.suspended_reason end,
    'whatsapp', case when s.owner_id = (select auth.uid()) then v.whatsapp_e164 end,
    'badge', case when s.owner_id = (select auth.uid()) then
      (select jsonb_build_object('status', b.status, 'reason', b.reason, 'created_at', b.created_at)
       from public.shop_badge_requests b where b.shop_id = s.id order by b.created_at desc limit 1) end
  ) order by (s.owner_id = (select auth.uid())) desc nulls last, s.name), '[]')
  from public.shops s
  join public.shop_private v on v.shop_id = s.id
  left join public.shop_members m on m.shop_id = s.id and m.user_id = (select auth.uid())
  where s.status <> 'closed' and (s.owner_id = (select auth.uid()) or m.user_id is not null);
$$;

-- -----------------------------------------------------------------------------
-- 8. Vendeur : équipe
-- -----------------------------------------------------------------------------
create or replace function public.shop_team(p_shop_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_shop(p_shop_id, 'shop.manage');
  return jsonb_build_object(
    'members', (select coalesce(jsonb_agg(jsonb_build_object('user_id', m.user_id, 'role', m.role_code, 'added_at', m.added_at,
                  'name', nullif(concat_ws(' ', p.last_name, p.first_name), ''), 'email', u.email) order by m.added_at), '[]')
                from public.shop_members m join public.profiles p on p.id = m.user_id join auth.users u on u.id = m.user_id
                where m.shop_id = p_shop_id),
    'invitations', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', i.email, 'role', i.role_code,
                      'created_at', i.created_at) order by i.created_at), '[]')
                    from public.shop_invitations i where i.shop_id = p_shop_id));
end;
$$;

-- La réponse est la même que l'adresse ait un compte ou non : rien n'est révélé.
create or replace function public.invite_shop_member(p_shop_id uuid, p_email text, p_role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_user uuid;
begin
  perform private.require_shop(p_shop_id, 'shop.manage');
  if p_role is null or p_role not in ('manager', 'vendeur', 'caissier', 'livraison') then
    raise exception 'Rôle inconnu.' using errcode = '22023';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(v_email) > 200 then
    raise exception 'Adresse e-mail invalide.' using errcode = '22023';
  end if;
  if exists (select 1 from public.shop_members m join auth.users u on u.id = m.user_id
             where m.shop_id = p_shop_id and lower(u.email) = v_email) then
    raise exception 'Cette personne fait déjà partie de l''équipe.' using errcode = '23505';
  end if;
  if (select count(*) from public.shop_invitations where shop_id = p_shop_id) >= 20 then
    raise exception 'Trop d''invitations en attente : retirez-en avant d''en envoyer d''autres.' using errcode = '22023';
  end if;
  insert into public.shop_invitations (shop_id, email, role_code, invited_by)
  values (p_shop_id, v_email, p_role, auth.uid())
  on conflict (shop_id, email) do update set role_code = excluded.role_code, invited_by = excluded.invited_by;
  perform private.log_shop('invite', p_shop_id, jsonb_build_object('role', p_role));
  select u.id into v_user from auth.users u
  where lower(u.email) = v_email and u.email_confirmed_at is not null and u.id <> auth.uid();
  perform private.notify(v_user, 'shop.invitation',
    jsonb_build_object('boutique', (select name from public.shops where id = p_shop_id)), jsonb_build_object('shop_id', p_shop_id));
end;
$$;

create or replace function public.cancel_shop_invitation(p_invitation_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop uuid;
begin
  select shop_id into v_shop from public.shop_invitations where id = p_invitation_id;
  perform private.require_shop(v_shop, 'shop.manage');
  delete from public.shop_invitations where id = p_invitation_id;
end;
$$;

create or replace function public.my_shop_invitations()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'role', i.role_code, 'created_at', i.created_at,
           'shop_name', s.name, 'shop_city', s.city) order by i.created_at desc), '[]')
  from public.shop_invitations i
  join public.shops s on s.id = i.shop_id and s.status <> 'closed'
  join auth.users u on u.id = (select auth.uid()) and lower(u.email) = i.email and u.email_confirmed_at is not null;
$$;

create or replace function public.answer_shop_invitation(p_invitation_id uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_inv public.shop_invitations;
begin
  select i.* into v_inv from public.shop_invitations i
  join public.shops s on s.id = i.shop_id and s.status <> 'closed'
  join auth.users u on u.id = v_uid and lower(u.email) = i.email and u.email_confirmed_at is not null
  where i.id = p_invitation_id for update of i;
  if not found then
    raise exception 'Invitation introuvable.' using errcode = 'P0002';
  end if;
  if coalesce(p_accept, false) then
    if exists (select 1 from public.shops where id = v_inv.shop_id and owner_id = v_uid) then
      raise exception 'Vous êtes déjà propriétaire de cette boutique.' using errcode = '22023';
    end if;
    insert into public.shop_members (shop_id, user_id, role_code, added_by)
    values (v_inv.shop_id, v_uid, v_inv.role_code, v_inv.invited_by)
    on conflict (shop_id, user_id) do update set role_code = excluded.role_code;
    perform private.log_shop('join', v_inv.shop_id, jsonb_build_object('user_id', v_uid, 'role', v_inv.role_code));
  end if;
  delete from public.shop_invitations where id = v_inv.id;
end;
$$;

-- p_role vide : retirer la personne. Un membre peut aussi quitter lui-même la boutique.
create or replace function public.set_shop_member_role(p_shop_id uuid, p_user_id uuid, p_role text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (p_role is null and p_user_id = auth.uid()) then
    perform private.require_shop(p_shop_id, 'shop.manage');
  end if;
  if p_role is null then
    delete from public.shop_members where shop_id = p_shop_id and user_id = p_user_id;
  elsif p_role in ('manager', 'vendeur', 'caissier', 'livraison') then
    update public.shop_members set role_code = p_role where shop_id = p_shop_id and user_id = p_user_id;
  else
    raise exception 'Rôle inconnu.' using errcode = '22023';
  end if;
  if not found then
    raise exception 'Cette personne ne fait pas partie de l''équipe.' using errcode = 'P0002';
  end if;
  perform private.log_shop('member_role', p_shop_id, jsonb_build_object('user_id', p_user_id, 'role', p_role));
end;
$$;

-- -----------------------------------------------------------------------------
-- 9. Badge
-- -----------------------------------------------------------------------------
-- p_documents : [{"kind": "id_front", "path": "<boutique>/<fichier>"}]
create or replace function public.request_shop_badge(
  p_shop_id uuid,
  p_seller_type text,
  p_documents jsonb,
  p_legal_name text default null,
  p_rccm text default null,
  p_ifu text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_kinds text[];
  v_doc record;
begin
  perform private.require_shop(p_shop_id, 'shop.manage');
  if (select verified_at from public.shops where id = p_shop_id) is not null then
    raise exception 'Votre boutique a déjà le badge.' using errcode = '22023';
  end if;
  if exists (select 1 from public.shop_badge_requests where shop_id = p_shop_id and status = 'pending') then
    raise exception 'Une demande est déjà en cours de contrôle.' using errcode = '23505';
  end if;
  if p_documents is null or jsonb_typeof(p_documents) <> 'array' or jsonb_array_length(p_documents) not between 1 and 4 then
    raise exception 'Ajoutez vos documents.' using errcode = '22023';
  end if;
  select array_agg(d ->> 'kind') into v_kinds from jsonb_array_elements(p_documents) d;
  if p_seller_type = 'individual' then
    if not 'id_front' = any (v_kinds) then
      raise exception 'Ajoutez la photo de votre pièce d''identité.' using errcode = '22023';
    end if;
  elsif p_seller_type = 'company' then
    if coalesce(btrim(p_legal_name), '') = '' then
      raise exception 'Indiquez le nom de l''entreprise.' using errcode = '22023';
    end if;
    if not (('rccm' = any (v_kinds) and coalesce(btrim(p_rccm), '') <> '')
            or ('ifu' = any (v_kinds) and coalesce(btrim(p_ifu), '') <> '')) then
      raise exception 'Ajoutez le numéro et la photo du RCCM ou de l''IFU.' using errcode = '22023';
    end if;
  else
    raise exception 'Choisissez particulier ou entreprise.' using errcode = '22023';
  end if;
  insert into public.shop_badge_requests (shop_id, seller_type, legal_name, rccm, ifu)
  values (p_shop_id, p_seller_type, nullif(btrim(p_legal_name), ''), nullif(btrim(p_rccm), ''), nullif(btrim(p_ifu), ''))
  returning id into v_id;
  for v_doc in select d ->> 'kind' as kind, d ->> 'path' as path from jsonb_array_elements(p_documents) d loop
    if v_doc.kind is null or v_doc.kind not in ('id_front', 'id_back', 'rccm', 'ifu') or v_doc.path is null
       or v_doc.path !~ ('^' || p_shop_id::text || '/[A-Za-z0-9._-]+$')
       or private.shop_document_is_used(v_doc.path)
       or not exists (select 1 from storage.objects o where o.bucket_id = 'shop-documents' and o.name = v_doc.path) then
      raise exception 'Document introuvable : envoyez-le de nouveau.' using errcode = '22023';
    end if;
    insert into public.shop_documents (request_id, kind, path) values (v_id, v_doc.kind, v_doc.path);
  end loop;
  -- Les pièces d'une ancienne demande refusée sont remplacées par les nouvelles.
  delete from public.shop_badge_requests where shop_id = p_shop_id and id <> v_id;
  perform private.log_shop('badge_request', p_shop_id);
  return v_id;
end;
$$;

create or replace function public.admin_badge_requests()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_permission('shops.verify');
  return (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'shop_id', s.id, 'shop_name', s.name, 'city', s.city,
      'seller_type', b.seller_type, 'legal_name', b.legal_name, 'rccm', b.rccm, 'ifu', b.ifu, 'created_at', b.created_at,
      'owner_name', nullif(concat_ws(' ', p.last_name, p.first_name), ''), 'whatsapp', v.whatsapp_e164,
      'documents', (select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind) order by d.kind)
                    from public.shop_documents d where d.request_id = b.id)) order by b.created_at), '[]')
    from public.shop_badge_requests b
    join public.shops s on s.id = b.shop_id
    join public.shop_private v on v.shop_id = s.id
    left join public.profiles p on p.id = s.owner_id
    where b.status = 'pending');
end;
$$;

-- Inscrit l'ouverture au journal, puis donne le chemin : le fichier est alors lisible 10 minutes par cette personne.
create or replace function public.admin_open_shop_document(p_document_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_path text;
  v_kind text;
begin
  perform private.require_permission('shops.verify');
  select path, kind into v_path, v_kind from public.shop_documents where id = p_document_id;
  if not found then
    raise exception 'Document introuvable.' using errcode = 'P0002';
  end if;
  insert into private.audit_logs (actor_id, action, entity, entity_id, after)
  values (auth.uid(), 'open', 'public.shop_documents', p_document_id::text, jsonb_build_object('kind', v_kind));
  return v_path;
end;
$$;

create or replace function public.admin_decide_badge(p_request_id uuid, p_approve boolean, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_req public.shop_badge_requests;
  v_shop public.shops;
  v_reason text := nullif(btrim(p_reason), '');
begin
  perform private.require_permission('shops.verify');
  select * into v_req from public.shop_badge_requests where id = p_request_id for update;
  if not found or v_req.status <> 'pending' then
    raise exception 'Demande introuvable ou déjà traitée.' using errcode = 'P0002';
  end if;
  if p_approve is null or (not p_approve and v_reason is null) then
    raise exception 'Indiquez le motif du refus.' using errcode = '22023';
  end if;
  select * into v_shop from public.shops where id = v_req.shop_id;
  if v_shop.owner_id = auth.uid() then
    raise exception 'Vous ne pouvez pas contrôler votre propre boutique.' using errcode = '42501';
  end if;
  update public.shop_badge_requests
  set status = case when p_approve then 'approved' else 'rejected' end,
      reason = case when p_approve then null else v_reason end, decided_at = now(), decided_by = auth.uid()
  where id = p_request_id;
  if p_approve then
    update public.shops set verified_at = now(), seller_type = v_req.seller_type where id = v_shop.id;
  end if;
  perform private.log_shop(case when p_approve then 'badge_approved' else 'badge_rejected' end, v_shop.id);
  perform private.notify(v_shop.owner_id, case when p_approve then 'shop.badge_approved' else 'shop.badge_rejected' end,
    jsonb_build_object('boutique', v_shop.name, 'motif', v_reason), jsonb_build_object('shop_id', v_shop.id));
end;
$$;

-- -----------------------------------------------------------------------------
-- 10. Signalements, articles retirés, suspension
-- -----------------------------------------------------------------------------
create or replace function public.report_shop(p_shop_id uuid, p_reason text, p_details text default null, p_product_id uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null or private.is_guest() then
    raise exception 'Connectez-vous pour signaler une boutique.' using errcode = '42501';
  end if;
  if p_reason is null or p_reason not in ('forbidden', 'counterfeit', 'fraud', 'offensive', 'other') then
    raise exception 'Choisissez un motif.' using errcode = '22023';
  end if;
  if p_reason = 'other' and coalesce(btrim(p_details), '') = '' then
    raise exception 'Décrivez le problème.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.shops where id = p_shop_id and status = 'open')
     or (p_product_id is not null and not exists (select 1 from public.products where id = p_product_id and shop_id = p_shop_id)) then
    raise exception 'Boutique ou article introuvable.' using errcode = 'P0002';
  end if;
  if (select count(*) from public.shop_reports where reporter_id = v_uid and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Vous avez envoyé beaucoup de signalements aujourd''hui. Réessayez demain.' using errcode = '22023';
  end if;
  insert into public.shop_reports (shop_id, product_id, reporter_id, reason, details)
  values (p_shop_id, p_product_id, v_uid, p_reason, left(nullif(btrim(p_details), ''), 500))
  on conflict do nothing;
end;
$$;

create or replace function public.admin_shop_reports(p_open_only boolean default true)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_permission('shops.read');
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select r.id, r.reason, r.details, r.status, r.created_at, r.handled_at,
           s.id as shop_id, s.name as shop_name, s.status as shop_status, s.verified_at is not null as shop_verified,
           p.id as product_id, p.name as product_name, p.price_fcfa as product_price, p.status as product_status,
           (select count(*) from public.shop_reports o where o.shop_id = r.shop_id and o.status = 'open'
              and o.product_id is not distinct from r.product_id) as same_open
    from public.shop_reports r
    join public.shops s on s.id = r.shop_id
    left join public.products p on p.id = r.product_id
    where not coalesce(p_open_only, true) or r.status = 'open'
    order by r.created_at limit 500) x);
end;
$$;

create or replace function private.suspend_shop(p_shop_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop public.shops;
begin
  select * into v_shop from public.shops where id = p_shop_id for update;
  if not found or v_shop.is_platform or v_shop.status <> 'open' then
    raise exception 'Cette boutique ne peut pas être suspendue.' using errcode = '22023';
  end if;
  update public.products set status = 'draft', hidden_by_shop = true where shop_id = p_shop_id and status = 'published';
  update public.shops set status = 'suspended' where id = p_shop_id;
  update public.shop_private set suspended_reason = p_reason where shop_id = p_shop_id;
  perform private.notify(v_shop.owner_id, 'shop.suspended', jsonb_build_object('boutique', v_shop.name, 'motif', p_reason),
    jsonb_build_object('shop_id', p_shop_id));
end;
$$;
revoke all on function private.suspend_shop(uuid, text) from public, anon, authenticated;

create or replace function public.admin_set_shop_suspended(p_shop_id uuid, p_suspended boolean, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reason text := nullif(btrim(p_reason), '');
  v_shop public.shops;
begin
  perform private.require_permission('shops.manage');
  if p_suspended then
    if v_reason is null then
      raise exception 'Indiquez le motif de la suspension.' using errcode = '22023';
    end if;
    perform private.suspend_shop(p_shop_id, v_reason);
  else
    update public.shops set status = 'open' where id = p_shop_id and status = 'suspended' returning * into v_shop;
    if not found then
      raise exception 'Cette boutique n''est pas suspendue.' using errcode = '22023';
    end if;
    update public.shop_private set suspended_reason = null where shop_id = p_shop_id;
    update public.products set status = 'published', hidden_by_shop = false
    where shop_id = p_shop_id and hidden_by_shop and status = 'draft' and withdrawn_at is null;
    update public.products set hidden_by_shop = false where shop_id = p_shop_id and hidden_by_shop;
    perform private.notify(v_shop.owner_id, 'shop.reopened', jsonb_build_object('boutique', v_shop.name),
      jsonb_build_object('shop_id', p_shop_id));
  end if;
end;
$$;

-- Retirer un article interdit (p_reason), ou lever le retrait (p_reason vide) : il redevient un brouillon.
create or replace function public.admin_set_product_withdrawn(p_product_id uuid, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reason text := nullif(btrim(p_reason), '');
  v_product public.products;
begin
  perform private.require_permission('shops.manage');
  if v_reason is null then
    update public.products set withdrawn_at = null, withdrawn_reason = null, status = 'draft'
    where id = p_product_id and withdrawn_at is not null;
  else
    update public.products set withdrawn_at = now(), withdrawn_reason = left(v_reason, 300), status = 'archived', hidden_by_shop = false
    where id = p_product_id and withdrawn_at is null returning * into v_product;
  end if;
  if not found then
    raise exception 'Article introuvable ou déjà traité.' using errcode = 'P0002';
  end if;
  if v_reason is not null then
    update public.shop_reports set status = 'product_removed', handled_at = now(), handled_by = auth.uid()
    where product_id = p_product_id and status = 'open';
    perform private.notify((select owner_id from public.shops where id = v_product.shop_id), 'shop.product_withdrawn',
      jsonb_build_object('article', v_product.name, 'motif', v_reason),
      jsonb_build_object('shop_id', v_product.shop_id, 'product_id', p_product_id));
  end if;
end;
$$;

create or replace function public.admin_handle_report(p_report_id uuid, p_action text, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_report public.shop_reports;
begin
  perform private.require_permission('shops.manage');
  select * into v_report from public.shop_reports where id = p_report_id for update;
  if not found or v_report.status <> 'open' then
    raise exception 'Signalement introuvable ou déjà traité.' using errcode = 'P0002';
  end if;
  if p_action = 'dismiss' then
    update public.shop_reports set status = 'dismissed', handled_at = now(), handled_by = auth.uid() where id = p_report_id;
    perform private.log_shop('report_dismissed', v_report.shop_id);
  elsif nullif(btrim(p_reason), '') is null then
    raise exception 'Indiquez le motif envoyé au vendeur.' using errcode = '22023';
  elsif p_action = 'remove_product' and v_report.product_id is not null then
    perform public.admin_set_product_withdrawn(v_report.product_id, p_reason);
  elsif p_action = 'suspend_shop' then
    perform public.admin_set_shop_suspended(v_report.shop_id, true, p_reason);
    update public.shop_reports set status = 'shop_suspended', handled_at = now(), handled_by = auth.uid()
    where shop_id = v_report.shop_id and status = 'open';
  else
    raise exception 'Action inconnue.' using errcode = '22023';
  end if;
end;
$$;

-- -----------------------------------------------------------------------------
-- 11. BurkiBuy : liste des boutiques et commission
-- -----------------------------------------------------------------------------
-- Taux général : non réglé au départ (aucune valeur inventée).
insert into public.app_settings (key, value, is_public) values ('marketplace.commission_rate', 'null'::jsonb, false)
on conflict (key) do nothing;

-- Taux applicable, en pourcentage ; null = pas encore réglé. BurkiBuy ne se facture pas de commission.
create or replace function private.shop_commission_rate(p_shop_id uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select case when s.is_platform then 0
              else coalesce(v.commission_rate,
                            (select case when jsonb_typeof(a.value) = 'number' then (a.value #>> '{}')::numeric end
                             from public.app_settings a where a.key = 'marketplace.commission_rate')) end
  from public.shops s join public.shop_private v on v.shop_id = s.id
  where s.id = p_shop_id;
$$;
revoke all on function private.shop_commission_rate(uuid) from public, anon, authenticated;

-- p_shop_id vide : taux général. p_rate vide pour une boutique : retour au taux général.
create or replace function public.admin_set_commission(p_rate numeric, p_shop_id uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_permission('shops.manage');
  if p_rate is not null and (p_rate < 0 or p_rate > 100 or p_rate <> round(p_rate, 2)) then
    raise exception 'Le taux doit être compris entre 0 et 100 %%, avec deux décimales au plus.' using errcode = '22023';
  end if;
  if p_shop_id is null then
    if p_rate is null then
      raise exception 'Indiquez le taux général.' using errcode = '22023';
    end if;
    update public.app_settings set value = to_jsonb(p_rate), updated_by = auth.uid() where key = 'marketplace.commission_rate';
  else
    if exists (select 1 from public.shops where id = p_shop_id and is_platform) then
      raise exception 'BurkiBuy ne se facture pas de commission.' using errcode = '22023';
    end if;
    update public.shop_private set commission_rate = p_rate where shop_id = p_shop_id;
    if not found then
      raise exception 'Boutique introuvable.' using errcode = 'P0002';
    end if;
    perform private.log_shop('commission', p_shop_id, jsonb_build_object('commission_rate', p_rate));
  end if;
end;
$$;

create or replace function public.admin_shops(p_search text default null, p_filter text default 'all', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_search text := nullif(btrim(p_search), '');
begin
  perform private.require_permission('shops.read');
  if p_filter is null or p_filter not in ('all', 'open', 'badge_pending', 'suspended', 'closed') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select jsonb_build_object('all', count(*) filter (where s.status <> 'closed'),
                 'open', count(*) filter (where s.status = 'open'), 'suspended', count(*) filter (where s.status = 'suspended'),
                 'closed', count(*) filter (where s.status = 'closed'),
                 'badge_pending', count(*) filter (where exists (select 1 from public.shop_badge_requests b
                                                                 where b.shop_id = s.id and b.status = 'pending')))
               from public.shops s),
    'general_rate', (select value from public.app_settings where key = 'marketplace.commission_rate'),
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select s.id, s.name, s.seller_type, s.city, s.district, s.status, s.is_platform, s.pickup_enabled, s.logo_path, s.created_at,
             s.verified_at is not null as verified,
             exists (select 1 from public.shop_badge_requests b where b.shop_id = s.id and b.status = 'pending') as badge_pending,
             nullif(concat_ws(' ', p.last_name, p.first_name), '') as owner_name, v.whatsapp_e164 as whatsapp,
             v.commission_rate as own_rate, v.suspended_reason,
             (select count(*) from public.products pr where pr.shop_id = s.id and pr.status = 'published') as products_online,
             (select count(*) from public.shop_members m where m.shop_id = s.id) + (s.owner_id is not null)::integer as team_size,
             (select count(*) from public.shop_reports r where r.shop_id = s.id and r.status = 'open') as open_reports
      from public.shops s
      join public.shop_private v on v.shop_id = s.id
      left join public.profiles p on p.id = s.owner_id
      where case p_filter when 'all' then s.status <> 'closed'
                          when 'badge_pending' then exists (select 1 from public.shop_badge_requests b
                                                            where b.shop_id = s.id and b.status = 'pending')
                          else s.status = p_filter end
        and (v_search is null or strpos(lower(concat_ws(' ', s.name, s.city, p.last_name, p.first_name, v.whatsapp_e164)),
                                        lower(v_search)) > 0)
      order by s.is_platform desc, s.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$$;

-- -----------------------------------------------------------------------------
-- 12. Notifications au vendeur
-- -----------------------------------------------------------------------------
insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('shop.invitation', 'account', 'client', 'Invitation dans une équipe', '{{boutique}} vous invite à rejoindre son équipe. Répondez depuis Compte.',
   '{{boutique}} vous invite à rejoindre son équipe.', 'Invitation à rejoindre l''équipe d''une boutique (V1)'),
  ('shop.badge_approved', 'account', 'client', 'Votre boutique est vérifiée', '{{boutique}} porte maintenant le badge « Boutique vérifiée ».',
   'Votre boutique a reçu son badge.', 'Vendeur : badge accordé (V1)'),
  ('shop.badge_rejected', 'account', 'client', 'Demande de badge refusée', '{{motif}} Vous pouvez envoyer de nouveaux documents.',
   'Votre demande de badge a été refusée.', 'Vendeur : badge refusé, avec le motif (V1)'),
  ('shop.suspended', 'account', 'client', 'Votre boutique est suspendue', '{{boutique}} n''est plus visible des clients. Motif : {{motif}}',
   'Votre boutique est suspendue.', 'Vendeur : boutique suspendue, avec le motif (V1)'),
  ('shop.reopened', 'account', 'client', 'Votre boutique est rouverte', '{{boutique}} est de nouveau visible des clients.',
   'Votre boutique est rouverte.', 'Vendeur : boutique rouverte (V1)'),
  ('shop.product_withdrawn', 'account', 'client', 'Un article a été retiré', '« {{article}} » a été retiré par BurkiBuy. Motif : {{motif}}',
   'Un de vos articles a été retiré par BurkiBuy.', 'Vendeur : article retiré par BurkiBuy, avec le motif (V1)')
on conflict (code) do nothing;

-- -----------------------------------------------------------------------------
-- 13. Droits d'appel
-- -----------------------------------------------------------------------------
do $$
declare
  f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname in ('open_shop', 'update_shop', 'close_my_shop', 'my_shops', 'shop_team',
             'invite_shop_member', 'cancel_shop_invitation', 'my_shop_invitations', 'answer_shop_invitation', 'set_shop_member_role',
             'request_shop_badge', 'admin_badge_requests', 'admin_open_shop_document', 'admin_decide_badge', 'report_shop',
             'admin_shop_reports', 'admin_set_shop_suspended', 'admin_set_product_withdrawn', 'admin_handle_report',
             'admin_set_commission', 'admin_shops') loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- 14. Journal des opérations : libellés
-- -----------------------------------------------------------------------------
create or replace function private.audit_entity_label(p_entity text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_entity
    when 'public.orders' then 'Commandes'
    when 'public.payments' then 'Paiements'
    when 'public.payment_proofs' then 'Captures de paiement'
    when 'public.cash_handovers' then 'Remises de caisse'
    when 'public.products' then 'Articles'
    when 'public.product_variants' then 'Couleurs et tailles'
    when 'public.product_media' then 'Photos'
    when 'public.product_stock' then 'Stock'
    when 'public.stock_levels' then 'Stock'
    when 'public.categories' then 'Catégories'
    when 'public.promotions' then 'Promotions'
    when 'public.promo_codes' then 'Codes promo'
    when 'public.announcements' then 'Annonces'
    when 'public.home_banners' then 'Bannières'
    when 'public.size_guides' then 'Guides des tailles'
    when 'public.product_reviews' then 'Avis'
    when 'public.return_requests' then 'Retours'
    when 'public.change_requests' then 'Demandes de modification'
    when 'public.app_settings' then 'Paramètres'
    when 'public.notification_templates' then 'Modèles de notification'
    when 'public.profiles' then 'Comptes'
    when 'public.user_roles' then 'Rôles des membres'
    when 'public.roles' then 'Rôles'
    when 'public.role_permissions' then 'Permissions des rôles'
    when 'public.shops' then 'Boutique'
    when 'public.shop_documents' then 'Pièce d''un vendeur'
    else replace(p_entity, 'public.', '')
  end;
$$;
