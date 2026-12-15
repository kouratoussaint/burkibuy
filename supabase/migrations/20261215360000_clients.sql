-- Lot 8.4 : clients (liste, fiche, historique des commandes, suspension effective).
--
-- Un « client » est un compte sans rôle d'équipe. Lecture : customers.read ; statut : customers.manage
-- (set_profile_status existant, déjà journalisé par audit_profiles_status).
--
-- Indicateurs d'un client :
--   commandes         : toutes ses commandes, annulées comprises ;
--   montant commandé  : total des commandes non annulées ;
--   montant encaissé  : encaissements non annulés de ses commandes ;
--   reste à payer     : pour chaque commande non annulée, total moins encaissé (jamais négatif), additionné.

-- -----------------------------------------------------------------------------
-- 1. Un compte suspendu ne commande plus et ne publie plus d'avis
-- -----------------------------------------------------------------------------
create or replace function private.ensure_active_account()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (to_jsonb(new) ->> tg_argv[0])::uuid;  -- colonne du compte, passée par le déclencheur
begin
  if exists (select 1 from public.profiles where id = v_user and status = 'suspended') then
    raise exception 'Votre compte est suspendu. Contactez la boutique.' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function private.ensure_active_account() from public, anon, authenticated;

create trigger orders_active_account before insert on public.orders
  for each row execute function private.ensure_active_account('owner_id');
create trigger product_reviews_active_account before insert or update on public.product_reviews
  for each row execute function private.ensure_active_account('user_id');

-- -----------------------------------------------------------------------------
-- 2. Indicateurs par client
-- -----------------------------------------------------------------------------
create or replace function private.customer_stats(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with o as (
    select o.id, o.status, o.total_fcfa, o.created_at,
           coalesce((select sum(p.amount_fcfa) from public.payments p
                     where p.order_id = o.id and p.voided_at is null), 0)::integer as paid
    from public.orders o where o.owner_id = p_user_id
  )
  select jsonb_build_object(
    'orders_count', count(*),
    'cancelled_count', count(*) filter (where status = 'cancelled'),
    'ordered_fcfa', coalesce(sum(total_fcfa) filter (where status <> 'cancelled'), 0),
    'paid_fcfa', coalesce(sum(paid), 0),
    'balance_fcfa', coalesce(sum(greatest(total_fcfa - paid, 0)) filter (where status <> 'cancelled'), 0),
    'last_order_at', max(created_at))
  from o;
$$;
revoke all on function private.customer_stats(uuid) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 3. Liste des clients
-- -----------------------------------------------------------------------------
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
           private.customer_stats(p.id) as stats
    from public.profiles p
    join auth.users u on u.id = p.id
    where not exists (select 1 from public.user_roles ur where ur.user_id = p.id)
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
      'whatsapp', whatsapp_e164, 'status', status, 'created_at', created_at) || stats
      order by rn), '[]'))
  into v_result
  from (select s.*, row_number() over () as rn from sorted s) x;
  return v_result;
end;
$$;
revoke all on function public.admin_list_customers(text, text, integer, integer) from public, anon;
grant execute on function public.admin_list_customers(text, text, integer, integer) to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Fiche client
-- -----------------------------------------------------------------------------
create or replace function public.admin_get_customer(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_profile public.profiles;
  v_email text;
  v_staff boolean;
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_profile from public.profiles where id = p_user_id;
  if not found then
    raise exception 'Client introuvable.' using errcode = 'P0002';
  end if;
  select email::text into v_email from auth.users where id = p_user_id;
  v_staff := exists (select 1 from public.user_roles where user_id = p_user_id);

  return jsonb_build_object(
    'id', v_profile.id,
    'first_name', v_profile.first_name,
    'last_name', v_profile.last_name,
    'name', nullif(trim(concat_ws(' ', v_profile.first_name, v_profile.last_name)), ''),
    'email', v_email,
    'whatsapp', v_profile.whatsapp_e164,
    'status', v_profile.status,
    'created_at', v_profile.created_at,
    'profile_completed', v_profile.profile_completed_at is not null,
    'is_staff', v_staff,
    'stats', private.customer_stats(p_user_id),
    'reviews_count', (select count(*) from public.product_reviews where user_id = p_user_id),
    'addresses', (select coalesce(jsonb_agg(jsonb_build_object(
                    'id', a.id, 'label', a.label, 'city', a.city, 'district', a.district, 'sector', a.sector,
                    'landmark', a.landmark, 'phone', a.phone, 'is_default', a.is_default)
                    order by a.is_default desc, a.created_at), '[]')
                  from public.addresses a where a.user_id = p_user_id),
    'orders', (select coalesce(jsonb_agg(jsonb_build_object(
                 'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
                 'total_fcfa', o.total_fcfa, 'created_at', o.created_at,
                 'paid_fcfa', private.order_paid(o.id),
                 'articles', (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id))
                 order by o.created_at desc), '[]')
               from public.orders o where o.owner_id = p_user_id),
    'can_manage', private.has_permission('customers.manage') and p_user_id <> auth.uid()
                  and (not v_staff or private.has_permission('users.manage'))
  );
end;
$$;
revoke all on function public.admin_get_customer(uuid) from public, anon;
grant execute on function public.admin_get_customer(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 5. Fiche commande : identifiant du client (lien vers sa fiche)
-- -----------------------------------------------------------------------------
create or replace function public.admin_get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_order from public.orders where id = p_order_id;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return public.get_order(p_order_id) || jsonb_build_object(
    'customer', (select jsonb_build_object('id', p.id, 'name', nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''),
                                           'whatsapp', p.whatsapp_e164, 'email', u.email)
                 from public.profiles p join auth.users u on u.id = p.id where p.id = v_order.owner_id),
    'notes', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'created_at', n.created_at,
                'author', nullif(trim(concat_ws(' ', a.first_name, a.last_name)), '')) order by n.created_at), '[]')
              from public.order_notes n left join public.profiles a on a.id = n.author_id
              where n.order_id = p_order_id),
    'transitions', private.available_transitions(v_order),
    'can_decide_changes', private.has_permission('orders.manage'),
    'delivery', case when v_order.fulfillment = 'delivery' then jsonb_build_object(
      'courier_id', v_order.courier_id,
      'courier_name', private.person_name(v_order.courier_id),
      'date', v_order.delivery_date,
      'can_assign', private.has_permission('orders.manage'),
      'couriers', (select coalesce(jsonb_agg(jsonb_build_object('id', c, 'name', private.person_name(c))
                                             order by private.person_name(c)), '[]')
                   from private.users_with_permission('deliveries.manage') c)) end,
    'updated_at', v_order.updated_at
  );
end;
$$;
