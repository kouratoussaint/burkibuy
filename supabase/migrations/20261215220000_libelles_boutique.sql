-- Libellés : « atelier » remplacé par « boutique » dans les textes vus par les clients (demande du 15/12/2026).
-- Fonctions redéfinies à l'identique, seuls les messages changent. Modèles de notification : seuls les textes
-- qui contiennent « atelier » sont réécrits.

create or replace function public.cancel_order(p_order_id uuid, p_reason text default null)
returns public.order_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
begin
  select * into v_order from public.orders where id = p_order_id and owner_id = v_uid for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if v_order.status = 'cancelled' then
    return v_order.status;
  end if;
  if not private.order_status_allowed('orders.client_cancel_statuses', v_order.status) then
    raise exception 'Cette commande ne peut plus être annulée depuis l''application : contactez la boutique.'
      using errcode = '22023';
  end if;
  if char_length(coalesce(p_reason, '')) > 500 then
    raise exception 'Motif trop long (500 caractères au plus).' using errcode = '22023';
  end if;
  update public.orders set status = 'cancelled' where id = p_order_id;
  update public.change_requests set status = 'withdrawn' where order_id = p_order_id and status = 'pending';
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (p_order_id, v_order.status, 'cancelled', v_uid,
          'Annulée par le client' || coalesce(' : ' || nullif(trim(p_reason), ''), ''));
  return 'cancelled';
end;
$$;

create or replace function public.request_order_change(
  p_order_id uuid,
  p_message text,
  p_order_item_id uuid default null,
  p_propose_latest_version boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_item public.order_items;
  v_version uuid;
  v_lines jsonb;
  v_quote jsonb;
  v_id uuid;
begin
  select * into v_order from public.orders where id = p_order_id and owner_id = v_uid for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if not private.order_status_allowed('orders.change_request_statuses', v_order.status) then
    raise exception 'La commande est déjà en fabrication : contactez la boutique.' using errcode = '22023';
  end if;
  if exists (select 1 from public.change_requests where order_id = p_order_id and status = 'pending') then
    raise exception 'Une demande est déjà en attente pour cette commande.' using errcode = '22023';
  end if;
  if char_length(trim(coalesce(p_message, ''))) not between 3 and 1000 then
    raise exception 'Décrivez la modification souhaitée (3 à 1 000 caractères).' using errcode = '22023';
  end if;
  if p_order_item_id is not null then
    select * into v_item from public.order_items where id = p_order_item_id and order_id = p_order_id;
    if not found then
      raise exception 'Article introuvable dans cette commande.' using errcode = 'P0002';
    end if;
  end if;

  if coalesce(p_propose_latest_version, false) then
    if v_item.creation_version_id is null then
      raise exception 'Choisissez un article personnalisé pour proposer une nouvelle version.' using errcode = '22023';
    end if;
    select c.current_version_id into v_version
    from public.creation_versions cv join public.creations c on c.id = cv.creation_id
    where cv.id = v_item.creation_version_id and c.owner_id = v_uid;
    if v_version is null or v_version = v_item.creation_version_id then
      raise exception 'Enregistrez d''abord une nouvelle version de la création.' using errcode = '22023';
    end if;
    select jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity)) into v_lines
    from public.order_item_lines l where l.order_item_id = v_item.id;
    v_quote := public.compute_quote(v_item.product_id, v_lines, p_creation_version_id => v_version,
                                    p_techniques => v_item.techniques, p_save => true);
  end if;

  insert into public.change_requests (order_id, order_item_id, requested_by, message, proposed_creation_version_id,
                                      proposed_quote_id, price_delta_fcfa)
  values (p_order_id, p_order_item_id, v_uid, trim(p_message), v_version, (v_quote ->> 'quote_id')::uuid,
          (v_quote ->> 'total_fcfa')::integer - v_item.total_fcfa)
  returning id into v_id;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (p_order_id, v_order.status, v_order.status, v_uid, 'Demande de modification envoyée');
  return v_id;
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
  if v_t.precondition is not null and not private.transition_precondition_ok(v_t.precondition, v_order) then
    raise exception '%', case v_t.precondition
      when 'human_review_approved' then 'La validation exige une revue humaine approuvée.'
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

update public.notification_templates
set title_tpl = replace(replace(title_tpl, 'L''atelier', 'La boutique'), 'l''atelier', 'la boutique'),
    body_tpl = replace(replace(body_tpl, 'L''atelier', 'La boutique'), 'l''atelier', 'la boutique'),
    push_body_tpl = replace(replace(push_body_tpl, 'L''atelier', 'La boutique'), 'l''atelier', 'la boutique'),
    description = replace(replace(description, 'L''atelier', 'La boutique'), 'l''atelier', 'la boutique')
where (title_tpl || body_tpl || push_body_tpl || description) ilike '%atelier%';

update public.pricing_rule_sets
set notes = replace(notes, 'tarifs de l''atelier', 'tarifs de la boutique')
where status = 'draft' and notes like '%tarifs de l''atelier%';
