-- Lot 2 (B100, maquettes L2-1 à L2-10 validées le 30/12/2026) : listes de la console et de l'application.
-- Articles de toutes les boutiques en une liste triable, suppression en groupe (un article qui a un historique
-- est archivé), dates des commandes, boutique des avis, filtre des clients.

-- -----------------------------------------------------------------------------
-- 1. Articles : suppression en groupe
-- -----------------------------------------------------------------------------
-- Vendu (même dans une commande annulée) ou acheté à un fournisseur : l'article ne s'efface pas.
create or replace function private.product_has_history(p_id uuid)
returns boolean
language sql
stable security definer
set search_path to ''
as $$
  select exists (select 1 from public.order_items i where i.product_id = p_id)
      or exists (select 1 from public.order_item_lines l join public.product_variants v on v.id = l.variant_id where v.product_id = p_id)
      or exists (select 1 from public.order_item_costs c where c.product_id = p_id)
      or exists (select 1 from public.stock_receipts r where r.product_id = p_id);
$$;

CREATE OR REPLACE FUNCTION public.admin_bulk_products(p_ids uuid[], p_action text, p_category_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_done integer := 0;
  v_archived integer := 0;
  v_skipped text[] := '{}';
  r public.products;
  v_new uuid;
  v_slug text;
  v_n integer;
begin
  if not private.has_permission('catalog.manage') and not exists (select private.my_shop_ids()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_ids is null or cardinality(p_ids) = 0 then
    raise exception 'Sélectionnez au moins un article.' using errcode = '22023';
  end if;
  if cardinality(p_ids) > 200 then
    raise exception 'Au plus 200 articles à la fois.' using errcode = '22023';
  end if;
  if exists (select 1 from public.products p where p.id = any(p_ids) and not private.can_edit_product(p.id)) then
    raise exception 'Un article choisi n''est pas à vous.' using errcode = '42501';
  end if;
  if p_action not in ('publish', 'draft', 'archive', 'category', 'duplicate', 'restore', 'delete') then
    raise exception 'Action inconnue.' using errcode = '22023';
  end if;
  if p_action = 'category' and p_category_id is not null
     and not exists (select 1 from public.categories where id = p_category_id) then
    raise exception 'Catégorie introuvable.' using errcode = 'P0002';
  end if;

  for r in select * from public.products where id = any(p_ids) order by name for update loop
    case p_action
      when 'publish' then
        if r.withdrawn_at is not null then
          v_skipped := v_skipped || r.name;
        elsif r.category_id is null then
          -- Lot C3 : pas de publication sans catégorie.
          v_skipped := v_skipped || r.name;
        elsif r.price_fcfa is null and not exists (select 1 from public.product_variants v
                                                where v.product_id = r.id and v.price_fcfa is not null) then
          v_skipped := v_skipped || r.name;
        elsif r.status <> 'published' then
          update public.products set status = 'published' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'draft' then
        if r.status <> 'draft' then
          update public.products set status = 'draft' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'archive' then
        if r.status <> 'archived' then
          update public.products set status = 'archived' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'restore' then
        if r.status = 'archived' then
          update public.products set status = 'draft' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'delete' then
        if r.withdrawn_at is not null and not private.has_permission('catalog.manage') then
          -- Un article retiré par BurkiBuy reste consultable : son vendeur ne l'efface pas.
          v_skipped := v_skipped || r.name;
        elsif private.product_has_history(r.id) then
          if r.status <> 'archived' then
            update public.products set status = 'archived' where id = r.id;
          end if;
          v_archived := v_archived + 1;
        else
          delete from public.products where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'category' then
        if r.category_id is distinct from p_category_id then
          update public.products set category_id = p_category_id where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'duplicate' then
        -- Un article retiré par BurkiBuy ne se recopie pas.
        if r.withdrawn_at is not null then
          v_skipped := v_skipped || r.name;
          continue;
        end if;
        v_n := 1;
        loop
          v_slug := left(r.slug, 70) || '-copie' || case when v_n > 1 then '-' || v_n else '' end;
          exit when not exists (select 1 from public.products where slug = v_slug);
          v_n := v_n + 1;
        end loop;
        insert into public.products (category_id, slug, name, description, product_kind, position, status, price_fcfa,
                                     promo_price_fcfa, promo_starts_at, promo_ends_at, is_test, shop_id)
        values (r.category_id, v_slug, left('Copie de ' || r.name, 120), r.description, r.product_kind, r.position,
                'draft', r.price_fcfa, r.promo_price_fcfa, r.promo_starts_at, r.promo_ends_at, r.is_test, r.shop_id)
        returning id into v_new;
        insert into public.product_variants (product_id, sku, size, color_name, color_hex, material, availability,
                                             position, price_fcfa, promo_price_fcfa)
        select v_new, v.sku || '-C' || upper(substr(replace(v_new::text, '-', ''), 1, 6)), v.size, v.color_name,
               v.color_hex, v.material, v.availability, v.position, v.price_fcfa, v.promo_price_fcfa
        from public.product_variants v
        where v.product_id = r.id and v.archived_at is null;
        v_done := v_done + 1;
    end case;
  end loop;
  return jsonb_build_object('done', v_done, 'skipped', to_jsonb(v_skipped))
    || case when p_action = 'delete' then jsonb_build_object('archived', v_archived) else '{}'::jsonb end;
end;
$function$;

-- Ce qui se passera avant de confirmer : effacés, archivés, laissés.
create or replace function public.products_delete_preview(p_ids uuid[])
returns jsonb
language plpgsql
stable security definer
set search_path to ''
as $$
begin
  if exists (select 1 from public.products p where p.id = any(p_ids) and not private.can_edit_product(p.id)) then
    raise exception 'Un article choisi n''est pas à vous.' using errcode = '42501';
  end if;
  return (select jsonb_build_object('deleted', count(*) filter (where not kept and not history),
                                    'archived', count(*) filter (where not kept and history), 'kept', count(*) filter (where kept))
          from (select p.withdrawn_at is not null and not private.has_permission('catalog.manage') as kept,
                       private.product_has_history(p.id) as history
                from public.products p where p.id = any(p_ids)) x);
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. Articles de toutes les boutiques
-- -----------------------------------------------------------------------------
create or replace function public.admin_list_products(p_search text default null, p_status text default 'all', p_shop_ids uuid[] default null,
  p_category_ids uuid[] default null, p_sort text default 'recent', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable security definer
set search_path to ''
as $$
declare
  v_search text := nullif(private.fold_text(p_search), '');
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if coalesce(p_status, 'all') not in ('all', 'published', 'draft', 'archived', 'no_category', 'out') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  if coalesce(p_sort, 'recent') not in ('recent', 'name', 'price_asc', 'price_desc', 'stock') then
    raise exception 'Tri inconnu.' using errcode = '22023';
  end if;
  return (
    with rows as materialized (
      select p.id, p.name, p.status, p.category_id, p.shop_id, p.updated_at, p.slug, p.price_fcfa, p.withdrawn_at is not null as withdrawn,
             case when coalesce(p.promo_starts_at, now()) <= now() and coalesce(p.promo_ends_at, 'infinity') > now() then p.promo_price_fcfa end as promo_price_fcfa,
             s.name as shop_name, s.is_platform, c.name as category,
             coalesce(k.on_hand, 0) - coalesce(k.reserved, 0) as available,
             p.status <> 'archived' and coalesce(k.on_hand, 0) - coalesce(k.reserved, 0) <= 0 as out_of_stock,
             p.is_test or private.staff_edits_shop(p.shop_id) or private.owns_shop(p.shop_id) as can_edit
      from public.products p
      join public.shops s on s.id = p.shop_id
      left join public.categories c on c.id = p.category_id
      left join public.product_stock k on k.product_id = p.id
      where (p_shop_ids is null or p.shop_id = any(p_shop_ids))
        and (p_category_ids is null or p.category_id = any(p_category_ids) or c.parent_id = any(p_category_ids))
        and (v_search is null or strpos(private.fold_text(p.name), v_search) > 0)),
    kept as (
      select * from rows r
      where case coalesce(p_status, 'all') when 'all' then r.status <> 'archived' when 'out' then r.out_of_stock
                 when 'no_category' then r.category_id is null and r.status <> 'archived' else r.status::text = p_status end)
    select jsonb_build_object(
      'total', (select count(*) from kept),
      'counts', (select jsonb_build_object('all', count(*) filter (where status <> 'archived'), 'published', count(*) filter (where status = 'published'),
                   'draft', count(*) filter (where status = 'draft'), 'out', count(*) filter (where out_of_stock),
                   'no_category', count(*) filter (where category_id is null and status <> 'archived'),
                   'archived', count(*) filter (where status = 'archived')) from rows),
      'shops', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'products', n) order by s.is_platform desc, s.name), '[]')
                from (select p.shop_id, count(*) as n from public.products p where p.status <> 'archived' group by p.shop_id) q
                join public.shops s on s.id = q.shop_id),
      'items', (select coalesce(jsonb_agg(to_jsonb(x) || jsonb_build_object(
                    'thumb', private.product_thumb(x.id),
                    'sizes', (select count(distinct v.size) from public.product_variants v where v.product_id = x.id and v.archived_at is null),
                    'colors', (select count(distinct lower(v.color_name)) from public.product_variants v where v.product_id = x.id and v.archived_at is null))
                  order by x.rn), '[]')
                from (select r.*, row_number() over (order by
                          case when p_sort = 'name' then private.fold_text(r.name) end,
                          case when p_sort = 'price_asc' then r.price_fcfa end nulls last,
                          case when p_sort = 'price_desc' then r.price_fcfa end desc nulls last,
                          case when p_sort = 'stock' then r.available end nulls last,
                          r.updated_at desc, r.id) as rn
                      from kept r order by rn
                      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x)));
