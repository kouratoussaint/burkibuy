-- « Commande clôturée » devient « commande terminée » (demande du 29/12/2026, B80).
-- Libellé du statut closed côté serveur, message de l'étape, et messages déjà enregistrés.

CREATE OR REPLACE FUNCTION private.order_status_label(p order_status)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case p
    when 'received' then 'Reçue' when 'technical_check' then 'Contrôle technique' when 'human_review' then 'Revue humaine'
    when 'correction_requested' then 'Correction demandée' when 'approved' then 'Confirmée'
    when 'production_preparation' then 'En préparation' when 'in_production' then 'En production'
    when 'quality_control' then 'Contrôle qualité' when 'ready' then 'Prête' when 'ready_for_pickup' then 'Prête au retrait'
    when 'out_for_delivery' then 'En livraison' when 'delivered' then 'Livrée' when 'collected' then 'Retirée'
    when 'delivery_failed' then 'Livraison échouée' when 'returned' then 'Retournée' when 'closed' then 'Terminée'
    when 'cancelled' then 'Annulée' end;
$function$;

CREATE OR REPLACE FUNCTION private.order_close_if_paid(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if v_order.status in ('delivered', 'collected') and private.order_paid(p_order_id) >= v_order.total_fcfa then
    update public.orders set status = 'closed' where id = p_order_id;
    insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
    values (p_order_id, v_order.status, 'closed', null, 'Commande remise et payée : terminée', true);
  end if;
end;
$function$;

update public.order_events
set comment = 'Commande remise et payée : terminée'
where comment = 'Commande remise et payée : clôturée';
