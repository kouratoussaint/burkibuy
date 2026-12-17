-- Lot C1 (D76, 17/12/2026) : l'équipe saisit une commande pour un client (vente reçue par WhatsApp, par téléphone
-- ou en boutique). Bases communes aux lots C2 (modifier une commande) et C3 (remises, codes promo) :
-- canal et auteur de la commande, remise sur la commande.

-- -----------------------------------------------------------------------------
-- 1. Colonnes de la commande
-- -----------------------------------------------------------------------------
alter table public.orders
  add column channel text not null default 'app' check (channel in ('app', 'whatsapp', 'phone', 'shop')),
  add column created_by uuid references auth.users (id) on delete set null,
  add column discount_fcfa integer not null default 0 check (discount_fcfa >= 0),
  add column promo_code text check (promo_code is null or char_length(promo_code) between 2 and 30);
alter table public.orders drop constraint orders_check;
alter table public.orders add constraint orders_total_check
  check (total_fcfa = items_total_fcfa + delivery_fee_fcfa - discount_fcfa and discount_fcfa <= items_total_fcfa);

comment on column public.orders.channel is 'Origine : app (le client), whatsapp, phone, shop (saisie par l''équipe, lot C1).';
comment on column public.orders.discount_fcfa is 'Remise sur la commande (C2 remise manuelle, C3 code promo).';

