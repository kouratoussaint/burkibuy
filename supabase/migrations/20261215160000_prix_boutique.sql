-- =============================================================================
-- Jalon 7 · Lot 7.1 — Prix et promotions des articles de la boutique (D20)
-- La boutique vend les articles eux-mêmes (ex. T-shirts) à leur prix, saisi par l'atelier :
-- prix de l'article, prix propre possible par variante, promotion (prix promotionnel affiché avec
-- l'ancien prix barré) sur l'article ou la variante, dates de début et de fin facultatives.
-- Un article sans prix n'est pas vendable. La grille tarifaire ne sert plus qu'aux articles
-- personnalisés (en pause) et aux frais de livraison par ville.
-- La personnalisation (éditeur, modèles, 3D) est masquée : réglage public features.personalization.
-- =============================================================================

alter table public.products
  add column price_fcfa integer check (price_fcfa >= 0),
  add column promo_price_fcfa integer check (promo_price_fcfa >= 0),
  add column promo_starts_at timestamptz,
  add column promo_ends_at timestamptz,
  add constraint products_promo_below_price
    check (promo_price_fcfa is null or price_fcfa is null or promo_price_fcfa < price_fcfa),
  add constraint products_promo_window
    check (promo_starts_at is null or promo_ends_at is null or promo_ends_at > promo_starts_at);
comment on column public.products.price_fcfa is 'Prix de vente (FCFA) ; null : article non vendable.';
comment on column public.products.promo_price_fcfa is 'Prix promotionnel ; l''ancien prix est affiché barré.';

alter table public.product_variants
  add column price_fcfa integer check (price_fcfa >= 0),
  add column promo_price_fcfa integer check (promo_price_fcfa >= 0),
  add constraint product_variants_promo_below_price
    check (promo_price_fcfa is null or price_fcfa is null or promo_price_fcfa < price_fcfa);
comment on column public.product_variants.price_fcfa is 'Prix propre à la variante (sinon celui de l''article).';

insert into public.app_settings (key, value, is_public) values
  ('features.personalization', 'false'::jsonb, true)
on conflict (key) do nothing;

-- Devis et commandes : un article de la boutique n'a ni création ni modèle, ni grille.
alter table public.price_quotes alter column rule_set_id drop not null;
alter table public.orders alter column rule_set_id drop not null;
do $$
declare
  r record;
begin
  for r in select conrelid::regclass as tbl, conname from pg_constraint
           where conrelid in ('public.cart_items'::regclass, 'public.order_items'::regclass)
             and contype = 'c' and pg_get_constraintdef(oid) like '%num_nonnulls%'
  loop
    execute format('alter table %s drop constraint %I', r.tbl, r.conname);
  end loop;
end;
$$;
alter table public.cart_items add constraint cart_items_one_source
  check (num_nonnulls(creation_version_id, template_version_id) <= 1);
alter table public.order_items add constraint order_items_one_source
  check (num_nonnulls(creation_version_id, template_version_id) <= 1);

-- -----------------------------------------------------------------------------
-- Prix d'une variante à un instant donné : normal, actuel (promotion comprise), promotion en cours.
-- -----------------------------------------------------------------------------
create or replace function private.variant_price(p_variant uuid, p_at timestamptz)
returns table (regular integer, current_price integer, on_promo boolean)
language sql
stable
set search_path = ''
as $$
  with x as (
    select coalesce(v.price_fcfa, p.price_fcfa) as regular,
           coalesce(v.promo_price_fcfa, p.promo_price_fcfa) as promo,
           (p.promo_starts_at is null or p.promo_starts_at <= p_at)
             and (p.promo_ends_at is null or p.promo_ends_at > p_at) as in_window
    from public.product_variants v join public.products p on p.id = v.product_id
    where v.id = p_variant
  )
  select regular,
         case when promo is not null and regular is not null and promo < regular and in_window then promo else regular end,
         promo is not null and regular is not null and promo < regular and in_window
  from x;
$$;
revoke all on function private.variant_price(uuid, timestamptz) from public;

