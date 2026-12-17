-- Lot C2 (17/12/2026) : l'équipe modifie une commande avant sa préparation (articles, quantités, frais de livraison,
-- remise). Totaux recalculés par le serveur, réservation de stock ajustée, client prévenu, modification journalisée.

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('order.updated', 'orders', 'client', 'Commande modifiée',
   'La boutique a modifié votre commande {{numero}}. Nouveau total : {{total}}.',
   'Votre commande a été modifiée.', 'Client : commande modifiée par la boutique (lot C2)')
on conflict (code) do nothing;

-- Étapes où la commande est encore modifiable : avant la préparation (les articles ne sont pas encore sortis du stock).
create or replace function private.order_editable(p_status public.order_status)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_status in ('received', 'technical_check', 'human_review', 'correction_requested', 'approved');
$$;
revoke all on function private.order_editable(public.order_status) from public, anon;

create or replace function public.admin_update_order(
  p_order_id uuid,
  p_items jsonb default null,
  p_delivery_fee integer default null,
  p_discount integer default null,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_before jsonb;
  v_lines_before jsonb;
  v_item jsonb;
  v_quote jsonb;
  v_quotes jsonb := '[]';
  v_items_total integer;
  v_fee integer;
  v_discount integer;
  v_position integer := 0;
  v_item_id uuid;
  v_entry jsonb;
  v_name text;
  r record;
  v_changes text[] := '{}';
  v_reason text := nullif(btrim(p_reason), '');
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if not private.order_editable(v_order.status) then
    raise exception 'Commande déjà en préparation : elle ne peut plus être modifiée.' using errcode = '22023';
  end if;
  if char_length(v_reason) > 300 then
    raise exception 'Motif trop long (300 caractères au plus).' using errcode = '22023';
  end if;

  v_before := jsonb_build_object(
    'items', (select coalesce(jsonb_agg(jsonb_build_object('product', i.product_name, 'total_fcfa', i.total_fcfa,
               'lines', (select jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'color', l.color_name,
                          'size', l.size, 'quantity', l.quantity)) from public.order_item_lines l where l.order_item_id = i.id))
               order by i.position), '[]') from public.order_items i where i.order_id = p_order_id),
    'items_total_fcfa', v_order.items_total_fcfa, 'delivery_fee_fcfa', v_order.delivery_fee_fcfa,
    'discount_fcfa', v_order.discount_fcfa, 'total_fcfa', v_order.total_fcfa);
  v_items_total := v_order.items_total_fcfa;
  select jsonb_agg(jsonb_build_array(x.variant_id, x.q) order by x.variant_id) into v_lines_before
  from (select l.variant_id, sum(l.quantity)::integer as q from public.order_item_lines l
        join public.order_items i on i.id = l.order_item_id where i.order_id = p_order_id group by l.variant_id) x;

  -- Articles : la liste complète remplace l'ancienne.
  if p_items is not null then
    if exists (select 1 from public.order_items where order_id = p_order_id and creation_version_id is not null) then
      raise exception 'Commande personnalisée : ses articles se modifient avec une demande de modification.'
        using errcode = '22023';
    end if;
    if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) not between 1 and 50 then
      raise exception 'Gardez au moins un article (pour tout retirer, annulez la commande).' using errcode = '22023';
    end if;
    -- Commande confirmée : on rend d'abord sa réservation, pour que le contrôle de stock la compte comme libre.
    if v_order.status = 'approved' then
      for r in select * from private.order_reserved(p_order_id) loop
        perform private.stock_release(r.variant_id, r.quantity, p_order_id);
      end loop;
    end if;
    v_items_total := 0;
    for v_item in select e from jsonb_array_elements(p_items) e loop
      begin
        v_quote := public.compute_quote((v_item ->> 'product_id')::uuid, coalesce(v_item -> 'lines', '[]'), p_save => true);
      exception when sqlstate '22023' or sqlstate 'P0002' then
        raise exception '« % » : %', coalesce((select name from public.products where id = (v_item ->> 'product_id')::uuid),
          'Article'), sqlerrm using errcode = '22023';
      end;
      v_quotes := v_quotes || jsonb_build_object('product_id', v_item ->> 'product_id', 'quote', v_quote);
      v_items_total := v_items_total + (v_quote ->> 'total_fcfa')::integer;
    end loop;
    delete from public.order_items where order_id = p_order_id;
    for v_entry in select e from jsonb_array_elements(v_quotes) e loop
      v_position := v_position + 1;
      select name into v_name from public.products where id = (v_entry ->> 'product_id')::uuid;
      insert into public.order_items (order_id, position, product_id, product_name, title, techniques, quantity, quote_id,
                                      total_fcfa, price_detail)
      values (p_order_id, v_position, (v_entry ->> 'product_id')::uuid, v_name, v_name, '{}',
              (v_entry #>> '{quote,quantity}')::integer, (v_entry #>> '{quote,quote_id}')::uuid,
              (v_entry #>> '{quote,total_fcfa}')::integer, (v_entry -> 'quote') - 'quote_id' - 'expires_at')
      returning id into v_item_id;
      insert into public.order_item_lines (order_item_id, variant_id, sku, size, color_name, quantity)
      select v_item_id, v.id, v.sku, v.size, v.color_name, (l ->> 'quantity')::integer
      from jsonb_array_elements(v_entry #> '{quote,variants}') l
      join public.product_variants v on v.id = (l ->> 'variant_id')::uuid;
    end loop;
    if v_order.status = 'approved' then
      for r in
        select l.variant_id, sum(l.quantity)::integer as q
        from public.order_item_lines l join public.order_items i on i.id = l.order_item_id
        where i.order_id = p_order_id group by l.variant_id
      loop
        perform private.stock_reserve(r.variant_id, r.q, p_order_id);
      end loop;
    end if;
    if v_lines_before is distinct from (select jsonb_agg(jsonb_build_array(x.variant_id, x.q) order by x.variant_id)
         from (select l.variant_id, sum(l.quantity)::integer as q from public.order_item_lines l
               join public.order_items i on i.id = l.order_item_id where i.order_id = p_order_id group by l.variant_id) x) then
      v_changes := array_append(v_changes, 'articles');
    end if;
  end if;

  v_fee := v_order.delivery_fee_fcfa;
  if p_delivery_fee is not null then
    if v_order.fulfillment <> 'delivery' then
      raise exception 'Commande à retirer en boutique : pas de frais de livraison.' using errcode = '22023';
    end if;
    if p_delivery_fee < 0 or p_delivery_fee > 1000000 then
      raise exception 'Frais de livraison invalides.' using errcode = '22023';
    end if;
    if p_delivery_fee <> v_fee then v_changes := array_append(v_changes, 'frais de livraison'); end if;
    v_fee := p_delivery_fee;
  end if;

  v_discount := coalesce(p_discount, v_order.discount_fcfa);
  if v_discount < 0 then
    raise exception 'Remise invalide.' using errcode = '22023';
  end if;
  if v_discount > v_items_total then
    raise exception 'La remise dépasse le montant des articles (% FCFA).', v_items_total using errcode = '22023';
  end if;
  if v_discount <> v_order.discount_fcfa then v_changes := array_append(v_changes, 'remise'); end if;

  if cardinality(v_changes) = 0 then
    raise exception 'Aucun changement à enregistrer.' using errcode = '22023';
  end if;

  update public.orders
     set items_total_fcfa = v_items_total, delivery_fee_fcfa = v_fee, discount_fcfa = v_discount,
         total_fcfa = v_items_total + v_fee - v_discount, updated_at = now()
   where id = p_order_id
  returning * into v_order;

  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (p_order_id, v_order.status, v_order.status, auth.uid(),
          'Commande modifiée (' || array_to_string(v_changes, ', ') || ')' || coalesce(' : ' || v_reason, ''), true);
  insert into private.audit_logs (actor_id, action, entity, entity_id, before, after)
  values (auth.uid(), 'order.modified', 'public.orders', p_order_id::text, v_before,
          jsonb_build_object('changes', to_jsonb(v_changes), 'reason', v_reason,
                             'items_total_fcfa', v_order.items_total_fcfa, 'delivery_fee_fcfa', v_order.delivery_fee_fcfa,
                             'discount_fcfa', v_order.discount_fcfa, 'total_fcfa', v_order.total_fcfa));
  if v_order.owner_id is not null then
    perform private.notify(v_order.owner_id, 'order.updated',
      jsonb_build_object('numero', v_order.number,
                         'total', replace(to_char(v_order.total_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
      jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id));
  end if;

  return jsonb_build_object('id', v_order.id, 'total_fcfa', v_order.total_fcfa, 'changes', to_jsonb(v_changes));
end;
$$;
revoke all on function public.admin_update_order(uuid, jsonb, integer, integer, text) from public, anon;
grant execute on function public.admin_update_order(uuid, jsonb, integer, integer, text) to authenticated;

-- Fiche commande : modifiable ou non.
alter function public.admin_get_order(uuid) rename to admin_get_order_c2;
alter function public.admin_get_order_c2(uuid) set schema private;
revoke all on function private.admin_get_order_c2(uuid) from public, anon, authenticated;

create or replace function public.admin_get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.admin_get_order_c2(p_order_id) || (select jsonb_build_object(
    'can_edit', private.has_permission('orders.manage') and private.order_editable(o.status)
                and not exists (select 1 from public.order_items i where i.order_id = o.id and i.creation_version_id is not null),
    'edit_lines', (select coalesce(jsonb_agg(jsonb_build_object('product_id', i.product_id, 'product_name', i.product_name,
                     'variant_id', l.variant_id, 'color', l.color_name, 'size', l.size, 'quantity', l.quantity)
                     order by i.position, l.color_name, l.size), '[]')
                   from public.order_items i join public.order_item_lines l on l.order_item_id = i.id
                   where i.order_id = o.id))
  from public.orders o where o.id = p_order_id);
end;
$$;
revoke all on function public.admin_get_order(uuid) from public, anon;
grant execute on function public.admin_get_order(uuid) to authenticated;
