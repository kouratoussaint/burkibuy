-- =============================================================================
-- Jalon 7 · Lot 7.4 — Parcours de commande simplifié de la boutique (D20, D21 ; règles S2 et S3)
--   Commande d'articles de la boutique (aucune création ni modèle) :
--     Reçue → Confirmée par la boutique (orders.manage) → En préparation (production.manage)
--     → Prête au retrait ou En livraison (deliveries.manage) → Retirée ou Livrée.
--   Pas de contrôle technique ni de revue humaine : ils restent réservés aux créations personnalisées.
--   Stock (S2) : réservation à la confirmation, sortie au passage « En préparation » ; libération des
--   réservations restantes à l'annulation. S3 : une confirmation n'est jamais refusée pour manque de
--   stock ; l'équipe stock est alertée. La préparation exige les articles en stock.
--   Une commande annulée après sa préparation n'est pas remise en stock automatiquement (à décider).
-- =============================================================================

create or replace function private.is_shop_order(p_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not exists (
    select 1 from public.order_items i
    where i.order_id = p_order_id and (i.creation_version_id is not null or i.template_version_id is not null));
$$;
revoke all on function private.is_shop_order(uuid) from public;

create or replace function private.transition_precondition_ok(p_code text, p_order public.orders)
returns boolean
language plpgsql
stable
set search_path = ''
as $$
begin
  if p_code is null then
    return true;
  end if;
  return case p_code
    -- Module de revue humaine : avec la personnalisation. Aucune validation possible sans revue approuvée.
    when 'human_review_approved' then false
    when 'fulfillment_delivery' then p_order.fulfillment = 'delivery'
    when 'fulfillment_pickup' then p_order.fulfillment = 'pickup'
    when 'shop_order' then private.is_shop_order(p_order.id)
    when 'custom_order' then not private.is_shop_order(p_order.id)
    when 'shop_delivery' then p_order.fulfillment = 'delivery' and private.is_shop_order(p_order.id)
    when 'shop_pickup' then p_order.fulfillment = 'pickup' and private.is_shop_order(p_order.id)
    else false
  end;
end;
$$;
revoke all on function private.transition_precondition_ok(text, public.orders) from public;

alter table public.order_status_transitions drop constraint order_status_transitions_precondition_check;
alter table public.order_status_transitions add constraint order_status_transitions_precondition_check
  check (precondition in ('human_review_approved', 'fulfillment_delivery', 'fulfillment_pickup',
                          'shop_order', 'custom_order', 'shop_delivery', 'shop_pickup'));

insert into public.order_status_transitions (from_status, to_status, permission_code, precondition, requires_comment) values
  ('received', 'approved', 'orders.manage', 'shop_order', false),
  ('production_preparation', 'ready_for_pickup', 'deliveries.manage', 'shop_pickup', false),
  ('production_preparation', 'out_for_delivery', 'deliveries.manage', 'shop_delivery', false);
-- La fabrication ne concerne que les créations personnalisées.
update public.order_status_transitions set precondition = 'custom_order'
where from_status = 'production_preparation' and to_status = 'in_production';

create or replace function public.transition_order(
  p_order_id uuid,
  p_from public.order_status,
  p_to public.order_status,
  p_comment text default null
)
returns public.order_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_t public.order_status_transitions;
  v_comment text := nullif(trim(coalesce(p_comment, '')), '');
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or not private.has_permission('orders.read') then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if v_order.status <> p_from then
    raise exception 'La commande a changé de statut entre-temps : rechargez la fiche.' using errcode = '40001';
  end if;
  select * into v_t from public.order_status_transitions where from_status = p_from and to_status = p_to;
  if not found then
    raise exception 'Transition interdite.' using errcode = '22023';
  end if;
  if v_t.permission_code is null or not private.has_permission(v_t.permission_code) then
    raise exception 'Permission insuffisante pour cette transition.' using errcode = '42501';
  end if;
  if v_t.precondition is not null and not private.transition_precondition_ok(v_t.precondition, v_order) then
    raise exception '%', case v_t.precondition
      when 'human_review_approved' then 'La validation exige une revue humaine approuvée.'
      when 'shop_order' then 'Cette étape concerne les commandes d''articles de la boutique.'
      when 'custom_order' then 'Cette étape concerne les créations personnalisées.'
      else 'Cette étape ne correspond pas au mode de remise de la commande.' end
      using errcode = '22023';
  end if;
  if v_t.requires_comment and v_comment is null then
    raise exception 'Indiquez un motif.' using errcode = '22023';
  end if;
  if char_length(coalesce(v_comment, '')) > 500 then
    raise exception 'Motif trop long (500 caractères au plus).' using errcode = '22023';
  end if;

  update public.orders set status = p_to where id = p_order_id;
  if p_to = 'cancelled' then
    update public.change_requests set status = 'withdrawn' where order_id = p_order_id and status = 'pending';
  end if;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (p_order_id, p_from, p_to, auth.uid(),
          case when p_to = 'cancelled' then 'Annulée par la boutique : ' || v_comment else v_comment end);
  return p_to;
end;
$$;

-- -----------------------------------------------------------------------------
-- Stock (S2, S3) au changement de statut
-- -----------------------------------------------------------------------------
insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('team.stock.shortage', 'orders', 'team', 'Stock insuffisant',
   'La commande {{numero}} est confirmée mais des articles manquent en stock : {{manque}}.',
   'Stock insuffisant pour une commande confirmée.', 'Équipe (stock) : manque à la confirmation d''une commande')
on conflict (code) do nothing;

-- Quantités encore réservées par une commande, par variante (réservations − libérations − sorties).
create or replace function private.order_reserved(p_order_id uuid)
returns table (variant_id uuid, quantity integer)
language sql
stable
security definer
set search_path = ''
as $$
  select m.variant_id, sum(m.quantity)::integer
  from public.stock_movements m
  where m.order_id = p_order_id and m.kind in ('reservation', 'release', 'consumption')
  group by m.variant_id
  having sum(m.quantity) > 0;
$$;
revoke all on function private.order_reserved(uuid) from public;

create or replace function private.order_stock_on_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  v_short integer;
  v_missing text := '';
  v_user uuid;
  v_on_hand integer;
begin
  if new.status = old.status then
    return null;
  end if;
  if new.status = 'approved' then
    for r in
      select l.variant_id, sum(l.quantity)::integer as q,
             concat_ws(' · ', min(i.product_name), min(l.color_name), min(l.size)) as label
      from public.order_item_lines l
      join public.order_items i on i.id = l.order_item_id
      where i.order_id = new.id
      group by l.variant_id
      order by min(i.position)
    loop
      v_short := private.stock_reserve(r.variant_id, r.q, new.id);
      if v_short > 0 then
        v_missing := v_missing || case when v_missing = '' then '' else ', ' end
                     || r.label || ' (manque ' || v_short || ')';
      end if;
    end loop;
    if v_missing <> '' then
      for v_user in select private.users_with_permission('stock.manage') loop
        perform private.notify(v_user, 'team.stock.shortage',
          jsonb_build_object('numero', new.number, 'manque', v_missing),
          jsonb_build_object('route', '/admin/commandes/' || new.id, 'order_id', new.id));
      end loop;
    end if;
  elsif new.status = 'production_preparation' then
    for r in
      select o.variant_id, o.quantity as q, v.sku
      from private.order_reserved(new.id) o
      join public.product_variants v on v.id = o.variant_id
    loop
      select coalesce(s.on_hand, 0) into v_on_hand from public.stock_levels s where s.variant_id = r.variant_id;
      if coalesce(v_on_hand, 0) < r.q then
        raise exception 'Stock insuffisant pour préparer la commande : % article(s) % en stock, % nécessaire(s). Enregistrez d''abord la réception dans Stock.',
          coalesce(v_on_hand, 0), r.sku, r.q using errcode = '22023';
      end if;
      perform private.stock_consume(r.variant_id, r.q, new.id);
    end loop;
  elsif new.status = 'cancelled' then
    for r in select * from private.order_reserved(new.id) loop
      perform private.stock_release(r.variant_id, r.quantity, new.id);
    end loop;
  end if;
  return null;
end;
$$;
revoke all on function private.order_stock_on_status() from public;
create trigger orders_stock_on_status after update of status on public.orders
  for each row execute function private.order_stock_on_status();

-- -----------------------------------------------------------------------------
-- Messages aux clients adaptés à la boutique (modèles non retouchés par l'équipe seulement)
-- -----------------------------------------------------------------------------
update public.notification_templates set
  body_tpl = 'Votre commande {{numero}} a bien été reçue. La boutique va la confirmer.'
where code = 'order.received' and updated_by is null;
update public.notification_templates set
  title_tpl = 'Commande confirmée', body_tpl = 'La boutique a confirmé votre commande {{numero}}.',
  push_body_tpl = 'Votre commande a été confirmée.', description = 'Client : commande confirmée par la boutique'
where code = 'order.approved' and updated_by is null;
update public.notification_templates set
  title_tpl = 'En préparation', body_tpl = 'Votre commande {{numero}} est en préparation.',
  push_body_tpl = 'Votre commande est en préparation.', description = 'Client : commande en préparation'
where code = 'order.in_production' and updated_by is null;
update public.notification_templates set
  body_tpl = 'La commande {{numero}} vient d''être passée ({{total}}).', push_body_tpl = 'Nouvelle commande à confirmer.'
where code = 'team.order.received' and updated_by is null;
