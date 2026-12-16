-- Reçu PDF (16/12/2026) : contenu d'un reçu d'encaissement pour le client (sa commande) et pour l'équipe.
-- Le PDF est fabriqué sur l'appareil (application, console Web) ; le serveur donne seulement les données autorisées.
-- En-tête : nom de la boutique et WhatsApp réglé dans Paramètres (support.whatsapp_e164), rien d'autre (D65).
create or replace function public.get_receipt(p_payment_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_pay public.payments;
  v_order public.orders;
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  select * into v_pay from public.payments where id = p_payment_id;
  if not found then
    raise exception 'Reçu introuvable.' using errcode = 'P0002';
  end if;
  select * into v_order from public.orders where id = v_pay.order_id;
  if v_order.owner_id is distinct from auth.uid()
     and not (private.has_permission('orders.read') or private.has_permission('payments.record')
              or private.has_permission('payments.void')) then
    raise exception 'Reçu introuvable.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'shop', jsonb_build_object(
      'name', 'MON MOOD.',
      'whatsapp', (select nullif(value #>> '{}', '') from public.app_settings where key = 'support.whatsapp_e164')),
    'receipt_number', v_pay.receipt_number,
    'received_at', v_pay.received_at,
    'amount_fcfa', v_pay.amount_fcfa,
    'method', v_pay.method,
    'reference', v_pay.reference,
    'voided', v_pay.voided_at is not null,
    'void_reason', v_pay.void_reason,
    'received_by', (select private.person_name(v_pay.received_by)),
    'order', jsonb_build_object(
      'number', v_order.number,
      'created_at', v_order.created_at,
      'fulfillment', v_order.fulfillment,
      'items_total_fcfa', v_order.items_total_fcfa,
      'delivery_fee_fcfa', v_order.delivery_fee_fcfa,
      'total_fcfa', v_order.total_fcfa,
      'customer', coalesce(private.person_name(v_order.owner_id), 'Client'),
      'phone', v_order.contact_phone,
      'items', (select coalesce(jsonb_agg(jsonb_build_object('title', i.title, 'quantity', i.quantity,
                                                             'total_fcfa', i.total_fcfa) order by i.position), '[]')
                from public.order_items i where i.order_id = v_order.id)),
    -- Payé et reste à la date du reçu (encaissements non annulés reçus jusqu'à lui) et aujourd'hui.
    'paid_at_receipt_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                             where p.order_id = v_order.id and p.voided_at is null and p.received_at <= v_pay.received_at),
    'paid_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                  where p.order_id = v_order.id and p.voided_at is null)
  );
end;
$$;
revoke all on function public.get_receipt(uuid) from public, anon;
grant execute on function public.get_receipt(uuid) to authenticated;
