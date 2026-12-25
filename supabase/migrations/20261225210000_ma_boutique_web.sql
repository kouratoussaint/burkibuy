-- « Ma boutique » sur le Web (maquettes WEB-V-… validées le 25/12/2026 à 19:29).
-- Rien ne change dans les règles : ces fonctions rendent seulement ce que les écrans affichent en plus.
-- Les nouveaux paramètres sont facultatifs : l'application Android appelle les mêmes fonctions comme avant.

-- -----------------------------------------------------------------------------
-- 1. Conditions affichées avant d'ouvrir une boutique, et limites de saisie
-- -----------------------------------------------------------------------------
create or replace function public.marketplace_info()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'open_enabled', private.setting_on('marketplace.open_enabled'),
    'badge_enabled', private.setting_on('marketplace.badge_enabled'),
    'pickup_enabled', private.setting_on('marketplace.pickup_enabled'),
    'reports_enabled', private.setting_on('marketplace.reports_enabled'),
    'commission_rate', (select m.commission_rate from private.marketplace m),
    'payout_min_fcfa', greatest(private.setting_int('payouts.min_amount', 5000), 1),
    'payout_delay_hours', greatest(private.setting_int('payouts.delay_hours', 24), 1),
    'max_photos', greatest(private.setting_int('marketplace.max_photos', 10), 0));
$$;

-- -----------------------------------------------------------------------------
-- 2. Mes articles : adresse sur le site, ventes, options, rangement ; tri au choix
-- -----------------------------------------------------------------------------
drop function public.my_shop_products(text, text, integer, integer);
create function public.my_shop_products(
  p_filter text default 'all', p_search text default null, p_limit integer default 50, p_offset integer default 0, p_sort text default 'recent')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_shop uuid := (select s.id from public.shops s where s.owner_id = auth.uid() and s.status <> 'closed');
  v_search text := nullif(private.fold_text(p_search), '');
begin
  if v_shop is null or not private.owns_shop(v_shop) then
    raise exception 'Vous n''avez pas de boutique.' using errcode = '42501';
  end if;
  if p_filter is null or p_filter not in ('all', 'published', 'draft', 'archived', 'withdrawn', 'low_stock') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  if p_sort is null or p_sort not in ('recent', 'sold', 'stock', 'price_asc') then
    raise exception 'Tri inconnu.' using errcode = '22023';
  end if;
  return (
    with rows as (
      select p.id, p.slug, p.name, p.price_fcfa, p.promo_price_fcfa, p.promo_starts_at, p.promo_ends_at, p.category_id, p.withdrawn_reason,
             p.updated_at, p.hidden_by_shop, p.published_at is not null as was_published, private.product_thumb(p.id) as thumb_path,
             case when p.withdrawn_at is not null then 'withdrawn' else p.status::text end as state,
             coalesce(k.on_hand, 0) - coalesce(k.reserved, 0) as available,
             p.status <> 'archived' and coalesce(k.on_hand, 0) - coalesce(k.reserved, 0) <= coalesce(k.reorder_threshold, 0) as low_stock
      from public.products p left join public.product_stock k on k.product_id = p.id
      where p.shop_id = v_shop),
    sales as (
      select i.product_id, sum(i.quantity)::integer as sold
      from public.order_items i join public.orders o on o.id = i.order_id
      where o.shop_id = v_shop and o.status <> 'cancelled' and i.product_id is not null group by i.product_id)
    select jsonb_build_object(
      'counts', (select jsonb_build_object('all', count(*) filter (where state <> 'archived'), 'published', count(*) filter (where state = 'published'),
                   'draft', count(*) filter (where state = 'draft'), 'archived', count(*) filter (where state = 'archived'),
                   'withdrawn', count(*) filter (where state = 'withdrawn'), 'low_stock', count(*) filter (where low_stock)) from rows),
      'items', (select coalesce(jsonb_agg(to_jsonb(x) || jsonb_build_object(
                    'category', (select c.name from public.categories c where c.id = x.category_id),
                    'sizes', (select count(distinct v.size) from public.product_variants v where v.product_id = x.id and v.archived_at is null),
                    'colors', (select count(distinct lower(v.color_name)) from public.product_variants v where v.product_id = x.id and v.archived_at is null))
                  order by x.rn), '[]') from (
        select r.*, coalesce(s.sold, 0) as sold,
               row_number() over (order by (r.state = 'withdrawn') desc,
                 case when p_sort = 'sold' then coalesce(s.sold, 0) end desc nulls last,
                 case p_sort when 'stock' then r.available when 'price_asc' then coalesce(r.promo_price_fcfa, r.price_fcfa) end nulls last,
                 r.updated_at desc, r.id) as rn
        from rows r left join sales s on s.product_id = r.id
        where case p_filter when 'all' then r.state <> 'archived' when 'low_stock' then r.low_stock else r.state = p_filter end
          and (v_search is null or strpos(private.fold_text(r.name), v_search) > 0)
        order by rn
        limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x)));
end;
$$;

-- -----------------------------------------------------------------------------
-- 3. Commandes : photos, montant des articles, recherche
-- -----------------------------------------------------------------------------
drop function public.my_shop_orders(text, integer, integer);
create function public.my_shop_orders(
  p_filter text default 'all', p_limit integer default 50, p_offset integer default 0, p_search text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_shop uuid := private.my_shop_id();
  v_search text := nullif(private.fold_text(left(p_search, 80)), '');
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  if p_filter is null or p_filter not in ('all', 'to_confirm', 'to_prepare', 'to_deliver', 'done') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(t, n), '{}') from (
                 select private.seller_order_tab(status) as t, count(*) as n from public.orders where shop_id = v_shop group by 1) c),
    'oldest_at', (select min(created_at) from public.orders where shop_id = v_shop and status = 'received'),
    'alert_hours', private.order_late_hours(),
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select o.id, o.number, o.status, private.seller_order_tab(o.status) as tab, o.fulfillment, o.handed_by, o.total_fcfa,
             o.items_total_fcfa as items_fcfa, o.created_at,
             o.address ->> 'city' as city, coalesce(nullif(private.person_name(o.owner_id), ''), 'Client') as customer,
             private.order_paid(o.id) as paid_fcfa,
             (select string_agg(concat_ws(', ', i.product_name, (select string_agg(concat_ws(' ', l.color_name, l.size), ' / ')
                                                                from public.order_item_lines l where l.order_item_id = i.id))
                                || case when i.quantity > 1 then ' × ' || i.quantity else '' end, ' ; ' order by i.position)
              from public.order_items i where i.order_id = o.id) as summary,
             (select coalesce(jsonb_agg(t.path), '[]') from (
                select private.product_thumb(i.product_id) as path from public.order_items i where i.order_id = o.id order by i.position limit 3) t
              where t.path is not null) as thumbs
      from public.orders o
      where o.shop_id = v_shop and (p_filter = 'all' or private.seller_order_tab(o.status) = p_filter)
        and (v_search is null
             or strpos(private.fold_text(o.number), v_search) > 0
             or strpos(private.fold_text(private.person_name(o.owner_id)), v_search) > 0
             or exists (select 1 from public.order_items i where i.order_id = o.id and strpos(private.fold_text(i.product_name), v_search) > 0))
      order by case when private.seller_order_tab(o.status) <> 'done' then o.created_at end, o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$$;

