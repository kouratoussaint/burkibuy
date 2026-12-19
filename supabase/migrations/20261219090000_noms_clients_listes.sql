-- Lot R1 (D110, 19/12/2026) : le nom du client dans le journal des paiements et dans les retours.
-- Ces deux listes n'en renvoyaient pas : l'aperçu client (D106) s'ouvrait sur un lien « Client ».
-- Nom affiché : private.person_name (nom et prénom, sinon e-mail, sinon WhatsApp) ; « Compte supprimé » si le
-- compte n'existe plus (commande anonymisée, lot 9.2).

create or replace function public.admin_list_payments(p_from date default current_date, p_to date default current_date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.has_permission('payments.record') or private.has_permission('payments.void')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                'id', p.id, 'receipt_number', p.receipt_number, 'order_id', p.order_id, 'order_number', o.number,
                'customer_id', o.owner_id,
                'customer_name', coalesce(private.person_name(o.owner_id), 'Compte supprimé'),
                'amount_fcfa', p.amount_fcfa, 'method', p.method, 'reference', p.reference, 'note', p.note,
                'received_at', p.received_at, 'received_by', private.person_name(p.received_by),
                'voided', p.voided_at is not null, 'void_reason', p.void_reason) order by p.received_at desc), '[]')
              from public.payments p join public.orders o on o.id = p.order_id
              where p.received_at >= p_from and p.received_at < p_to + 1),
    'total_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.payments
                   where voided_at is null and received_at >= p_from and received_at < p_to + 1),
    'by_method', (select coalesce(jsonb_object_agg(method, total), '{}') from (
                    select method, sum(amount_fcfa) as total from public.payments
                    where voided_at is null and received_at >= p_from and received_at < p_to + 1 group by method) m),
    'can_void', private.has_permission('payments.void'));
end;
$$;
revoke all on function public.admin_list_payments(date, date) from public, anon;
grant execute on function public.admin_list_payments(date, date) to authenticated;

-- Retours à traiter (en attente ou acceptés), avec la commande et le client. Même droit que la lecture des retours
-- par l'équipe (politique return_requests_read : orders.manage).
create or replace function public.admin_open_returns()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
            'id', r.id, 'order_id', r.order_id, 'order_item_id', r.order_item_id, 'reason', r.reason, 'wish', r.wish,
            'description', r.description, 'photo_path', r.photo_path, 'status', r.status, 'staff_note', r.staff_note,
            'created_at', r.created_at, 'decided_at', r.decided_at,
            'orders', jsonb_build_object('number', o.number),
            'customer_id', o.owner_id,
            'customer_name', coalesce(private.person_name(o.owner_id), 'Compte supprimé'))
          order by r.created_at), '[]')
          from public.return_requests r join public.orders o on o.id = r.order_id
          where r.status in ('pending', 'accepted'));
end;
$$;
revoke all on function public.admin_open_returns() from public, anon;
grant execute on function public.admin_open_returns() to authenticated;
