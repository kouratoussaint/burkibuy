-- Statistiques v6 (16/12/2026, maquettes ST validées, D71) : ventes, clients, rapport de la boutique.
-- Tout est calculé à partir des données enregistrées (commandes, étapes, encaissements, articles, captures, retours,
-- avis). Jour local : Africa/Ouagadougou. Comparaison : période de même longueur juste avant.
-- Droits : stats.read (ou orders.read). Montants seulement avec stats.finance ; noms et numéros des clients seulement
-- avec customers.read ; alertes de stock avec stock.read.

-- Chiffres clés d'une période (réutilisés pour la période précédente).
create or replace function private.stats_summary(p_from date, p_to date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with o as (
    select x.* from public.orders x where private.local_day(x.created_at) between p_from and p_to
  ), ok as (
    select * from o where status not in ('cancelled')
  ), firsts as (
    select owner_id, min(created_at) as first_at from public.orders
    where status <> 'cancelled' and owner_id is not null group by owner_id
  ), active as (
    select distinct owner_id from ok where owner_id is not null
  ), counts as (
    select owner_id, count(*) as n from public.orders
    where status <> 'cancelled' and owner_id is not null and private.local_day(created_at) <= p_to group by owner_id
  ), handed as (
    select e.order_id, min(e.created_at) as at from public.order_events e
    where e.to_status in ('delivered', 'collected') group by e.order_id
  ), confirmed as (
    select e.order_id, min(e.created_at) as at from public.order_events e where e.to_status = 'approved' group by e.order_id
  )
  select jsonb_build_object(
    'orders', (select count(*) from o),
    'cancelled', (select count(*) from o where status = 'cancelled'),
    'ordered_fcfa', (select coalesce(sum(total_fcfa), 0) from ok),
    'cashed_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                    where p.voided_at is null and private.local_day(p.received_at) between p_from and p_to),
    'items_sold', (select coalesce(sum(i.quantity), 0) from public.order_items i join ok on ok.id = i.order_id),
    'active_customers', (select count(*) from active),
    'new_customers', (select count(*) from firsts f
                      where private.local_day(f.first_at) between p_from and p_to),
    'returning_customers', (select count(*) from active a join counts c using (owner_id) where c.n >= 2),
    'guest_customers', (select count(*) from active a join auth.users u on u.id = a.owner_id where u.is_anonymous),
    'confirm_minutes', (select round(avg(extract(epoch from (c.at - ok.created_at)) / 60))
                        from ok join confirmed c on c.order_id = ok.id),
    'handover_days', (select round((avg(extract(epoch from (h.at - x.created_at)) / 86400))::numeric, 1)
                      from handed h join public.orders x on x.id = h.order_id
                      where private.local_day(h.at) between p_from and p_to),
    'proofs_reviewed', (select count(*) from public.payment_proofs pp
                        where pp.reviewed_at is not null and private.local_day(pp.reviewed_at) between p_from and p_to),
    'proofs_fast', (select count(*) from public.payment_proofs pp
                    where pp.reviewed_at is not null and private.local_day(pp.reviewed_at) between p_from and p_to
                      and pp.reviewed_at - pp.created_at <= interval '1 hour'),
    'returns', (select count(*) from public.return_requests r where private.local_day(r.created_at) between p_from and p_to),
    'reviews', (select count(*) from public.product_reviews v
                where v.status = 'visible' and private.local_day(v.created_at) between p_from and p_to),
    'reviewers', (select count(distinct v.user_id) from public.product_reviews v
                  where v.status = 'visible' and private.local_day(v.created_at) between p_from and p_to),
    'rating', (select round(avg(v.rating)::numeric, 1) from public.product_reviews v
               where v.status = 'visible' and private.local_day(v.created_at) between p_from and p_to)
  )
$$;
revoke all on function private.stats_summary(date, date) from public, anon, authenticated;

create or replace function public.admin_stats(p_from date default null, p_to date default null, p_group text default 'day')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_today date := private.local_day(now());
  v_to date := coalesce(p_to, v_today);
  v_from date := coalesce(p_from, coalesce(p_to, v_today) - 6);
  v_len integer;
  v_prev_from date;
  v_prev_to date;
  v_finance boolean := private.has_permission('stats.finance');
  v_people boolean := private.has_permission('customers.read');
  v_cur jsonb;
  v_prev jsonb;
  v_result jsonb;
begin
  if not (private.has_permission('stats.read') or private.has_permission('orders.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_from > v_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if v_to - v_from > 366 then
    raise exception 'Choisissez une période d''un an au plus.' using errcode = '22023';
  end if;
  if p_group not in ('day', 'week', 'month') then
    raise exception 'Regroupement inconnu.' using errcode = '22023';
  end if;
  v_len := v_to - v_from + 1;
  v_prev_to := v_from - 1;
  v_prev_from := v_from - v_len;
  v_cur := private.stats_summary(v_from, v_to);
  v_prev := private.stats_summary(v_prev_from, v_prev_to);

  with ok as (
    select o.* from public.orders o
    where o.status <> 'cancelled' and private.local_day(o.created_at) between v_from and v_to
  ), ok_prev as (
    select o.* from public.orders o
    where o.status <> 'cancelled' and private.local_day(o.created_at) between v_prev_from and v_prev_to
  ), buckets as (
    select (case p_group when 'day' then d::date
                         when 'week' then date_trunc('week', d)::date
                         else date_trunc('month', d)::date end) as b
    from generate_series(v_from, v_to, interval '1 day') d
    group by 1
  ), series as (
    select b.b,
      (select count(*) from ok where (case p_group when 'day' then private.local_day(ok.created_at)
                                                     when 'week' then date_trunc('week', private.local_day(ok.created_at))::date
                                                     else date_trunc('month', private.local_day(ok.created_at))::date end) = b.b) as orders,
      (select coalesce(sum(ok.total_fcfa), 0) from ok where (case p_group when 'day' then private.local_day(ok.created_at)
                                                     when 'week' then date_trunc('week', private.local_day(ok.created_at))::date
                                                     else date_trunc('month', private.local_day(ok.created_at))::date end) = b.b) as ordered,
      (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
       where p.voided_at is null and private.local_day(p.received_at) between v_from and v_to
         and (case p_group when 'day' then private.local_day(p.received_at)
                           when 'week' then date_trunc('week', private.local_day(p.received_at))::date
                           else date_trunc('month', private.local_day(p.received_at))::date end) = b.b) as cashed
    from buckets b
  ), items as (
    select i.product_id, coalesce(i.product_name, i.title) as name, c.name as category, i.quantity, i.total_fcfa
    from public.order_items i join ok on ok.id = i.order_id
    left join public.products pr on pr.id = i.product_id
    left join public.categories c on c.id = pr.category_id
  ), items_prev as (
    select i.product_id, i.quantity from public.order_items i join ok_prev on ok_prev.id = i.order_id
  ), open_orders as (
    select o.id, o.number, o.owner_id, o.status, o.total_fcfa - coalesce((select sum(p.amount_fcfa) from public.payments p
                                                    where p.order_id = o.id and p.voided_at is null), 0) as balance
    from public.orders o where o.status not in ('cancelled', 'returned', 'closed')
  ), last_orders as (
    select owner_id, max(created_at) as last_at, count(*) as n from public.orders
    where status <> 'cancelled' and owner_id is not null group by owner_id
  ), gaps as (
    select extract(epoch from (created_at - lag(created_at) over (partition by owner_id order by created_at))) / 86400 as gap
    from public.orders where status <> 'cancelled' and owner_id is not null and private.local_day(created_at) <= v_to
  ), firsts as (
    select owner_id, min(created_at) as first_at from public.orders
    where status <> 'cancelled' and owner_id is not null group by owner_id
  )
  select jsonb_build_object(
    'from', v_from, 'to', v_to, 'prev_from', v_prev_from, 'prev_to', v_prev_to, 'group', p_group,
    'can_finance', v_finance, 'can_people', v_people,
    'stock_alerts', case when private.has_permission('stock.read') then (
      select jsonb_build_object('count', count(*), 'out', count(*) filter (where available <= 0))
      from (select coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) as available, coalesce(s.reorder_threshold, 0) as threshold
            from public.product_variants v join public.products p on p.id = v.product_id
            left join public.stock_levels s on s.variant_id = v.id
            where v.archived_at is null and p.status <> 'archived') a
      where available <= threshold) end,
    'current', v_cur, 'previous', v_prev,
    'series', (select coalesce(jsonb_agg(jsonb_build_object('at', s.b, 'orders', s.orders,
                 'ordered_fcfa', case when v_finance then s.ordered end, 'cashed_fcfa', case when v_finance then s.cashed end)
                 order by s.b), '[]') from series s),
    'by_method', case when v_finance then (select coalesce(jsonb_object_agg(m, total), '{}') from (
                   select p.method::text as m, sum(p.amount_fcfa) as total from public.payments p
                   where p.voided_at is null and private.local_day(p.received_at) between v_from and v_to group by 1) x) end,
    'outstanding_fcfa', case when v_finance then (select coalesce(sum(balance), 0) from open_orders where balance > 0) end,
    'handed_over_unpaid_fcfa', case when v_finance then (select coalesce(sum(balance), 0) from open_orders
                                                         where balance > 0 and status in ('delivered', 'collected')) end,
    'by_category', (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'quantity', q,
                      'amount_fcfa', case when v_finance then a end) order by a desc), '[]')
                    from (select coalesce(category, 'Sans catégorie') as name, sum(quantity) as q, sum(total_fcfa) as a
                          from items group by 1) x),
    'top_products', (select coalesce(jsonb_agg(jsonb_build_object('product_id', product_id, 'name', name, 'quantity', q,
                       'amount_fcfa', case when v_finance then a end,
                       'previous_quantity', (select coalesce(sum(ip.quantity), 0) from items_prev ip where ip.product_id = x.product_id))
                       order by q desc, a desc), '[]')
                     from (select product_id, min(name) as name, sum(quantity) as q, sum(total_fcfa) as a
                           from items group by product_id order by 3 desc, 4 desc limit 10) x),
    'fulfillment', jsonb_build_object('delivery', (select count(*) from ok where fulfillment = 'delivery'),
                                      'pickup', (select count(*) from ok where fulfillment = 'pickup')),
    'districts', (select coalesce(jsonb_agg(jsonb_build_object('name', d, 'orders', n) order by n desc), '[]')
                  from (select coalesce(nullif(address ->> 'district', ''), address ->> 'city') as d, count(*) as n
                        from ok where fulfillment = 'delivery' and address is not null group by 1
                        having coalesce(nullif(address ->> 'district', ''), address ->> 'city') is not null
                        order by 2 desc limit 6) x),
    'heatmap', (select coalesce(jsonb_agg(jsonb_build_object('dow', dow, 'slot', slot, 'orders', n)), '[]')
                from (select extract(isodow from o.created_at at time zone 'Africa/Ouagadougou')::int as dow,
                             (extract(hour from o.created_at at time zone 'Africa/Ouagadougou')::int / 3) as slot, count(*) as n
                      from ok o group by 1, 2) x),
    'cancel_reason', (select e.comment from public.order_events e
                      where e.to_status = 'cancelled' and nullif(trim(e.comment), '') is not null
                        and private.local_day(e.created_at) between v_from and v_to
                      group by e.comment order by count(*) desc, max(e.created_at) desc limit 1),
    'new_by_week', (select coalesce(jsonb_agg(jsonb_build_object('week', w, 'customers',
                      (select count(*) from firsts f where date_trunc('week', private.local_day(f.first_at))::date = w)) order by w), '[]')
                    from (select date_trunc('week', v_to - 7 * g)::date as w from generate_series(0, 7) g) x),
    'habits', jsonb_build_object(
      'days_between_orders', (select round(avg(gap)::numeric, 0) from gaps where gap is not null),
      'orders_per_customer', (select round((count(*)::numeric / nullif(count(distinct owner_id), 0)), 1) from ok where owner_id is not null),
      'basket_new_fcfa', case when v_finance then (select round(avg(ok.total_fcfa)) from ok join firsts f on f.owner_id = ok.owner_id
                                                   where private.local_day(f.first_at) between v_from and v_to) end,
      'basket_returning_fcfa', case when v_finance then (select round(avg(ok.total_fcfa)) from ok join firsts f on f.owner_id = ok.owner_id
                                                         where private.local_day(f.first_at) < v_from) end),
    'top_customers', case when v_people then (select coalesce(jsonb_agg(jsonb_build_object('id', owner_id, 'name', private.person_name(owner_id),
                       'orders', n, 'amount_fcfa', case when v_finance then a end) order by a desc), '[]')
                     from (select owner_id, count(*) as n, sum(total_fcfa) as a from ok where owner_id is not null
                           group by owner_id order by 3 desc limit 5) x) end,
    'to_relaunch', case when v_people then (select coalesce(jsonb_agg(jsonb_build_object('id', l.owner_id, 'name', private.person_name(l.owner_id),
                       'orders', l.n, 'days', v_today - private.local_day(l.last_at),
                       'whatsapp', coalesce(pf.whatsapp_e164,
                         (select o.contact_phone from public.orders o where o.owner_id = l.owner_id order by o.created_at desc limit 1)))
                       order by l.last_at desc), '[]')
                     from (select * from last_orders where private.local_day(last_at) < v_today - 60 order by last_at desc limit 10) l
                     left join public.profiles pf on pf.id = l.owner_id) end,
    'dues', case when v_people and v_finance then (select coalesce(jsonb_agg(jsonb_build_object('order_id', id, 'number', number,
                  'name', private.person_name(owner_id), 'status', status, 'balance_fcfa', balance) order by balance desc), '[]')
                from (select * from open_orders where balance > 0 order by balance desc limit 10) x) end
  ) into v_result;
  return v_result;
end;
$$;
revoke all on function public.admin_stats(date, date, text) from public, anon;
grant execute on function public.admin_stats(date, date, text) to authenticated;