-- -----------------------------------------------------------------------------
-- 4. Mon argent : un mois au choix (le mois en cours et tous les mouvements sinon)
-- -----------------------------------------------------------------------------
create function public.my_shop_month(p_month date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_shop uuid := private.my_shop_id();
  v_from date := date_trunc('month', p_month)::date;
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  if v_from is null then
    raise exception 'Mois inconnu.' using errcode = '22023';
  end if;
  return (
    with l as (select * from public.shop_ledger x where x.shop_id = v_shop
               and private.local_day(x.created_at) >= v_from and private.local_day(x.created_at) < (v_from + interval '1 month')::date)
    select jsonb_build_object(
      'month', (select jsonb_build_object('from', v_from, 'sales_fcfa', coalesce(sum(sales_fcfa), 0), 'delivery_fcfa', coalesce(sum(delivery_fcfa), 0),
                  'commission_fcfa', coalesce(sum(commission_fcfa), 0), 'earnings_fcfa', coalesce(sum(sales_fcfa + delivery_fcfa - commission_fcfa), 0)) from l),
      'movements', (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]') from (
        select l.id, l.kind, l.amount_fcfa, l.cash_fcfa, l.commission_fcfa, l.created_at, l.order_id,
               o.number as order_number, p.number as payout_number,
               case when l.amount_fcfa > 0 and l.available_at > now() then l.available_at end as available_at,
               l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and r.status = 'pending') as held_by_return
        from l left join public.orders o on o.id = l.order_id left join public.shop_payouts p on p.id = l.payout_id
        order by l.id desc limit 500) x)));
end;
$$;

-- -----------------------------------------------------------------------------
-- 5. Droits
-- -----------------------------------------------------------------------------
revoke all on function public.my_shop_products(text, text, integer, integer, text) from public, anon, authenticated;
revoke all on function public.my_shop_orders(text, integer, integer, text) from public, anon, authenticated;
revoke all on function public.my_shop_month(date) from public, anon, authenticated;
grant execute on function public.my_shop_products(text, text, integer, integer, text) to authenticated;
grant execute on function public.my_shop_orders(text, integer, integer, text) to authenticated;
grant execute on function public.my_shop_month(date) to authenticated;
