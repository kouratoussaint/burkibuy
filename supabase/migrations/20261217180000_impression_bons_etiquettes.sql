-- Lot P2-C (maquettes P2C validées le 17/12/2026 : « validé », décision D103) : bons de préparation (2 par page A4)
-- et étiquettes de livraison (4 par page A4), en PDF, à l'unité ou en lot. Les PDF sont construits par les consoles
-- (Web et Android) à partir de ces données ; rien n'est stocké.

-- Données d'impression des commandes choisies, dans l'ordre demandé (200 au plus). Lecture « Commandes ».
create or replace function public.admin_print_orders(p_ids uuid[], p_team_notes boolean default true)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_notes boolean := p_team_notes and (private.has_permission('customers.read') or private.has_permission('orders.read'));
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_ids is null or cardinality(p_ids) = 0 or cardinality(p_ids) > 200 then
    raise exception 'Choisissez entre 1 et 200 commandes.' using errcode = '22023';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', o.id, 'number', o.number, 'created_at', o.created_at, 'status', o.status,
      'customer', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client sans nom'),
      'phone', o.contact_phone, 'fulfillment', o.fulfillment,
      'city', o.address ->> 'city', 'district', o.address ->> 'district', 'landmark', o.address ->> 'landmark',
      'note', nullif(btrim(coalesce(o.note, '')), ''),
      'team_notes', case when v_notes then coalesce((
          select jsonb_agg(n.body order by n.created_at desc) from (
            select body, created_at from public.customer_notes where customer_id = o.owner_id
            order by created_at desc limit 2) n), '[]') else '[]' end,
      'items', coalesce((
          select jsonb_agg(jsonb_build_object('product', i.product_name, 'color', l.color_name, 'size', l.size,
                                              'quantity', l.quantity) order by i.position, l.color_name, l.size)
          from public.order_items i join public.order_item_lines l on l.order_item_id = i.id
          where i.order_id = o.id), '[]'),
      'total_fcfa', o.total_fcfa, 'paid_fcfa', private.order_paid(o.id),
      'balance_fcfa', greatest(o.total_fcfa - private.order_paid(o.id), 0),
      'courier', case when o.courier_id is not null then private.person_name(o.courier_id) end
    ) order by x.ord)
    from unnest(p_ids) with ordinality as x(id, ord)
    join public.orders o on o.id = x.id), '[]');
end;
$$;

-- « Toutes les commandes à préparer » : commandes confirmées, les plus anciennes d'abord.
create or replace function public.admin_orders_to_prepare()
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return coalesce((select array_agg(id order by created_at) from public.orders where status = 'approved'), '{}');
end;
$$;

-- Après impression (option) : les commandes « Confirmée » passent à « En préparation » ; les autres ne bougent pas.
create or replace function public.admin_mark_preparing(p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_n integer := 0;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  for v_id in select o.id from public.orders o where o.id = any (coalesce(p_ids, '{}')) and o.status = 'approved' order by o.created_at loop
    perform public.transition_order(v_id, 'approved', 'production_preparation', null);
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$$;

revoke all on function public.admin_print_orders(uuid[], boolean) from public, anon;
revoke all on function public.admin_orders_to_prepare() from public, anon;
revoke all on function public.admin_mark_preparing(uuid[]) from public, anon;
grant execute on function public.admin_print_orders(uuid[], boolean) to authenticated;
grant execute on function public.admin_orders_to_prepare() to authenticated;
grant execute on function public.admin_mark_preparing(uuid[]) to authenticated;