-- Devis d'un article de la boutique : prix actuels × quantités, sans remise de quantité ni minimum.
create or replace function private.article_quote(p_product uuid, p_lines jsonb, p_at timestamptz)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  v_line jsonb;
  v_variant uuid;
  v_qty integer;
  v_total_qty integer := 0;
  v_price record;
  v_variants jsonb := '[]';
  v_articles integer := 0;
  v_regular_total integer := 0;
begin
  for v_line in select l from jsonb_array_elements(p_lines) l loop
    v_variant := (v_line ->> 'variant_id')::uuid;
    v_qty := (v_line ->> 'quantity')::integer;
    select * into v_price from private.variant_price(v_variant, p_at);
    if v_price.current_price is null then
      raise exception 'Cet article n''a pas encore de prix : il n''est pas en vente.' using errcode = '22023';
    end if;
    v_total_qty := v_total_qty + v_qty;
    v_articles := v_articles + v_price.current_price * v_qty;
    v_regular_total := v_regular_total + v_price.regular * v_qty;
    v_variants := v_variants || jsonb_build_object(
      'variant_id', v_variant, 'quantity', v_qty, 'unit_base_fcfa', v_price.current_price, 'unit_print_fcfa', 0,
      'regular_unit_fcfa', v_price.regular, 'on_promo', v_price.on_promo,
      'amount_fcfa', v_price.current_price * v_qty);
  end loop;
  return jsonb_build_object(
    'rule_set', null,
    'product_id', p_product,
    'quantity', v_total_qty,
    'variants', v_variants,
    'zones', '[]'::jsonb,
    'setup', '[]'::jsonb,
    'articles_fcfa', v_articles,
    'setup_fcfa', 0,
    'discount_percent', 0,
    'discount_fcfa', 0,
    'promo_savings_fcfa', v_regular_total - v_articles,
    'minimum_adjustment_fcfa', 0,
    'total_fcfa', v_articles,
    'unit_fcfa', round(v_articles::numeric / greatest(v_total_qty, 1))::integer,
    'priced_at', p_at
  );
end;
$$;
revoke all on function private.article_quote(uuid, jsonb, timestamptz) from public;

