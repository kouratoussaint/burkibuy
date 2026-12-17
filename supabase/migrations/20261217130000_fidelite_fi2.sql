-- FI-2 (17/12/2026, maquettes FI2-W-Commande, FI2-M-Commande, FI2-M-Accueil, FI2-W-Stats, FI2-M-Stats validées : « vasy »).
-- 1. L'équipe utilise les points du client sur une commande saisie (C1) ou modifiée (C2), mêmes règles que l'application.
-- 2. (application seulement) encart « Vous avez N points » sur l'accueil.
-- 3. Statistiques › Fidélité : public.admin_loyalty_stats.

-- -----------------------------------------------------------------------------
-- 1. Récompense gardée sur la commande ; plusieurs mouvements possibles par commande (modifications)
-- -----------------------------------------------------------------------------
alter table public.orders add column loyalty_reward jsonb;
comment on column public.orders.loyalty_reward is 'Récompense de fidélité appliquée : {"variant_id", "points", "tier"} (FI-2).';
drop index public.loyalty_ledger_used_once;
drop index public.loyalty_ledger_refunded_once;
alter table public.loyalty_ledger add column detail jsonb;
comment on column public.loyalty_ledger.detail is 'Gain : part du montant, de la commande et du bonus (statistiques FI-2).';

-- Points encore pris par une commande (utilisés moins rendus).
create or replace function private.loyalty_order_net_used(p_order_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(-sum(points), 0)::integer from public.loyalty_ledger
  where order_id = p_order_id and kind in ('used', 'refunded');
$$;
revoke all on function private.loyalty_order_net_used(uuid) from public, anon, authenticated;

-- Annulation : tous les points encore pris par la commande sont rendus.
create or replace function private.loyalty_on_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_used integer;
  v_earned integer;
  v_months integer := coalesce((private.loyalty_cfg() ->> 'expiry_months')::integer, 0);
begin
  select * into o from public.orders where id = new.id;
  if not found then
    return null;
  end if;
  if o.status = 'cancelled' then
    v_used := private.loyalty_order_net_used(o.id);
    if v_used > 0 then
      insert into public.loyalty_ledger (user_id, kind, points, order_id, label, expires_at)
      values (o.owner_id, 'refunded', v_used, o.id, 'Points rendus : commande ' || o.number || ' annulée',
              case when v_months > 0 then now() + make_interval(months => v_months) end);
    end if;
  elsif o.status = 'returned' then
    v_earned := coalesce((select sum(points) from public.loyalty_ledger where order_id = o.id and kind in ('earned', 'removed')), 0);
    if v_earned > 0 then
      insert into public.loyalty_ledger (user_id, kind, points, order_id, label)
      values (o.owner_id, 'removed', -v_earned, o.id, 'Points retirés : commande ' || o.number || ' retournée');
    end if;
  else
    perform private.loyalty_try_credit(o.id);
  end if;
  return null;
end;
$$;

-- Gain : on garde la répartition (montant, commande, bonus) pour les statistiques.
create or replace function private.loyalty_try_credit(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_cfg jsonb := private.loyalty_cfg();
  v_calc jsonb;
  v_points integer;
  v_months integer := coalesce((v_cfg ->> 'expiry_months')::integer, 0);
begin
  select * into o from public.orders where id = p_order_id;
  if not found or o.status not in ('delivered', 'collected', 'closed') or not private.loyalty_order_counts(o)
     or private.order_paid(o.id) < o.total_fcfa
     or exists (select 1 from public.loyalty_ledger where order_id = o.id and kind = 'earned') then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtext('loyalty:' || o.owner_id));
  v_calc := private.loyalty_points_for(o.items_total_fcfa - o.discount_fcfa,
    (select count(*)::integer from public.loyalty_ledger where user_id = o.owner_id and kind = 'earned') + 1, v_cfg);
  v_points := (v_calc ->> 'total')::integer;
  if v_points <= 0 then
    return;
  end if;
  insert into public.loyalty_ledger (user_id, kind, points, order_id, label, expires_at, detail)
  values (o.owner_id, 'earned', v_points, o.id, 'Commande ' || o.number || ' terminée',
          case when v_months > 0 then now() + make_interval(months => v_months) end, v_calc)
  on conflict do nothing;
  if found then
    perform private.notify(o.owner_id, 'loyalty.earned',
      jsonb_build_object('numero', o.number, 'points', v_points, 'solde', private.loyalty_balance(o.owner_id)),
      jsonb_build_object('route', '/profil/points'));
  end if;
end;
$$;

-- Prix d'une récompense sur une commande, sans regarder le solde : {"variant_id", "points"} ou {"variant_id", "tier"}.
create or replace function private.loyalty_price(p_order_id uuid, p_reward jsonb)
returns table (points integer, discount integer, product_name text, variant_id uuid, tier integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  c jsonb := private.loyalty_cfg();
  v_variant uuid;
  v_unit integer;
  v_name text;
  v_tier jsonb;
  v_t integer;
  v_cap integer;
  v_points integer;
  v_discount integer;
begin
  if not coalesce((c ->> 'enabled')::boolean, false) then
    raise exception 'Le programme de fidélité n''est pas actif.' using errcode = '22023';
  end if;
  begin
    v_variant := (p_reward ->> 'variant_id')::uuid;
  exception when others then
    v_variant := null;
  end;
  select u.unit, u.product_name into v_unit, v_name from private.order_unit_price(p_order_id, v_variant) u;
  if v_unit is null then
    raise exception 'Choisissez un article de la commande pour les points.' using errcode = '22023';
  end if;
  if c ->> 'mode' = 'tiers' then
    v_t := coalesce((p_reward ->> 'tier')::integer, 0);
    v_tier := c -> 'tiers' -> (v_t - 1);
    if v_tier is null or v_t < 1 then
      raise exception 'Palier de récompense inconnu.' using errcode = '22023';
    end if;
    v_points := (v_tier ->> 'points')::integer;
    v_discount := floor(v_unit * (v_tier ->> 'pct')::numeric / 100)::integer;
    v_cap := (v_tier ->> 'cap')::integer;
    if v_cap is not null then
      v_discount := least(v_discount, v_cap);
    end if;
  else
    v_t := null;
    v_points := coalesce((p_reward ->> 'points')::integer, 0);
    if v_points < greatest((c ->> 'min_points')::integer, 1) then
      raise exception 'Utilisez au moins % points.', greatest((c ->> 'min_points')::integer, 1) using errcode = '22023';
    end if;
    v_cap := floor(v_unit * (c ->> 'max_pct')::numeric / 100)::integer;
    v_discount := v_points * (c ->> 'point_value')::integer;
    if v_discount > v_cap then
      raise exception 'Au plus % points sur « % ».', ceil(v_cap::numeric / (c ->> 'point_value')::integer)::integer, v_name
        using errcode = '22023';
    end if;
  end if;
  return query select v_points, v_discount, v_name, v_variant, v_t;
end;
$$;
revoke all on function private.loyalty_price(uuid, jsonb) from public, anon, authenticated;

-- Applique une récompense (nouvelle, changée ou retirée) à une commande verrouillée : mouvements de points pour la
-- différence, remise et total recalculés. p_reward null = plus de points sur cette commande.
create or replace function private.loyalty_apply(p_order_id uuid, p_reward jsonb, p_actor uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  r record;
  v_old integer;
  v_new integer := 0;
  v_disc integer := 0;
  v_other integer;
  v_reward jsonb;
  v_balance integer;
  v_months integer := coalesce((private.loyalty_cfg() ->> 'expiry_months')::integer, 0);
begin
  select * into o from public.orders where id = p_order_id for update;
  v_other := o.discount_fcfa - o.loyalty_discount_fcfa;
  v_old := private.loyalty_order_net_used(o.id);
  if p_reward is not null then
    if o.owner_id is null then
      raise exception 'Commande sans client : pas de points.' using errcode = '22023';
    end if;
    if o.promo_code is not null and not coalesce((private.loyalty_cfg() ->> 'with_promo')::boolean, false) then
      raise exception 'Les points ne se cumulent pas avec un code promo : choisissez l''un ou l''autre.' using errcode = '22023';
    end if;
    select * into r from private.loyalty_price(o.id, p_reward);
    v_new := r.points;
    v_disc := least(r.discount, greatest(o.items_total_fcfa - v_other, 0));
    v_reward := jsonb_strip_nulls(jsonb_build_object('variant_id', r.variant_id, 'points', r.points, 'tier', r.tier));
    perform private.loyalty_expire(o.owner_id);
    v_balance := private.loyalty_balance(o.owner_id);
    if v_new - v_old > v_balance then
      raise exception 'Solde insuffisant : le client a % points.', v_balance + v_old using errcode = '22023';
    end if;
  end if;
  if v_new > v_old then
    insert into public.loyalty_ledger (user_id, kind, points, order_id, label, created_by)
    values (o.owner_id, 'used', -(v_new - v_old), o.id,
            'Réduction utilisée · ' || o.number || ' (' || r.product_name || ')', p_actor);
  elsif v_new < v_old then
    insert into public.loyalty_ledger (user_id, kind, points, order_id, label, created_by, expires_at)
    values (o.owner_id, 'refunded', v_old - v_new, o.id, 'Points rendus : commande ' || o.number || ' modifiée', p_actor,
            case when v_months > 0 then now() + make_interval(months => v_months) end);
  end if;
  update public.orders set discount_fcfa = v_other + v_disc, loyalty_points_used = v_new, loyalty_discount_fcfa = v_disc,
                           loyalty_reward = v_reward, total_fcfa = items_total_fcfa + delivery_fee_fcfa - v_other - v_disc
   where id = o.id returning * into o;
  return jsonb_build_object('points', v_new, 'discount_fcfa', v_disc, 'total_fcfa', o.total_fcfa,
                            'changed', v_new <> v_old or v_disc <> (o.loyalty_discount_fcfa));
end;
$$;
revoke all on function private.loyalty_apply(uuid, jsonb, uuid) from public, anon, authenticated;

-- Commande de l'application : la récompense est gardée sur la commande (pour une modification par l'équipe).
create or replace function public.place_order(
  p_idempotency_key uuid,
  p_fulfillment public.fulfillment_mode,
  p_address_id uuid default null,
  p_note text default null,
  p_expected_total_fcfa integer default null,
  p_promo_code text default null,
  p_loyalty jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_result jsonb;
  v_order public.orders;
  r record;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if p_loyalty is null or jsonb_typeof(p_loyalty) <> 'object' then
    return private.place_order_fi(p_idempotency_key, p_fulfillment, p_address_id, p_note, p_expected_total_fcfa, p_promo_code);
  end if;
  if coalesce((select is_anonymous from auth.users where id = v_uid), false) then
    raise exception 'Créez votre compte pour utiliser vos points.' using errcode = '22023';
  end if;
  if nullif(btrim(p_promo_code), '') is not null and not coalesce((private.loyalty_cfg() ->> 'with_promo')::boolean, false) then
    raise exception 'Les points ne se cumulent pas avec un code promo : choisissez l''un ou l''autre.' using errcode = '22023';
  end if;
  v_result := private.place_order_fi(p_idempotency_key, p_fulfillment, p_address_id, p_note, null, p_promo_code);
  if (v_result ->> 'replayed')::boolean then
    return v_result;
  end if;
  select * into v_order from public.orders where id = (v_result ->> 'id')::uuid for update;
  select * into r from private.loyalty_reward(v_uid, v_order.id, p_loyalty);
  r.discount := least(r.discount, v_order.items_total_fcfa - v_order.discount_fcfa);
  update public.orders set discount_fcfa = discount_fcfa + r.discount, loyalty_points_used = r.points,
                           loyalty_discount_fcfa = r.discount, total_fcfa = total_fcfa - r.discount,
                           loyalty_reward = jsonb_strip_nulls(jsonb_build_object('variant_id', p_loyalty ->> 'variant_id',
                                                                                 'points', r.points, 'tier', p_loyalty -> 'tier'))
   where id = v_order.id returning * into v_order;
  insert into public.loyalty_ledger (user_id, kind, points, order_id, label, created_by)
  values (v_uid, 'used', -r.points, v_order.id, 'Réduction utilisée · ' || v_order.number || ' (' || r.product_name || ')', v_uid);
  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_order.total_fcfa then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_order.total_fcfa using errcode = '22023';
  end if;
  return v_result || jsonb_build_object('total_fcfa', v_order.total_fcfa, 'discount_fcfa', v_order.discount_fcfa,
                                        'loyalty_points_used', r.points, 'loyalty_discount_fcfa', r.discount);
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. Commande saisie par l'équipe (C1) avec les points du client
-- -----------------------------------------------------------------------------
alter function public.admin_create_order(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb)
  rename to admin_create_order_fi2;
alter function public.admin_create_order_fi2(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb)
  set schema private;
revoke all on function private.admin_create_order_fi2(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb)
  from public, anon, authenticated;

create or replace function public.admin_create_order(
  p_customer jsonb,
  p_items jsonb,
  p_fulfillment public.fulfillment_mode,
  p_address jsonb default null,
  p_delivery_fee integer default null,
  p_note text default null,
  p_channel text default 'whatsapp',
  p_confirm boolean default false,
  p_payment jsonb default null,
  p_loyalty jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_result jsonb;
  v_applied jsonb;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  v_result := private.admin_create_order_fi2(p_customer, p_items, p_fulfillment, p_address, p_delivery_fee, p_note,
                                             p_channel, p_confirm, p_payment);
  if p_loyalty is null or jsonb_typeof(p_loyalty) <> 'object' then
    return v_result;
  end if;
  v_applied := private.loyalty_apply((v_result ->> 'id')::uuid, p_loyalty, auth.uid());
  if private.order_paid((v_result ->> 'id')::uuid) > (v_applied ->> 'total_fcfa')::integer then
    raise exception 'Le montant déjà payé dépasse le total après les points (% FCFA).', v_applied ->> 'total_fcfa'
      using errcode = '22023';
  end if;
  return v_result || jsonb_build_object('total_fcfa', (v_applied ->> 'total_fcfa')::integer,
                                        'loyalty_points_used', (v_applied ->> 'points')::integer);
end;
$$;
revoke all on function public.admin_create_order(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb, jsonb)
  from public, anon;
grant execute on function public.admin_create_order(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb, jsonb)
  to authenticated;

-- Client retrouvé par son numéro : son solde de points (bloc « Utiliser les points du client »).
alter function public.admin_find_customer(text) rename to admin_find_customer_fi2;
alter function public.admin_find_customer_fi2(text) set schema private;
revoke all on function private.admin_find_customer_fi2(text) from public, anon, authenticated;
create or replace function public.admin_find_customer(p_phone text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v jsonb;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  v := private.admin_find_customer_fi2(p_phone);
  if v is null then
    return null;
  end if;
  perform private.loyalty_expire((v ->> 'id')::uuid);
  return v || jsonb_build_object('loyalty_balance', private.loyalty_balance((v ->> 'id')::uuid));
end;
$$;
revoke all on function public.admin_find_customer(text) from public, anon;
grant execute on function public.admin_find_customer(text) to authenticated;

-- -----------------------------------------------------------------------------
-- 3. Modification par l'équipe (C2) : changer, garder ou retirer les points
-- -----------------------------------------------------------------------------
-- p_discount = remise de la boutique seule (hors points) ; p_loyalty : null = garder la récompense (ajustée si l'article
-- change de prix, rendue si l'article réduit n'est plus dans la commande), {"remove": true} = retirer les points,
-- {"variant_id", "points" | "tier"} = nouvelle récompense.
alter function public.admin_update_order(uuid, jsonb, integer, integer, text) rename to admin_update_order_fi2;
alter function public.admin_update_order_fi2(uuid, jsonb, integer, integer, text) set schema private;
revoke all on function private.admin_update_order_fi2(uuid, jsonb, integer, integer, text) from public, anon, authenticated;

create or replace function public.admin_update_order(
  p_order_id uuid,
  p_items jsonb default null,
  p_delivery_fee integer default null,
  p_discount integer default null,
  p_reason text default null,
  p_loyalty jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_before integer;
  v_before_disc integer;
  v_reward jsonb;
  v_max integer;
  v_cfg jsonb := private.loyalty_cfg();
  v_unit integer;
  v_applied jsonb;
  v_result jsonb;
  v_points_change boolean;
  v_other_change boolean;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into o from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if not private.order_editable(o.status) then
    raise exception 'Commande déjà en préparation : elle ne peut plus être modifiée.' using errcode = '22023';
  end if;
  v_before := o.loyalty_points_used;
  v_before_disc := o.loyalty_discount_fcfa;
  v_points_change := p_loyalty is not null;
  v_other_change := p_items is not null or p_delivery_fee is not null
                    or (p_discount is not null and p_discount <> o.discount_fcfa - o.loyalty_discount_fcfa);

  -- La remise des points est mise de côté pendant la modification (la fonction C2 ne voit que la remise de la boutique).
  if o.loyalty_discount_fcfa > 0 then
    update public.orders set discount_fcfa = discount_fcfa - loyalty_discount_fcfa, total_fcfa = total_fcfa + loyalty_discount_fcfa
     where id = p_order_id;
  end if;
  if v_other_change then
    v_result := private.admin_update_order_fi2(p_order_id, p_items, p_delivery_fee, p_discount, p_reason);
  elsif not v_points_change then
    raise exception 'Aucun changement à enregistrer.' using errcode = '22023';
  end if;
  update public.orders set loyalty_discount_fcfa = 0 where id = p_order_id;

  -- Récompense à appliquer.
  if p_loyalty is not null and coalesce((p_loyalty ->> 'remove')::boolean, false) then
    v_reward := null;
  elsif p_loyalty is not null then
    v_reward := p_loyalty;
  elsif o.loyalty_reward is not null then
    v_reward := o.loyalty_reward;
    if not exists (select 1 from private.order_unit_price(p_order_id, (v_reward ->> 'variant_id')::uuid)) then
      v_reward := null;  -- article réduit retiré : points rendus
    elsif v_cfg ->> 'mode' <> 'tiers' then
      -- Valeur fixe : si le prix de l'article a baissé, les points sont ramenés au plafond.
      select u.unit into v_unit from private.order_unit_price(p_order_id, (v_reward ->> 'variant_id')::uuid) u;
      v_max := floor(v_unit * (v_cfg ->> 'max_pct')::numeric / 100 / greatest((v_cfg ->> 'point_value')::integer, 1))::integer;
      if (v_reward ->> 'points')::integer > v_max then
        v_reward := case when v_max >= greatest((v_cfg ->> 'min_points')::integer, 1)
                         then jsonb_set(v_reward, '{points}', to_jsonb(v_max)) end;
      end if;
    end if;
  end if;
  v_applied := private.loyalty_apply(p_order_id, v_reward, auth.uid());
  select * into o from public.orders where id = p_order_id;

  if not v_other_change then
    if o.loyalty_points_used = v_before and o.loyalty_discount_fcfa = v_before_disc then
      raise exception 'Aucun changement à enregistrer.' using errcode = '22023';
    end if;
    insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
    values (p_order_id, o.status, o.status, auth.uid(),
            'Commande modifiée (points)' || coalesce(' : ' || nullif(btrim(p_reason), ''), ''), true);
    insert into private.audit_logs (actor_id, action, entity, entity_id, before, after)
    values (auth.uid(), 'order.modified', 'public.orders', p_order_id::text,
            jsonb_build_object('loyalty_points_used', v_before, 'loyalty_discount_fcfa', v_before_disc),
            jsonb_build_object('changes', '["points"]'::jsonb, 'loyalty_points_used', o.loyalty_points_used,
                               'loyalty_discount_fcfa', o.loyalty_discount_fcfa, 'total_fcfa', o.total_fcfa));
    perform private.notify(o.owner_id, 'order.updated',
      jsonb_build_object('numero', o.number,
                         'total', replace(to_char(o.total_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
      jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id));
    v_result := jsonb_build_object('id', o.id, 'changes', '["points"]'::jsonb);
  elsif o.loyalty_points_used <> v_before or o.loyalty_discount_fcfa <> v_before_disc then
    -- Le dernier événement « Commande modifiée » mentionne aussi les points ; la notification déjà partie donne le total
    -- avant points : on la remplace par le bon total.
    update public.order_events set comment = regexp_replace(comment, '^Commande modifiée \(([^)]*)\)', 'Commande modifiée (\1, points)')
     where id = (select max(id) from public.order_events where order_id = p_order_id);
    v_result := jsonb_set(v_result, '{changes}', (v_result -> 'changes') || '["points"]'::jsonb);
  end if;
  if v_other_change and o.owner_id is not null then
    update public.notifications set body = regexp_replace(body, 'Nouveau total : [^.]*\.',
             'Nouveau total : ' || replace(to_char(o.total_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA.')
     where id = (select id from public.notifications where user_id = o.owner_id and template_code = 'order.updated'
                 order by created_at desc limit 1);
  end if;
  return v_result || jsonb_build_object('total_fcfa', o.total_fcfa, 'loyalty_points_used', o.loyalty_points_used);
end;
$$;
revoke all on function public.admin_update_order(uuid, jsonb, integer, integer, text, jsonb) from public, anon;
grant execute on function public.admin_update_order(uuid, jsonb, integer, integer, text, jsonb) to authenticated;

-- Fiche commande : récompense, solde du client et réglages (pour le bloc points de la modification).
create or replace function private.order_loyalty(p_order_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'loyalty_points_used', o.loyalty_points_used,
    'loyalty_discount_fcfa', o.loyalty_discount_fcfa,
    'loyalty_reward', o.loyalty_reward,
    'loyalty_earned', (select sum(points) from public.loyalty_ledger where order_id = o.id and kind in ('earned', 'removed')),
    'loyalty_pending', case when not exists (select 1 from public.loyalty_ledger where order_id = o.id and kind = 'earned')
                             and o.status not in ('cancelled', 'returned', 'delivery_failed')
                             and private.loyalty_order_counts(o)
                            then private.loyalty_estimate(o.id) end)
  from public.orders o where o.id = p_order_id;
$$;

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
  return private.admin_get_order_fi(p_order_id) || coalesce(private.order_loyalty(p_order_id), '{}')
    || (select jsonb_build_object('loyalty_balance', case when o.owner_id is not null then private.loyalty_balance(o.owner_id) end,
                                  'loyalty_config', private.loyalty_cfg(),
                                  -- Prix d'une unité de chaque couleur · taille (bloc points de la modification).
                                  'loyalty_units', coalesce((select jsonb_object_agg(v.variant_id, u.unit)
                                                             from (select distinct l.variant_id from public.order_item_lines l
                                                                   join public.order_items i on i.id = l.order_item_id
                                                                   where i.order_id = o.id) v
                                                             cross join lateral private.order_unit_price(o.id, v.variant_id) u), '{}'))
        from public.orders o where o.id = p_order_id);
end;
$$;

-- -----------------------------------------------------------------------------
-- 4. Statistiques › Fidélité (même période et comparaison que admin_stats)
-- -----------------------------------------------------------------------------
create or replace function private.loyalty_period(p_from timestamptz, p_to timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'earned', coalesce(sum(points) filter (where kind = 'earned'), 0),
    'used', coalesce(-sum(points) filter (where kind = 'used'), 0) - coalesce(sum(points) filter (where kind = 'refunded' and order_id is not null
                                                                          and label like 'Points rendus : commande % modifiée'), 0),
    'expired', coalesce(-sum(points) filter (where kind = 'expired'), 0),
    'removed', coalesce(-sum(points) filter (where kind = 'removed'), 0),
    'adjusted', coalesce(sum(points) filter (where kind = 'adjusted'), 0),
    'from_amount', coalesce(sum((detail ->> 'amount')::integer) filter (where kind = 'earned'), 0),
    'from_orders', coalesce(sum((detail ->> 'order')::integer) filter (where kind = 'earned'), 0),
    'from_bonus', coalesce(sum((detail ->> 'bonus')::integer) filter (where kind = 'earned'), 0),
    'from_adjust', coalesce(sum(points) filter (where kind = 'adjusted' and points > 0), 0),
    'discount_fcfa', (select coalesce(sum(o.loyalty_discount_fcfa), 0) from public.orders o
                      where o.status <> 'cancelled' and o.created_at >= p_from and o.created_at < p_to),
    'orders_with_points', (select count(*) from public.orders o
                           where o.status <> 'cancelled' and o.loyalty_points_used > 0 and o.created_at >= p_from and o.created_at < p_to),
    'orders', (select count(*) from public.orders o where o.status <> 'cancelled' and o.created_at >= p_from and o.created_at < p_to))
  from public.loyalty_ledger where created_at >= p_from and created_at < p_to;
$$;
revoke all on function private.loyalty_period(timestamptz, timestamptz) from public, anon, authenticated;

create or replace function public.admin_loyalty_stats(p_from date default null, p_to date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_today date := private.local_day(now());
  v_to date := coalesce(p_to, v_today);
  v_from date := coalesce(p_from, coalesce(p_to, v_today) - 29);
  v_len integer;
  v_a timestamptz;
  v_b timestamptz;
  v_pa timestamptz;
  v_days integer := greatest(coalesce((private.loyalty_cfg() ->> 'notice_days')::integer, 30), 1);
  v_people boolean := private.has_permission('customers.read');
begin
  if not (private.has_permission('stats.read') or private.has_permission('orders.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_from > v_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if v_to - v_from > 366 then
    raise exception 'Période d''un an au plus.' using errcode = '22023';
  end if;
  v_len := v_to - v_from + 1;
  v_a := (v_from::timestamp) at time zone 'Africa/Ouagadougou';
  v_b := ((v_to + 1)::timestamp) at time zone 'Africa/Ouagadougou';
  v_pa := ((v_from - v_len)::timestamp) at time zone 'Africa/Ouagadougou';
  return jsonb_build_object(
    'from', v_from, 'to', v_to,
    'enabled', coalesce((private.loyalty_cfg() ->> 'enabled')::boolean, false),
    'point_value', coalesce((private.loyalty_cfg() ->> 'point_value')::integer, 0),
    'current', private.loyalty_period(v_a, v_b),
    'previous', private.loyalty_period(v_pa, v_a),
    'held', (select coalesce(sum(b), 0) from (select greatest(sum(points), 0) as b from public.loyalty_ledger group by user_id) s),
    'customers_with_points', (select count(*) from (select user_id from public.loyalty_ledger group by user_id having sum(points) > 0) s),
    'customers_can_spend', (select count(*) from (select l.user_id from public.loyalty_ledger l join auth.users u on u.id = l.user_id
                                                   where not coalesce(u.is_anonymous, false) group by l.user_id
                                                   having sum(l.points) >= greatest(coalesce((private.loyalty_cfg() ->> 'min_points')::integer, 1), 1)) s),
    'expiring_soon', (select coalesce(sum(remaining), 0) from public.loyalty_ledger
                      where points > 0 and expired_at is null and remaining > 0 and expires_at <= now() + make_interval(days => v_days)),
    'notice_days', v_days,
    'daily', (select jsonb_agg(jsonb_build_object('day', d::date,
                'earned', coalesce((select sum(points) from public.loyalty_ledger where kind = 'earned'
                                    and private.local_day(created_at) = d::date), 0),
                'used', coalesce((select -sum(points) from public.loyalty_ledger where kind = 'used'
                                  and private.local_day(created_at) = d::date), 0)) order by d)
              from generate_series(v_from, v_to, interval '1 day') d),
    'customers', case when v_people then coalesce((select jsonb_agg(x order by (x ->> 'used')::integer desc) from (
        select jsonb_build_object('id', l.user_id, 'name', nullif(private.person_name(l.user_id), ''),
                                  'used', -sum(l.points), 'balance', private.loyalty_balance(l.user_id),
                                  'discount_fcfa', (select coalesce(sum(o.loyalty_discount_fcfa), 0) from public.orders o
                                                    where o.owner_id = l.user_id and o.status <> 'cancelled'
                                                      and o.created_at >= v_a and o.created_at < v_b)) as x
        from public.loyalty_ledger l where l.kind = 'used' and l.created_at >= v_a and l.created_at < v_b
        group by l.user_id order by -sum(l.points) desc limit 5) s), '[]') else '[]' end,
    'basket_with_points', (select round(avg(items_total_fcfa))::integer from public.orders
                           where status <> 'cancelled' and loyalty_points_used > 0 and created_at >= v_a and created_at < v_b),
    'basket_without_points', (select round(avg(items_total_fcfa))::integer from public.orders
                              where status <> 'cancelled' and loyalty_points_used = 0 and created_at >= v_a and created_at < v_b),
    -- Clients ayant gagné des points avant la fin de la période, et part de ceux qui ont recommandé après leur premier gain.
    'returning', (select jsonb_build_object('earners', count(*), 'returned', count(*) filter (where exists (
                    select 1 from public.orders o where o.owner_id = e.user_id and o.status <> 'cancelled'
                      and o.created_at > e.first_at and o.created_at < v_b)))
                  from (select user_id, min(created_at) as first_at from public.loyalty_ledger
                        where kind = 'earned' and created_at < v_b group by user_id) e),
    'days_between_orders', (select round(avg(gap), 1) from (
                              select extract(epoch from created_at - lag(created_at) over (partition by owner_id order by created_at)) / 86400 as gap
                              from public.orders where status <> 'cancelled' and owner_id is not null and created_at < v_b) g
                            where gap is not null));
end;
$$;
revoke all on function public.admin_loyalty_stats(date, date) from public, anon;
grant execute on function public.admin_loyalty_stats(date, date) to authenticated;
