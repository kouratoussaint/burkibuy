-- =============================================================================
-- Jalon 8 · Lot 8.1 — Paramètres de la boutique (Android et Web, permission settings.manage)
--   Remise (livraison, retrait, lieu de retrait), frais de livraison par ville sans grille tarifaire,
--   numéro WhatsApp de la boutique, annulation par le client (M6), format du numéro de commande (M8).
--   Frais de livraison : ville listée dans les paramètres, sinon frais par défaut des paramètres, sinon
--   règle « Livraison » de la grille active (compatibilité D18) ; sinon livraison indisponible pour la ville.
-- =============================================================================

insert into public.app_settings (key, value, is_public) values
  ('delivery.city_fees', '{}'::jsonb, false),
  ('delivery.default_fee', 'null'::jsonb, false)
on conflict (key) do nothing;

-- Frais fixés dans les paramètres pour une ville (ou frais par défaut) ?
create or replace function private.delivery_fee_settings(p_city text)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select (e.value #>> '{}')::integer
     from public.app_settings s, jsonb_each(s.value) e
     where s.key = 'delivery.city_fees' and jsonb_typeof(s.value) = 'object'
       and lower(e.key) = lower(trim(p_city))
     limit 1),
    (select (s.value #>> '{}')::integer from public.app_settings s
     where s.key = 'delivery.default_fee' and jsonb_typeof(s.value) = 'number'));
$$;
revoke all on function private.delivery_fee_settings(text) from public;

create or replace function private.delivery_fee_in_settings(p_city text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.delivery_fee_settings(p_city) is not null;
$$;
revoke all on function private.delivery_fee_in_settings(text) from public;

create or replace function private.delivery_fee(p_set uuid, p_city text)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    private.delivery_fee_settings(p_city),
    (select r.amount_fcfa from public.pricing_rules r
     where p_set is not null and r.rule_set_id = p_set and r.kind = 'delivery'
       and (r.city is null or lower(r.city) = lower(trim(p_city)))
     order by (r.city is not null) desc, r.position, r.id
     limit 1));
$$;
revoke all on function private.delivery_fee(uuid, text) from public;

create or replace function public.delivery_quote(p_city text)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_set uuid;
  v_fee integer;
begin
  select id into v_set from public.pricing_rule_sets where status = 'active';
  v_fee := private.delivery_fee(v_set, p_city);
  if v_fee is null then
    raise exception 'Livraison indisponible pour « % » : choisissez le retrait ou une autre adresse.', p_city
      using errcode = '22023';
  end if;
  return v_fee;
end;
$$;
revoke all on function public.delivery_quote(text) from public, anon;
grant execute on function public.delivery_quote(text) to authenticated;

