-- Lot C1 de l'audit des consoles (maquettes validées le 29/12/2026 à 17:3x) : une seule définition par chiffre
-- d'argent sur les deux consoles, stock bas limité à la boutique BurkiBuy, commandes en attente du paiement du client
-- et rappel au client (une fois par heure au plus ; pas d'annulation automatique, réponse du 29/12/2026 à 17:26).

alter table public.orders add column if not exists payment_reminded_at timestamptz;

-- Stock bas : articles de la boutique BurkiBuy dont le disponible est au seuil d'alerte ou en dessous (même règle
-- pour la tuile de l'accueil et la liste « Stock en alerte »). Les ruptures des vendeurs vont sur leur fiche (lot C3).
create or replace function private.platform_low_stock()
 returns table (product_id uuid, product_name text, available integer, threshold integer)
 language sql stable security definer set search_path to ''
as $$
  select p.id, p.name, coalesce(s.on_hand, 0) - coalesce(s.reserved, 0), coalesce(s.reorder_threshold, 0)
  from public.products p left join public.product_stock s on s.product_id = p.id
  where p.status <> 'archived' and private.is_platform_shop(p.shop_id)
    and coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) <= coalesce(s.reorder_threshold, 0)
$$;

-- « Pour les vendeurs » : aujourd'hui, argent disponible des vendeurs et retraits demandés pas encore envoyés.
create or replace function private.for_sellers_fcfa()
 returns integer language sql stable security definer set search_path to ''
as $$
  select (coalesce((select sum(greatest(b.available, 0)) from public.shops s cross join lateral private.shop_balance(s.id) b
                    where not s.is_platform), 0)
          + coalesce((select sum(amount_fcfa) from public.shop_payouts where status = 'requested'), 0))::integer
$$;

CREATE OR REPLACE FUNCTION public.console_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_orders boolean := private.has_permission('orders.read');
  v_finance boolean := private.has_permission('stats.finance') or private.has_permission('payments.record');
  v_today date := (now() at time zone 'Africa/Ouagadougou')::date;
  v jsonb := '{}';
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_orders then
    v := v || jsonb_build_object(
      'orders_today', (select count(*) from public.orders
                       where (created_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'to_confirm', (select count(*) from public.orders where status = 'received' and private.is_platform_shop(shop_id)),
      'sellers_to_confirm', (select count(*) from public.orders where status = 'received' and not private.is_platform_shop(shop_id)),
      'late_sellers', (select count(*) from public.orders o where private.order_is_late(o)),
      'awaiting_payment', (select count(*) from public.orders o where o.released_at is null and o.status <> 'cancelled'),
      'to_prepare', (select count(*) from public.orders where status in ('approved', 'production_preparation') and private.is_platform_shop(shop_id)),
      'ready', (select count(*) from public.orders where status in ('ready', 'ready_for_pickup') and handed_by = 'platform'),
      'out_for_delivery', (select count(*) from public.orders where status = 'out_for_delivery' and handed_by = 'platform'),
      'unassigned', (select count(*) from public.orders where fulfillment = 'delivery' and handed_by = 'platform' and courier_id is null
                     and status in ('approved', 'production_preparation', 'ready')),
      'recent', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                   select o.id, o.number, o.status, o.total_fcfa, o.created_at,
                          coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer
                   from public.orders o order by o.created_at desc limit 5) r));
  end if;
  if v_finance then
    v := v || jsonb_build_object(
      'cashed_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and collected_by = 'platform' and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'cashed_sellers_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and collected_by = 'seller' and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'for_sellers', private.for_sellers_fcfa(),
      'to_collect', (select coalesce(sum(greatest(o.total_fcfa - private.order_paid(o.id), 0)), 0) from public.orders o
                     where o.status in ('delivered', 'collected')),
      'to_collect_orders', (select count(*) from public.orders o
                            where o.status in ('delivered', 'collected') and o.total_fcfa > private.order_paid(o.id)),
      'sales_today', (select coalesce(sum(total_fcfa), 0) from public.orders
                      where status <> 'cancelled' and (created_at at time zone 'Africa/Ouagadougou')::date = v_today));
  end if;
  if private.has_permission('payments.record') then
    v := v || jsonb_build_object('proofs', (select count(*) from public.payment_proofs where status = 'pending'));
  end if;
  if private.has_permission('deliveries.manage') then
    v := v || jsonb_build_object('my_deliveries', (select count(*) from public.orders
      where courier_id = auth.uid() and status in ('approved', 'production_preparation', 'ready', 'out_for_delivery')));
  end if;
  if private.has_permission('stock.read') or private.has_permission('catalog.manage') then
    v := v || jsonb_build_object('low_stock', (select count(*) from private.platform_low_stock()));
  end if;
  if private.has_permission('shops.payouts') then
    v := v || jsonb_build_object('payouts_to_send', (select count(*) from public.shop_payouts where status = 'requested'));
  end if;
  return v;