-- compute_quote : article de la boutique au prix de l'article.
create or replace function public.compute_quote(
  p_product_id uuid,
  p_lines jsonb,
  p_creation_id uuid default null,
  p_creation_version_id uuid default null,
  p_template_version_id uuid default null,
  p_techniques jsonb default '{}',
  p_save boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_set uuid;
  v_doc jsonb;
  v_doc_product uuid;
  v_line jsonb;
  v_lines jsonb := '[]';
  v_seen uuid[] := '{}';
  v_variant uuid;
  v_qty integer;
  v_total_qty integer := 0;
  v_min_qty integer;
  v_zone jsonb;
  v_code text;
  v_zone_id uuid;
  v_zone_name text;
  v_tech text;
  v_techniques jsonb := '{}';
  v_result jsonb;
  v_hours integer;
  v_quote_id uuid;
  v_expires timestamptz;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if num_nonnulls(p_creation_id, p_creation_version_id, p_template_version_id) > 1 then
    raise exception 'Un devis porte sur une seule création ou un seul modèle.' using errcode = '22023';
  end if;
  if coalesce(p_save, false) and p_creation_id is not null then
    raise exception 'Enregistrez une version de la création avant de demander un devis.' using errcode = '22023';
  end if;
  select id into v_set from public.pricing_rule_sets where status = 'active';
  -- La grille n'est nécessaire qu'aux articles personnalisés (création ou modèle) ; un article de la
  -- boutique est vendu à son prix (D20).
  if v_set is null and num_nonnulls(p_creation_id, p_creation_version_id, p_template_version_id) > 0 then
    raise exception 'Les prix ne sont pas encore disponibles : aucune grille tarifaire n''est publiée.'
      using errcode = '55000';
  end if;
  if not private.product_is_public(p_product_id) then
    raise exception 'Produit indisponible.' using errcode = '22023';
  end if;

  -- Quantités par variante (répartition par tailles, M3).
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 50 then
    raise exception 'Indiquez entre 1 et 50 variantes.' using errcode = '22023';
  end if;
  for v_line in select l from jsonb_array_elements(p_lines) l loop
    begin
      v_variant := (v_line ->> 'variant_id')::uuid;
      v_qty := (v_line ->> 'quantity')::integer;
    exception when others then
      raise exception 'Variante ou quantité invalide.' using errcode = '22023';
    end;
    if v_variant is null or v_qty is null or v_qty not between 1 and 100000 then
      raise exception 'Quantité invalide (1 à 100 000 par variante).' using errcode = '22023';
    end if;
    if v_variant = any (v_seen) then
      raise exception 'Une variante apparaît deux fois.' using errcode = '22023';
    end if;
    if not exists (select 1 from public.product_variants
                   where id = v_variant and product_id = p_product_id and archived_at is null
                     and availability = 'available') then
      raise exception 'Variante indisponible pour cet article.' using errcode = '22023';
    end if;
    v_seen := v_seen || v_variant;
    v_total_qty := v_total_qty + v_qty;
    v_lines := v_lines || jsonb_build_object('variant_id', v_variant, 'quantity', v_qty);
  end loop;
  select coalesce((value #>> '{}')::integer, 1) into v_min_qty from public.app_settings where key = 'orders.min_quantity';
  if v_total_qty < coalesce(v_min_qty, 1) then
    raise exception 'Quantité minimale : % article(s).', v_min_qty using errcode = '22023';
  end if;

  -- Document : création de l'utilisateur (dernier état ou version figée) ou modèle publié.
  if p_creation_id is not null then
    select document, product_id into v_doc, v_doc_product from public.creations
    where id = p_creation_id and owner_id = v_uid;
    if not found then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
  elsif p_creation_version_id is not null then
    select v.document, c.product_id into v_doc, v_doc_product
    from public.creation_versions v join public.creations c on c.id = v.creation_id
    where v.id = p_creation_version_id and c.owner_id = v_uid;
    if not found then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
  elsif p_template_version_id is not null then
    select v.document, t.product_id into v_doc, v_doc_product
    from public.template_versions v join public.templates t on t.id = v.template_id
    where v.id = p_template_version_id
      and (private.template_is_public(t.id) or private.has_permission('templates.manage'));
    if not found then
      raise exception 'Modèle introuvable.' using errcode = 'P0002';
    end if;
  end if;
  if v_doc is not null and v_doc_product <> p_product_id then
    raise exception 'La création ne correspond pas à cet article.' using errcode = '22023';
  end if;

  -- Technique de chaque zone imprimée : choisie (M1) si la zone l'accepte, sinon la première.
  for v_zone in select z from jsonb_array_elements(coalesce(v_doc -> 'zones', '[]')) z loop
    continue when not exists (select 1 from jsonb_array_elements(coalesce(v_zone -> 'elements', '[]')) e
                              where coalesce((e ->> 'visible')::boolean, true));
    v_code := v_zone ->> 'zone_code';
    v_zone_id := (v_zone ->> 'zone_id')::uuid;
    select name into v_zone_name from public.personalization_zones where id = v_zone_id;
    if not found then
      raise exception 'La zone « % » n''existe plus : ouvrez la création pour la mettre à jour.', v_code
        using errcode = '22023';
    end if;
    v_tech := p_techniques ->> v_code;
    if v_tech is not null then
      if not exists (select 1 from public.zone_techniques zt join public.techniques t on t.code = zt.technique_code
                     where zt.zone_id = v_zone_id and zt.technique_code = v_tech and t.active) then
        raise exception 'Technique indisponible pour la zone « % ».', v_zone_name using errcode = '22023';
      end if;
    else
      select zt.technique_code into v_tech
      from public.zone_techniques zt join public.techniques t on t.code = zt.technique_code
      where zt.zone_id = v_zone_id and t.active
      order by t.position, t.code
      limit 1;
      if v_tech is null then
        raise exception 'Aucune technique d''impression n''est prévue pour la zone « % ».', v_zone_name
          using errcode = '22023';
      end if;
    end if;
    v_techniques := v_techniques || jsonb_build_object(v_code, v_tech);
  end loop;

  if v_doc is null then
    v_result := private.article_quote(p_product_id, v_lines, now());
  else
    v_result := private.quote_compute(v_set, p_product_id, v_lines, v_doc, v_techniques);
  end if;

  if coalesce(p_save, false) then
    select coalesce((value #>> '{}')::integer, 48) into v_hours
    from public.app_settings where key = 'pricing.quote_validity_hours';
    v_expires := now() + make_interval(hours => greatest(coalesce(v_hours, 48), 1));
    insert into public.price_quotes (owner_id, rule_set_id, product_id, creation_version_id, template_version_id,
                                     input, result, total_fcfa, expires_at)
    values (v_uid, case when v_doc is null then null else v_set end, p_product_id, p_creation_version_id, p_template_version_id,
            jsonb_build_object('lines', v_lines, 'techniques', v_techniques, 'document', v_doc),
            v_result, (v_result ->> 'total_fcfa')::integer, v_expires)
    returning id into v_quote_id;
    v_result := v_result || jsonb_build_object('quote_id', v_quote_id, 'expires_at', v_expires);
  end if;
  return v_result;
end;
$$;
revoke all on function public.compute_quote(uuid, jsonb, uuid, uuid, uuid, jsonb, boolean) from public, anon;
grant execute on function public.compute_quote(uuid, jsonb, uuid, uuid, uuid, jsonb, boolean) to authenticated;

-- add_to_cart : article de la boutique sans création ni modèle.
create or replace function public.add_to_cart(
  p_product_id uuid,
  p_lines jsonb,
  p_creation_id uuid default null,
  p_template_version_id uuid default null,
  p_techniques jsonb default '{}'
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_version uuid;
  v_title text;
  v_quote jsonb;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if num_nonnulls(p_creation_id, p_template_version_id) > 1 then
    raise exception 'Choisissez une création ou un modèle, pas les deux.' using errcode = '22023';
  end if;
  if (select count(*) from public.cart_items where owner_id = v_uid) >= 50 then
    raise exception 'Le panier est plein (50 lignes au plus).' using errcode = '22023';
  end if;
  if p_creation_id is not null then
    select current_version_id, title into v_version, v_title
    from public.creations where id = p_creation_id and owner_id = v_uid;
    if not found then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
    if v_version is null then
      raise exception 'Enregistrez la création avant de l''ajouter au panier.' using errcode = '22023';
    end if;
  elsif p_template_version_id is not null then
    select t.name into v_title from public.template_versions v join public.templates t on t.id = v.template_id
    where v.id = p_template_version_id;
  else
    -- Article de la boutique (D20) : vendu tel quel, à son prix.
    select name into v_title from public.products where id = p_product_id;
  end if;

  -- Validation complète (article, variantes, quantités, techniques, grille) par le devis serveur.
  v_quote := public.compute_quote(p_product_id, p_lines, p_creation_version_id => v_version,
                                  p_template_version_id => p_template_version_id, p_techniques => p_techniques);

  insert into public.cart_items (owner_id, product_id, creation_version_id, template_version_id, title)
  values (v_uid, p_product_id, v_version, p_template_version_id, coalesce(v_title, 'Article'))
  returning id into v_id;
  perform private.cart_store(v_id, p_product_id, v_quote);
  return v_id;
end;
$$;
revoke all on function public.add_to_cart(uuid, jsonb, uuid, uuid, jsonb) from public, anon;
grant execute on function public.add_to_cart(uuid, jsonb, uuid, uuid, jsonb) to authenticated;

-- Frais de livraison et commande : grille facultative.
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
  v_fee := case when v_set is null then null else private.delivery_fee(v_set, p_city) end;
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
    v_fee := case when v_set.id is null then null else private.delivery_fee(v_set.id, v_address.city) end;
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
            or (p_fulfillment = 'delivery' and coalesce(v_set.is_sample, false)),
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
revoke all on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer) from public, anon;
grant execute on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer) to authenticated;