create or replace function public.place_order(
  p_idempotency_key uuid,
  p_fulfillment public.fulfillment_mode,
  p_address_id uuid default null,
  p_note text default null,
  p_expected_total_fcfa integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_set public.pricing_rule_sets;
  v_address public.addresses;
  v_snapshot jsonb;
  v_phone text;
  v_item record;
  v_quote jsonb;
  v_items jsonb := '[]';
  v_items_total integer := 0;
  v_fee integer := 0;
  v_prefix text;
  v_digits integer;
  v_position integer := 0;
  v_item_id uuid;
  v_entry jsonb;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if p_idempotency_key is null then
    raise exception 'Clé de commande manquante.' using errcode = '22023';
  end if;

  -- Rejeu : la même clé renvoie la même commande (verrou contre deux envois simultanés).
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text || p_idempotency_key::text, 0));
  select * into v_order from public.orders where owner_id = v_uid and idempotency_key = p_idempotency_key;
  if found then
    return jsonb_build_object('id', v_order.id, 'number', v_order.number, 'status', v_order.status,
                              'total_fcfa', v_order.total_fcfa, 'replayed', true);
  end if;

  if not coalesce((select (value #>> '{}')::boolean from public.app_settings
                   where key = case p_fulfillment when 'delivery' then 'orders.delivery_enabled'
                                                  else 'orders.pickup_enabled' end), false) then
    raise exception 'Ce mode de remise n''est pas proposé pour le moment.' using errcode = '22023';
  end if;

  -- Grille active : frais de livraison et articles personnalisés seulement (D20).
  select * into v_set from public.pricing_rule_sets where status = 'active';

  -- Contact et adresse (instantanés).
  select whatsapp_e164 into v_phone from public.profiles where id = v_uid;
  if p_fulfillment = 'delivery' then
    select * into v_address from public.addresses where id = p_address_id and user_id = v_uid;
    if not found then
      raise exception 'Choisissez une adresse de livraison.' using errcode = '22023';
    end if;
    v_snapshot := jsonb_strip_nulls(jsonb_build_object('label', v_address.label, 'city', v_address.city,
      'district', v_address.district, 'sector', v_address.sector, 'landmark', v_address.landmark,
      'phone', v_address.phone));
    v_phone := coalesce(v_address.phone, v_phone);
    v_fee := private.delivery_fee(v_set.id, v_address.city);
    if v_fee is null then
      raise exception 'Livraison indisponible pour « % » : choisissez le retrait ou une autre adresse.',
        v_address.city using errcode = '22023';
    end if;
  end if;
  if v_phone is null then
    raise exception 'Ajoutez votre numéro WhatsApp à votre profil pour être contacté.' using errcode = '22023';
  end if;

  -- Lignes du panier : devis recalculés et enregistrés (le prix de l'app est ignoré).
  for v_item in
    select i.*, p.name as product_name,
           (select jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity))
            from public.cart_item_lines l where l.cart_item_id = i.id) as lines
    from public.cart_items i join public.products p on p.id = i.product_id
    where i.owner_id = v_uid
    order by i.created_at, i.id
    for update of i
  loop
    begin
      v_quote := public.compute_quote(v_item.product_id, coalesce(v_item.lines, '[]'),
        p_creation_version_id => v_item.creation_version_id, p_template_version_id => v_item.template_version_id,
        p_techniques => v_item.techniques, p_save => true);
    exception when sqlstate '22023' or sqlstate 'P0002' then
      raise exception '« % » : %', v_item.title, sqlerrm using errcode = '22023';
    end;
    v_items := v_items || jsonb_build_object('item', to_jsonb(v_item), 'quote', v_quote);
    v_items_total := v_items_total + (v_quote ->> 'total_fcfa')::integer;
  end loop;
  if jsonb_array_length(v_items) = 0 then
    raise exception 'Votre panier est vide.' using errcode = '22023';
  end if;

  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_items_total + v_fee then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_items_total + v_fee using errcode = '22023';
  end if;

  select coalesce(max(value #>> '{}') filter (where key = 'orders.number_prefix'), 'MM-'),
         coalesce(max((value #>> '{}')::integer) filter (where key = 'orders.number_digits'), 6)
  into v_prefix, v_digits
  from public.app_settings where key in ('orders.number_prefix', 'orders.number_digits');

  insert into public.orders (number, owner_id, fulfillment, address, contact_phone, note, items_total_fcfa,
                             delivery_fee_fcfa, total_fcfa, rule_set_id, is_sample_pricing, idempotency_key)
  values (v_prefix || lpad(nextval('public.order_number_seq')::text, greatest(v_digits, 1), '0'), v_uid,
          p_fulfillment, v_snapshot, v_phone, nullif(trim(p_note), ''), v_items_total, v_fee,
          v_items_total + v_fee, v_set.id,
          -- Tarifs fictifs : une ligne chiffrée par la grille d'essai, ou sa livraison.
          coalesce((select bool_or(coalesce((e #>> '{quote,rule_set,is_sample}')::boolean, false))
                    from jsonb_array_elements(v_items) e), false)
            or (p_fulfillment = 'delivery' and coalesce(v_set.is_sample, false)
                and not private.delivery_fee_in_settings(v_address.city)),
          p_idempotency_key)
  returning * into v_order;

  for v_entry in select e from jsonb_array_elements(v_items) e loop
    v_position := v_position + 1;
    insert into public.order_items (order_id, position, product_id, product_name, title, creation_version_id,
                                    template_version_id, techniques, quantity, quote_id, total_fcfa, price_detail)
    values (v_order.id, v_position, (v_entry #>> '{item,product_id}')::uuid, v_entry #>> '{item,product_name}',
            v_entry #>> '{item,title}', (v_entry #>> '{item,creation_version_id}')::uuid,
            (v_entry #>> '{item,template_version_id}')::uuid,
            coalesce((select jsonb_object_agg(z ->> 'zone_code', z ->> 'technique_code')
                      from jsonb_array_elements(v_entry #> '{quote,zones}') z), '{}'),
            (v_entry #>> '{quote,quantity}')::integer, (v_entry #>> '{quote,quote_id}')::uuid,
            (v_entry #>> '{quote,total_fcfa}')::integer, (v_entry -> 'quote') - 'quote_id' - 'expires_at')
    returning id into v_item_id;
    insert into public.order_item_lines (order_item_id, variant_id, sku, size, color_name, quantity)
    select v_item_id, v.id, v.sku, v.size, v.color_name, (l ->> 'quantity')::integer
    from jsonb_array_elements(v_entry #> '{quote,variants}') l
    join public.product_variants v on v.id = (l ->> 'variant_id')::uuid;
  end loop;

  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (v_order.id, null, 'received', v_uid, 'Commande reçue');
  delete from public.cart_items where owner_id = v_uid;

  return jsonb_build_object('id', v_order.id, 'number', v_order.number, 'status', v_order.status,
                            'total_fcfa', v_order.total_fcfa, 'replayed', false);
end;
$$;

-- -----------------------------------------------------------------------------
-- Lecture et enregistrement des paramètres (avec contrôles)
-- -----------------------------------------------------------------------------
create or replace function public.admin_get_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select jsonb_object_agg(key, value) from public.app_settings
          where key in ('orders.delivery_enabled', 'orders.pickup_enabled', 'orders.pickup_place',
                        'delivery.city_fees', 'delivery.default_fee', 'support.whatsapp_e164',
                        'orders.client_cancel_statuses', 'orders.number_prefix', 'orders.number_digits',
                        'address.cities'));
end;
$$;
revoke all on function public.admin_get_settings() from public, anon;
grant execute on function public.admin_get_settings() to authenticated;

create or replace function public.admin_update_settings(p_values jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  e record;
  v jsonb;
  c record;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_values is null or jsonb_typeof(p_values) <> 'object' then
    raise exception 'Paramètres invalides.' using errcode = '22023';
  end if;
  for e in select * from jsonb_each(p_values) loop
    v := e.value;
    case e.key
      when 'orders.delivery_enabled', 'orders.pickup_enabled' then
        if jsonb_typeof(v) <> 'boolean' then raise exception 'Valeur oui / non attendue.' using errcode = '22023'; end if;
      when 'orders.pickup_place' then
        if jsonb_typeof(v) = 'string' and btrim(v #>> '{}') = '' then v := 'null'; end if;
        if jsonb_typeof(v) not in ('string', 'null') or char_length(coalesce(v #>> '{}', '')) > 200 then
          raise exception 'Lieu de retrait : 200 caractères au plus.' using errcode = '22023';
        end if;
        if jsonb_typeof(v) = 'string' then v := to_jsonb(btrim(v #>> '{}')); end if;
      when 'support.whatsapp_e164' then
        if jsonb_typeof(v) = 'string' and btrim(v #>> '{}') = '' then v := 'null'; end if;
        if jsonb_typeof(v) = 'string' and (v #>> '{}') !~ '^\+[1-9][0-9]{7,14}$' then
          raise exception 'Numéro WhatsApp au format international, ex. +22670000000.' using errcode = '22023';
        end if;
        if jsonb_typeof(v) not in ('string', 'null') then raise exception 'Numéro WhatsApp invalide.' using errcode = '22023'; end if;
      when 'delivery.default_fee' then
        if jsonb_typeof(v) not in ('number', 'null')
           or (jsonb_typeof(v) = 'number' and ((v #>> '{}')::numeric < 0 or (v #>> '{}')::numeric > 1000000
                                                or (v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric))) then
          raise exception 'Frais par défaut : un montant entier en FCFA, ou vide.' using errcode = '22023';
        end if;
      when 'delivery.city_fees' then
        if jsonb_typeof(v) <> 'object' then raise exception 'Frais par ville invalides.' using errcode = '22023'; end if;
        for c in select * from jsonb_each(v) loop
          if btrim(c.key) = '' or jsonb_typeof(c.value) <> 'number' or (c.value #>> '{}')::numeric < 0
             or (c.value #>> '{}')::numeric > 1000000 or (c.value #>> '{}')::numeric <> trunc((c.value #>> '{}')::numeric) then
            raise exception 'Frais de « % » : un montant entier en FCFA.', c.key using errcode = '22023';
          end if;
        end loop;
      when 'orders.client_cancel_statuses' then
        if v not in ('[]'::jsonb, '["received"]'::jsonb, '["received", "approved"]'::jsonb) then
          raise exception 'Annulation par le client : jamais, jusqu''à « Reçue » ou jusqu''à « Confirmée ».' using errcode = '22023';
        end if;
      when 'orders.number_prefix' then
        if jsonb_typeof(v) <> 'string' or (v #>> '{}') !~ '^[A-Z0-9-]{0,8}$' then
          raise exception 'Préfixe : 8 caractères au plus (lettres majuscules, chiffres, tiret).' using errcode = '22023';
        end if;
      when 'orders.number_digits' then
        if jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric not between 4 and 10
           or (v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric) then
          raise exception 'Nombre de chiffres : de 4 à 10.' using errcode = '22023';
        end if;
      else
        raise exception 'Paramètre inconnu : %.', e.key using errcode = '22023';
    end case;
    insert into public.app_settings (key, value, is_public) values (e.key, v, false)
    on conflict (key) do update set value = excluded.value, updated_by = auth.uid();
  end loop;
  if not coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'orders.delivery_enabled'), true)
     and not coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'orders.pickup_enabled'), true) then
    raise exception 'Gardez au moins un mode de remise : livraison ou retrait.' using errcode = '22023';
  end if;
end;
$$;
revoke all on function public.admin_update_settings(jsonb) from public, anon;
grant execute on function public.admin_update_settings(jsonb) to authenticated;