end;
$function$;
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
                    'cashed_fcfa', (select coalesce(sum(amount_fcfa), 0) from period_payments pp where pp.day = d.day))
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
CREATE OR REPLACE FUNCTION public.admin_list_orders(p_status order_status DEFAULT NULL::order_status, p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_shop_id uuid DEFAULT NULL::uuid, p_late boolean DEFAULT false)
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
      select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, o.created_at, o.is_sample_pricing,
             o.released_at is null and o.status <> 'cancelled' as awaiting_payment,
             nullif(trim(concat_ws(' ', p.last_name, p.first_name)), '') as customer_name,
             (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
             exists (select 1 from public.change_requests r where r.order_id = o.id and r.status = 'pending')
               as pending_change,
             o.address ->> 'city' as city, o.handed_by, o.part, o.parts, coalesce(o.group_number, o.number) as group_number,
             (select s.name from public.shops s where s.id = o.shop_id and not s.is_platform) as shop_name, private.order_is_late(o) as late,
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
CREATE OR REPLACE FUNCTION public.console_header()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'name', private.person_name(auth.uid()),
    'first_name', (select nullif(trim(first_name), '') from public.profiles where id = auth.uid()),
    'roles', (select coalesce(jsonb_agg(r.name order by r.name), '[]') from public.user_roles ur
              join public.roles r on r.id = ur.role_id and r.active
              where ur.user_id = auth.uid()),
    'returns_open', case when private.has_permission('orders.manage')
                         then (select count(*) from public.return_requests r where private.return_bucket(r) in ('to_decide', 'to_finish')) end,
    'reports_open', case when private.has_permission('shops.read')
                         then (select count(*) from public.shop_reports where status = 'open') end,
    'payouts_pending', case when private.has_permission('shops.payouts')
                            then (select count(*) from public.shop_payouts where status = 'requested')
                                 + (select count(*) from public.shop_settlements where status = 'pending') end,
    'brands_pending', case when private.has_permission('catalog.manage')
                           then (select count(*) from public.brands where pending) end,
    'badges_pending', case when private.has_permission('shops.verify')
                           then (select count(*) from public.shop_badge_requests where status = 'pending') end
  );
end;
$function$;
CREATE OR REPLACE FUNCTION public.admin_get_order(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.admin_get_order_fi(p_order_id) || coalesce(private.order_loyalty(p_order_id), '{}')
    || (select jsonb_build_object('payment_reminded_at', o.payment_reminded_at,
                                  'can_remind_payment', o.released_at is null and o.status <> 'cancelled'
                                    and private.has_permission('orders.manage')
                                    and (o.payment_reminded_at is null or o.payment_reminded_at <= now() - interval '1 hour'))
        from public.orders o where o.id = p_order_id)
    || (select jsonb_build_object('loyalty_balance', case when o.owner_id is not null then private.loyalty_balance(o.owner_id) end,
                                  'loyalty_config', private.loyalty_cfg(),
                                  -- Prix d'une unité de chaque couleur · taille (bloc points de la modification).
                                  'loyalty_units', coalesce((select jsonb_object_agg(v.variant_id, u.unit)
                                                             from (select distinct l.variant_id from public.order_item_lines l
                                                                   join public.order_items i on i.id = l.order_item_id
                                                                   where i.order_id = o.id) v
                                                             cross join lateral private.order_unit_price(o.id, v.variant_id) u), '{}'),
                                  'customer_notes', jsonb_build_object(
                                    'count', (select count(*) from public.customer_notes n where n.customer_id = o.owner_id),
                                    'last', (select jsonb_build_object('body', n.body, 'created_at', n.created_at,
                                                                       'author', coalesce(nullif(private.person_name(n.author_id), ''), 'Membre supprimé'))
                                             from public.customer_notes n where n.customer_id = o.owner_id
                                             order by n.created_at desc limit 1)))
        from public.orders o where o.id = p_order_id);
end;
$function$;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('order.payment_reminder', 'orders', 'client', 'Votre commande attend votre paiement',
   'La commande {{numero}} chez {{boutique}} attend votre paiement de {{montant}}. Payez maintenant pour qu''elle soit préparée.',
   'Votre commande {{numero}} attend votre paiement.', 'Client : rappel de paiement envoyé par l''équipe (lot C1)')
on conflict (code) do nothing;

-- Rappel au client d'une commande payée à la commande et pas encore payée : une fois par heure au plus.
create or replace function public.admin_remind_order_payment(p_order_id uuid)
 returns jsonb language plpgsql security definer set search_path to ''
as $$
declare
  o public.orders;
  v_shop text;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into o from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if o.released_at is not null or o.status = 'cancelled' then
    raise exception 'Cette commande n''attend pas le paiement du client.' using errcode = '22023';
  end if;
  if o.owner_id is null then
    raise exception 'Le client n''a plus de compte : appelez-le.' using errcode = '22023';
  end if;
  if o.payment_reminded_at is not null and o.payment_reminded_at > now() - interval '1 hour' then
    raise exception 'Un rappel a déjà été envoyé à %. Prochain rappel possible à %.',
      to_char(o.payment_reminded_at at time zone 'Africa/Ouagadougou', 'HH24:MI'),
      to_char((o.payment_reminded_at + interval '1 hour') at time zone 'Africa/Ouagadougou', 'HH24:MI') using errcode = '22023';
  end if;
  update public.orders set payment_reminded_at = now() where id = o.id;
  select name into v_shop from public.shops where id = o.shop_id;
  perform private.notify(o.owner_id, 'order.payment_reminder', jsonb_build_object('numero', o.number, 'boutique', coalesce(v_shop, 'BurkiBuy'),
    'montant', replace(to_char(greatest(o.total_fcfa - private.order_paid(o.id), 0), 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
    jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id), null);
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (o.id, o.status, o.status, auth.uid(), 'Rappel de paiement envoyé au client', false);
  return jsonb_build_object('reminded_at', now());
end;
$$;
revoke all on function public.admin_remind_order_payment(uuid) from public, anon;
grant execute on function public.admin_remind_order_payment(uuid) to authenticated;
revoke all on function private.platform_low_stock() from public, anon, authenticated;
revoke all on function private.for_sellers_fcfa() from public, anon, authenticated;