end;
$$;

-- -----------------------------------------------------------------------------
-- 3. Commandes : dates et boutique
-- -----------------------------------------------------------------------------
drop function public.admin_list_orders(public.order_status, text, integer, integer, uuid, boolean);
CREATE OR REPLACE FUNCTION public.admin_list_orders(p_status order_status DEFAULT NULL::order_status, p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_shop_id uuid DEFAULT NULL::uuid, p_late boolean DEFAULT false, p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_search text := nullif(trim(coalesce(p_search, '')), '');
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(status, n), '{}')
               from (select status, count(*) as n from public.orders where p_shop_id is null or shop_id = p_shop_id group by status) c),
    'late', (select count(*) from public.orders o where private.order_is_late(o) and (p_shop_id is null or o.shop_id = p_shop_id)),
    'awaiting', (select count(*) from public.orders o where o.released_at is null and o.status <> 'cancelled'
                 and (p_shop_id is null or o.shop_id = p_shop_id)),
    'items', (select coalesce(jsonb_agg(row_to_json(x)::jsonb order by x.created_at desc), '[]') from (
      select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, private.order_due(o.id) as due_fcfa, o.created_at, o.is_sample_pricing,
             o.released_at is null and o.status <> 'cancelled' as awaiting_payment,
             nullif(trim(concat_ws(' ', p.last_name, p.first_name)), '') as customer_name,
             (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
             exists (select 1 from public.change_requests r where r.order_id = o.id and r.status = 'pending')
               as pending_change,
             o.address ->> 'city' as city, o.handed_by, o.part, o.parts, coalesce(o.group_number, o.number) as group_number,
             (select s.name from public.shops s where s.id = o.shop_id and not s.is_platform) as shop_name, o.shop_id, o.contact_phone as phone,
             (select s.logo_path from public.shops s where s.id = o.shop_id) as shop_logo, private.order_is_late(o) as late,
             (select coalesce(jsonb_agg(t.path), '[]') from (
                select private.product_thumb(i.product_id) as path from public.order_items i
                where i.order_id = o.id and i.product_id is not null order by i.position limit 3) t
              where t.path is not null) as thumbs,
             (select coalesce(sum(pa.amount_fcfa), 0) from public.payments pa
              where pa.order_id = o.id and pa.voided_at is null) as paid_fcfa,
             coalesce(
               (select pf.method::text from public.payment_proofs pf
                where pf.order_id = o.id and pf.status <> 'rejected' order by pf.created_at desc limit 1),
               (select pa.method::text from public.payments pa
                where pa.order_id = o.id and pa.voided_at is null order by pa.received_at desc limit 1)
             ) as pay_method,
             exists (select 1 from public.payment_proofs pf where pf.order_id = o.id and pf.status = 'pending')
               as proof_pending
      from public.orders o left join public.profiles p on p.id = o.owner_id
      where (p_status is null or o.status = p_status)
        and (p_shop_id is null or o.shop_id = p_shop_id)
        and (p_from is null or o.created_at >= p_from::timestamp at time zone 'Africa/Ouagadougou')
        and (p_to is null or o.created_at < (p_to + 1)::timestamp at time zone 'Africa/Ouagadougou')
        and (not coalesce(p_late, false) or private.order_is_late(o))
        and (v_search is null or o.number ilike '%' || v_search || '%'
             or concat_ws(' ', p.last_name, p.first_name) ilike '%' || v_search || '%'
             or o.contact_phone like '%' || regexp_replace(v_search, '\s', '', 'g') || '%')
      order by o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)
    ) x)
  );
