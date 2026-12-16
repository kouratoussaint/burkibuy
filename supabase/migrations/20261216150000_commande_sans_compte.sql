-- Commander sans compte (16/12/2026, maquettes V4 validées).
-- L'application ouvre une session invitée (connexion anonyme Supabase) : mêmes règles de sécurité que pour un
-- compte, les données restent liées à l'identifiant de la session. Créer un compte garde cet identifiant.
-- Réservés aux comptes (choix de la boutique) : avis, retours et échanges, favoris et alertes.

-- 1. Invité : jeton « is_anonymous » de Supabase Auth.
create or replace function private.is_guest()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false)
$$;
revoke all on function private.is_guest() from public, anon;
grant execute on function private.is_guest() to authenticated;

-- 2. Fonctions réservées aux comptes : refus clair, côté serveur.
create or replace function private.forbid_guest()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is not null and private.is_guest() then
    raise exception '%', tg_argv[0] using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function private.forbid_guest() from public, anon, authenticated;

create trigger product_reviews_account_only before insert on public.product_reviews
  for each row execute function private.forbid_guest('Créez un compte pour publier un avis.');
create trigger return_requests_account_only before insert on public.return_requests
  for each row execute function private.forbid_guest('Créez un compte pour demander un retour ou un échange.');
create trigger favorites_account_only before insert on public.favorites
  for each row execute function private.forbid_guest('Créez un compte pour garder vos favoris.');
create trigger product_alerts_account_only before insert on public.product_alerts
  for each row execute function private.forbid_guest('Créez un compte pour recevoir des alertes.');

-- 3. Retrouver une commande passée sans compte : numéro + numéro WhatsApp. La commande rejoint la session
--    courante (autre téléphone, réinstallation, ou compte créé ailleurs). Seules les commandes d'invités sont
--    concernées : celles d'un compte restent dans ce compte. 5 essais par heure.
create table private.guest_lookups (
  user_id uuid not null,
  at      timestamptz not null default now()
);
create index guest_lookups_user_idx on private.guest_lookups (user_id, at);

