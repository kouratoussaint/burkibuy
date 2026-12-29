-- =============================================================================
-- Lot C4 de l'audit des consoles : statistiques (maquettes C4 validées le 29/12/2026 à 21:36).
--  * Statistiques › Place de marché : ventes de toutes les boutiques, commission, argent, boutiques actives, meilleures
--    et à surveiller (annulations, retards, signalements), qualité du service, paiement (admin_marketplace_stats).
--  * « Bénéfice » devient « Gain de BurkiBuy » : commission des vendeurs + marge de la boutique BurkiBuy − dépenses.
--  * Graphique par jour du tableau de bord : l'encaissé compte aussi les espèces reçues par les vendeurs.
-- =============================================================================

-- Tableau de bord : encaissé par jour, BurkiBuy et vendeurs.
CREATE OR REPLACE FUNCTION public.admin_dashboard(p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_today date := private.local_day(now());
  v_to date := coalesce(p_to, v_today);
  v_from date := coalesce(p_from, coalesce(p_to, v_today) - 6);
  v_finance boolean := private.has_permission('stats.finance');
  v_stock boolean := private.has_permission('stock.read');
  v_result jsonb;
begin
  if not (private.has_permission('stats.read') or private.has_permission('orders.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_from > v_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if v_to - v_from > 365 then
    raise exception 'Choisissez une période d''un an au plus.' using errcode = '22023';
  end if;

  with period_orders as (
    select o.id, o.status, o.total_fcfa, o.owner_id, private.local_day(o.created_at) as day
    from public.orders o
    where private.local_day(o.created_at) between v_from and v_to
  ), period_payments as (
    select p.amount_fcfa, private.local_day(p.received_at) as day
    from public.payments p
    where p.voided_at is null and p.collected_by = 'platform' and private.local_day(p.received_at) between v_from and v_to
  ), day_payments as (
    -- Lot C4 : le graphique par jour compte tout l'encaissé (BurkiBuy et vendeurs), comme les statistiques.
    select p.amount_fcfa, private.local_day(p.received_at) as day
    from public.payments p
    where p.voided_at is null and private.local_day(p.received_at) between v_from and v_to
  ), open_orders as (
    select o.status, greatest(o.total_fcfa - private.order_paid(o.id), 0) as balance, o.released_at is not null as released
    from public.orders o
    where o.status <> 'cancelled'
  ), tops as (
    select i.product_id, max(i.product_name) as name, sum(i.quantity)::integer as quantity,
           sum(i.total_fcfa)::integer as amount
    from public.order_items i
    join period_orders po on po.id = i.order_id and po.status <> 'cancelled'
    group by i.product_id
    order by 3 desc, 4 desc, 2
    limit 5
  ), alerts as (
    select l.product_name, null::text as sku, null::text as size, null::text as color_name, l.available, l.threshold
    from private.platform_low_stock() l
  )
  select jsonb_build_object(
    'from', v_from,
    'to', v_to,
    'can_finance', v_finance,
    'can_stock', v_stock,
    'orders', (select jsonb_build_object(
                 'placed', count(*),
                 'cancelled', count(*) filter (where status = 'cancelled'),
                 'handed_over', count(*) filter (where status in ('delivered', 'collected', 'closed')),
                 'by_status', coalesce((select jsonb_object_agg(status, n) from (
                     select status, count(*) as n from period_orders group by status) s), '{}'))
               from period_orders),
    'to_handle', (select jsonb_build_object(
                    'to_confirm', count(*) filter (where status = 'received'),
                    'to_prepare', count(*) filter (where status in ('approved', 'production_preparation')),
                    'ready_for_pickup', count(*) filter (where status = 'ready_for_pickup'),
                    'out_for_delivery', count(*) filter (where status = 'out_for_delivery'),
                    'delivery_failed', count(*) filter (where status = 'delivery_failed'))
                  from public.orders),
    'finance', case when v_finance then jsonb_build_object(
      'ordered_fcfa', (select coalesce(sum(total_fcfa), 0) from period_orders where status <> 'cancelled'),
      'cashed_fcfa', (select coalesce(sum(amount_fcfa), 0) from period_payments),
      'average_basket_fcfa', (select coalesce(round(avg(total_fcfa)), 0) from period_orders where status <> 'cancelled'),
      'outstanding_fcfa', (select coalesce(sum(balance), 0) from open_orders),
      'handed_over_unpaid_fcfa', (select coalesce(sum(balance), 0) from open_orders
                                  where status in ('delivered', 'collected')),
      'cashed_sellers_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                              where p.voided_at is null and p.collected_by = 'seller' and private.local_day(p.received_at) between v_from and v_to),
      'for_sellers_fcfa', private.for_sellers_fcfa(),
      'to_collect_orders', (select count(*) from open_orders where status in ('delivered', 'collected') and balance > 0),
      'cod_upcoming_fcfa', (select coalesce(sum(balance), 0) from open_orders
                            where status not in ('delivered', 'collected', 'closed', 'returned') and released)) end,
    'days', (select coalesce(jsonb_agg(jsonb_build_object(
               'day', d.day,
               'orders', (select count(*) from period_orders po where po.day = d.day))
               || case when v_finance then jsonb_build_object(
                    'ordered_fcfa', (select coalesce(sum(total_fcfa), 0) from period_orders po
                                     where po.day = d.day and po.status <> 'cancelled'),
                    'cashed_fcfa', (select coalesce(sum(amount_fcfa), 0) from day_payments pp where pp.day = d.day))
                  else '{}'::jsonb end
               order by d.day), '[]')
             from (select generate_series(v_from, v_to, interval '1 day')::date as day) d),
    'top_products', (select coalesce(jsonb_agg(jsonb_build_object('product_id', product_id, 'name', name,
                       'quantity', quantity) || case when v_finance then jsonb_build_object('amount_fcfa', amount)
                                                     else '{}'::jsonb end
                       order by quantity desc, amount desc, name), '[]') from tops),
    'customers', jsonb_build_object(
      'new', (select count(*) from public.profiles p
              where private.local_day(p.created_at) between v_from and v_to
                and not exists (select 1 from public.user_roles ur where ur.user_id = p.id)),
      'buyers', (select count(distinct owner_id) from period_orders where status <> 'cancelled')),
    'stock_alerts', case when v_stock then jsonb_build_object(
      'count', (select count(*) from alerts),
      'items', (select coalesce(jsonb_agg(to_jsonb(a) order by a.available, a.product_name, a.sku), '[]')
                from (select * from alerts order by available, product_name, sku limit 10) a)) end
  ) into v_result;
  return v_result;
end;
$function$;

-- Gain de BurkiBuy.
CREATE OR REPLACE FUNCTION private.profit_period(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with done as (
    select o.id, o.total_fcfa, o.items_total_fcfa, o.discount_fcfa, o.delivery_fee_fcfa
    from public.orders o
    where o.status in ('delivered', 'collected', 'closed')
      -- Lot C4 : seuls les articles de la boutique BurkiBuy donnent une marge ; les vendeurs, une commission.
      and private.is_platform_shop(o.shop_id)
      and private.order_paid(o.id) >= o.total_fcfa
      and (coalesce((select min(e.created_at) from public.order_events e
                     where e.order_id = o.id and e.to_status in ('delivered', 'collected')), o.updated_at)
           at time zone 'Africa/Ouagadougou')::date between p_from and p_to
  ), items as (
    select i.id, i.product_id, d.id as order_id, i.quantity,
           -- part de la remise de la commande répartie au prorata des articles
           case when d.items_total_fcfa > 0
                then i.total_fcfa - round(i.total_fcfa::numeric * d.discount_fcfa / d.items_total_fcfa)::integer
                else i.total_fcfa end as net,
           (select sum(c.quantity * c.unit_cost_fcfa) from public.order_item_costs c where c.order_item_id = i.id) as cost,
           (exists (select 1 from public.order_item_costs c where c.order_item_id = i.id and c.unit_cost_fcfa is null)
            or not exists (select 1 from public.order_item_costs c where c.order_item_id = i.id)) as unknown
    from public.order_items i join done d on d.id = i.order_id
  ), ex as (
    select x.amount_fcfa, c.name from public.expenses x join public.expense_categories c on c.id = x.category_id
    where x.cancelled_at is null and x.spent_on between p_from and p_to
  ), com as (
    -- Commission inscrite au grand livre des boutiques sur la période (retours déduits).
    select coalesce(sum(l.commission_fcfa), 0)::bigint as commission, coalesce(sum(l.sales_fcfa), 0)::bigint as seller_sales
    from public.shop_ledger l
    where l.kind in ('order', 'return') and not private.is_platform_shop(l.shop_id)
      and (l.created_at at time zone 'Africa/Ouagadougou')::date between p_from and p_to
  ), k as (
    select coalesce((select sum(total_fcfa) from done), 0)::bigint as sales,
           (select commission from com) as commission, (select seller_sales from com) as seller_sales,
           coalesce((select sum(delivery_fee_fcfa) from done), 0)::bigint as fees,
           coalesce((select sum(net) from items), 0)::bigint as items_sales,
           coalesce((select sum(net) from items where not unknown), 0)::bigint as known_sales,
           coalesce((select sum(net) from items where unknown), 0)::bigint as unknown_sales,
           coalesce((select sum(quantity) from items where unknown), 0)::bigint as unknown_pieces,
           coalesce((select sum(quantity) from items), 0)::bigint as pieces,
           coalesce((select sum(cost) from items where not unknown), 0)::bigint as cost,
           coalesce((select sum(amount_fcfa) from ex), 0)::bigint as expenses,
           (select count(*) from ex) as expenses_count,
           (select count(*) from done) as orders
  )
  select jsonb_build_object(
    'sales_fcfa', k.sales, 'orders', k.orders, 'delivery_fees_fcfa', k.fees, 'items_sales_fcfa', k.items_sales,
    'known_sales_fcfa', k.known_sales, 'unknown_sales_fcfa', k.unknown_sales, 'unknown_pieces', k.unknown_pieces,
    'pieces', k.pieces, 'cost_fcfa', k.cost, 'gross_margin_fcfa', k.known_sales - k.cost,
    'margin_pct', case when k.known_sales > 0 then round((k.known_sales - k.cost) * 1000.0 / k.known_sales) / 10 end,
    'expenses_fcfa', k.expenses, 'expenses_count', k.expenses_count,
    -- Gain de BurkiBuy : commission + marge de la boutique BurkiBuy − dépenses (frais de livraison non comptés).
    'commission_fcfa', k.commission, 'seller_sales_fcfa', k.seller_sales,
    'profit_fcfa', k.commission + k.known_sales - k.cost - k.expenses,
    'by_category', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'sales_fcfa', g.sales, 'margin_fcfa', g.margin,
                                                                 'margin_pct', case when g.sales > 0 then round(g.margin * 1000.0 / g.sales) / 10 end)
                                              order by g.margin desc)
                             from (select coalesce(c.name, 'Sans catégorie') as name, sum(i.net) as sales, sum(i.net - i.cost) as margin
                                   from items i join public.products p on p.id = i.product_id
                                   left join public.categories c on c.id = p.category_id
                                   where not i.unknown group by 1) g), '[]'),
    'products', coalesce((select jsonb_agg(jsonb_build_object('id', g.product_id, 'name', g.name, 'thumb', private.product_thumb(g.product_id),
                                                              'pieces', g.pieces, 'sales_fcfa', g.sales,
                                                              'margin_fcfa', case when not g.unknown then g.margin end,
                                                              'margin_pct', case when not g.unknown and g.sales > 0 then round(g.margin * 1000.0 / g.sales) / 10 end,
                                                              'unknown', g.unknown)
                                           order by g.unknown, g.margin desc nulls last)
                          from (select i.product_id, p.name, sum(i.quantity) as pieces, sum(i.net) as sales,
                                       sum(i.net - coalesce(i.cost, 0)) as margin, bool_or(i.unknown) as unknown
                                from items i join public.products p on p.id = i.product_id
                                group by i.product_id, p.name) g), '[]'),
    'unknown_products', coalesce((select jsonb_agg(distinct jsonb_build_object('id', p.id, 'name', p.name))
                                  from items i join public.products p on p.id = i.product_id where i.unknown), '[]'),
    'expenses_by_category', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'amount_fcfa', g.amount) order by g.amount desc)
                                      from (select name, sum(amount_fcfa) as amount from ex group by name) g), '[]')
  )
  from k;