end;
$function$;

-- -----------------------------------------------------------------------------
-- 4. Avis : boutique de l'article
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_list_reviews(p_status text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_contact boolean := private.has_permission('customers.read');
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select r.id, r.rating, r.comment, r.status, r.hidden_reason, r.created_at, r.product_id, r.anonymous,
           r.reply, r.replied_at, private.reply_author(r) as reply_by,
           (select coalesce(jsonb_agg(jsonb_build_object('id', ph.id, 'path', ph.path, 'status', ph.status,
                                                         'hidden_reason', ph.hidden_reason) order by ph.position), '[]')
              from public.review_photos ph where ph.review_id = r.id) as photos,
           p.name as product_name, (select jsonb_build_object('id', s.id, 'name', s.name, 'logo_path', s.logo_path)
              from public.shops s where s.id = p.shop_id) as shop, private.review_author(r.user_id) as author, o.number as order_number,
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
             'created_at', o.created_at, 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'city', o.address ->> 'city',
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
    where p_status is null
       or (p_status in ('visible', 'hidden') and r.status = p_status)
       or (p_status = 'unanswered' and r.reply is null and r.status = 'visible')
       or (p_status = 'answered' and r.reply is not null)
       or (p_status = 'photos' and exists (select 1 from public.review_photos ph where ph.review_id = r.id))
    order by r.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x);