-- Réponse : {"order_id": …} ou {"error": "invalid" | "not_found" | "account"} ; jamais d'exception sur un échec,
-- pour que chaque essai compte (une exception annulerait l'enregistrement de l'essai).
create or replace function public.find_guest_order(p_number text, p_phone text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_digits text := right(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 8);
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if (select count(*) from private.guest_lookups where user_id = v_uid and at > now() - interval '1 hour') >= 5 then
    raise exception 'Trop d''essais. Réessayez dans une heure ou écrivez-nous sur WhatsApp.' using errcode = '22023';
  end if;
  insert into private.guest_lookups (user_id) values (v_uid);
  if length(v_digits) < 8 or coalesce(trim(p_number), '') = '' then
    return jsonb_build_object('error', 'invalid');
  end if;

  select o.* into v_order from public.orders o
  where upper(o.number) = upper(trim(p_number))
    and right(regexp_replace(coalesce(o.contact_phone, ''), '\D', '', 'g'), 8) = v_digits
  for update;
  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_order.owner_id <> v_uid then
    if not exists (select 1 from auth.users where id = v_order.owner_id and coalesce(is_anonymous, false)) then
      return jsonb_build_object('error', 'account');
    end if;
    update public.orders set owner_id = v_uid where id = v_order.id;
    update public.notifications set user_id = v_uid
      where user_id = v_order.owner_id and data ->> 'order_id' = v_order.id::text;
  end if;
  return jsonb_build_object('order_id', v_order.id);
end;
$$;
revoke all on function public.find_guest_order(text, text) from public, anon;
grant execute on function public.find_guest_order(text, text) to authenticated;

-- 4. Se connecter à un compte existant depuis une session invitée : un jeton à usage unique, demandé par
--    l'invité juste avant la connexion, permet au compte de reprendre ses commandes, son panier et ses adresses.
create table private.guest_handoffs (
  token_hash text primary key,
  guest_id   uuid not null,
  expires_at timestamptz not null default now() + interval '15 minutes'
);

create or replace function public.guest_handoff()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if auth.uid() is null or not private.is_guest() then
    raise exception 'Réservé aux sessions invitées.' using errcode = '42501';
  end if;
  delete from private.guest_handoffs where guest_id = auth.uid() or expires_at < now();
  insert into private.guest_handoffs (token_hash, guest_id)
    values (encode(sha256(convert_to(v_token, 'UTF8')), 'hex'), auth.uid());
  return v_token;
end;
$$;
revoke all on function public.guest_handoff() from public, anon;
grant execute on function public.guest_handoff() to authenticated;

create or replace function public.claim_guest(p_token text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_guest uuid;
  v_orders integer;
begin
  if v_uid is null or private.is_guest() then
    raise exception 'Connectez-vous à votre compte.' using errcode = '42501';
  end if;
  delete from private.guest_handoffs
    where token_hash = encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex') and expires_at > now()
    returning guest_id into v_guest;
  if v_guest is null or v_guest = v_uid
     or not exists (select 1 from auth.users where id = v_guest and coalesce(is_anonymous, false)) then
    return 0;
  end if;
  update public.orders set owner_id = v_uid where owner_id = v_guest;
  get diagnostics v_orders = row_count;
  update public.cart_items set owner_id = v_uid where owner_id = v_guest;
  update public.addresses set user_id = v_uid, is_default = false where user_id = v_guest;
  update public.notifications set user_id = v_uid where user_id = v_guest;
  delete from public.device_tokens where user_id = v_guest;
  return v_orders;
end;
$$;
revoke all on function public.claim_guest(text) from public, anon;
grant execute on function public.claim_guest(text) to authenticated;

-- 5. Listes de la console : un invité n'apparaît que s'il a commandé (chaque ouverture de l'application sans
--    compte crée une session invitée).
create or replace function private.visible_person(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not coalesce((select is_anonymous from auth.users where id = p_user), false)
         or exists (select 1 from public.orders where owner_id = p_user)
$$;
revoke all on function private.visible_person(uuid) from public, anon, authenticated;

create or replace function public.admin_list_customers(
  p_search text default null,
  p_sort text default 'recent',
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_search text := nullif(trim(p_search), '');
  v_result jsonb;
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if coalesce(p_sort, 'recent') not in ('recent', 'new', 'orders', 'amount', 'name') then
    raise exception 'Tri inconnu.' using errcode = '22023';
  end if;

  with base as (
    select p.id, u.email::text as email, p.first_name, p.last_name, p.whatsapp_e164, p.status, p.created_at,
           coalesce(u.is_anonymous, false) as is_guest, private.customer_stats(p.id) as stats
    from public.profiles p
    join auth.users u on u.id = p.id
    where not exists (select 1 from public.user_roles ur where ur.user_id = p.id)
      and private.visible_person(p.id)
      and (v_search is null
           or u.email::text ilike '%' || v_search || '%'
           or concat_ws(' ', p.first_name, p.last_name) ilike '%' || v_search || '%'
           or concat_ws(' ', p.last_name, p.first_name) ilike '%' || v_search || '%'
           or coalesce(p.whatsapp_e164, '') ilike '%' || replace(v_search, ' ', '') || '%'
           or exists (select 1 from public.orders o where o.owner_id = p.id and o.number ilike '%' || v_search || '%'))
  ), sorted as (
    select b.*, count(*) over () as total
    from base b
    order by
      case when coalesce(p_sort, 'recent') = 'recent' then (b.stats ->> 'last_order_at')::timestamptz end desc nulls last,
      case when p_sort = 'orders' then (b.stats ->> 'orders_count')::integer end desc,
      case when p_sort = 'amount' then (b.stats ->> 'ordered_fcfa')::integer end desc,
      case when p_sort = 'name' then nullif(lower(concat_ws(' ', b.last_name, b.first_name)), '') end asc nulls last,
      b.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 100)
    offset greatest(coalesce(p_offset, 0), 0)
  )
  select jsonb_build_object(
    'total', coalesce(max(total), 0),
    'items', coalesce(jsonb_agg(jsonb_build_object(
      'id', id, 'name', nullif(trim(concat_ws(' ', first_name, last_name)), ''), 'email', email,
      'whatsapp', whatsapp_e164, 'status', status, 'created_at', created_at, 'is_guest', is_guest) || stats
      order by rn), '[]'))
  into v_result
  from (select s.*, row_number() over () as rn from sorted s) x;
  return v_result;
end;
$$;
revoke all on function public.admin_list_customers(text, text, integer, integer) from public, anon;
grant execute on function public.admin_list_customers(text, text, integer, integer) to authenticated;

create or replace function public.customer_kpis()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (
    select jsonb_build_object(
      'total', count(*),
      'new_7d', count(*) filter (where p.created_at >= now() - interval '7 days'),
      'loyal', count(*) filter (where (select count(*) from public.orders o
                                       where o.owner_id = p.id and o.status <> 'cancelled') >= 2))
    from public.profiles p
    where not exists (select 1 from public.user_roles ur where ur.user_id = p.id)
      and private.visible_person(p.id)
  );
end;
$$;

create or replace function public.admin_team_overview()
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
  return jsonb_build_object(
    'roles', (select coalesce(jsonb_object_agg(r.code, (select count(*) from public.user_roles ur where ur.role_id = r.id)), '{}')
              from public.roles r where r.active),
    'staff', (select count(distinct user_id) from public.user_roles),
    'clients', (select count(*) from public.profiles p join auth.users u on u.id = p.id
                where not coalesce(u.is_anonymous, false)
                  and not exists (select 1 from public.user_roles ur where ur.user_id = p.id)),
    'guests', (select count(*) from auth.users u
               where coalesce(u.is_anonymous, false) and exists (select 1 from public.orders o where o.owner_id = u.id)),
    'suspended', (select count(*) from public.profiles where status = 'suspended'));
end;
$$;