-- -----------------------------------------------------------------------------
-- 2. Client d'une commande saisie par l'équipe
-- -----------------------------------------------------------------------------
-- Client choisi (compte existant) ou retrouvé par son WhatsApp ; sinon une fiche client sans compte est créée
-- (comme un invité, D51) avec son nom et son numéro. Il pourra retrouver la commande par numéro + WhatsApp (D53).
create or replace function private.staff_order_customer(p_customer jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid := nullif(p_customer ->> 'user_id', '')::uuid;
  v_phone text := regexp_replace(coalesce(p_customer ->> 'phone', ''), '[\s.-]', '', 'g');
  v_last text := nullif(btrim(p_customer ->> 'last_name'), '');
  v_first text := nullif(btrim(p_customer ->> 'first_name'), '');
begin
  if v_id is not null then
    if not exists (select 1 from public.profiles where id = v_id) then
      raise exception 'Client introuvable.' using errcode = 'P0002';
    end if;
    return v_id;
  end if;
  if v_phone ~ '^[0-9]{8}$' then v_phone := '+226' || v_phone; end if;
  if v_phone !~ '^\+[1-9][0-9]{7,14}$' then
    raise exception 'Numéro WhatsApp du client : 8 chiffres, ou format international (+226…).' using errcode = '22023';
  end if;
  -- Compte existant avec ce numéro (compte complet d'abord, puis fiche déjà créée par la boutique).
  select p.id into v_id from public.profiles p join auth.users u on u.id = p.id
  where p.whatsapp_e164 = v_phone and p.status = 'active'
  order by u.is_anonymous, p.created_at limit 1;
  if v_id is not null then
    return v_id;
  end if;
  if v_last is null and v_first is null then
    raise exception 'Nom du client obligatoire pour un nouveau client.' using errcode = '22023';
  end if;
  v_id := gen_random_uuid();
  -- Fiche sans connexion possible (aucun moyen de se connecter) ; le profil est créé par le déclencheur habituel.
  insert into auth.users (id, is_anonymous, raw_app_meta_data, raw_user_meta_data, created_at)
  values (v_id, true, '{"provider": "boutique"}', '{}', now());
  update public.profiles set last_name = coalesce(v_last, v_first), first_name = case when v_last is not null then v_first end,
                             whatsapp_e164 = v_phone
  where id = v_id;
  return v_id;
end;
$$;
revoke all on function private.staff_order_customer(jsonb) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 3. Saisie d'une commande par l'équipe
-- -----------------------------------------------------------------------------
create or replace function public.admin_create_order(
  p_customer jsonb,
  p_items jsonb,
  p_fulfillment public.fulfillment_mode,
  p_address jsonb default null,
  p_delivery_fee integer default null,
  p_note text default null,
  p_channel text default 'whatsapp',
  p_confirm boolean default false,
  p_payment jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_staff uuid := auth.uid();
  v_owner uuid;
  v_order public.orders;
  v_set public.pricing_rule_sets;
  v_phone text;
  v_city text;
  v_snapshot jsonb;
  v_fee integer := 0;
  v_item jsonb;
  v_quote jsonb;
  v_quotes jsonb := '[]';
  v_total integer := 0;
  v_prefix text;
  v_digits integer;
  v_position integer := 0;
  v_item_id uuid;
  v_entry jsonb;
  v_name text;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_channel not in ('whatsapp', 'phone', 'shop') then
    raise exception 'Canal inconnu.' using errcode = '22023';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) not between 1 and 50 then
    raise exception 'Ajoutez au moins un article.' using errcode = '22023';
  end if;

  v_owner := private.staff_order_customer(coalesce(p_customer, '{}'));
  select whatsapp_e164 into v_phone from public.profiles where id = v_owner;
  select * into v_set from public.pricing_rule_sets where status = 'active';

  if p_fulfillment = 'delivery' then
    v_city := nullif(btrim(p_address ->> 'city'), '');
    if v_city is null then
      raise exception 'Ville de livraison obligatoire.' using errcode = '22023';
    end if;
    v_snapshot := jsonb_strip_nulls(jsonb_build_object('city', v_city,
      'district', nullif(btrim(p_address ->> 'district'), ''), 'landmark', nullif(btrim(p_address ->> 'landmark'), ''),
      'phone', nullif(btrim(p_address ->> 'phone'), '')));
    v_fee := coalesce(p_delivery_fee, private.delivery_fee(v_set.id, v_city));
    if v_fee is null then
      raise exception 'Pas de frais de livraison pour « % » : indiquez-les.', v_city using errcode = '22023';
    end if;
    if v_fee < 0 or v_fee > 1000000 then
      raise exception 'Frais de livraison invalides.' using errcode = '22023';
    end if;
  end if;
  if v_phone is null then
    raise exception 'Numéro WhatsApp du client manquant.' using errcode = '22023';
  end if;

  -- Prix calculés par le serveur (comme pour une commande du client), stock contrôlé (lot F1).
  for v_item in select e from jsonb_array_elements(p_items) e loop
    begin
      v_quote := public.compute_quote((v_item ->> 'product_id')::uuid, coalesce(v_item -> 'lines', '[]'), p_save => true);
    exception when sqlstate '22023' or sqlstate 'P0002' then
      raise exception '« % » : %', coalesce((select name from public.products where id = (v_item ->> 'product_id')::uuid), 'Article'),
        sqlerrm using errcode = '22023';
    end;
    v_quotes := v_quotes || jsonb_build_object('product_id', v_item ->> 'product_id', 'quote', v_quote);
    v_total := v_total + (v_quote ->> 'total_fcfa')::integer;
  end loop;

  select coalesce(max(value #>> '{}') filter (where key = 'orders.number_prefix'), 'MM-'),
         coalesce(max((value #>> '{}')::integer) filter (where key = 'orders.number_digits'), 6)
  into v_prefix, v_digits
  from public.app_settings where key in ('orders.number_prefix', 'orders.number_digits');

  insert into public.orders (number, owner_id, fulfillment, address, contact_phone, note, items_total_fcfa,
                             delivery_fee_fcfa, total_fcfa, rule_set_id, is_sample_pricing, idempotency_key,
                             channel, created_by)
  values (v_prefix || lpad(nextval('public.order_number_seq')::text, greatest(v_digits, 1), '0'), v_owner,
          p_fulfillment, v_snapshot, coalesce(v_snapshot ->> 'phone', v_phone), nullif(btrim(p_note), ''), v_total, v_fee,
          v_total + v_fee, v_set.id, false, gen_random_uuid(), p_channel, v_staff)
  returning * into v_order;

  for v_entry in select e from jsonb_array_elements(v_quotes) e loop
    v_position := v_position + 1;
    select name into v_name from public.products where id = (v_entry ->> 'product_id')::uuid;
    insert into public.order_items (order_id, position, product_id, product_name, title, techniques, quantity, quote_id,
                                    total_fcfa, price_detail)
    values (v_order.id, v_position, (v_entry ->> 'product_id')::uuid, v_name, v_name, '{}',
            (v_entry #>> '{quote,quantity}')::integer, (v_entry #>> '{quote,quote_id}')::uuid,
            (v_entry #>> '{quote,total_fcfa}')::integer, (v_entry -> 'quote') - 'quote_id' - 'expires_at')
    returning id into v_item_id;
    insert into public.order_item_lines (order_item_id, variant_id, sku, size, color_name, quantity)
    select v_item_id, v.id, v.sku, v.size, v.color_name, (l ->> 'quantity')::integer
    from jsonb_array_elements(v_entry #> '{quote,variants}') l
    join public.product_variants v on v.id = (l ->> 'variant_id')::uuid;
  end loop;

  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (v_order.id, null, 'received', v_staff,
          'Commande saisie par la boutique (' || case p_channel when 'whatsapp' then 'WhatsApp'
            when 'phone' then 'téléphone' else 'en boutique' end || ')');

  if coalesce(p_confirm, false) then
    perform public.transition_order(v_order.id, 'received', 'approved', null);
  end if;
  if p_payment is not null and coalesce((p_payment ->> 'amount')::integer, 0) > 0 then
    perform public.record_payment(v_order.id, (p_payment ->> 'amount')::integer, (p_payment ->> 'method')::public.payment_method,
                                  gen_random_uuid(), nullif(btrim(p_payment ->> 'reference'), ''), null);
  end if;

  select * into v_order from public.orders where id = v_order.id;
  return jsonb_build_object('id', v_order.id, 'number', v_order.number, 'status', v_order.status,
                            'total_fcfa', v_order.total_fcfa, 'customer_id', v_owner);
end;
$$;
revoke all on function public.admin_create_order(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb)
  from public, anon;
grant execute on function public.admin_create_order(jsonb, jsonb, public.fulfillment_mode, jsonb, integer, text, text, boolean, jsonb)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Fiche commande : canal, saisie par, remise
-- -----------------------------------------------------------------------------
alter function public.admin_get_order(uuid) rename to admin_get_order_c1;
alter function public.admin_get_order_c1(uuid) set schema private;
revoke all on function private.admin_get_order_c1(uuid) from public, anon, authenticated;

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
  return private.admin_get_order_c1(p_order_id) || (select jsonb_build_object(
    'channel', o.channel,
    'created_by_name', private.person_name(o.created_by),
    'discount_fcfa', o.discount_fcfa,
    'promo_code', o.promo_code)
  from public.orders o where o.id = p_order_id);
end;
$$;
revoke all on function public.admin_get_order(uuid) from public, anon;
grant execute on function public.admin_get_order(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 5. Retrouver un client par son numéro (pour préremplir le nom à la saisie)
-- -----------------------------------------------------------------------------
create or replace function public.admin_find_customer(p_phone text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[\s.-]', '', 'g');
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_phone ~ '^[0-9]{8}$' then v_phone := '+226' || v_phone; end if;
  return (select jsonb_build_object('id', p.id, 'last_name', p.last_name, 'first_name', p.first_name,
                                    'whatsapp', p.whatsapp_e164, 'is_guest', u.is_anonymous,
                                    'orders_count', (select count(*) from public.orders o where o.owner_id = p.id))
          from public.profiles p join auth.users u on u.id = p.id
          where p.whatsapp_e164 = v_phone and p.status = 'active'
          order by u.is_anonymous, p.created_at limit 1);
end;
$$;
revoke all on function public.admin_find_customer(text) from public, anon;
grant execute on function public.admin_find_customer(text) to authenticated;
