-- =============================================================================
-- Jalon 10 · Lot 10.6 — Console Android de l'équipe
-- 1. Accueil : montants du jour et compteurs « à traiter », limités à ce que le rôle permet.
-- 2. Tournée : le livreur ordonne ses livraisons (Q4 : ordre manuel, sans calcul de distance).
-- =============================================================================

create or replace function public.console_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
      'to_confirm', (select count(*) from public.orders where status = 'received'),
      'to_prepare', (select count(*) from public.orders where status in ('approved', 'production_preparation')),
      'ready', (select count(*) from public.orders where status in ('ready', 'ready_for_pickup')),
      'out_for_delivery', (select count(*) from public.orders where status = 'out_for_delivery'),
      'unassigned', (select count(*) from public.orders where fulfillment = 'delivery' and courier_id is null
                     and status in ('approved', 'production_preparation', 'ready')),
      'recent', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                   select o.id, o.number, o.status, o.total_fcfa, o.created_at,
                          coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer
                   from public.orders o order by o.created_at desc limit 5) r));
  end if;
  if v_finance then
    v := v || jsonb_build_object(
      'cashed_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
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
    v := v || jsonb_build_object('low_stock', (select count(*) from public.stock_levels s
      join public.product_variants pv on pv.id = s.variant_id and pv.archived_at is null
      where s.on_hand - s.reserved <= 3));
  end if;
  return v;
end;
$$;
revoke all on function public.console_overview() from public, anon;
grant execute on function public.console_overview() to authenticated;

-- Ordre de tournée (1, 2, 3…) fixé par le livreur pour ses livraisons.
alter table public.orders add column route_position integer check (route_position between 1 and 500);

create or replace function public.set_route_order(p_order_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  i integer;
begin
  if not private.has_permission('deliveries.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if coalesce(array_length(p_order_ids, 1), 0) > 500 then
    raise exception 'Tournée trop longue.' using errcode = '22023';
  end if;
  for i in 1 .. coalesce(array_length(p_order_ids, 1), 0) loop
    update public.orders set route_position = i
    where id = p_order_ids[i] and (courier_id = auth.uid() or private.has_permission('orders.manage'));
  end loop;
end;
$$;
revoke all on function public.set_route_order(uuid[]) from public, anon;
grant execute on function public.set_route_order(uuid[]) to authenticated;

-- Livraisons enrichies de l'ordre de tournée.
alter function public.courier_deliveries(boolean) rename to courier_deliveries_core;
alter function public.courier_deliveries_core(boolean) set schema private;
revoke all on function private.courier_deliveries_core(boolean) from public, anon, authenticated;

create or replace function public.courier_deliveries(p_all boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('deliveries.manage') and not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(d || jsonb_build_object('route_position', o.route_position)
                                    order by o.route_position nulls last, ord), '[]')
          from jsonb_array_elements(private.courier_deliveries_core(p_all)) with ordinality as e(d, ord)
          join public.orders o on o.id = (d ->> 'id')::uuid);
end;
$$;
revoke all on function public.courier_deliveries(boolean) from public, anon;
grant execute on function public.courier_deliveries(boolean) to authenticated;
