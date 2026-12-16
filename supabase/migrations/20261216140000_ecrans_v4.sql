-- Écrans v4 (maquettes validées le 16/12/2026) : stock par produit, fiche client enrichie.

-- 1. Stock : plusieurs variantes réglées en une seule transaction (tout passe ou rien).
--    p_items : [{"variant_id": "…", "mode": "add" | "set", "quantity": 10}, …]
--    « add » = entrée de stock (journal « receipt ») ; « set » = inventaire (journal « adjustment »).
create or replace function public.stock_apply_many(p_items jsonb, p_note text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item jsonb;
  v_count integer := 0;
  v_mode text;
  v_qty integer;
  v_variant uuid;
begin
  if not private.has_permission('stock.manage') then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Aucune variante à régler.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_items) > 200 then
    raise exception 'Trop de variantes en une fois (200 au plus).' using errcode = '22023';
  end if;
  for v_item in select * from jsonb_array_elements(p_items) loop
    v_variant := (v_item ->> 'variant_id')::uuid;
    v_mode := v_item ->> 'mode';
    v_qty := (v_item ->> 'quantity')::integer;
    if v_mode = 'add' then
      if v_qty <> 0 then
        perform public.stock_receive(v_variant, v_qty, coalesce(p_note, 'Réception'));
        v_count := v_count + 1;
      end if;
    elsif v_mode = 'set' then
      if v_qty is distinct from (select on_hand from public.stock_levels where variant_id = v_variant) then
        perform public.stock_count(v_variant, v_qty, coalesce(p_note, 'Inventaire'));
        v_count := v_count + 1;
      end if;
    else
      raise exception 'Mode inconnu : %.', v_mode using errcode = '22023';
    end if;
  end loop;
  return v_count;
end;
$$;
revoke all on function public.stock_apply_many(jsonb, text) from public, anon;
grant execute on function public.stock_apply_many(jsonb, text) to authenticated;

-- 2. Fiche client v4 : profil calculé sur les commandes réelles (rien d'inventé), vignettes des commandes,
--    derniers avis, invité ou compte, dernière connexion.
create or replace function private.customer_insights(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with o as (select * from public.orders where owner_id = p_user_id and status <> 'cancelled')
  select jsonb_build_object(
    'avg_basket_fcfa', (select round(avg(total_fcfa))::integer from o),
    'preferred_payment', (select p.method::text from public.payments p join o on o.id = p.order_id
                          where p.voided_at is null group by p.method order by count(*) desc, max(p.received_at) desc limit 1),
    'sizes', (select coalesce(jsonb_agg(s order by n desc, s), '[]') from (
                select l.size as s, sum(l.quantity) as n from public.order_item_lines l
                join public.order_items i on i.id = l.order_item_id join o on o.id = i.order_id
                where l.size is not null group by l.size order by n desc limit 4) x),
    'top_category', (select c.name from public.order_items i join o on o.id = i.order_id
                     join public.products p on p.id = i.product_id join public.categories c on c.id = p.category_id
                     group by c.name order by sum(i.quantity) desc limit 1),
    'loyal', (select count(*) >= 2 from o)
  );
$$;
revoke all on function private.customer_insights(uuid) from public, anon, authenticated;

create or replace function public.admin_get_customer(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_profile public.profiles;
  v_user auth.users;
  v_staff boolean;
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_profile from public.profiles where id = p_user_id;
  if not found then
    raise exception 'Client introuvable.' using errcode = 'P0002';
  end if;
  select * into v_user from auth.users where id = p_user_id;
  v_staff := exists (select 1 from public.user_roles where user_id = p_user_id);

  return jsonb_build_object(
    'id', v_profile.id,
    'first_name', v_profile.first_name,
    'last_name', v_profile.last_name,
    'name', nullif(trim(concat_ws(' ', v_profile.first_name, v_profile.last_name)), ''),
    'email', v_user.email::text,
    'whatsapp', v_profile.whatsapp_e164,
    'status', v_profile.status,
    'created_at', v_profile.created_at,
    'last_seen_at', v_user.last_sign_in_at,
    'is_guest', coalesce(v_user.is_anonymous, false),
    'profile_completed', v_profile.profile_completed_at is not null,
    'is_staff', v_staff,
    'stats', private.customer_stats(p_user_id),
    'insights', private.customer_insights(p_user_id),
    'reviews_count', (select count(*) from public.product_reviews where user_id = p_user_id),
    'reviews', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                  select rv.rating, rv.comment, rv.created_at, rv.status, p.name as product_name
                  from public.product_reviews rv join public.products p on p.id = rv.product_id
                  where rv.user_id = p_user_id order by rv.created_at desc limit 5) r),
    'addresses', (select coalesce(jsonb_agg(jsonb_build_object(
                    'id', a.id, 'label', a.label, 'city', a.city, 'district', a.district, 'sector', a.sector,
                    'landmark', a.landmark, 'phone', a.phone, 'is_default', a.is_default)
                    order by a.is_default desc, a.created_at), '[]')
                  from public.addresses a where a.user_id = p_user_id),
    'orders', (select coalesce(jsonb_agg(jsonb_build_object(
                 'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
                 'total_fcfa', o.total_fcfa, 'created_at', o.created_at,
                 'paid_fcfa', private.order_paid(o.id),
                 'articles', (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id),
                 'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                              select private.product_thumb(i.product_id) as path from public.order_items i
                              where i.order_id = o.id order by i.position limit 3) t where t.path is not null))
                 order by o.created_at desc), '[]')
               from public.orders o where o.owner_id = p_user_id),
    'can_manage', private.has_permission('customers.manage') and p_user_id <> auth.uid()
                  and (not v_staff or private.has_permission('users.manage'))
  );
