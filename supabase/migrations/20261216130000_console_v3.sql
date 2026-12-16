-- Console v3 (maquettes validées le 16/12/2026) : liste des commandes illustrée et en-tête du menu « Plus ».
-- Aucune donnée nouvelle n'est créée : on expose seulement ce qui existe déjà (vignettes, ville, mode de paiement).

-- 1. Liste des commandes : vignettes (3 au plus), ville de livraison, payé, dernier mode de paiement,
--    capture en attente. Même signature et mêmes contrôles qu'avant.
create or replace function public.admin_list_orders(
  p_status public.order_status default null,
  p_search text default null,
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
  v_search text := nullif(trim(coalesce(p_search, '')), '');
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(status, n), '{}')
               from (select status, count(*) as n from public.orders group by status) c),
    'items', (select coalesce(jsonb_agg(row_to_json(x)::jsonb order by x.created_at desc), '[]') from (
      select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, o.created_at, o.is_sample_pricing,
             nullif(trim(concat_ws(' ', p.first_name, p.last_name)), '') as customer_name,
             (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
             exists (select 1 from public.change_requests r where r.order_id = o.id and r.status = 'pending')
               as pending_change,
             o.address ->> 'city' as city,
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
        and (v_search is null or o.number ilike '%' || v_search || '%'
             or concat_ws(' ', p.first_name, p.last_name) ilike '%' || v_search || '%'
             or o.contact_phone like '%' || regexp_replace(v_search, '\s', '', 'g') || '%')
      order by o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)
    ) x)
  );
end;
$$;
revoke all on function public.admin_list_orders(public.order_status, text, integer, integer) from public, anon;
grant execute on function public.admin_list_orders(public.order_status, text, integer, integer) to authenticated;

-- 2. En-tête du menu « Plus » : nom de la personne connectée, ses rôles actifs, retours en attente.
create or replace function public.console_header()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'name', private.person_name(auth.uid()),
    'roles', (select coalesce(jsonb_agg(r.name order by r.name), '[]') from public.user_roles ur
              join public.roles r on r.id = ur.role_id and r.active
              where ur.user_id = auth.uid()),
    'returns_open', case when private.has_permission('orders.manage')
                         then (select count(*) from public.return_requests where status = 'pending') end
  );
end;
$$;
revoke all on function public.console_header() from public, anon;
grant execute on function public.console_header() to authenticated;

-- 3. Chiffres clés de la page Clients : total, nouveaux sur 7 jours, fidèles (2 commandes non annulées ou plus).
create or replace function public.customer_kpis()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (
    select jsonb_build_object(
      'total', count(*),
      'new_7d', count(*) filter (where p.created_at >= now() - interval '7 days'),
      'loyal', count(*) filter (where (select count(*) from public.orders o
                                       where o.owner_id = p.id and o.status <> 'cancelled') >= 2))
    from public.profiles p
    where not exists (select 1 from public.user_roles ur where ur.user_id = p.id)
  );
end;
$$;
revoke all on function public.customer_kpis() from public, anon;
grant execute on function public.customer_kpis() to authenticated;
