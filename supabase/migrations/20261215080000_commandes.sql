-- =============================================================================
-- Jalon 6 · Lot 6.4 — Tunnel de commande (rapport de phase 1 §6.5 « Passer commande »)
-- place_order transforme le panier en commande dans UNE transaction : contrôle du propriétaire,
-- devis recalculés et enregistrés avec la grille active (aucun prix reçu de l'app), instantanés
-- (adresse, articles, variantes), statut « reçue » journalisé, panier vidé. Une clé d'idempotence
-- générée par l'app rend le rejeu sans effet : même clé = même commande, jamais de doublon.
--
-- Remise (réponse du 15/12/2026) : livraison ou retrait au choix du client ; frais de livraison
-- réglables par ville (règles tarifaires « livraison », ville précise sinon frais par défaut).
-- Restent en réglages provisoires : format du numéro (M8), lieu de retrait (communiqué par l'atelier).
-- =============================================================================

create type public.order_status as enum (
  'received', 'technical_check', 'human_review', 'correction_requested', 'approved',
  'production_preparation', 'in_production', 'quality_control', 'ready', 'ready_for_pickup',
  'out_for_delivery', 'delivered', 'collected', 'delivery_failed', 'returned', 'closed', 'cancelled'
);
create type public.fulfillment_mode as enum ('delivery', 'pickup');

create sequence public.order_number_seq;

create table public.orders (
  id                uuid primary key default gen_random_uuid(),
  number            text not null unique,
  owner_id          uuid not null references auth.users (id) on delete restrict,
  status            public.order_status not null default 'received',
  fulfillment       public.fulfillment_mode not null,
  -- Instantané de l'adresse de livraison (M9 : ville, quartier, secteur, repère), null au retrait.
  address           jsonb check (address is null or jsonb_typeof(address) = 'object'),
  contact_phone     text not null check (contact_phone ~ '^\+[1-9][0-9]{7,14}$'),
  note              text check (char_length(note) <= 500),
  items_total_fcfa  integer not null check (items_total_fcfa >= 0),
  delivery_fee_fcfa integer not null default 0 check (delivery_fee_fcfa >= 0),
  total_fcfa        integer not null check (total_fcfa = items_total_fcfa + delivery_fee_fcfa),
  rule_set_id       uuid not null references public.pricing_rule_sets (id) on delete restrict,
  is_sample_pricing boolean not null default false,
  idempotency_key   uuid not null,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  unique (owner_id, idempotency_key),
  check ((fulfillment = 'delivery') = (address is not null))
);
comment on table public.orders is 'Commandes (lot 6.4). Écriture par RPC uniquement ; statut journalisé dans order_events.';
create index orders_owner_idx on public.orders (owner_id, created_at desc);
create index orders_status_idx on public.orders (status, created_at);
create trigger orders_updated_at before update on public.orders
  for each row execute function private.set_updated_at();
create trigger audit_orders after insert or update or delete on public.orders
  for each row execute function private.audit_row();

create table public.order_items (
  id                  uuid primary key default gen_random_uuid(),
  order_id            uuid not null references public.orders (id) on delete cascade,
  position            integer not null,
  product_id          uuid not null references public.products (id) on delete restrict,
  product_name        text not null,
  title               text not null,
  -- Versions figées : une création commandée ne peut plus être supprimée.
  creation_version_id uuid references public.creation_versions (id) on delete restrict,
  template_version_id uuid references public.template_versions (id) on delete restrict,
  techniques          jsonb not null default '{}',
  quantity            integer not null check (quantity > 0),
  quote_id            uuid not null references public.price_quotes (id) on delete restrict,
  total_fcfa          integer not null check (total_fcfa >= 0),
  price_detail        jsonb not null,
  unique (order_id, position),
  check (num_nonnulls(creation_version_id, template_version_id) = 1)
);
create index order_items_order_idx on public.order_items (order_id);

create table public.order_item_lines (
  order_item_id uuid not null references public.order_items (id) on delete cascade,
  variant_id    uuid not null references public.product_variants (id) on delete restrict,
  sku           text,
  size          text,
  color_name    text,
  quantity      integer not null check (quantity > 0),
  primary key (order_item_id, variant_id)
);

-- Historique des statuts (ajout seul).
create table public.order_events (
  id             bigint generated always as identity primary key,
  order_id       uuid not null references public.orders (id) on delete cascade,
  from_status    public.order_status,
  to_status      public.order_status not null,
  actor_id       uuid references auth.users (id) on delete set null,
  comment        text,
  client_visible boolean not null default true,
  created_at     timestamptz not null default now()
);
create index order_events_order_idx on public.order_events (order_id, id);

alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.order_item_lines enable row level security;
alter table public.order_events enable row level security;

create policy "commandes: les siennes ou équipe" on public.orders for select to authenticated
  using (owner_id = (select auth.uid()) or (select private.has_permission('orders.read')));
create policy "lignes de commande: comme la commande" on public.order_items for select to authenticated
  using (exists (select 1 from public.orders o where o.id = order_id
                 and (o.owner_id = (select auth.uid()) or (select private.has_permission('orders.read')))));
create policy "variantes commandées: comme la commande" on public.order_item_lines for select to authenticated
  using (exists (select 1 from public.order_items i join public.orders o on o.id = i.order_id
                 where i.id = order_item_id
                   and (o.owner_id = (select auth.uid()) or (select private.has_permission('orders.read')))));
create policy "historique: visible du client ou équipe" on public.order_events for select to authenticated
  using (exists (select 1 from public.orders o where o.id = order_id
                 and ((o.owner_id = (select auth.uid()) and client_visible)
                      or (select private.has_permission('orders.read')))));

revoke all on public.orders, public.order_items, public.order_item_lines, public.order_events from anon, authenticated;
grant select on public.orders, public.order_items, public.order_item_lines, public.order_events to authenticated;
revoke all on sequence public.order_number_seq from anon, authenticated;

-- Réglages : modes de remise, lieu de retrait (communiqué par l'atelier) et format du numéro (M8).
insert into public.app_settings (key, value, is_public) values
  ('orders.delivery_enabled', 'true'::jsonb, true),
  ('orders.pickup_enabled', 'true'::jsonb, true),
  ('orders.pickup_place', 'null'::jsonb, true),       -- adresse de l'atelier : à renseigner
  ('orders.number_prefix', '"MM-"'::jsonb, false),     -- M8 : à confirmer
  ('orders.number_digits', '6'::jsonb, false)          -- M8 : à confirmer (ex. MM-000125)
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- Frais de livraison d'une ville avec une grille : règle de la ville, sinon règle par défaut.
-- -----------------------------------------------------------------------------
create or replace function private.delivery_fee(p_set uuid, p_city text)
returns integer
language sql
stable
set search_path = ''
as $$
  select r.amount_fcfa from public.pricing_rules r
  where r.rule_set_id = p_set and r.kind = 'delivery'
    and (r.city is null or lower(r.city) = lower(trim(p_city)))
  order by (r.city is not null) desc, r.position, r.id
  limit 1;
$$;
revoke all on function private.delivery_fee(uuid, text) from public;

-- Frais affichés au client avant validation (recalculés par place_order).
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
  if v_set is null then
    raise exception 'Les prix ne sont pas encore disponibles : aucune grille tarifaire n''est publiée.'
      using errcode = '55000';
  end if;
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

-- -----------------------------------------------------------------------------
-- place_order
-- -----------------------------------------------------------------------------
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

  select * into v_set from public.pricing_rule_sets where status = 'active';
  if v_set.id is null then
    raise exception 'Les prix ne sont pas encore disponibles : aucune grille tarifaire n''est publiée.'
      using errcode = '55000';
  end if;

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
          v_items_total + v_fee, v_set.id, v_set.is_sample, p_idempotency_key)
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

-- Une création commandée reste disponible pour l'atelier : sa suppression est refusée avec un motif.
create or replace function private.creation_not_ordered()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if exists (select 1 from public.order_items i join public.creation_versions v on v.id = i.creation_version_id
             where v.creation_id = old.id) then
    raise exception 'Cette création fait partie d''une commande : elle ne peut pas être supprimée.'
      using errcode = '22023';
  end if;
  return old;
end;
$$;
create trigger creations_not_ordered before delete on public.creations
  for each row execute function private.creation_not_ordered();
