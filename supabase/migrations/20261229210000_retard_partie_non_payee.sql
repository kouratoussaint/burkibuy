-- Correction du 29/12/2026 (trouvée pendant l'audit des consoles) : une partie payée à la commande et pas encore
-- payée n'a pas de released_at ; « en retard » valait alors null et la liste des commandes de la console Web ne
-- s'affichait plus (champ attendu oui ou non). Une commande que le vendeur n'a pas encore reçue n'est jamais en retard.
create or replace function private.order_is_late(o public.orders)
 returns boolean
 language sql
 stable security definer
 set search_path to ''
as $function$ select coalesce(o.status = 'received' and not private.is_platform_shop(o.shop_id)
             and o.released_at < now() - make_interval(hours => private.order_late_hours()), false) $function$;

-- Même correction pour les captures d'une seule partie : « cod_enabled » manquait et la liste des captures de la
-- console Web ne s'affichait plus (champ attendu oui ou non).
CREATE OR REPLACE FUNCTION public.pending_payment_proofs()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'order_id', p.order_id, 'number', case when p.group_wide then coalesce(o.group_number, o.number) else o.number end, 'method', p.method, 'amount_fcfa', p.amount_fcfa,
      'image_path', p.image_path, 'created_at', p.created_at, 'customer', coalesce(private.person_name(o.owner_id), 'Compte supprimé'),
      'total_fcfa', o.total_fcfa, 'balance_fcfa', case when p.group_wide then private.order_group_balance(o.group_id) else greatest(o.total_fcfa - private.order_paid(o.id), 0) end,
      'group_wide', p.group_wide, 'parts', case when p.group_wide then (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'number', g.number, 'shop', s.name,
               'due_fcfa', greatest(g.total_fcfa - private.order_paid(g.id), 0), 'awaiting_payment', g.released_at is null,
               'cod_enabled', s.cod_enabled,
               -- Pré-cochée : celles que le client a voulu payer, sinon les parties payées d'abord.
               'intended', case when p.part_ids is not null then g.id = any (p.part_ids) else g.released_at is null end) order by g.part), '[]')
             from public.orders g join public.shops s on s.id = g.shop_id where g.group_id = o.group_id and g.status <> 'cancelled')
             else jsonb_build_array(jsonb_build_object('id', o.id, 'number', o.number, 'shop', (select name from public.shops where id = o.shop_id),
               'due_fcfa', greatest(o.total_fcfa - private.order_paid(o.id), 0), 'awaiting_payment', o.released_at is null,
               'cod_enabled', coalesce((select s2.cod_enabled from public.shops s2 where s2.id = o.shop_id), false), 'intended', true)) end)
      order by p.created_at), '[]')
    from public.payment_proofs p join public.orders o on o.id = p.order_id
    where p.status = 'pending');
end;
$function$;
CREATE OR REPLACE FUNCTION public.admin_payment_proofs(p_status text DEFAULT NULL::text, p_limit integer DEFAULT 100, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_status is not null and p_status not in ('pending', 'validated', 'rejected') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select jsonb_build_object(
                 'all', count(*), 'pending', count(*) filter (where status = 'pending'),
                 'validated', count(*) filter (where status = 'validated'),
                 'rejected', count(*) filter (where status = 'rejected'))
               from public.payment_proofs),
    'items', (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
      select p.id, p.order_id, case when p.group_wide then coalesce(o.group_number, o.number) else o.number end as number, p.method, p.amount_fcfa, p.image_path, p.status, p.reject_reason,
             p.created_at, p.reviewed_at, private.person_name(p.reviewed_by) as reviewed_by,
             pa.receipt_number, pa.amount_fcfa as validated_fcfa,
             o.owner_id as customer_id, coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer,
             case when p.group_wide then private.order_group_balance(o.group_id) else greatest(o.total_fcfa - private.order_paid(o.id), 0) end as balance_fcfa,
             p.group_wide, case when p.group_wide then (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'number', g.number, 'shop', s.name,
               'due_fcfa', greatest(g.total_fcfa - private.order_paid(g.id), 0), 'awaiting_payment', g.released_at is null,
               'cod_enabled', s.cod_enabled,
               -- Pré-cochée : celles que le client a voulu payer, sinon les parties payées d'abord.
               'intended', case when p.part_ids is not null then g.id = any (p.part_ids) else g.released_at is null end) order by g.part), '[]')
             from public.orders g join public.shops s on s.id = g.shop_id where g.group_id = o.group_id and g.status <> 'cancelled')
             else jsonb_build_array(jsonb_build_object('id', o.id, 'number', o.number, 'shop', (select name from public.shops where id = o.shop_id),
               'due_fcfa', greatest(o.total_fcfa - private.order_paid(o.id), 0), 'awaiting_payment', o.released_at is null,
               'cod_enabled', coalesce((select s2.cod_enabled from public.shops s2 where s2.id = o.shop_id), false), 'intended', true)) end as parts
      from public.payment_proofs p
      join public.orders o on o.id = p.order_id
      left join public.payments pa on pa.id = p.payment_id
      where p_status is null or p.status = p_status
      order by p.created_at desc
      limit least(greatest(coalesce(p_limit, 100), 1), 300) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$function$;
