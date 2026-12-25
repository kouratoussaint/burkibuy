-- =============================================================================
-- Lot V2 : commandes par vendeur (décisions B32 à B37, maquettes V2 validées le 25/12/2026 à 14:05).
--  * Un panier chez plusieurs vendeurs crée une commande par vendeur, réunies sous un même numéro (BB-000123 : -1, -2…).
--    Chaque part suit le circuit déjà en place : statuts, stock, paiements, livraison, reçus, avis, retours.
--  * Le vendeur confirme, prépare, livre et encaisse sa part ; il ne voit que ses commandes, par les fonctions ci-dessous.
--  * Qui livre, relances et alertes : réglables dans la console.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Réglages
-- -----------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values
  ('delivery.default_carrier', 'text', false, 'Qui livre les commandes des vendeurs'),
  ('delivery.city_carriers', 'json', false, 'Qui livre, par ville'),
  ('delivery.fee_to_carrier', 'boolean', false, 'Frais de livraison pour celui qui livre'),
  ('orders.seller_remind_hours', 'integer', false, 'Rappel au vendeur après (heures)'),
  ('orders.seller_alert_hours', 'integer', false, 'Alerte à BurkiBuy après (heures)'),
  ('orders.seller_auto_cancel', 'boolean', false, 'Annuler une commande sans réponse')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('delivery.default_carrier', '"seller"', false),
  ('delivery.city_carriers', '{}', false),
  ('delivery.fee_to_carrier', 'true', false),
  ('orders.seller_remind_hours', '2', false),
  ('orders.seller_alert_hours', '6', false),
  ('orders.seller_auto_cancel', 'false', false)
on conflict (key) do nothing;
-- Réponses du 25/12/2026 à 14:05 : 1 000 F partout au départ, numéros « BB- ». Une valeur déjà réglée est gardée.
update public.app_settings set value = '1000' where key = 'delivery.default_fee' and value = 'null';
update public.app_settings set value = '"BB-"' where key = 'orders.number_prefix' and value = '"MM-"';

alter table public.shop_private add column carrier text check (carrier in ('seller', 'platform'));
comment on column public.shop_private.carrier is 'Qui livre cette boutique ; vide : règle de la ville, puis règle générale.';

-- -----------------------------------------------------------------------------
-- 2. Une commande par vendeur
-- -----------------------------------------------------------------------------
alter table public.orders
  add column shop_id         uuid references public.shops (id) on delete restrict,
  add column group_id        uuid not null default gen_random_uuid(),
  add column group_number    text,
  add column part            smallint not null default 1 check (part between 1 and 50),
  add column parts           smallint not null default 1 check (parts between 1 and 50),
  -- Qui remet la commande au client : le vendeur ou BurkiBuy.
  add column handed_by       text not null default 'platform' check (handed_by in ('seller', 'platform')),
  -- Taux de commission au moment de la commande (figé).
  add column commission_rate numeric(5, 2) check (commission_rate between 0 and 100),
  add column reminded_at     timestamptz,
  add column alerted_at      timestamptz;
update public.orders o set shop_id = coalesce(
  (select p.shop_id from public.order_items i join public.products p on p.id = i.product_id where i.order_id = o.id order by i.position limit 1),
  '00000000-0000-4000-8000-000000000001');
alter table public.orders drop constraint orders_owner_id_idempotency_key_key;
alter table public.orders add constraint orders_owner_key_part_key unique (owner_id, idempotency_key, part);
create index orders_shop_idx on public.orders (shop_id, status, created_at desc);
create index orders_group_idx on public.orders (group_id);

alter table public.payments add column collected_by text not null default 'platform' check (collected_by in ('seller', 'platform'));
comment on column public.payments.collected_by is 'seller : espèces gardées par le vendeur ; elles ne sont pas dans la caisse de BurkiBuy.';
alter table public.payment_proofs add column group_wide boolean not null default false;

create or replace function private.is_platform_shop(p_shop_id uuid)
returns boolean
language sql
immutable
set search_path = ''
as $$ select p_shop_id is null or p_shop_id = '00000000-0000-4000-8000-000000000001' $$;

