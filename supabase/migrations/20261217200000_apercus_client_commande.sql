-- Aperçus « client » et « commande » (17/12/2026, 19:23 : « reproduire cette fonctionnalité (appui sur le client ou
-- la commande) sur toute l'application ») : la carte rapide des avis (P2-A) devient disponible partout où l'équipe
-- voit un client ou une commande (captures, paiements, livraisons, retours, statistiques). D106.
-- Mêmes données que la carte des avis ; le client se trouve par son id ou par une de ses commandes.

create or replace function private.customer_peek_json(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', pr.id,
    'name', private.person_name(pr.id),
    'since', pr.created_at,
    'guest', coalesce(u.is_anonymous, false),
    'city', (select a.city from public.addresses a where a.user_id = pr.id order by a.is_default desc limit 1),
    'whatsapp', case when private.has_permission('customers.read') then pr.whatsapp_e164 end,
    'can_open', private.has_permission('customers.read'),
    'stats', private.customer_stats(pr.id),
    'reviews_count', (select count(*) from public.product_reviews x where x.user_id = pr.id),
    'notes_count', (select count(*) from public.customer_notes n where n.customer_id = pr.id))
  from public.profiles pr left join auth.users u on u.id = pr.id
  where pr.id = p_user;
$$;
revoke all on function private.customer_peek_json(uuid) from public, anon, authenticated;

create or replace function private.order_peek_json(p_order uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
    'created_at', o.created_at, 'total_fcfa', o.total_fcfa, 'city', o.address ->> 'city',
    'paid_fcfa', private.order_paid(o.id),
    'pay_method', (select pa.method::text from public.payments pa where pa.order_id = o.id and pa.voided_at is null
                   order by pa.received_at desc limit 1),
    'articles', (select coalesce(sum(q.quantity), 0) from public.order_items q where q.order_id = o.id),
    'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                 select private.product_thumb(q.product_id) as path from public.order_items q
                 where q.order_id = o.id order by q.position limit 3) t where t.path is not null),
    'customer_id', o.owner_id,
    'can_open', private.has_permission('orders.read'))
  from public.orders o where o.id = p_order;
$$;
revoke all on function private.order_peek_json(uuid) from public, anon, authenticated;

-- Carte client : par son id, ou par une de ses commandes.
create or replace function public.admin_customer_peek(p_user_id uuid default null, p_order_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := p_user_id;
begin
  if not (private.has_permission('customers.read') or private.has_permission('orders.read')
          or private.has_permission('payments.record') or private.has_permission('deliveries.manage')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_user is null and p_order_id is not null then
    select owner_id into v_user from public.orders where id = p_order_id;
  end if;
  return private.customer_peek_json(v_user);
end;
$$;

create or replace function public.admin_order_peek(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.has_permission('orders.read') or private.has_permission('payments.record')
          or private.has_permission('deliveries.manage') or private.has_permission('customers.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.order_peek_json(p_order_id);
end;
$$;

revoke all on function public.admin_customer_peek(uuid, uuid), public.admin_order_peek(uuid) from public, anon;
grant execute on function public.admin_customer_peek(uuid, uuid), public.admin_order_peek(uuid) to authenticated;