$function$;

-- -----------------------------------------------------------------------------
-- Statistiques › Place de marché
-- -----------------------------------------------------------------------------
-- Une commande annulée « par le vendeur » : annulée par le propriétaire de sa boutique, ou faute de réponse.
create or replace function private.cancelled_by_seller(p_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.order_events e join public.orders o on o.id = e.order_id join public.shops s on s.id = o.shop_id
    where e.order_id = p_order_id and e.to_status = 'cancelled' and not s.is_platform
      and (e.actor_id = s.owner_id or (e.actor_id is null and e.comment like 'Annulée : le vendeur n''a pas répondu%')))
$$;

create or replace function public.admin_marketplace_stats(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_finance boolean := private.has_permission('stats.finance');
begin
  if not private.has_permission('stats.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 3660 then
    raise exception 'Période invalide.' using errcode = '22023';
  end if;
  return (
    with led as (
      -- Ventes des vendeurs : inscrites au grand livre (partie livrée et payée), comme leur commission.
      select l.shop_id, l.order_id, l.kind, l.sales_fcfa, l.commission_fcfa
      from public.shop_ledger l
      where l.kind in ('order', 'return') and not private.is_platform_shop(l.shop_id)
        and private.local_day(l.created_at) between p_from and p_to
    ), plat as (
      -- Boutique BurkiBuy : commandes livrées et payées sur la période (mêmes règles que le gain).
      select o.id, o.items_total_fcfa - o.discount_fcfa as sales
      from public.orders o
      where private.is_platform_shop(o.shop_id) and o.status in ('delivered', 'collected', 'closed')
        and private.order_paid(o.id) >= o.total_fcfa
        and private.local_day(coalesce(private.order_handed_at(o.id), o.updated_at)) between p_from and p_to
    ), placed as (
      select o.* from public.orders o where private.local_day(o.created_at) between p_from and p_to
    ), released as (
      select o.* from public.orders o
      where not private.is_platform_shop(o.shop_id) and o.released_at is not null
        and private.local_day(o.released_at) between p_from and p_to
    ), per_shop as (
      select s.id, s.name, s.city,
             coalesce((select sum(l.sales_fcfa) from led l where l.shop_id = s.id), 0) as sales,
             (select count(distinct l.order_id) from led l where l.shop_id = s.id and l.kind = 'order') as orders,
             (select count(*) from released r where r.shop_id = s.id) as released,
             (select count(*) from released r where r.shop_id = s.id and private.cancelled_by_seller(r.id)) as cancelled,
             (select count(*) from public.orders o where o.shop_id = s.id and o.alerted_at is not null
                and private.local_day(o.alerted_at) between p_from and p_to) as late,
             (select count(*) from public.shop_reports r where r.shop_id = s.id and r.status = 'open') as reports
      from public.shops s where not s.is_platform
    ), handed as (
      select o.id, o.received_confirmed_at from public.orders o
      cross join lateral (select private.order_handed_at(o.id) as at) h
      where h.at is not null and private.local_day(h.at) between p_from and p_to
    ), confirm as (
      select extract(epoch from (min(e.created_at) - r.released_at)) / 60 as minutes
      from released r join public.order_events e on e.order_id = r.id and e.from_status = 'received'
        and e.to_status not in ('received', 'cancelled') and e.created_at >= r.released_at
      group by r.id, r.released_at
    ), proofs as (
      select p.created_at, p.reviewed_at from public.payment_proofs p
      where p.status <> 'pending' and p.reviewed_at is not null and private.local_day(p.reviewed_at) between p_from and p_to
    ), payouts as (
      select p.decided_at, p.due_at from public.shop_payouts p
      where p.status = 'paid' and private.local_day(p.decided_at) between p_from and p_to
    ), totals as (
      select coalesce((select sum(sales_fcfa) from led), 0)::bigint as seller_sales,
             coalesce((select sum(commission_fcfa) from led), 0)::bigint as commission,
             coalesce((select sum(sales) from plat), 0)::bigint as platform_sales,
             (select count(distinct order_id) from led where kind = 'order') + (select count(*) from plat) as orders
    )
    select jsonb_build_object(
      'from', p_from, 'to', p_to, 'can_finance', v_finance,
      'sales', (select jsonb_build_object(
                  'total_fcfa', t.seller_sales + t.platform_sales, 'orders', t.orders,
                  'seller_sales_fcfa', t.seller_sales, 'platform_sales_fcfa', t.platform_sales,
                  'platform_share_pct', case when t.seller_sales + t.platform_sales > 0
                                             then round(t.platform_sales * 100.0 / (t.seller_sales + t.platform_sales)) end)
                || case when v_finance then jsonb_build_object(
                     'commission_fcfa', t.commission,
                     'rate_pct', case when t.seller_sales > 0 then round(t.commission * 100.0 / t.seller_sales, 1) end)
                   else '{}'::jsonb end
                from totals t),
      'money', case when v_finance then jsonb_build_object(
                 'cashed_platform_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.payments
                                          where voided_at is null and collected_by = 'platform'
                                            and private.local_day(received_at) between p_from and p_to),
                 'cashed_sellers_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.payments
                                         where voided_at is null and collected_by = 'seller'
                                           and private.local_day(received_at) between p_from and p_to),
                 'for_sellers_fcfa', private.for_sellers_fcfa(),
                 'debt_fcfa', (select coalesce(sum(b.debt), 0) from public.shops s cross join lateral private.shop_balance(s.id) b
                               where not s.is_platform),
                 'debtors', (select count(*) from public.shops s cross join lateral private.shop_balance(s.id) b
                             where not s.is_platform and b.debt > 0)) end,
      'shops', jsonb_build_object(
        'active', (select count(*) from per_shop where orders > 0) + case when exists (select 1 from plat) then 1 else 0 end,
        'new', (select count(*) from public.shops s where not s.is_platform and private.local_day(s.created_at) between p_from and p_to),
        'suspended', (select count(*) from public.shops s where s.status = 'suspended'),
        'top', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'city', x.city, 'orders', x.orders)
                                          || case when v_finance then jsonb_build_object('sales_fcfa', x.sales) else '{}'::jsonb end
                                          order by x.sales desc, x.orders desc), '[]')
                from (select * from per_shop where orders > 0 order by sales desc, orders desc limit 5) x),
        -- À surveiller : annulations par le vendeur, retards, signalements ouverts (décision du 29/12/2026).
        'watch', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'released', x.released,
                                                               'cancelled', x.cancelled, 'late', x.late, 'reports', x.reports)
                                            order by x.score desc, x.name), '[]')
                  from (select *, cancelled * 2 + late + reports * 2 as score from per_shop
                        where cancelled + late + reports > 0 order by cancelled * 2 + late + reports * 2 desc, name limit 5) x)),
      'quality', jsonb_build_object(
        'confirm_minutes', (select round(avg(minutes)) from confirm),
        'confirmed_orders', (select count(*) from confirm),
        'released', (select count(*) from released),
        'cancelled_by_sellers', (select count(*) from released r where private.cancelled_by_seller(r.id)),
        'handed', (select count(*) from handed),
        'receipts_confirmed', (select count(*) from handed where received_confirmed_at is not null),
        'proofs', (select count(*) from proofs),
        'proofs_within_hour', (select count(*) from proofs where reviewed_at - created_at <= interval '1 hour'),
        'payouts', (select count(*) from payouts),
        'payouts_on_time', (select count(*) from payouts where decided_at <= due_at),
        'payout_hours', private.setting_int('payouts.delay_hours', 24)),
      'payment', jsonb_build_object(
        'pay_first', (select count(*) from placed where coalesce(pay_first, false)),
        'on_delivery', (select count(*) from placed where not coalesce(pay_first, false)))
    ));
end;
$$;

do $$
declare
  f record;
begin
  for f in (select p.oid::regprocedure::text as sig, n.nspname as ns from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where (n.nspname = 'private' and p.proname = 'cancelled_by_seller')
               or (n.nspname = 'public' and p.proname = 'admin_marketplace_stats')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.ns = 'public' then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end;
$$;
