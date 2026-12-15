-- Lot 8.6 : rapport « commandé / encaissé » par commande, exportable (CSV dans l'admin Web).
--
-- Accès : stats.finance. Une ligne par commande créée sur la période (jours de Ouagadougou, un an au plus) :
-- montant commandé (0 si annulée), encaissé (encaissements non annulés, toutes dates), reste à payer.
create or replace function public.admin_orders_report(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('stats.finance') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if p_to - p_from > 365 then
    raise exception 'Choisissez une période d''un an au plus.' using errcode = '22023';
  end if;

  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'number', o.number,
      'day', private.local_day(o.created_at),
      'customer', coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''), o.contact_phone),
      'status', o.status,
      'fulfillment', o.fulfillment,
      'total_fcfa', o.total_fcfa,
      'ordered_fcfa', case when o.status = 'cancelled' then 0 else o.total_fcfa end,
      'paid_fcfa', x.paid,
      'balance_fcfa', case when o.status = 'cancelled' then 0 else greatest(o.total_fcfa - x.paid, 0) end)
      order by o.created_at, o.number), '[]')
    from public.orders o
    left join public.profiles p on p.id = o.owner_id
    cross join lateral (select private.order_paid(o.id) as paid) x
    where private.local_day(o.created_at) between p_from and p_to
  );
end;
$$;
revoke all on function public.admin_orders_report(date, date) from public, anon;
grant execute on function public.admin_orders_report(date, date) to authenticated;
