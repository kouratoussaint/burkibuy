-- =============================================================================
-- Jalon 8 · Lot 8.2 — Livraisons
--   Un responsable des commandes (orders.manage) confie une commande à livrer à un livreur
--   (deliveries.manage) et fixe la date prévue ; le livreur voit ses livraisons, part en livraison, note la
--   remise ou l'échec (motif) et peut reporter la date de ses propres livraisons. Une livraison confiée n'est
--   menée que par son livreur (ou par un responsable). Le client voit la date prévue.
-- =============================================================================

alter table public.orders
  add column courier_id uuid references auth.users (id) on delete set null,
  add column delivery_date date;
create index orders_courier_idx on public.orders (courier_id, status) where courier_id is not null;

create or replace function private.person_name(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''), u.email)
  from auth.users u left join public.profiles p on p.id = u.id
  where u.id = p_user;
$$;
revoke all on function private.person_name(uuid) from public;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('team.delivery.assigned', 'orders', 'team', 'Livraison confiée',
   'La commande {{numero}} vous est confiée pour livraison{{date}}.', 'Une livraison vous est confiée.',
   'Équipe (livreur) : livraison confiée')
on conflict (code) do nothing;

create or replace function public.get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_staff boolean := private.has_permission('orders.read');
begin
  select * into v_order from public.orders where id = p_order_id;
  if not found or (v_order.owner_id is distinct from v_uid and not v_staff) then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'id', v_order.id, 'number', v_order.number, 'status', v_order.status, 'fulfillment', v_order.fulfillment,
    'address', v_order.address, 'contact_phone', v_order.contact_phone, 'note', v_order.note,
    'items_total_fcfa', v_order.items_total_fcfa, 'delivery_fee_fcfa', v_order.delivery_fee_fcfa,
    'total_fcfa', v_order.total_fcfa, 'is_sample_pricing', v_order.is_sample_pricing,
    'created_at', v_order.created_at,
    'delivery_date', v_order.delivery_date,
    'pickup_place', (select value from public.app_settings where key = 'orders.pickup_place'),
    'can_cancel', v_order.owner_id = v_uid
                  and private.order_status_allowed('orders.client_cancel_statuses', v_order.status),
    'can_request_change', v_order.owner_id = v_uid
                  and private.order_status_allowed('orders.change_request_statuses', v_order.status)
                  and not exists (select 1 from public.change_requests r
                                  where r.order_id = v_order.id and r.status = 'pending'),
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', i.id, 'position', i.position, 'product_name', i.product_name, 'title', i.title,
        'quantity', i.quantity, 'total_fcfa', i.total_fcfa, 'techniques', i.techniques,
        'creation_version_id', i.creation_version_id, 'template_version_id', i.template_version_id,
        'version_no', cv.version_no,
        -- Dernière version enregistrée de la création, si elle diffère (proposable en modification).
        'newer_version_no', case when c.current_version_id is distinct from i.creation_version_id
                                 and c.owner_id = v_uid then nv.version_no end,
        'lines', (select coalesce(jsonb_agg(jsonb_build_object('size', l.size, 'color_name', l.color_name,
                    'quantity', l.quantity) order by l.size), '[]')
                  from public.order_item_lines l where l.order_item_id = i.id),
        'product_id', i.product_id,
        -- Avis du client sur cette ligne (lot 7.3) et possibilité d'en donner un.
        'review', (select jsonb_build_object('id', r.id, 'rating', r.rating, 'comment', r.comment,
                                             'status', r.status, 'hidden_reason', r.hidden_reason)
                   from public.product_reviews r where r.order_item_id = i.id),
        'can_review', v_order.owner_id = v_uid and v_order.status in ('delivered', 'collected', 'closed')
      ) order by i.position), '[]')
      from public.order_items i
      left join public.creation_versions cv on cv.id = i.creation_version_id
      left join public.creations c on c.id = cv.creation_id
      left join public.creation_versions nv on nv.id = c.current_version_id
      where i.order_id = v_order.id),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('to_status', e.to_status, 'comment', e.comment,
        'created_at', e.created_at) order by e.id), '[]')
      from public.order_events e where e.order_id = v_order.id and (e.client_visible or v_staff)),
    'change_requests', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'message', r.message,
        'status', r.status, 'order_item_id', r.order_item_id, 'price_delta_fcfa', r.price_delta_fcfa,
        'proposed_version_no', pv.version_no, 'decision_note', r.decision_note, 'created_at', r.created_at)
        order by r.created_at desc), '[]')
      from public.change_requests r left join public.creation_versions pv on pv.id = r.proposed_creation_version_id
      where r.order_id = v_order.id)
  );
end;
$$;