end;
$function$;

-- -----------------------------------------------------------------------------
-- 5. Clients : filtre
-- -----------------------------------------------------------------------------
drop function public.admin_list_customers(text, text, integer, integer);
CREATE OR REPLACE FUNCTION public.admin_list_customers(p_search text DEFAULT NULL::text, p_sort text DEFAULT 'recent'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_filter text DEFAULT 'all'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

  if coalesce(p_filter, 'all') not in ('all', 'owing', 'suspended', 'buyers') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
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
           or concat_ws(' ', p.last_name, p.first_name) ilike '%' || v_search || '%'
           or concat_ws(' ', p.last_name, p.first_name) ilike '%' || v_search || '%'
           or coalesce(p.whatsapp_e164, '') ilike '%' || replace(v_search, ' ', '') || '%'
           or exists (select 1 from public.orders o where o.owner_id = p.id and o.number ilike '%' || v_search || '%'))
  ), sorted as (
    select b.*, count(*) over () as total
    from base b
    where case coalesce(p_filter, 'all')
            when 'owing' then (b.stats ->> 'balance_fcfa')::integer > 0
            when 'suspended' then b.status = 'suspended'
            when 'buyers' then (b.stats ->> 'orders_count')::integer > 0
            else true end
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
      'id', id, 'name', nullif(trim(concat_ws(' ', last_name, first_name)), ''), 'email', email,
      'whatsapp', whatsapp_e164, 'status', status, 'created_at', created_at, 'is_guest', is_guest) || stats
      order by rn), '[]'))
  into v_result
  from (select s.*, row_number() over () as rn from sorted s) x;
  return v_result;
end;
$function$;

-- -----------------------------------------------------------------------------
-- 6. Droits
-- -----------------------------------------------------------------------------
do $$
declare
  f record;
begin
  for f in (select p.oid::regprocedure::text as sig, n.nspname as ns from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where (n.nspname = 'private' and p.proname = 'product_has_history')
               or (n.nspname = 'public' and p.proname in ('admin_bulk_products', 'products_delete_preview', 'admin_list_products', 'admin_list_orders',
                                                          'admin_list_reviews', 'admin_list_customers'))) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.ns = 'public' then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end;
$$;