-- Règle de la boutique, sinon de la ville, sinon générale. Un retrait se fait toujours chez le vendeur.
create or replace function private.order_handed_by(p_shop_id uuid, p_city text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when private.is_platform_shop(p_shop_id) then 'platform'
    when p_city is null then 'seller'
    else coalesce(
      (select v.carrier from public.shop_private v where v.shop_id = p_shop_id),
      (select e.value from public.app_settings s, jsonb_each_text(s.value) e
       where s.key = 'delivery.city_carriers' and jsonb_typeof(s.value) = 'object'
         and lower(e.key) = lower(btrim(p_city)) and e.value in ('seller', 'platform') limit 1),
      (select s.value #>> '{}' from public.app_settings s
       where s.key = 'delivery.default_carrier' and s.value #>> '{}' in ('seller', 'platform')),
      'seller') end;
$$;

-- Le premier article donne le vendeur ; les suivants doivent venir de la même boutique.
create or replace function private.order_item_shop()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_shop uuid;
begin
  select * into v_order from public.orders where id = new.order_id;
  select shop_id into v_shop from public.products where id = new.product_id;
  if v_order.shop_id is null then
    update public.orders set shop_id = v_shop, commission_rate = private.shop_commission_rate(v_shop),
      handed_by = private.order_handed_by(v_shop, v_order.address ->> 'city')
    where id = new.order_id;
  elsif v_order.shop_id is distinct from v_shop then
    raise exception 'Une commande concerne un seul vendeur : saisissez une commande par vendeur.' using errcode = '22023';
  end if;
  return new;
end;
$$;
create trigger order_items_shop before insert on public.order_items for each row execute function private.order_item_shop();

-- 6 h quand la boutique et le client sont dans la même ville réglée (Ouagadougou), sinon le délai général (B35).
create or replace function private.delivery_lead_hours(p_city text, p_shop_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select case when lower(btrim(coalesce(p_city, ''))) = lower(btrim(coalesce(
                     (select s.city from public.shops s where s.id = coalesce(p_shop_id, '00000000-0000-4000-8000-000000000001')), '')))
              then private.delivery_lead_hours(p_city)
              else private.delivery_lead_hours(null) end;
$$;

create or replace function private.order_late_hours() returns integer language sql stable security definer set search_path = ''
as $$ select greatest(private.setting_int('orders.seller_alert_hours', 6), 1) $$;

create or replace function private.order_is_late(o public.orders)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select o.status = 'received' and not private.is_platform_shop(o.shop_id)
             and o.created_at < now() - make_interval(hours => private.order_late_hours()) $$;

-- Reste à payer des parts encore en cours d'une même commande.
create or replace function private.order_group_balance(p_group_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$ select coalesce(sum(greatest(o.total_fcfa - private.order_paid(o.id), 0)), 0)::integer
      from public.orders o where o.group_id = p_group_id and o.status <> 'cancelled' $$;

-- Un code promo reste utilisé tant qu'une des parts n'est pas annulée.
create or replace function private.order_group_alive(p_group_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select exists (select 1 from public.orders where group_id = p_group_id and status <> 'cancelled') $$;

create or replace function private.order_return_days(p_order_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$ select greatest(private.setting_int('returns.window_days', 7),
        coalesce((select s.return_days from public.orders o join public.shops s on s.id = o.shop_id where o.id = p_order_id), 0)) $$;

-- Qui est prévenu d'un manque de stock : le vendeur pour ses articles, sinon l'équipe.
create or replace function private.order_stock_watchers(p_order_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select s.owner_id from public.orders o join public.shops s on s.id = o.shop_id
  where o.id = p_order_id and not s.is_platform and s.owner_id is not null
  union
  select u from private.users_with_permission('stock.manage') u
  where private.is_platform_shop((select shop_id from public.orders where id = p_order_id));
$$;
create or replace function private.order_staff_route(p_order_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$ select case when private.is_platform_shop((select shop_id from public.orders where id = p_order_id))
                  then '/admin/commandes/' else '/ma-boutique/commandes/' end || p_order_id $$;

-- -----------------------------------------------------------------------------
-- 3. Passer commande
-- -----------------------------------------------------------------------------
drop function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb);
drop function private.place_order_fi(uuid, public.fulfillment_mode, uuid, text, integer, text);
drop function private.place_order_core(uuid, public.fulfillment_mode, uuid, text, integer);

create or replace function private.order_group_result(p_group_id uuid, p_replayed boolean)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', (array_agg(o.id order by o.part))[1], 'number', coalesce(max(o.group_number), max(o.number)),
    'status', (array_agg(o.status order by o.part))[1], 'total_fcfa', sum(o.total_fcfa), 'replayed', p_replayed,
    'discount_fcfa', sum(o.discount_fcfa), 'parts', count(*),
    'orders', jsonb_agg(jsonb_build_object('id', o.id, 'number', o.number, 'total_fcfa', o.total_fcfa) order by o.part))
  from public.orders o where o.group_id = p_group_id;
$$;

create or replace function private.order_parts_rows(p_shops jsonb)
returns table (shop_id uuid, mode public.fulfillment_mode, rank bigint)
language sql
immutable
set search_path = ''
as $$ select (e ->> 'shop_id')::uuid, (e ->> 'mode')::public.fulfillment_mode, n from jsonb_array_elements(p_shops) with ordinality x(e, n) $$;

-- p_modes : mode de remise par boutique ({"<boutique>": "pickup"}) ; sinon p_fulfillment pour toutes.
create or replace function private.place_order_parts(p_idempotency_key uuid, p_fulfillment public.fulfillment_mode,
  p_address_id uuid, p_note text, p_expected_total_fcfa integer, p_promo_code text, p_modes jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_group uuid := gen_random_uuid();
  v_set public.pricing_rule_sets;
  v_address public.addresses;
  v_snapshot jsonb;
  v_phone text;
  v_profile_phone text;
  v_item record;
  v_quote jsonb;
  v_items jsonb := '[]';
  v_items_total integer := 0;
  v_fee integer;
  v_part_fee integer;
  v_fees integer := 0;
  v_discount integer := 0;
  v_part_discount integer;
  v_before bigint := 0;
  v_code_id uuid;
  v_code text;
  v_shops jsonb;
  v_base text;
  v_prefix text;
  v_digits integer;
  v_parts integer;
  v_part integer := 0;
  v_position integer;
  v_item_id uuid;
  v_entry jsonb;
  v_first uuid;
  v_mode public.fulfillment_mode;
  s record;
begin
  if p_idempotency_key is null then
    raise exception 'Clé de commande manquante.' using errcode = '22023';
  end if;
  -- Rejeu : la même clé renvoie la même commande (verrou contre deux envois simultanés).
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text || p_idempotency_key::text, 0));
  select * into v_order from public.orders where owner_id = v_uid and idempotency_key = p_idempotency_key order by part limit 1;
  if found then
    return private.order_group_result(v_order.group_id, true);
  end if;
  if p_modes is not null and (jsonb_typeof(p_modes) <> 'object'
     or exists (select 1 from jsonb_each_text(p_modes) m where m.value is null or m.value not in ('delivery', 'pickup'))) then
    raise exception 'Mode de remise inconnu.' using errcode = '22023';
  end if;

  -- Grille active : frais de livraison et articles personnalisés seulement (D20).
  select * into v_set from public.pricing_rule_sets where status = 'active';
  select whatsapp_e164 into v_profile_phone from public.profiles where id = v_uid;

  -- Une part par vendeur, dans l'ordre du panier.
  select coalesce(jsonb_agg(jsonb_build_object('shop_id', x.shop_id, 'mode', coalesce(p_modes ->> x.shop_id::text, p_fulfillment::text))
                            order by x.first_at, x.shop_id), '[]')
  into v_shops
  from (select p.shop_id, min(i.created_at) as first_at from public.cart_items i join public.products p on p.id = i.product_id
        where i.owner_id = v_uid group by p.shop_id) x;

  for s in select t.*, sh.name, sh.is_platform, sh.pickup_enabled from private.order_parts_rows(v_shops) t join public.shops sh on sh.id = t.shop_id order by t.rank loop
    if s.mode = 'delivery' or s.is_platform then
      if not coalesce((select (value #>> '{}')::boolean from public.app_settings
                       where key = case s.mode when 'delivery' then 'orders.delivery_enabled' else 'orders.pickup_enabled' end), false) then
        raise exception 'Ce mode de remise n''est pas proposé pour le moment.' using errcode = '22023';
      end if;
    elsif not s.pickup_enabled or not private.setting_on('marketplace.pickup_enabled') then
      raise exception '« % » ne propose pas le retrait : choisissez la livraison.', s.name using errcode = '22023';
    end if;
  end loop;

  -- Contact et adresse (instantanés).
  v_phone := v_profile_phone;
  if exists (select 1 from private.order_parts_rows(v_shops) where mode = 'delivery') or (p_fulfillment = 'delivery' and v_shops = '[]') then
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
    select i.*, p.name as product_name, p.shop_id,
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

  if nullif(btrim(p_promo_code), '') is not null then
    select d.code_id, d.code, d.discount into v_code_id, v_code, v_discount from private.promo_discount(p_promo_code, v_items_total, v_uid) d;
  end if;
  select count(*), coalesce(sum(case when mode = 'delivery' then v_fee end), 0) into v_parts, v_fees from private.order_parts_rows(v_shops);
  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_items_total + v_fees - v_discount then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_items_total + v_fees - v_discount using errcode = '22023';
  end if;

  select coalesce(max(value #>> '{}') filter (where key = 'orders.number_prefix'), 'BB-'),
         coalesce(max((value #>> '{}')::integer) filter (where key = 'orders.number_digits'), 6)
  into v_prefix, v_digits
  from public.app_settings where key in ('orders.number_prefix', 'orders.number_digits');
  v_base := v_prefix || lpad(nextval('public.order_number_seq')::text, greatest(v_digits, 1), '0');

  for s in select t.shop_id, t.mode, (select sum((e #>> '{quote,total_fcfa}')::integer)::integer from jsonb_array_elements(v_items) e
                                       where (e #>> '{item,shop_id}')::uuid = t.shop_id) as total
           from private.order_parts_rows(v_shops) t order by t.rank loop
    v_part := v_part + 1;
    v_mode := s.mode;
    v_part_fee := case when v_mode = 'delivery' then v_fee else 0 end;
    -- La remise se partage selon le montant de chaque part, sans perdre un franc.
    v_part_discount := (v_discount * (v_before + s.total) / greatest(v_items_total, 1) - v_discount * v_before / greatest(v_items_total, 1))::integer;
    v_before := v_before + s.total;
    insert into public.orders (number, group_id, group_number, part, parts, shop_id, commission_rate, handed_by,
                               owner_id, fulfillment, address, contact_phone, note, items_total_fcfa,
                               delivery_fee_fcfa, discount_fcfa, promo_code, total_fcfa, rule_set_id, is_sample_pricing, idempotency_key)
    values (v_base || case when v_parts > 1 then '-' || v_part else '' end, v_group, v_base, v_part, v_parts, s.shop_id,
            private.shop_commission_rate(s.shop_id),
            private.order_handed_by(s.shop_id, case when v_mode = 'delivery' then v_address.city end),
            v_uid, v_mode, case when v_mode = 'delivery' then v_snapshot end,
            case when v_mode = 'delivery' then v_phone else coalesce(v_profile_phone, v_phone) end,
            nullif(trim(p_note), ''), s.total, v_part_fee, v_part_discount, v_code,
            s.total + v_part_fee - v_part_discount, v_set.id,
            -- Tarifs fictifs : une ligne chiffrée par la grille d'essai, ou sa livraison.
            coalesce((select bool_or(coalesce((e #>> '{quote,rule_set,is_sample}')::boolean, false))
                      from jsonb_array_elements(v_items) e where (e #>> '{item,shop_id}')::uuid = s.shop_id), false)
              or (v_mode = 'delivery' and coalesce(v_set.is_sample, false)
                  and not private.delivery_fee_in_settings(v_address.city)),
            p_idempotency_key)
    returning * into v_order;
    if v_part = 1 then
      v_first := v_order.id;
    end if;

    v_position := 0;
    for v_entry in select e from jsonb_array_elements(v_items) e where (e #>> '{item,shop_id}')::uuid = s.shop_id loop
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
  end loop;

  if nullif(btrim(p_promo_code), '') is not null then
    insert into public.promo_code_uses (code_id, order_id, user_id, discount_fcfa) values (v_code_id, v_first, v_uid, v_discount);
  end if;
  delete from public.cart_items where owner_id = v_uid;
  return private.order_group_result(v_group, false);
end;
$$;

create function public.place_order(p_idempotency_key uuid, p_fulfillment public.fulfillment_mode, p_address_id uuid default null,
  p_note text default null, p_expected_total_fcfa integer default null, p_promo_code text default null, p_loyalty jsonb default null,
  p_modes jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_result jsonb;
  v_order public.orders;
  v_total integer;
  r record;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if p_loyalty is null or jsonb_typeof(p_loyalty) <> 'object' then
    perform private.promo_checked(v_uid, p_promo_code);
    return private.place_order_parts(p_idempotency_key, p_fulfillment, p_address_id, p_note, p_expected_total_fcfa, p_promo_code, p_modes);
  end if;
  if coalesce((select is_anonymous from auth.users where id = v_uid), false) then
    raise exception 'Créez votre compte pour utiliser vos points.' using errcode = '22023';
  end if;
  if nullif(btrim(p_promo_code), '') is not null and not coalesce((private.loyalty_cfg() ->> 'with_promo')::boolean, false) then
    raise exception 'Les points ne se cumulent pas avec un code promo : choisissez l''un ou l''autre.' using errcode = '22023';
  end if;
  perform private.promo_checked(v_uid, p_promo_code);
  v_result := private.place_order_parts(p_idempotency_key, p_fulfillment, p_address_id, p_note, null, p_promo_code, p_modes);
  if (v_result ->> 'replayed')::boolean then
    return v_result;
  end if;
  -- Les points réduisent la part qui contient l'article choisi.
  select o.* into v_order from public.orders o
  where o.group_id = (select group_id from public.orders where id = (v_result ->> 'id')::uuid)
  order by exists (select 1 from public.order_items i join public.order_item_lines l on l.order_item_id = i.id
                   where i.order_id = o.id and l.variant_id::text = p_loyalty ->> 'variant_id') desc, o.part limit 1 for update;
  select * into r from private.loyalty_reward(v_uid, v_order.id, p_loyalty);
  r.discount := least(r.discount, v_order.items_total_fcfa - v_order.discount_fcfa);
  update public.orders set discount_fcfa = discount_fcfa + r.discount, loyalty_points_used = r.points,
                           loyalty_discount_fcfa = r.discount, total_fcfa = total_fcfa - r.discount,
                           loyalty_reward = jsonb_strip_nulls(jsonb_build_object('variant_id', p_loyalty ->> 'variant_id',
                                                                                 'points', r.points, 'tier', p_loyalty -> 'tier'))
   where id = v_order.id returning * into v_order;
  insert into public.loyalty_ledger (user_id, kind, points, order_id, label, created_by)
  values (v_uid, 'used', -r.points, v_order.id, 'Réduction utilisée · ' || v_order.number || ' (' || r.product_name || ')', v_uid);
  v_result := private.order_group_result(v_order.group_id, false);
  v_total := (v_result ->> 'total_fcfa')::integer;
  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_total then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_total using errcode = '22023';
  end if;
  return v_result || jsonb_build_object('loyalty_points_used', r.points, 'loyalty_discount_fcfa', r.discount);
end;
$$;
revoke all on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb, jsonb) from public, anon;
grant execute on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb, jsonb) to authenticated;

-- Panier : la boutique de chaque article.

create or replace function public.get_cart()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_uid uuid := auth.uid();
  v_item record;
  v_items jsonb := '[]';
  v_lines jsonb;
  v_doc jsonb;
  v_zones jsonb;
  v_quote jsonb;
  v_error text;
  v_total integer := 0;
  v_sample boolean := false;
  v_complete boolean := true;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  for v_item in
    select i.*, p.name as product_name, s.id as shop_id, s.name as shop_name, s.city as shop_city, s.district as shop_district,
           s.logo_path as shop_logo, s.verified_at is not null as shop_verified, s.is_platform as shop_platform,
           case when s.is_platform then true else s.pickup_enabled and private.setting_on('marketplace.pickup_enabled') end as shop_pickup
    from public.cart_items i join public.products p on p.id = i.product_id join public.shops s on s.id = p.shop_id
    where i.owner_id = v_uid order by i.created_at, i.id
  loop
    select coalesce(jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity, 'size', v.size,
             'color_name', v.color_name, 'color_hex', v.color_hex) order by v.position, v.size), '[]')
    into v_lines
    from public.cart_item_lines l join public.product_variants v on v.id = l.variant_id
    where l.cart_item_id = v_item.id;

    select document into v_doc from public.creation_versions where id = v_item.creation_version_id;
    if v_doc is null then
      select document into v_doc from public.template_versions where id = v_item.template_version_id;
    end if;
    -- Zones imprimées et techniques possibles (M1).
    select coalesce(jsonb_agg(jsonb_build_object(
             'zone_code', z ->> 'zone_code', 'zone_name', pz.name,
             'techniques', (select coalesce(jsonb_agg(jsonb_build_object('code', t.code, 'name', t.name)
                                                      order by t.position, t.code), '[]')
                            from public.zone_techniques zt join public.techniques t on t.code = zt.technique_code
                            where zt.zone_id = pz.id and t.active))), '[]')
    into v_zones
    from jsonb_array_elements(coalesce(v_doc -> 'zones', '[]')) z
    left join public.personalization_zones pz on pz.id = (z ->> 'zone_id')::uuid
    where exists (select 1 from jsonb_array_elements(coalesce(z -> 'elements', '[]')) e
                  where coalesce((e ->> 'visible')::boolean, true));

    v_quote := null;
    v_error := null;
    begin
      v_quote := public.compute_quote(v_item.product_id,
        (select coalesce(jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity)), '[]')
         from public.cart_item_lines l where l.cart_item_id = v_item.id),
        p_creation_version_id => v_item.creation_version_id, p_template_version_id => v_item.template_version_id,
        p_techniques => v_item.techniques);
      v_total := v_total + (v_quote ->> 'total_fcfa')::integer;
      v_sample := v_sample or coalesce((v_quote #>> '{rule_set,is_sample}')::boolean, false);
    exception when sqlstate '22023' or sqlstate 'P0002' or sqlstate '55000' then
      v_error := sqlerrm;
      v_complete := false;
    end;

    v_items := v_items || jsonb_build_object(
      'id', v_item.id, 'product_id', v_item.product_id, 'product_name', v_item.product_name, 'title', v_item.title,
      'creation_version_id', v_item.creation_version_id, 'template_version_id', v_item.template_version_id,
      'techniques', v_item.techniques, 'lines', v_lines, 'zones', v_zones, 'quote', v_quote, 'error', v_error,
      'shop', jsonb_build_object('id', v_item.shop_id, 'name', v_item.shop_name, 'city', v_item.shop_city, 'district', v_item.shop_district,
                                 'logo_path', v_item.shop_logo, 'verified', v_item.shop_verified, 'is_platform', v_item.shop_platform,
                                 'pickup', v_item.shop_pickup));
  end loop;
  return jsonb_build_object('items', v_items, 'total_fcfa', v_total, 'is_sample', v_sample,
                            'complete', v_complete and jsonb_array_length(v_items) > 0);
end;
$$;


-- Code promo : une seule utilisation par commande, même répartie entre plusieurs vendeurs.

create or replace function private.promo_discount(p_code text, p_items_total integer, p_user uuid)
 RETURNS TABLE(code_id uuid, code text, discount integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  c public.promo_codes;
  v_uses integer;
begin
  select * into c from public.promo_codes pc where pc.code = upper(btrim(p_code));
  if not found or not c.active then
    raise exception 'Ce code promo n''existe pas.' using errcode = '22023';
  end if;
  if c.starts_at is not null and c.starts_at > now() then
    raise exception 'Ce code promo n''est pas encore valable.' using errcode = '22023';
  end if;
  if c.ends_at is not null and c.ends_at <= now() then
    raise exception 'Ce code promo a expiré.' using errcode = '22023';
  end if;
  if p_items_total < c.min_order_fcfa then
    raise exception 'Ce code est valable dès % FCFA d''articles.',
      replace(to_char(c.min_order_fcfa, 'FM999,999,999'), ',', U&'\202F') using errcode = '22023';
  end if;
  if c.max_uses is not null then
    select count(*) into v_uses from public.promo_code_uses u join public.orders o on o.id = u.order_id
    where u.code_id = c.id and private.order_group_alive(o.group_id);
    if v_uses >= c.max_uses then
      raise exception 'Ce code promo a déjà été utilisé autant de fois que prévu.' using errcode = '22023';
    end if;
  end if;
  if c.once_per_customer and p_user is not null and exists (
       select 1 from public.promo_code_uses u join public.orders o on o.id = u.order_id
       where u.code_id = c.id and u.user_id = p_user and private.order_group_alive(o.group_id)) then
    raise exception 'Vous avez déjà utilisé ce code promo.' using errcode = '22023';
  end if;
  return query select c.id, c.code,
    least(p_items_total, case when c.kind = 'percent' then (p_items_total * c.value / 100)::integer else c.value end);
end;
$$;

create or replace function public.admin_list_promo_codes()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(to_jsonb(c) || jsonb_build_object(
      'uses', (select count(*) from public.promo_code_uses u join public.orders o on o.id = u.order_id
               where u.code_id = c.id and private.order_group_alive(o.group_id)),
      'discount_total_fcfa', (select coalesce(sum(u.discount_fcfa), 0) from public.promo_code_uses u
                              join public.orders o on o.id = u.order_id where u.code_id = c.id and private.order_group_alive(o.group_id)))
    order by c.created_at desc), '[]') from public.promo_codes c);
end;
$$;


-- -----------------------------------------------------------------------------
-- 4. Notifications
-- -----------------------------------------------------------------------------
insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('shop.order_received', 'account', 'client', 'Nouvelle commande à confirmer', 'Commande {{numero}} de {{total}} pour {{boutique}}. Confirmez-la vite.',
   'Commande {{numero}} : {{total}}. À confirmer.', 'Vendeur : commande reçue (V2)'),
  ('shop.order_cancelled', 'account', 'client', 'Commande annulée', 'La commande {{numero}} a été annulée. Ne la préparez pas.',
   'Commande {{numero}} annulée.', 'Vendeur : commande annulée par le client ou BurkiBuy (V2)'),
  ('shop.order_reminder', 'account', 'client', 'Une commande vous attend', 'La commande {{numero}} attend votre confirmation depuis {{heures}} h. BurkiBuy est prévenu si vous ne répondez pas.',
   'Commande {{numero}} : à confirmer depuis {{heures}} h.', 'Vendeur : rappel (V2)'),
  ('team.order.late', 'account', 'team', 'Commande sans réponse', '{{boutique}} n''a pas confirmé la commande {{numero}} depuis {{heures}} h.',
   '{{boutique}} : commande {{numero}} sans réponse.', 'Équipe : vendeur en retard (V2)'),
  ('team.order.refund', 'account', 'team', 'Remboursement à faire', 'La commande {{numero}} est annulée alors que {{montant}} ont été payés : remboursez le client.',
   'Commande {{numero}} : {{montant}} à rembourser.', 'Équipe : commande payée puis annulée (V2)')
on conflict (code) do nothing;

create or replace function private.on_order_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_order public.orders;
  v_vars jsonb;
  v_data jsonb;
  v_team uuid;
  v_prev_template text;
  v_note text;
  v_shop public.shops;
  v_paid integer;
begin
  select * into v_order from public.orders where id = new.order_id;
  v_vars := jsonb_build_object('numero', v_order.number,
                               'total', replace(to_char(v_order.total_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA');
  v_data := jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id);
  select * into v_shop from public.shops where id = v_order.shop_id;
  -- Message de l'équipe seulement (pas celui du client, ni un texte automatique de l'application).
  v_note := case when new.actor_id is distinct from v_order.owner_id then new.comment end;

  -- Une commande chez plusieurs vendeurs : une seule confirmation de réception, avec le numéro commun.
  if new.from_status is null and v_order.parts > 1 then
    if v_order.part = 1 then
      perform private.notify(v_order.owner_id, private.order_template(new.to_status),
        v_vars || jsonb_build_object('numero', v_order.group_number), v_data, v_note);
    end if;
  elsif new.client_visible and new.from_status is distinct from new.to_status then
    -- Pas de doublon quand deux statuts internes partagent le même message (ex. contrôle → revue), sauf message.
    v_prev_template := case when new.from_status is null then null else private.order_template(new.from_status) end;
    if private.order_template(new.to_status) is distinct from v_prev_template or v_note is not null then
      perform private.notify(v_order.owner_id, private.order_template(new.to_status), v_vars, v_data, v_note);
    end if;
  end if;

  -- Le vendeur est prévenu de ses commandes ; l'équipe l'est pour celles de BurkiBuy, puis en cas de retard.
  if not private.is_platform_shop(v_order.shop_id) then
    if v_shop.owner_id is not null and v_shop.owner_id is distinct from new.actor_id then
      if new.to_status = 'received' and new.from_status is null then
        perform private.notify(v_shop.owner_id, 'shop.order_received', v_vars || jsonb_build_object('boutique', v_shop.name),
          jsonb_build_object('route', '/ma-boutique/commandes/' || v_order.id, 'order_id', v_order.id));
      elsif new.to_status = 'cancelled' and new.from_status is distinct from 'cancelled' then
        perform private.notify(v_shop.owner_id, 'shop.order_cancelled', v_vars,
          jsonb_build_object('route', '/ma-boutique/commandes/' || v_order.id, 'order_id', v_order.id));
      end if;
    end if;
  end if;
  if new.to_status = 'cancelled' and new.from_status is distinct from 'cancelled' then
    v_paid := private.order_paid(v_order.id);
    if v_paid > 0 then
      for v_team in select private.users_with_permission('payments.void') loop
        perform private.notify(v_team, 'team.order.refund', v_vars || jsonb_build_object('montant',
          replace(to_char(v_paid, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
          jsonb_build_object('route', '/admin/commandes/' || v_order.id, 'order_id', v_order.id));
      end loop;
    end if;
  end if;

  for v_team in select private.users_with_permission('orders.manage') loop
    continue when v_team = new.actor_id;
    if new.to_status = 'received' and new.from_status is null and private.is_platform_shop(v_order.shop_id) then
      perform private.notify(v_team, 'team.order.received', v_vars, v_data);
    elsif new.to_status = 'cancelled' and new.actor_id = v_order.owner_id then
      perform private.notify(v_team, 'team.order.cancelled', v_vars, v_data);
    elsif new.from_status = new.to_status and new.comment = 'Demande de modification envoyée' then
      perform private.notify(v_team, 'team.change_request', v_vars, v_data);
    end if;
  end loop;
  return null;
end;
$$;

create or replace function private.order_stock_on_status()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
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
      for v_user in select private.order_stock_watchers(new.id) loop
        perform private.notify(v_user, 'team.stock.shortage',
          jsonb_build_object('numero', new.number, 'manque', v_missing),
          jsonb_build_object('route', private.order_staff_route(new.id), 'order_id', new.id));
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
      select coalesce(s.on_hand, 0) into v_on_hand from public.product_stock s
       where s.product_id = (select product_id from public.product_variants where id = r.variant_id);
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
      for v_user in select private.order_stock_watchers(new.id) loop
        perform private.notify(v_user, 'team.stock.prepared_short',
          jsonb_build_object('numero', new.number, 'manque', v_missing),
          jsonb_build_object('route', private.order_staff_route(new.id), 'order_id', new.id));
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

-- E-mail « stock bas » : articles de BurkiBuy seulement ; le vendeur voit les siens dans Ma boutique.

create or replace function private.mail_on_stock()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_before integer := old.on_hand - old.reserved;
  v_after integer := new.on_hand - new.reserved;
begin
  if not private.is_platform_shop((select shop_id from public.products where id = new.product_id)) then
    return null;
  end if;
  if v_after <= new.reorder_threshold and v_before > old.reorder_threshold then
    perform private.admin_email_send('stock.low', jsonb_build_object(
      'stock', jsonb_build_object('article', (select name from public.products where id = new.product_id),
                                  'disponible', greatest(v_after, 0)::text, 'seuil', new.reorder_threshold::text,
                                  'en_stock', new.on_hand::text, 'reserve', new.reserved::text),
      'commande', jsonb_build_object('lien', (select rtrim(value #>> '{}', '/') || '/stock'
                                              from public.app_settings where key = 'admin_email.console_url'))));
  end if;
  return null;
end;
$$;


-- -----------------------------------------------------------------------------
-- 5. Lecture par le client
-- -----------------------------------------------------------------------------
create or replace function private.order_shop_info(p_order_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'shop', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'district', s.district, 'logo_path', s.logo_path,
                               'verified', s.verified_at is not null, 'is_platform', s.is_platform),
    'handed_by', o.handed_by, 'group_id', o.group_id, 'group_number', coalesce(o.group_number, o.number), 'part', o.part, 'parts', o.parts,
    'late', private.order_is_late(o), 'reminded_at', o.reminded_at)
    -- Une demande de modification s'adresse à l'équipe : le vendeur d'une boutique ne la reçoit pas.
    || case when s.is_platform then '{}'::jsonb
            else jsonb_build_object('can_request_change', false, 'pickup_place', to_jsonb(concat_ws(', ', 'Chez ' || s.name, s.district, s.city))) end
    -- Le vendeur livre lui-même : le client peut l'appeler pendant la livraison.
    || case when o.handed_by = 'seller' and o.status = 'out_for_delivery'
            then jsonb_build_object('courier', jsonb_build_object('first_name', s.name, 'phone', v.whatsapp_e164)) else '{}'::jsonb end
  from public.orders o join public.shops s on s.id = coalesce(o.shop_id, '00000000-0000-4000-8000-000000000001')
  left join public.shop_private v on v.shop_id = s.id
  where o.id = p_order_id;
$$;

create or replace function private.get_order_c3(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v jsonb;
  o public.orders;
  v_courier jsonb;
  v_eta timestamptz;
  v_received timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  v := private.get_order_core(p_order_id);
  select * into o from public.orders where id = p_order_id;
  if o.status = 'out_for_delivery' and o.courier_id is not null then
    select jsonb_build_object('first_name', p.first_name, 'phone', p.whatsapp_e164) into v_courier
    from public.profiles p where p.id = o.courier_id;
  end if;
  if o.fulfillment = 'delivery' and o.status not in ('delivered', 'closed', 'cancelled', 'collected') then
    if o.delivery_date is not null then
      v_eta := (o.delivery_date + time '18:00') at time zone 'Africa/Ouagadougou';
    else
      select min(e.created_at) into v_received from public.order_events e
      where e.order_id = o.id and e.to_status = 'approved';
      v_eta := coalesce(v_received, o.created_at)
               + make_interval(hours => private.delivery_lead_hours(o.address ->> 'city', o.shop_id));
    end if;
  end if;
  return v || jsonb_build_object(
    'courier', v_courier,
    'estimated_delivery_at', v_eta,
    'lead_hours', case when o.fulfillment = 'delivery' then private.delivery_lead_hours(o.address ->> 'city', o.shop_id) end,
    'thumbs', (select coalesce(jsonb_object_agg(i.id, private.product_thumb(i.product_id)), '{}')
               from public.order_items i where i.order_id = o.id and i.product_id is not null),
    'step_messages', private.step_messages(o)
  );
end;
$$;

create or replace function public.get_order(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  if auth.uid() is null then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return private.get_order_fi(p_order_id) || coalesce(private.order_loyalty(p_order_id), '{}')
    || coalesce(private.order_shop_info(p_order_id), '{}');
end;
$$;

create or replace function public.request_order_change(p_order_id uuid, p_message text, p_order_item_id uuid DEFAULT NULL::uuid, p_propose_latest_version boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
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
  if not private.is_platform_shop(v_order.shop_id) then
    raise exception 'Cette commande vient d''un vendeur : écrivez à BurkiBuy pour la modifier.' using errcode = '22023';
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


-- Toute la commande du client : une part par vendeur.
create or replace function public.my_order_group(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_group uuid;
begin
  select group_id into v_group from public.orders where id = p_order_id and owner_id = auth.uid();
  if v_group is null then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return (select jsonb_build_object(
    'number', max(coalesce(o.group_number, o.number)), 'created_at', min(o.created_at),
    'total_fcfa', coalesce(sum(o.total_fcfa) filter (where o.status <> 'cancelled'), 0),
    'paid_fcfa', coalesce(sum(private.order_paid(o.id)) filter (where o.status <> 'cancelled'), 0),
    'balance_fcfa', private.order_group_balance(v_group),
    'proof_pending', exists (select 1 from public.payment_proofs p join public.orders x on x.id = p.order_id
                             where x.group_id = v_group and p.status = 'pending'),
    'parts', jsonb_agg(public.get_order(o.id) order by o.part))
    from public.orders o where o.group_id = v_group and o.owner_id = auth.uid());
end;
$$;

create or replace function public.my_orders(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, o.created_at, o.is_sample_pricing,
           o.address ->> 'city' as city, coalesce(o.group_number, o.number) as group_number, o.group_id, o.part, o.parts,
           (select s.name from public.shops s where s.id = o.shop_id and not s.is_platform) as shop_name,
           (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
           private.order_paid(o.id) as paid_fcfa,
           exists (select 1 from public.payment_proofs pf join public.orders g on g.id = pf.order_id
                   where pf.status = 'pending' and (g.id = o.id or (pf.group_wide and g.group_id = o.group_id))) as proof_pending,
           not exists (select 1 from public.order_items i where i.order_id = o.id
                       and not exists (select 1 from public.product_reviews r where r.order_item_id = i.id)) as reviewed,
           (select coalesce(jsonb_agg(t.path), '[]') from (
              select private.product_thumb(i.product_id) as path from public.order_items i
              where i.order_id = o.id order by i.position limit 3) t where t.path is not null) as thumbs,
           (select e.comment from public.order_events e
            where e.order_id = o.id and e.to_status = o.status and e.client_visible and e.comment is not null
              and e.actor_id is distinct from o.owner_id
            order by e.created_at desc limit 1) as last_message
    from public.orders o
    where o.owner_id = auth.uid()
    order by o.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 100)) x);
end;
$$;


-- Suivi sans compte : le numéro commun retrouve toute la commande.

create or replace function public.find_guest_order(p_number text, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_digits text := right(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 8);
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if (select count(*) from private.guest_lookups where user_id = v_uid and at > now() - interval '1 hour') >= 5 then
    raise exception 'Trop d''essais. Réessayez dans une heure ou écrivez-nous sur WhatsApp.' using errcode = '22023';
  end if;
  insert into private.guest_lookups (user_id) values (v_uid);
  if length(v_digits) < 8 or coalesce(trim(p_number), '') = '' then
    return jsonb_build_object('error', 'invalid');
  end if;

  select o.* into v_order from public.orders o
  where upper(trim(p_number)) in (upper(o.number), upper(o.group_number))
    and right(regexp_replace(coalesce(o.contact_phone, ''), '\D', '', 'g'), 8) = v_digits
  order by o.part limit 1
  for update;
  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_order.owner_id <> v_uid then
    if not exists (select 1 from auth.users where id = v_order.owner_id and coalesce(is_anonymous, false)) then
      return jsonb_build_object('error', 'account');
    end if;
    update public.orders set owner_id = v_uid where group_id = v_order.group_id and owner_id = v_order.owner_id;
    update public.notifications set user_id = v_uid
      where user_id = v_order.owner_id and data ->> 'order_id' in (select id::text from public.orders where group_id = v_order.group_id);
  end if;
  return jsonb_build_object('order_id', v_order.id);
end;
$$;


-- Retours : le délai de la boutique, 7 jours au moins (B11).

create or replace function public.create_return_request(p_order_item_id uuid, p_reason text, p_wish text, p_description text DEFAULT NULL::text, p_photo_path text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_order public.orders;
  v_received timestamptz;
  v_id uuid;
  u uuid;
begin
  select o.* into v_order from public.orders o join public.order_items i on i.order_id = o.id
  where i.id = p_order_item_id and o.owner_id = auth.uid();
  if not found then raise exception 'Article introuvable.' using errcode = 'P0002'; end if;
  if not coalesce((select value = 'true'::jsonb from public.app_settings where key = 'returns.enabled'), true) then
    raise exception 'La boutique ne prend pas de retour en ce moment. Contactez-la sur WhatsApp.' using errcode = '22023';
  end if;
  if v_order.status not in ('delivered', 'collected', 'closed') then
    raise exception 'Un retour se demande après la réception de la commande.' using errcode = '22023';
  end if;
  select max(e.created_at) into v_received from public.order_events e
  where e.order_id = v_order.id and e.to_status in ('delivered', 'collected');
  if coalesce(v_received, v_order.updated_at) < now() - make_interval(days => private.order_return_days(v_order.id)) then
    raise exception 'Le délai de % jours après la réception est dépassé. Contactez la boutique.',
      private.order_return_days(v_order.id) using errcode = '22023';
  end if;
  if exists (select 1 from public.return_requests where order_item_id = p_order_item_id and status in ('pending', 'accepted')) then
    raise exception 'Une demande est déjà en cours pour cet article.' using errcode = '22023';
  end if;
  if p_photo_path is not null and split_part(p_photo_path, '/', 1) <> v_order.id::text then
    raise exception 'Photo invalide.' using errcode = '22023';
  end if;
  insert into public.return_requests (order_id, order_item_id, reason, wish, description, photo_path)
  values (v_order.id, p_order_item_id, p_reason, p_wish, nullif(btrim(p_description), ''), p_photo_path)
  returning id into v_id;
  for u in select private.users_with_permission('orders.manage') loop
    perform private.notify(u, 'team.return_request',
      jsonb_build_object('numero', v_order.number, 'motif', case p_reason when 'defective' then 'article défectueux'
        when 'not_conforming' then 'article non conforme' else 'taille qui ne convient pas' end),
      jsonb_build_object('route', '/admin/retours'));
  end loop;
  return v_id;
end;
$$;


-- -----------------------------------------------------------------------------
-- 6. Paiements
-- -----------------------------------------------------------------------------
-- p_group : une seule capture pour toute la commande, à BurkiBuy.
drop function public.submit_payment_proof(uuid, public.payment_method, integer, text);

create or replace function public.submit_payment_proof(p_order_id uuid, p_method payment_method, p_amount_fcfa integer, p_image_path text, p_group boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_order public.orders;
  v_balance integer;
  v_group_balance integer;
  v_id uuid;
  u uuid;
begin
  select * into v_order from public.orders where id = p_order_id and owner_id = auth.uid();
  if not found then raise exception 'Commande introuvable.' using errcode = 'P0002'; end if;
  if v_order.status = 'cancelled' then raise exception 'Cette commande est annulée.' using errcode = '22023'; end if;
  if not coalesce((select value = 'true'::jsonb from public.app_settings where key = 'payments.proofs_enabled'), true) then
    raise exception 'L''envoi de captures n''est pas proposé par la boutique.' using errcode = '22023';
  end if;
  if p_method not in ('orange_money', 'moov_money') then
    raise exception 'Moyen de paiement mobile inconnu.' using errcode = '22023';
  end if;
  if coalesce(((select value from public.app_settings where key = 'payments.mobile_money') -> p_method::text ->> 'enabled')::boolean, false) is not true then
    raise exception 'Ce moyen de paiement n''est pas proposé par la boutique.' using errcode = '22023';
  end if;
  v_group_balance := private.order_group_balance(v_order.group_id)
    - coalesce((select sum(p.amount_fcfa) from public.payment_proofs p join public.orders g on g.id = p.order_id
                where g.group_id = v_order.group_id and p.status = 'pending'), 0);
  v_balance := case when coalesce(p_group, false) then v_group_balance else least(v_group_balance,
    v_order.total_fcfa - private.order_paid(p_order_id)
               - coalesce((select sum(amount_fcfa) from public.payment_proofs
                           where order_id = p_order_id and status = 'pending' and not group_wide), 0)) end;
  if p_amount_fcfa is null or p_amount_fcfa <= 0 then
    raise exception 'Indiquez le montant payé.' using errcode = '22023';
  end if;
  if p_amount_fcfa > v_balance then
    raise exception 'Montant supérieur au reste à payer (% FCFA).', greatest(v_balance, 0) using errcode = '22023';
  end if;
  if p_image_path is null or split_part(p_image_path, '/', 1) <> p_order_id::text then
    raise exception 'Capture manquante.' using errcode = '22023';
  end if;
  insert into public.payment_proofs (order_id, method, amount_fcfa, image_path, group_wide)
  values (p_order_id, p_method, p_amount_fcfa, p_image_path, coalesce(p_group, false) and v_order.parts > 1) returning id into v_id;
  for u in select private.users_with_permission('payments.record') loop
    perform private.notify(u, 'team.payment_proof',
      jsonb_build_object('numero', case when p_group then coalesce(v_order.group_number, v_order.number) else v_order.number end, 'montant', p_amount_fcfa || ' FCFA',
                         'moyen', case p_method when 'orange_money' then 'Orange Money' else 'Moov Money' end),
      jsonb_build_object('route', '/admin/captures'));
  end loop;
  return v_id;
end;
$$;

revoke all on function public.submit_payment_proof(uuid, public.payment_method, integer, text, boolean) from public, anon;
grant execute on function public.submit_payment_proof(uuid, public.payment_method, integer, text, boolean) to authenticated;

-- Capture vérifiée : le montant couvre les parts l'une après l'autre, un reçu par vendeur.

create or replace function public.review_payment_proof(p_id uuid, p_accept boolean, p_amount_fcfa integer DEFAULT NULL::integer, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  p public.payment_proofs;
  v_order public.orders;
  v_result jsonb;
  v_rest integer;
  v_part record;
  v_one jsonb;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into p from public.payment_proofs where id = p_id for update;
  if not found then raise exception 'Capture introuvable.' using errcode = 'P0002'; end if;
  if p.status <> 'pending' then raise exception 'Capture déjà vérifiée.' using errcode = '22023'; end if;
  select * into v_order from public.orders where id = p.order_id;
  if p_accept then
    if p.group_wide then
      v_rest := coalesce(p_amount_fcfa, p.amount_fcfa);
      if v_rest is null or v_rest <= 0 or v_rest > private.order_group_balance(v_order.group_id) then
        raise exception 'Montant supérieur au reste à payer (% FCFA).', private.order_group_balance(v_order.group_id) using errcode = '22023';
      end if;
      for v_part in select o.id, o.part, o.total_fcfa - private.order_paid(o.id) as due from public.orders o
                    where o.group_id = v_order.group_id and o.status <> 'cancelled' order by o.part loop
        continue when v_part.due <= 0 or v_rest <= 0;
        v_one := public.record_payment(v_part.id, least(v_part.due, v_rest), p.method,
          md5(p.id::text || ':' || v_part.part)::uuid, 'Capture vérifiée', null);
        v_rest := v_rest - least(v_part.due, v_rest);
        v_result := coalesce(v_result, v_one);
      end loop;
    else
    v_result := public.record_payment(p.order_id, coalesce(p_amount_fcfa, p.amount_fcfa), p.method, p.id,
                                      'Capture vérifiée', null);
    end if;
    update public.payment_proofs set status = 'validated', payment_id = (v_result ->> 'id')::uuid,
      amount_fcfa = coalesce(p_amount_fcfa, p.amount_fcfa), reviewed_by = auth.uid(), reviewed_at = now()
    where id = p_id;
    return v_result;
  end if;
  if v_reason is null then raise exception 'Indiquez le motif du refus.' using errcode = '22023'; end if;
  update public.payment_proofs set status = 'rejected', reject_reason = left(v_reason, 300),
    reviewed_by = auth.uid(), reviewed_at = now()
  where id = p_id;
  perform private.notify(v_order.owner_id, 'payment.proof_rejected',
    jsonb_build_object('numero', v_order.number, 'motif', v_reason),
    jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id));
  return jsonb_build_object('status', 'rejected');
end;
$$;

create or replace function public.admin_payment_proofs(p_status text DEFAULT NULL::text, p_limit integer DEFAULT 100, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_status is not null and p_status not in ('pending', 'validated', 'rejected') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select jsonb_build_object(
                 'all', count(*), 'pending', count(*) filter (where status = 'pending'),
                 'validated', count(*) filter (where status = 'validated'),
                 'rejected', count(*) filter (where status = 'rejected'))
               from public.payment_proofs),
    'items', (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
      select p.id, p.order_id, case when p.group_wide then coalesce(o.group_number, o.number) else o.number end as number, p.method, p.amount_fcfa, p.image_path, p.status, p.reject_reason,
             p.created_at, p.reviewed_at, private.person_name(p.reviewed_by) as reviewed_by,
             pa.receipt_number, pa.amount_fcfa as validated_fcfa,
             o.owner_id as customer_id, coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer,
             case when p.group_wide then private.order_group_balance(o.group_id) else greatest(o.total_fcfa - private.order_paid(o.id), 0) end as balance_fcfa
      from public.payment_proofs p
      join public.orders o on o.id = p.order_id
      left join public.payments pa on pa.id = p.payment_id
      where p_status is null or p.status = p_status
      order by p.created_at desc
      limit least(greatest(coalesce(p_limit, 100), 1), 300) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$$;

create or replace function public.pending_payment_proofs()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'order_id', p.order_id, 'number', case when p.group_wide then coalesce(o.group_number, o.number) else o.number end, 'method', p.method, 'amount_fcfa', p.amount_fcfa,
      'image_path', p.image_path, 'created_at', p.created_at, 'customer', coalesce(private.person_name(o.owner_id), 'Compte supprimé'),
      'total_fcfa', o.total_fcfa, 'balance_fcfa', case when p.group_wide then private.order_group_balance(o.group_id) else greatest(o.total_fcfa - private.order_paid(o.id), 0) end)
      order by p.created_at), '[]')
    from public.payment_proofs p join public.orders o on o.id = p.order_id
    where p.status = 'pending');
end;
$$;

-- Caisse : les espèces gardées par les vendeurs n'y entrent pas.

create or replace function private.cash_held(p_user uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
  select ((select coalesce(sum(p.amount_fcfa), 0) from public.payments p
           where p.received_by = p_user and p.method = 'cash' and p.collected_by = 'platform' and p.voided_at is null)
        - (select coalesce(sum(h.amount_fcfa), 0) from public.cash_handovers h
           where h.from_user = p_user and h.voided_at is null))::integer;
$$;

create or replace function public.cash_overview(p_day date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_uid uuid := auth.uid();
  v_all boolean := private.has_permission('payments.void');
  v_day date := coalesce(p_day, (now() at time zone 'Africa/Ouagadougou')::date);
  v_start timestamptz := v_day::timestamp at time zone 'Africa/Ouagadougou';
  v_end timestamptz := (v_day + 1)::timestamp at time zone 'Africa/Ouagadougou';
begin
  if not (v_all or private.has_permission('payments.record')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'can_manage', v_all,
    'day', v_day,
    'people', (select coalesce(jsonb_agg(jsonb_build_object(
        'user_id', u.id, 'name', private.person_name(u.id), 'held_fcfa', private.cash_held(u.id),
        'day_cash_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                          where p.received_by = u.id and p.method = 'cash' and p.voided_at is null and p.collected_by = 'platform'
                            and p.received_at >= v_start and p.received_at < v_end),
        'day_mobile_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                            where p.received_by = u.id and p.method <> 'cash' and p.voided_at is null and p.collected_by = 'platform'
                              and p.received_at >= v_start and p.received_at < v_end),
        'day_handed_fcfa', (select coalesce(sum(h.amount_fcfa), 0) from public.cash_handovers h
                            where h.from_user = u.id and h.voided_at is null
                              and h.created_at >= v_start and h.created_at < v_end),
        'last_handover_at', (select max(h.created_at) from public.cash_handovers h
                             where h.from_user = u.id and h.voided_at is null))
      order by private.cash_held(u.id) desc, private.person_name(u.id)), '[]')
      from (select distinct p.received_by as id from public.payments p where p.received_by is not null and p.collected_by = 'platform'
            union select h.from_user from public.cash_handovers h) u
      where v_all or u.id = v_uid),
    'handovers', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', h.id, 'from_user', h.from_user, 'from_name', private.person_name(h.from_user),
        'amount_fcfa', h.amount_fcfa, 'received_by_name', private.person_name(h.received_by), 'note', h.note,
        'created_at', h.created_at, 'voided', h.voided_at is not null, 'void_reason', h.void_reason)
      order by h.created_at desc), '[]')
      from (select * from public.cash_handovers h where v_all or h.from_user = v_uid
            order by h.created_at desc limit 100) h)
  );
end;
$$;


-- -----------------------------------------------------------------------------
-- 7. Espace vendeur
-- -----------------------------------------------------------------------------
create or replace function private.my_shop_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$ select id from public.shops where owner_id = (select auth.uid()) and status <> 'closed' $$;

create or replace function private.seller_order_tab(p_status public.order_status)
returns text
language sql
immutable
set search_path = ''
as $$ select case when p_status = 'received' then 'to_confirm'
                  when p_status in ('approved', 'production_preparation') then 'to_prepare'
                  when private.order_is_open(p_status) or p_status = 'returned' then 'to_deliver'
                  else 'done' end $$;

-- Gain du vendeur : articles, livraison s'il livre, moins la commission sur les articles après remise (B7, B33).
-- Une remise offerte par BurkiBuy ne réduit pas la part du vendeur (B12).
create or replace function private.seller_money(o public.orders)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('items_fcfa', o.items_total_fcfa, 'delivery_fcfa', d.fee, 'commission_rate', o.commission_rate,
    'commission_fcfa', c.fee, 'earnings_fcfa', o.items_total_fcfa + d.fee - c.fee)
  from (select case when o.handed_by = 'seller' and private.setting_on('delivery.fee_to_carrier') then o.delivery_fee_fcfa else 0 end as fee) d,
       (select round((o.items_total_fcfa - o.discount_fcfa) * coalesce(o.commission_rate, 0) / 100)::integer as fee) c;
$$;

create or replace function public.my_shop_orders(p_filter text default 'all', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_shop uuid := private.my_shop_id();
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  if p_filter is null or p_filter not in ('all', 'to_confirm', 'to_prepare', 'to_deliver', 'done') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(t, n), '{}') from (
                 select private.seller_order_tab(status) as t, count(*) as n from public.orders where shop_id = v_shop group by 1) c),
    'oldest_at', (select min(created_at) from public.orders where shop_id = v_shop and status = 'received'),
    'alert_hours', private.order_late_hours(),
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select o.id, o.number, o.status, private.seller_order_tab(o.status) as tab, o.fulfillment, o.handed_by, o.total_fcfa, o.created_at,
             o.address ->> 'city' as city, coalesce(nullif(private.person_name(o.owner_id), ''), 'Client') as customer,
             private.order_paid(o.id) as paid_fcfa,
             (select string_agg(concat_ws(', ', i.product_name, (select string_agg(concat_ws(' ', l.color_name, l.size), ' / ')
                                                                from public.order_item_lines l where l.order_item_id = i.id))
                                || case when i.quantity > 1 then ' × ' || i.quantity else '' end, ' ; ' order by i.position)
              from public.order_items i where i.order_id = o.id) as summary
      from public.orders o
      where o.shop_id = v_shop and (p_filter = 'all' or private.seller_order_tab(o.status) = p_filter)
      order by case when private.seller_order_tab(o.status) <> 'done' then o.created_at end, o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$$;

-- Ce que le vendeur peut faire maintenant (une livraison confiée à BurkiBuy s'arrête à « prête »).
create or replace function private.seller_actions(o public.orders)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select case o.status
    when 'received' then array['confirm', 'refuse']
    when 'approved' then array['ready', 'refuse']
    when 'production_preparation' then array['ready']
    when 'ready' then case when o.handed_by = 'seller' then array['depart', 'refuse'] else '{}'::text[] end
    when 'ready_for_pickup' then array['deliver', 'refuse']
    when 'out_for_delivery' then case when o.handed_by = 'seller' then array['deliver', 'absent'] else '{}'::text[] end
    when 'delivery_failed' then case when o.handed_by = 'seller' then array['depart', 'refuse'] else '{}'::text[] end
    else '{}'::text[] end;
$$;

create or replace function public.my_shop_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  o public.orders;
begin
  select * into o from public.orders where id = p_order_id and shop_id = private.my_shop_id();
  if auth.uid() is null or not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment, 'handed_by', o.handed_by, 'created_at', o.created_at,
    'confirm_before', case when o.status = 'received' then o.created_at + make_interval(hours => private.order_late_hours()) end,
    'estimated_at', case when o.fulfillment = 'delivery' then
        coalesce((select min(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status = 'approved'), o.created_at)
        + make_interval(hours => private.delivery_lead_hours(o.address ->> 'city', o.shop_id)) end,
    'customer', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client'),
    -- Coordonnées du client : seulement tant qu'elles servent à cette commande (B11).
    'phone', case when o.status <> 'cancelled' then o.contact_phone end,
    'address', case when o.status = 'cancelled' then jsonb_build_object('city', o.address ->> 'city') else o.address - 'label' - 'phone' end,
    'note', o.note, 'total_fcfa', o.total_fcfa, 'discount_fcfa', o.discount_fcfa, 'delivery_fee_fcfa', o.delivery_fee_fcfa,
    'paid_fcfa', private.order_paid(o.id), 'balance_fcfa', greatest(o.total_fcfa - private.order_paid(o.id), 0),
    'proof_pending', exists (select 1 from public.payment_proofs p join public.orders g on g.id = p.order_id
                             where g.group_id = o.group_id and p.status = 'pending' and (g.id = o.id or p.group_wide)),
    'money', private.seller_money(o), 'actions', to_jsonb(private.seller_actions(o)),
    'cancel_reason', (select e.comment from public.order_events e where e.order_id = o.id and e.to_status = 'cancelled' order by e.id desc limit 1),
    'steps', (select coalesce(jsonb_object_agg(e.to_status, e.at), '{}') from (
                select to_status, max(created_at) as at from public.order_events
                where order_id = o.id and from_status is distinct from to_status group by to_status) e),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'name', i.product_name, 'quantity', i.quantity, 'total_fcfa', i.total_fcfa,
                'thumb', private.product_thumb(i.product_id),
                'available', (select s.on_hand - s.reserved from public.product_stock s where s.product_id = i.product_id),
                'lines', (select coalesce(jsonb_agg(jsonb_build_object('size', l.size, 'color_name', l.color_name, 'quantity', l.quantity)
                                                    order by l.color_name, l.size), '[]') from public.order_item_lines l where l.order_item_id = i.id))
                order by i.position), '[]') from public.order_items i where i.order_id = o.id));
end;
$$;

-- Une étape faite par le vendeur. p_payment à la remise : « cash » (espèces, à lui) ou « mobile » (à BurkiBuy, vérifié ensuite).
create or replace function public.my_shop_order_step(p_order_id uuid, p_action text, p_reason text default null, p_payment text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_to public.order_status;
  v_balance integer;
  v_payment public.payments;
begin
  select * into o from public.orders where id = p_order_id and shop_id = private.my_shop_id() for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if p_action is null or not p_action = any (private.seller_actions(o)) then
    raise exception 'Cette commande a changé entre-temps : rechargez-la.' using errcode = '22023';
  end if;
  if p_action in ('refuse', 'absent') and v_reason is null then
    raise exception 'Indiquez un motif.' using errcode = '22023';
  end if;
  if char_length(coalesce(v_reason, '')) > 300 then
    raise exception 'Motif trop long (300 caractères au plus).' using errcode = '22023';
  end if;
  v_to := (case p_action
    when 'confirm' then 'approved'
    when 'refuse' then 'cancelled'
    when 'ready' then case when o.fulfillment = 'pickup' then 'ready_for_pickup' else 'ready' end
    when 'depart' then 'out_for_delivery'
    when 'absent' then 'delivery_failed'
    when 'deliver' then case when o.fulfillment = 'pickup' then 'collected' else 'delivered' end end)::public.order_status;
  v_balance := greatest(o.total_fcfa - private.order_paid(o.id), 0);
  if p_action = 'deliver' and v_balance > 0 and (p_payment is null or p_payment not in ('cash', 'mobile')) then
    raise exception 'Indiquez comment le client a payé.' using errcode = '22023';
  end if;

  -- « Prête » : le stock sort à ce moment-là, par l'étape de préparation.
  if p_action = 'ready' and o.status = 'approved' then
    update public.orders set status = 'production_preparation' where id = o.id;
  end if;
  update public.orders set status = v_to where id = o.id;
  if v_to = 'cancelled' then
    update public.change_requests set status = 'withdrawn' where order_id = o.id and status = 'pending';
  end if;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (o.id, o.status, v_to, auth.uid(), case when p_action = 'refuse' then 'Refusée par le vendeur : ' || v_reason else v_reason end);

  if p_action = 'deliver' and v_balance > 0 then
    if p_payment = 'cash' then
      insert into public.payments (order_id, receipt_number, amount_fcfa, method, note, idempotency_key, collected_by)
      values (o.id, 'REC-' || lpad(nextval('public.payment_receipt_seq')::text, 6, '0'), v_balance, 'cash',
              'Espèces reçues par le vendeur', gen_random_uuid(), 'seller')
      returning * into v_payment;
      insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
      values (o.id, v_to, v_to, auth.uid(), 'Encaissement ' || v_payment.receipt_number || ' : ' || v_balance || ' FCFA (vendeur)', false);
      perform private.notify(o.owner_id, 'order.payment_received', jsonb_build_object('numero', o.number, 'recu', v_payment.receipt_number,
        'montant', replace(to_char(v_balance, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
        jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id));
    else
      insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
      values (o.id, v_to, v_to, auth.uid(), 'Le vendeur indique un paiement mobile à BurkiBuy : ' || v_balance || ' FCFA à vérifier', false);
    end if;
  end if;
  if p_action = 'deliver' then
    perform private.order_close_if_paid(o.id);
  end if;
  return public.my_shop_order(o.id);
end;
$$;


-- -----------------------------------------------------------------------------
-- 8. Équipe : commandes des vendeurs, relances, qui livre
-- -----------------------------------------------------------------------------
create or replace function public.admin_order_group(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_group uuid;
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select group_id into v_group from public.orders where id = p_order_id;
  if v_group is null then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return (select jsonb_build_object(
      'number', max(coalesce(o.group_number, o.number)), 'created_at', min(o.created_at),
      'customer', max(coalesce(nullif(private.person_name(o.owner_id), ''), 'Client')),
      'city', max(o.address ->> 'city'), 'district', max(o.address ->> 'district'),
      'total_fcfa', coalesce(sum(o.total_fcfa) filter (where o.status <> 'cancelled'), 0),
      'alert_hours', private.order_late_hours(),
      'can_manage', private.has_permission('orders.manage'), 'can_cancel', private.has_permission('orders.cancel'),
      'parts', jsonb_agg(jsonb_build_object('id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
          'handed_by', o.handed_by, 'created_at', o.created_at, 'items_total_fcfa', o.items_total_fcfa, 'delivery_fee_fcfa', o.delivery_fee_fcfa,
          'discount_fcfa', o.discount_fcfa, 'total_fcfa', o.total_fcfa, 'paid_fcfa', private.order_paid(o.id),
          'late', private.order_is_late(o), 'reminded_at', o.reminded_at,
          'shop', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'logo_path', s.logo_path, 'is_platform', s.is_platform),
          'items', (select coalesce(jsonb_agg(jsonb_build_object('name', i.product_name, 'quantity', i.quantity, 'total_fcfa', i.total_fcfa) order by i.position), '[]')
                    from public.order_items i where i.order_id = o.id),
          'steps', (select coalesce(jsonb_object_agg(e.to_status, e.at), '{}') from (
                      select to_status, max(created_at) as at from public.order_events
                      where order_id = o.id and from_status is distinct from to_status group by to_status) e)) order by o.part))
    from public.orders o join public.shops s on s.id = coalesce(o.shop_id, '00000000-0000-4000-8000-000000000001') where o.group_id = v_group);
end;
$$;

create or replace function private.remind_seller(o public.orders)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.orders set reminded_at = now() where id = o.id;
  select private.notify(s.owner_id, 'shop.order_reminder',
    jsonb_build_object('numero', o.number, 'heures', floor(extract(epoch from now() - o.created_at) / 3600)::integer),
    jsonb_build_object('route', '/ma-boutique/commandes/' || o.id, 'order_id', o.id))
  from public.shops s where s.id = o.shop_id and s.owner_id is not null;
$$;

create or replace function public.admin_remind_seller(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
begin
  perform private.require_permission('orders.manage');
  select * into o from public.orders where id = p_order_id for update;
  if not found or private.is_platform_shop(o.shop_id) or o.status <> 'received' then
    raise exception 'Cette commande n''attend pas de réponse d''un vendeur.' using errcode = '22023';
  end if;
  if o.reminded_at > now() - interval '10 minutes' then
    raise exception 'Le vendeur vient d''être relancé. Attendez dix minutes ou appelez-le.' using errcode = '22023';
  end if;
  perform private.remind_seller(o);
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (o.id, o.status, o.status, auth.uid(), 'Vendeur relancé', false);
end;
$$;

-- Toutes les dix minutes : rappel au vendeur, puis alerte à BurkiBuy (et annulation, si le réglage est activé).
create or replace function private.watch_seller_orders()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_team uuid;
  v_n integer := 0;
  v_name text;
begin
  for o in select * from public.orders x where x.status = 'received' and not private.is_platform_shop(x.shop_id)
             and (x.reminded_at is null or x.alerted_at is null)
             and x.created_at < now() - make_interval(hours => least(greatest(private.setting_int('orders.seller_remind_hours', 2), 1), private.order_late_hours()))
           order by x.created_at for update skip locked loop
    if o.reminded_at is null then
      perform private.remind_seller(o);
      v_n := v_n + 1;
    end if;
    if o.alerted_at is null and private.order_is_late(o) then
      select name into v_name from public.shops where id = o.shop_id;
      update public.orders set alerted_at = now() where id = o.id;
      for v_team in select private.users_with_permission('orders.manage') loop
        perform private.notify(v_team, 'team.order.late', jsonb_build_object('numero', o.number, 'boutique', v_name,
          'heures', private.order_late_hours()), jsonb_build_object('route', '/admin/commandes/' || o.id || '/vendeurs', 'order_id', o.id));
      end loop;
      if private.setting_on('orders.seller_auto_cancel') then
        update public.orders set status = 'cancelled' where id = o.id;
        insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
        values (o.id, o.status, 'cancelled', null, 'Annulée : le vendeur n''a pas répondu');
      end if;
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end;
$$;

create or replace function public.admin_set_shop_carrier(p_shop_id uuid, p_carrier text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_permission('shops.manage');
  if p_carrier is not null and p_carrier not in ('seller', 'platform') then
    raise exception 'Choix inconnu.' using errcode = '22023';
  end if;
  update public.shop_private set carrier = p_carrier where shop_id = p_shop_id and not private.is_platform_shop(shop_id);
  if not found then
    raise exception 'Boutique introuvable.' using errcode = 'P0002';
  end if;
  perform private.log_shop('carrier', p_shop_id, jsonb_build_object('carrier', p_carrier));
end;
$$;

create or replace function public.admin_shops(p_search text DEFAULT NULL::text, p_filter text DEFAULT 'all'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_search text := nullif(btrim(p_search), '');
begin
  perform private.require_permission('shops.read');
  if p_filter is null or p_filter not in ('all', 'open', 'badge_pending', 'suspended', 'closed') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select jsonb_build_object('all', count(*) filter (where s.status <> 'closed'),
                 'open', count(*) filter (where s.status = 'open'), 'suspended', count(*) filter (where s.status = 'suspended'),
                 'closed', count(*) filter (where s.status = 'closed'),
                 'badge_pending', count(*) filter (where exists (select 1 from public.shop_badge_requests b
                                                                 where b.shop_id = s.id and b.status = 'pending')))
               from public.shops s),
    'general_rate', (select commission_rate from private.marketplace),
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select s.id, s.name, s.seller_type, s.city, s.district, s.status, s.is_platform, s.pickup_enabled, s.logo_path, s.created_at,
             s.verified_at is not null as verified,
             exists (select 1 from public.shop_badge_requests b where b.shop_id = s.id and b.status = 'pending') as badge_pending,
             nullif(concat_ws(' ', p.last_name, p.first_name), '') as owner_name, v.whatsapp_e164 as whatsapp,
             v.commission_rate as own_rate, v.suspended_reason, v.carrier,
             (select count(*) from public.products pr where pr.shop_id = s.id and pr.status = 'published') as products_online,
             (select count(*) from public.shop_reports r where r.shop_id = s.id and r.status = 'open') as open_reports
      from public.shops s
      join public.shop_private v on v.shop_id = s.id
      left join public.profiles p on p.id = s.owner_id
      where case p_filter when 'all' then s.status <> 'closed'
                          when 'badge_pending' then exists (select 1 from public.shop_badge_requests b
                                                            where b.shop_id = s.id and b.status = 'pending')
                          else s.status = p_filter end
        and (v_search is null or strpos(lower(concat_ws(' ', s.name, s.city, p.last_name, p.first_name, v.whatsapp_e164, s.id)),
                                        lower(v_search)) > 0)
      order by s.is_platform desc, s.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$$;


-- Liste : vendeur, retard, et filtres par boutique ou par retard.
drop function public.admin_list_orders(public.order_status, text, integer, integer);

create or replace function public.admin_list_orders(p_status order_status DEFAULT NULL::order_status, p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_shop_id uuid DEFAULT NULL::uuid, p_late boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_search text := nullif(trim(coalesce(p_search, '')), '');
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(status, n), '{}')
               from (select status, count(*) as n from public.orders where p_shop_id is null or shop_id = p_shop_id group by status) c),
    'late', (select count(*) from public.orders o where private.order_is_late(o) and (p_shop_id is null or o.shop_id = p_shop_id)),
    'items', (select coalesce(jsonb_agg(row_to_json(x)::jsonb order by x.created_at desc), '[]') from (
      select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, o.created_at, o.is_sample_pricing,
             nullif(trim(concat_ws(' ', p.last_name, p.first_name)), '') as customer_name,
             (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
             exists (select 1 from public.change_requests r where r.order_id = o.id and r.status = 'pending')
               as pending_change,
             o.address ->> 'city' as city, o.handed_by, o.part, o.parts, coalesce(o.group_number, o.number) as group_number,
             (select s.name from public.shops s where s.id = o.shop_id and not s.is_platform) as shop_name, private.order_is_late(o) as late,
             (select coalesce(jsonb_agg(t.path), '[]') from (
                select private.product_thumb(i.product_id) as path from public.order_items i
                where i.order_id = o.id and i.product_id is not null order by i.position limit 3) t
              where t.path is not null) as thumbs,
             (select coalesce(sum(pa.amount_fcfa), 0) from public.payments pa
              where pa.order_id = o.id and pa.voided_at is null) as paid_fcfa,
             coalesce(
               (select pf.method::text from public.payment_proofs pf
                where pf.order_id = o.id and pf.status <> 'rejected' order by pf.created_at desc limit 1),
               (select pa.method::text from public.payments pa
                where pa.order_id = o.id and pa.voided_at is null order by pa.received_at desc limit 1)
             ) as pay_method,
             exists (select 1 from public.payment_proofs pf where pf.order_id = o.id and pf.status = 'pending')
               as proof_pending
      from public.orders o left join public.profiles p on p.id = o.owner_id
      where (p_status is null or o.status = p_status)
        and (p_shop_id is null or o.shop_id = p_shop_id)
        and (not coalesce(p_late, false) or private.order_is_late(o))
        and (v_search is null or o.number ilike '%' || v_search || '%'
             or concat_ws(' ', p.last_name, p.first_name) ilike '%' || v_search || '%'
             or o.contact_phone like '%' || regexp_replace(v_search, '\s', '', 'g') || '%')
      order by o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)
    ) x)
  );
end;
$$;

revoke all on function public.admin_list_orders(public.order_status, text, integer, integer, uuid, boolean) from public, anon;
grant execute on function public.admin_list_orders(public.order_status, text, integer, integer, uuid, boolean) to authenticated;

-- Choix du filtre : boutiques qui ont au moins une commande.
create or replace function public.admin_order_shops()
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
  return (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.is_platform desc, s.name), '[]')
          from public.shops s where s.is_platform or exists (select 1 from public.orders o where o.shop_id = s.id));
end;
$$;

-- Compteurs et files de l'équipe : le travail de BurkiBuy seulement ; les vendeurs ont les leurs.

create or replace function public.console_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_orders boolean := private.has_permission('orders.read');
  v_finance boolean := private.has_permission('stats.finance') or private.has_permission('payments.record');
  v_today date := (now() at time zone 'Africa/Ouagadougou')::date;
  v jsonb := '{}';
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_orders then
    v := v || jsonb_build_object(
      'orders_today', (select count(*) from public.orders
                       where (created_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'to_confirm', (select count(*) from public.orders where status = 'received' and private.is_platform_shop(shop_id)),
      'late_sellers', (select count(*) from public.orders o where private.order_is_late(o)),
      'to_prepare', (select count(*) from public.orders where status in ('approved', 'production_preparation') and private.is_platform_shop(shop_id)),
      'ready', (select count(*) from public.orders where status in ('ready', 'ready_for_pickup') and handed_by = 'platform'),
      'out_for_delivery', (select count(*) from public.orders where status = 'out_for_delivery' and handed_by = 'platform'),
      'unassigned', (select count(*) from public.orders where fulfillment = 'delivery' and handed_by = 'platform' and courier_id is null
                     and status in ('approved', 'production_preparation', 'ready')),
      'recent', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                   select o.id, o.number, o.status, o.total_fcfa, o.created_at,
                          coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer
                   from public.orders o order by o.created_at desc limit 5) r));
  end if;
  if v_finance then
    v := v || jsonb_build_object(
      'cashed_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and collected_by = 'platform' and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'sales_today', (select coalesce(sum(total_fcfa), 0) from public.orders
                      where status <> 'cancelled' and (created_at at time zone 'Africa/Ouagadougou')::date = v_today));
  end if;
  if private.has_permission('payments.record') then
    v := v || jsonb_build_object('proofs', (select count(*) from public.payment_proofs where status = 'pending'));
  end if;
  if private.has_permission('deliveries.manage') then
    v := v || jsonb_build_object('my_deliveries', (select count(*) from public.orders
      where courier_id = auth.uid() and status in ('approved', 'production_preparation', 'ready', 'out_for_delivery')));
  end if;
  if private.has_permission('stock.read') or private.has_permission('catalog.manage') then
    v := v || jsonb_build_object('low_stock', (select count(*) from public.product_stock s
      join public.products p on p.id = s.product_id and p.status <> 'archived' and private.is_platform_shop(p.shop_id)
      where s.on_hand - s.reserved <= 3));
  end if;
  return v;
end;
$$;

-- « Encaissé » du tableau de bord : l'argent reçu par BurkiBuy.

create or replace function public.admin_dashboard(p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_today date := private.local_day(now());
  v_to date := coalesce(p_to, v_today);
  v_from date := coalesce(p_from, coalesce(p_to, v_today) - 6);
  v_finance boolean := private.has_permission('stats.finance');
  v_stock boolean := private.has_permission('stock.read');
  v_result jsonb;
begin
  if not (private.has_permission('stats.read') or private.has_permission('orders.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_from > v_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if v_to - v_from > 365 then
    raise exception 'Choisissez une période d''un an au plus.' using errcode = '22023';
  end if;

  with period_orders as (
    select o.id, o.status, o.total_fcfa, o.owner_id, private.local_day(o.created_at) as day
    from public.orders o
    where private.local_day(o.created_at) between v_from and v_to
  ), period_payments as (
    select p.amount_fcfa, private.local_day(p.received_at) as day
    from public.payments p
    where p.voided_at is null and p.collected_by = 'platform' and private.local_day(p.received_at) between v_from and v_to
  ), open_orders as (
    select o.status, greatest(o.total_fcfa - private.order_paid(o.id), 0) as balance
    from public.orders o
    where o.status <> 'cancelled'
  ), tops as (
    select i.product_id, max(i.product_name) as name, sum(i.quantity)::integer as quantity,
           sum(i.total_fcfa)::integer as amount
    from public.order_items i
    join period_orders po on po.id = i.order_id and po.status <> 'cancelled'
    group by i.product_id
    order by 3 desc, 4 desc, 2
    limit 5
  ), alerts as (
    select p.name as product_name, null::text as sku, null::text as size, null::text as color_name,
           coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) as available,
           coalesce(s.reorder_threshold, 0) as threshold
    from public.products p
    left join public.product_stock s on s.product_id = p.id
    where p.status <> 'archived'
      and coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) <= coalesce(s.reorder_threshold, 0)
  )
  select jsonb_build_object(
    'from', v_from,
    'to', v_to,
    'can_finance', v_finance,
    'can_stock', v_stock,
    'orders', (select jsonb_build_object(
                 'placed', count(*),
                 'cancelled', count(*) filter (where status = 'cancelled'),
                 'handed_over', count(*) filter (where status in ('delivered', 'collected', 'closed')),
                 'by_status', coalesce((select jsonb_object_agg(status, n) from (
                     select status, count(*) as n from period_orders group by status) s), '{}'))
               from period_orders),
    'to_handle', (select jsonb_build_object(
                    'to_confirm', count(*) filter (where status = 'received'),
                    'to_prepare', count(*) filter (where status in ('approved', 'production_preparation')),
                    'ready_for_pickup', count(*) filter (where status = 'ready_for_pickup'),
                    'out_for_delivery', count(*) filter (where status = 'out_for_delivery'),
                    'delivery_failed', count(*) filter (where status = 'delivery_failed'))
                  from public.orders),
    'finance', case when v_finance then jsonb_build_object(
      'ordered_fcfa', (select coalesce(sum(total_fcfa), 0) from period_orders where status <> 'cancelled'),
      'cashed_fcfa', (select coalesce(sum(amount_fcfa), 0) from period_payments),
      'average_basket_fcfa', (select coalesce(round(avg(total_fcfa)), 0) from period_orders where status <> 'cancelled'),
      'outstanding_fcfa', (select coalesce(sum(balance), 0) from open_orders),
      'handed_over_unpaid_fcfa', (select coalesce(sum(balance), 0) from open_orders
                                  where status in ('delivered', 'collected'))) end,
    'days', (select coalesce(jsonb_agg(jsonb_build_object(
               'day', d.day,
               'orders', (select count(*) from period_orders po where po.day = d.day))
               || case when v_finance then jsonb_build_object(
                    'ordered_fcfa', (select coalesce(sum(total_fcfa), 0) from period_orders po
                                     where po.day = d.day and po.status <> 'cancelled'),
                    'cashed_fcfa', (select coalesce(sum(amount_fcfa), 0) from period_payments pp where pp.day = d.day))
                  else '{}'::jsonb end
               order by d.day), '[]')
             from (select generate_series(v_from, v_to, interval '1 day')::date as day) d),
    'top_products', (select coalesce(jsonb_agg(jsonb_build_object('product_id', product_id, 'name', name,
                       'quantity', quantity) || case when v_finance then jsonb_build_object('amount_fcfa', amount)
                                                     else '{}'::jsonb end
                       order by quantity desc, amount desc, name), '[]') from tops),
    'customers', jsonb_build_object(
      'new', (select count(*) from public.profiles p
              where private.local_day(p.created_at) between v_from and v_to
                and not exists (select 1 from public.user_roles ur where ur.user_id = p.id)),
      'buyers', (select count(distinct owner_id) from period_orders where status <> 'cancelled')),
    'stock_alerts', case when v_stock then jsonb_build_object(
      'count', (select count(*) from alerts),
      'items', (select coalesce(jsonb_agg(to_jsonb(a) order by a.available, a.product_name, a.sku), '[]')
                from (select * from alerts order by available, product_name, sku limit 10) a)) end
  ) into v_result;
  return v_result;
end;
$$;

create or replace function public.admin_unpaid_orders(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  if not (private.has_permission('stats.finance') or private.has_permission('payments.record')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (
    with u as (
      select o.id, o.number, o.owner_id, o.status, o.created_at, o.total_fcfa, o.fulfillment,
             private.order_paid(o.id) as paid,
             o.status in ('delivered', 'collected', 'closed') as handed_over
      from public.orders o
      -- L'argent d'une commande livrée par le vendeur ne passe par BurkiBuy qu'après la remise (paiement mobile).
      where o.status <> 'cancelled' and (o.handed_by = 'platform' or o.status in ('delivered', 'collected', 'closed'))
    ), d as (
      select *, total_fcfa - paid as balance from u where paid < total_fcfa
    )
    select jsonb_build_object(
      'count', (select count(*) from d),
      'total_fcfa', (select coalesce(sum(balance), 0) from d),
      'handed_over_count', (select count(*) from d where handed_over),
      'handed_over_fcfa', (select coalesce(sum(balance), 0) from d where handed_over),
      'items', coalesce((select jsonb_agg(jsonb_build_object(
          'id', x.id, 'number', x.number,
          'customer', coalesce(nullif(private.person_name(x.owner_id), ''), 'Client sans nom'),
          'status', x.status, 'created_at', x.created_at, 'fulfillment', x.fulfillment,
          'total_fcfa', x.total_fcfa, 'paid_fcfa', x.paid, 'balance_fcfa', x.balance, 'handed_over', x.handed_over)
          order by x.handed_over desc, x.created_at)
        from (select * from d order by handed_over desc, created_at
              limit least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]')
    )
  );
end;
$$;

create or replace function private.courier_deliveries_core(p_all boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_all boolean := coalesce(p_all, false) and private.has_permission('orders.manage');
begin
  if not private.has_permission('deliveries.manage') and not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.sort_date, x.number), '[]') from (
    select o.id, o.number, o.status, o.address, o.contact_phone, o.total_fcfa, o.delivery_date, o.courier_id,
           coalesce(o.delivery_date, '9999-12-31'::date) as sort_date,
           greatest(o.total_fcfa - private.order_paid(o.id), 0) as balance_fcfa,
           private.person_name(o.courier_id) as courier_name,
           nullif(trim(concat_ws(' ', p.last_name, p.first_name)), '') as customer_name,
           (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
           private.available_transitions(o) as transitions
    from public.orders o
    left join public.profiles p on p.id = o.owner_id
    where o.fulfillment = 'delivery' and o.handed_by = 'platform'
      and (v_all or o.courier_id = auth.uid())
      and (o.status in ('approved', 'production_preparation', 'ready', 'out_for_delivery', 'delivery_failed', 'returned')
           or (o.status = 'delivered' and o.updated_at >= current_date))
  ) x);
end;
$$;

create or replace function public.admin_orders_to_prepare()
 RETURNS uuid[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return coalesce((select array_agg(id order by created_at) from public.orders where status = 'approved' and private.is_platform_shop(shop_id)), '{}');
end;
$$;

create or replace function public.set_order_delivery(p_order_id uuid, p_courier_id uuid, p_date date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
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
  if v_order.handed_by = 'seller' then
    raise exception 'Le vendeur livre lui-même cette commande.' using errcode = '22023';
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

create or replace function private.ctx_sample_me2(p_event text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_order uuid := (select id from public.orders order by created_at desc limit 1);
  v_ctx jsonb;
  p public.payments;
begin
  if v_order is not null then
    v_ctx := private.ctx_order(v_order);
  else
    v_ctx := jsonb_build_object(
      'client', jsonb_build_object('nom', 'Ouédraogo', 'prenom', 'Awa', 'nom_complet', 'Ouédraogo Awa', 'whatsapp', '+22670000001',
                                   'ville', 'Ouagadougou', 'nb_commandes', '4', 'depense_totale', private.fcfa_text(86500), 'type', 'Compte'),
      'commande', jsonb_build_object('numero', 'BB-000131', 'date', '17/12/2026 09:41', 'etape', 'Reçue', 'canal', 'application',
                                     'mode', 'Livraison', 'adresse', 'Ouagadougou, Gounghin, près de la pharmacie', 'nb_articles', '3',
                                     'sous_total', private.fcfa_text(14000), 'livraison', private.fcfa_text(1000),
                                     'total', private.fcfa_text(15000), 'paye', private.fcfa_text(0), 'reste_a_payer', private.fcfa_text(15000),
                                     'articles', '[[articles]]'),
      'articles', jsonb_build_array(
        jsonb_build_object('article', 'T-shirt Burkina Fière', 'variante', 'Noir · M', 'quantite', 2, 'prix', private.fcfa_text(8000)),
        jsonb_build_object('article', 'T-shirt Ouaga Vibes', 'variante', 'Blanc · L', 'quantite', 1, 'prix', private.fcfa_text(6000))));
  end if;
  v_ctx := jsonb_set(v_ctx, '{commande,etape_precedente}', '"Reçue"');
  select * into p from public.payments order by received_at desc limit 1;
  v_ctx := v_ctx || jsonb_build_object(
    'boutique', private.ctx_shop(),
    'action', private.ctx_action('Le client a changé de taille'),
    'paiement', case when p.id is not null then private.ctx_payment(p)
                     else jsonb_build_object('montant', private.fcfa_text(15000), 'moyen', 'Orange Money', 'reference', 'OM241217.0941',
                                             'recu', 'R-000042') end,
    'avis', jsonb_build_object('note', '5', 'commentaire', 'Très beau tissu, taille conforme.', 'article', 'T-shirt Burkina Fière'),
    'retour', jsonb_build_object('motif', 'Taille trop petite', 'souhait', 'Échange', 'precisions', 'Je voudrais la taille L.'),
    'stock', jsonb_build_object('article', 'T-shirt Burkina Fière', 'disponible', '3', 'seuil', '5', 'en_stock', '5', 'reserve', '2'),
    'caisse', jsonb_build_object('membre', 'Kaboré Issa', 'montant', private.fcfa_text(25000), 'reste_detenu', private.fcfa_text(0),
                                 'note', 'Fin de journée'),
    'promo', jsonb_build_object('code', 'TABASKI25', 'remise', private.fcfa_text(1500)));
  return v_ctx;
end;
$$;

create or replace function private.admin_create_order_fi2(p_customer jsonb, p_items jsonb, p_fulfillment fulfillment_mode, p_address jsonb DEFAULT NULL::jsonb, p_delivery_fee integer DEFAULT NULL::integer, p_note text DEFAULT NULL::text, p_channel text DEFAULT 'whatsapp'::text, p_confirm boolean DEFAULT false, p_payment jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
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

  select coalesce(max(value #>> '{}') filter (where key = 'orders.number_prefix'), 'BB-'),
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


-- -----------------------------------------------------------------------------
-- 9. Droits et tâche régulière
-- -----------------------------------------------------------------------------
do $$
declare
  f record;
begin
  for f in select p.oid::regprocedure as sig, n.nspname as ns from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where (n.nspname = 'public' and p.proname in ('my_order_group', 'my_shop_orders', 'my_shop_order', 'my_shop_order_step',
                    'admin_order_group', 'admin_remind_seller', 'admin_set_shop_carrier', 'admin_order_shops'))
              or (n.nspname = 'private' and p.proname in ('is_platform_shop', 'order_handed_by', 'order_item_shop', 'order_late_hours', 'order_is_late',
                    'order_group_balance', 'order_group_alive', 'order_return_days', 'order_stock_watchers', 'order_staff_route', 'order_group_result',
                    'place_order_parts', 'order_parts_rows', 'order_shop_info', 'my_shop_id', 'seller_order_tab', 'seller_money', 'seller_actions', 'remind_seller',
                    'watch_seller_orders') or (n.nspname = 'private' and p.proname = 'delivery_lead_hours')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.ns = 'public' then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end;
$$;

-- pg_cron est fourni par Supabase ; ailleurs (tests locaux sans l'extension), la tâche n'est pas programmée.
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('burkibuy-vendeurs', '*/10 * * * *', 'select private.watch_seller_orders()');
  end if;
exception when others then
  raise warning 'Relance des vendeurs non programmée : %', sqlerrm;
end;
$$;