create or replace function public.admin_get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_order from public.orders where id = p_order_id;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return public.get_order(p_order_id) || jsonb_build_object(
    'customer', (select jsonb_build_object('name', nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''),
                                           'whatsapp', p.whatsapp_e164, 'email', u.email)
                 from public.profiles p join auth.users u on u.id = p.id where p.id = v_order.owner_id),
    'notes', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'created_at', n.created_at,
                'author', nullif(trim(concat_ws(' ', a.first_name, a.last_name)), '')) order by n.created_at), '[]')
              from public.order_notes n left join public.profiles a on a.id = n.author_id
              where n.order_id = p_order_id),
    'transitions', private.available_transitions(v_order),
    'can_decide_changes', private.has_permission('orders.manage'),
    'delivery', case when v_order.fulfillment = 'delivery' then jsonb_build_object(
      'courier_id', v_order.courier_id,
      'courier_name', private.person_name(v_order.courier_id),
      'date', v_order.delivery_date,
      'can_assign', private.has_permission('orders.manage'),
      'couriers', (select coalesce(jsonb_agg(jsonb_build_object('id', c, 'name', private.person_name(c))
                                             order by private.person_name(c)), '[]')
                   from private.users_with_permission('deliveries.manage') c)) end,
    'updated_at', v_order.updated_at
  );
end;
$$;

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
  -- Une livraison confiée à un livreur n'est menée que par lui (ou par un responsable des commandes).
  if p_to in ('out_for_delivery', 'delivered', 'delivery_failed', 'returned') and v_order.courier_id is not null
     and v_order.courier_id is distinct from auth.uid() and not private.has_permission('orders.manage') then
    raise exception 'Cette livraison est confiée à un autre livreur.' using errcode = '42501';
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

-- Livreur et date prévue d'une commande à livrer.
create or replace function public.set_order_delivery(p_order_id uuid, p_courier_id uuid, p_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_manager boolean := private.has_permission('orders.manage');
  v_date text;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or not private.has_permission('orders.read') then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if not v_manager then
    -- Le livreur ne change que la date de ses propres livraisons.
    if not private.has_permission('deliveries.manage') or v_order.courier_id is distinct from auth.uid()
       or p_courier_id is distinct from v_order.courier_id then
      raise exception 'Permission insuffisante.' using errcode = '42501';
    end if;
  end if;
  if v_order.fulfillment <> 'delivery' then
    raise exception 'Cette commande est à retirer à la boutique.' using errcode = '22023';
  end if;
  if v_order.status in ('delivered', 'collected', 'closed', 'cancelled') then
    raise exception 'Cette commande est déjà terminée.' using errcode = '22023';
  end if;
  if p_courier_id is not null and not exists (
       select 1 from private.users_with_permission('deliveries.manage') u where u = p_courier_id) then
    raise exception 'Choisissez un membre de l''équipe chargé des livraisons.' using errcode = '22023';
  end if;
  if p_date is not null and p_date < current_date then
    raise exception 'La date prévue ne peut pas être passée.' using errcode = '22023';
  end if;
  update public.orders set courier_id = p_courier_id, delivery_date = p_date where id = p_order_id;
  v_date := case when p_date is null then '' else ' le ' || to_char(p_date, 'DD/MM/YYYY') end;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (p_order_id, v_order.status, v_order.status, auth.uid(),
          'Livraison : ' || coalesce(private.person_name(p_courier_id), 'aucun livreur')
            || case when p_date is null then '' else ', prévue le ' || to_char(p_date, 'DD/MM/YYYY') end,
          false);
  if p_courier_id is not null and p_courier_id is distinct from v_order.courier_id then
    perform private.notify(p_courier_id, 'team.delivery.assigned',
      jsonb_build_object('numero', v_order.number, 'date', v_date),
      jsonb_build_object('route', '/admin/livraisons', 'order_id', v_order.id));
  end if;
end;
$$;
revoke all on function public.set_order_delivery(uuid, uuid, date) from public, anon;
grant execute on function public.set_order_delivery(uuid, uuid, date) to authenticated;

-- Livraisons à faire : celles du livreur connecté, ou toutes (p_all) pour un responsable.
create or replace function public.courier_deliveries(p_all boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_all boolean := coalesce(p_all, false) and private.has_permission('orders.manage');
begin
  if not private.has_permission('deliveries.manage') and not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.sort_date, x.number), '[]') from (
    select o.id, o.number, o.status, o.address, o.contact_phone, o.total_fcfa, o.delivery_date, o.courier_id,
           coalesce(o.delivery_date, '9999-12-31'::date) as sort_date,
           private.person_name(o.courier_id) as courier_name,
           nullif(trim(concat_ws(' ', p.first_name, p.last_name)), '') as customer_name,
           (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
           private.available_transitions(o) as transitions
    from public.orders o
    left join public.profiles p on p.id = o.owner_id
    where o.fulfillment = 'delivery'
      and (v_all or o.courier_id = auth.uid())
      and (o.status in ('approved', 'production_preparation', 'ready', 'out_for_delivery', 'delivery_failed', 'returned')
           or (o.status = 'delivered' and o.updated_at >= current_date))
  ) x);
end;
$$;
revoke all on function public.courier_deliveries(boolean) from public, anon;
grant execute on function public.courier_deliveries(boolean) to authenticated;

-- Livreurs proposés à l'affectation (responsables des commandes).
create or replace function public.delivery_couriers()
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
  return (select coalesce(jsonb_agg(jsonb_build_object('id', c, 'name', private.person_name(c))
                                    order by private.person_name(c)), '[]')
          from private.users_with_permission('deliveries.manage') c);
end;
$$;
revoke all on function public.delivery_couriers() from public, anon;
grant execute on function public.delivery_couriers() to authenticated;
