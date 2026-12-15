-- =============================================================================
-- Lot 7.4 (suite) — Décisions du 15/12/2026 sur le stock des commandes de la boutique
--   1. « Autorise la préparation même sans stock » : au passage « En préparation », ce qui est en stock
--      sort du stock ; la part manquante est libérée de la réservation et l'équipe stock est alertée.
--   2. « On le réintègre automatiquement » : une commande annulée après sa préparation remet en stock
--      les articles sortis pour elle (mouvement d'entrée journalisé avec la commande).
-- =============================================================================

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('team.stock.prepared_short', 'orders', 'team', 'Préparée sans stock suffisant',
   'La commande {{numero}} est en préparation alors que le stock enregistré ne la couvre pas : {{manque}}. Pensez à mettre le stock à jour.',
   'Commande préparée sans stock suffisant.', 'Équipe (stock) : préparation d''une commande sans stock suffisant')
on conflict (code) do nothing;

-- Quantités sorties du stock pour une commande et pas encore réintégrées, par variante.
create or replace function private.order_consumed(p_order_id uuid)
returns table (variant_id uuid, quantity integer)
language sql
stable
security definer
set search_path = ''
as $$
  select m.variant_id,
         (- sum(m.quantity) filter (where m.kind = 'consumption')
          - coalesce(sum(m.quantity) filter (where m.kind = 'receipt'), 0))::integer
  from public.stock_movements m
  where m.order_id = p_order_id and m.kind in ('consumption', 'receipt')
  group by m.variant_id
  having (- sum(m.quantity) filter (where m.kind = 'consumption')
          - coalesce(sum(m.quantity) filter (where m.kind = 'receipt'), 0)) > 0;
$$;
revoke all on function private.order_consumed(uuid) from public;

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
  v_out integer;
begin
  if new.status = old.status then
    return null;
  end if;
  if new.status = 'approved' then
    -- S2 : réservation à la confirmation ; S3 : jamais de refus, l'équipe stock est alertée du manque.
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
    -- Préparation permise même sans stock (décision 1) : on sort ce qui est en stock, on libère le reste.
    for r in
      select o.variant_id, o.quantity as q,
             concat_ws(' · ', p.name, v.color_name, v.size) as label
      from private.order_reserved(new.id) o
      join public.product_variants v on v.id = o.variant_id
      join public.products p on p.id = v.product_id
    loop
      select coalesce(s.on_hand, 0) into v_on_hand from public.stock_levels s where s.variant_id = r.variant_id;
      v_out := least(coalesce(v_on_hand, 0), r.q);
      if v_out > 0 then
        perform private.stock_consume(r.variant_id, v_out, new.id);
      end if;
      if r.q > v_out then
        perform private.stock_release(r.variant_id, r.q - v_out, new.id);
        v_missing := v_missing || case when v_missing = '' then '' else ', ' end
                     || r.label || ' (manque ' || (r.q - v_out) || ')';
      end if;
    end loop;
    if v_missing <> '' then
      for v_user in select private.users_with_permission('stock.manage') loop
        perform private.notify(v_user, 'team.stock.prepared_short',
          jsonb_build_object('numero', new.number, 'manque', v_missing),
          jsonb_build_object('route', '/admin/commandes/' || new.id, 'order_id', new.id));
      end loop;
    end if;
  elsif new.status = 'cancelled' then
    for r in select * from private.order_reserved(new.id) loop
      perform private.stock_release(r.variant_id, r.quantity, new.id);
    end loop;
    -- Réintégration automatique des articles déjà sortis (décision 2).
    for r in select * from private.order_consumed(new.id) loop
      perform private.stock_apply(r.variant_id, 'receipt', r.quantity, 0,
        'Réintégration : commande ' || new.number || ' annulée', new.id);
    end loop;
  end if;
  return null;
end;
$$;
revoke all on function private.order_stock_on_status() from public;