end;
$$;
revoke all on function public.admin_get_customer(uuid) from public, anon;
grant execute on function public.admin_get_customer(uuid) to authenticated;

-- 3. Avis v4 : chiffres de la carte de statistiques ; chaque avis porte le résumé de son client et de sa
--    commande (zone qui s'ouvre au toucher). Contact du client seulement avec customers.read.
create or replace function public.admin_review_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select jsonb_build_object(
    'total', count(*),
    'average', round(avg(rating)::numeric, 1),
    'visible', count(*) filter (where status = 'visible'),
    'hidden', count(*) filter (where status = 'hidden'),
    'week', count(*) filter (where created_at >= now() - interval '7 days'),
    'low', count(*) filter (where rating <= 2),
    'by_rating', jsonb_build_object('1', count(*) filter (where rating = 1), '2', count(*) filter (where rating = 2),
                                    '3', count(*) filter (where rating = 3), '4', count(*) filter (where rating = 4),
                                    '5', count(*) filter (where rating = 5)))
    from public.product_reviews);
end;
$$;
revoke all on function public.admin_review_stats() from public, anon;
grant execute on function public.admin_review_stats() to authenticated;

create or replace function public.admin_list_reviews(p_status text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_contact boolean := private.has_permission('customers.read');
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select r.id, r.rating, r.comment, r.status, r.hidden_reason, r.created_at, r.product_id,
           p.name as product_name, private.review_author(r.user_id) as author, o.number as order_number,
           private.product_thumb(r.product_id) as thumb,
           jsonb_build_object(
             'id', r.user_id,
             'name', private.person_name(r.user_id),
             'since', pr.created_at,
             'city', (select a.city from public.addresses a where a.user_id = r.user_id order by a.is_default desc limit 1),
             'whatsapp', case when v_contact then pr.whatsapp_e164 end,
             'can_open', v_contact,
             'stats', private.customer_stats(r.user_id),
             'reviews_count', (select count(*) from public.product_reviews x where x.user_id = r.user_id)) as customer,
           jsonb_build_object(
             'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
             'created_at', o.created_at, 'total_fcfa', o.total_fcfa, 'city', o.address ->> 'city',
             'paid_fcfa', private.order_paid(o.id),
             'pay_method', (select pa.method::text from public.payments pa where pa.order_id = o.id and pa.voided_at is null
                            order by pa.received_at desc limit 1),
             'articles', (select coalesce(sum(q.quantity), 0) from public.order_items q where q.order_id = o.id),
             'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                          select private.product_thumb(q.product_id) as path from public.order_items q
                          where q.order_id = o.id order by q.position limit 3) t where t.path is not null),
             'can_open', private.has_permission('orders.read')) as "order"
    from public.product_reviews r
    join public.products p on p.id = r.product_id
    join public.order_items i on i.id = r.order_item_id
    join public.orders o on o.id = i.order_id
    left join public.profiles pr on pr.id = r.user_id
    where p_status is null or r.status = p_status
    order by r.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x);
end;
$$;
revoke all on function public.admin_list_reviews(text, integer, integer) from public, anon;
grant execute on function public.admin_list_reviews(text, integer, integer) to authenticated;

-- 4. Équipe et rôles v4 : dernière connexion, invités, filtre « suspendus », compteurs par rôle.
drop function if exists public.admin_list_users(text, boolean, integer, integer);
create function public.admin_list_users(
  p_search text default null,
  p_staff_only boolean default false,
  p_limit integer default 25,
  p_offset integer default 0,
  p_filter text default null  -- 'clients' (sans rôle, invités exclus) ou 'suspended'
)
returns table (
  user_id         uuid,
  email           text,
  first_name      text,
  last_name       text,
  whatsapp_e164   text,
  status          public.profile_status,
  roles           text[],
  created_at      timestamptz,
  last_sign_in_at timestamptz,
  is_anonymous    boolean,
  total_count     bigint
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
        p.created_at,
        u.last_sign_in_at,
        coalesce(u.is_anonymous, false) as is_anonymous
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
    where (not p_staff_only or cardinality(b.roles) > 0)
      and (p_filter is distinct from 'suspended' or b.status = 'suspended')
      and (p_filter is distinct from 'clients' or (cardinality(b.roles) = 0 and not b.is_anonymous))
      -- Invités sans commande (chaque ouverture de l'application sans compte) : non listés.
      and (not b.is_anonymous or exists (select 1 from public.orders o where o.owner_id = b.user_id))
    order by cardinality(b.roles) > 0 desc, b.created_at desc
    limit least(greatest(coalesce(p_limit, 25), 1), 100)
    offset greatest(coalesce(p_offset, 0), 0);
end;
$$;
revoke all on function public.admin_list_users(text, boolean, integer, integer, text) from public, anon;
grant execute on function public.admin_list_users(text, boolean, integer, integer, text) to authenticated;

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
    'guests', (select count(*) from auth.users u where coalesce(u.is_anonymous, false)),
    'suspended', (select count(*) from public.profiles where status = 'suspended'));
end;
$$;
revoke all on function public.admin_team_overview() from public, anon;
grant execute on function public.admin_team_overview() to authenticated;

-- 5. « Mes commandes » v4 : vignettes, payé, capture en attente, ville, avis déjà laissés.
create or replace function public.my_orders(p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, o.created_at, o.is_sample_pricing,
           o.address ->> 'city' as city,
           (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
           private.order_paid(o.id) as paid_fcfa,
           exists (select 1 from public.payment_proofs pf where pf.order_id = o.id and pf.status = 'pending') as proof_pending,
           not exists (select 1 from public.order_items i where i.order_id = o.id
                       and not exists (select 1 from public.product_reviews r where r.order_item_id = i.id)) as reviewed,
           (select coalesce(jsonb_agg(t.path), '[]') from (
              select private.product_thumb(i.product_id) as path from public.order_items i
              where i.order_id = o.id order by i.position limit 3) t where t.path is not null) as thumbs
    from public.orders o
    where o.owner_id = auth.uid()
    order by o.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 100)) x);
end;
$$;
revoke all on function public.my_orders(integer) from public, anon;
grant execute on function public.my_orders(integer) to authenticated;
