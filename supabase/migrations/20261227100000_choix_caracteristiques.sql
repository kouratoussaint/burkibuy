-- =============================================================================
-- Choix du client et caractéristiques selon le type de produit (B72, maquettes V6 validées le 27/12/2026)
--
-- * Modèle par type de produit (catégorie) : choix proposés (Stockage, RAM, Couleur, Taille, Poids…) avec leurs valeurs,
--   et caractéristiques (État, Garantie…), éventuellement obligatoires. Réglé dans la console (catalog.manage).
-- * Article : choix sans limite, valeurs libres, prix par combinaison des choix qui changent le prix, combinaison
--   « Indisponible ». Stock global par article inchangé (D73).
-- * Les colonnes size / color_name restent remplies (paniers, commandes, retours, impressions) : color_name = valeur du
--   choix couleur, size = autres valeurs jointes par « · ».
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Colonnes
-- -----------------------------------------------------------------------------
alter table public.products
  add column if not exists choices jsonb not null default '[]',
  add column if not exists features jsonb not null default '[]';
alter table public.products
  add constraint products_choices_array check (jsonb_typeof(choices) = 'array' and pg_column_size(choices) <= 65536),
  add constraint products_features_array check (jsonb_typeof(features) = 'array' and pg_column_size(features) <= 32768);

alter table public.product_variants
  add column if not exists options jsonb not null default '[]',
  add column if not exists label text;
alter table public.product_variants drop constraint if exists product_variants_size_check;
alter table public.product_variants
  add constraint product_variants_size_check check (char_length(size) <= 300),
  add constraint product_variants_options_array check (jsonb_typeof(options) = 'array');
alter table public.order_item_lines add column if not exists label text;

comment on column public.products.choices is 'Choix du client : [{name, color, price, values:[{value, hex}]}] (B72).';
comment on column public.products.features is 'Caractéristiques : [{name, value}] (B72).';
comment on column public.product_variants.options is 'Combinaison : [{name, value, color, hex}] dans l''ordre des choix (B72).';

-- -----------------------------------------------------------------------------
-- 2. Combinaison ↔ taille / couleur
-- -----------------------------------------------------------------------------
create or replace function private.option_key(p_options jsonb)
returns text
language sql
immutable
set search_path to ''
as $$
  select coalesce(string_agg(lower(e ->> 'name') || '=' || lower(e ->> 'value'), '|' order by lower(e ->> 'name'), lower(e ->> 'value')), '')
  from jsonb_array_elements(coalesce(p_options, '[]')) e;
$$;

create or replace function private.variant_options_sync()
returns trigger
language plpgsql
set search_path to ''
as $$
begin
  if tg_op = 'INSERT' and new.options = '[]'::jsonb and (new.size is not null or new.color_name is not null)
     or tg_op = 'UPDATE' and new.options is not distinct from old.options
        and (new.size is distinct from old.size or new.color_name is distinct from old.color_name
             or new.color_hex is distinct from old.color_hex) then
    -- Saisie ancienne (taille / couleur) : combinaison « Taille » et « Couleur ».
    new.options := (select coalesce(jsonb_agg(x order by o), '[]') from (
      select 1 as o, jsonb_build_object('name', 'Taille', 'value', new.size) as x where new.size is not null
      union all
      select 2, jsonb_strip_nulls(jsonb_build_object('name', 'Couleur', 'value', new.color_name, 'color', true, 'hex', new.color_hex))
      where new.color_name is not null) z);
  elsif tg_op = 'INSERT' and new.options <> '[]'::jsonb or tg_op = 'UPDATE' and new.options is distinct from old.options then
    new.size := (select string_agg(e ->> 'value', ' · ' order by o) from jsonb_array_elements(new.options) with ordinality t(e, o)
                 where not coalesce((e ->> 'color')::boolean, false));
    select e ->> 'value', e ->> 'hex' into new.color_name, new.color_hex
    from jsonb_array_elements(new.options) with ordinality t(e, o)
    where coalesce((e ->> 'color')::boolean, false) order by o limit 1;
    if not found then
      new.color_name := null;
      new.color_hex := null;
    end if;
  end if;
  new.label := (select string_agg(e ->> 'value', ' · ' order by o) from jsonb_array_elements(new.options) with ordinality t(e, o));
  return new;
end;
$$;

drop trigger if exists product_variants_options on public.product_variants;
create trigger product_variants_options before insert or update on public.product_variants
  for each row execute function private.variant_options_sync();

-- Libellé copié dans la ligne de commande (affichage des commandes passées).
create or replace function private.order_line_label()
returns trigger
language plpgsql
set search_path to ''
as $$
begin
  if new.label is null and new.variant_id is not null then
    select label into new.label from public.product_variants where id = new.variant_id;
  end if;
  return new;
end;
$$;
drop trigger if exists order_item_lines_label on public.order_item_lines;
create trigger order_item_lines_label before insert on public.order_item_lines
  for each row execute function private.order_line_label();

-- Choix d'un article déduits de ses combinaisons (articles d'avant B72 ou créés à l'ancienne).
create or replace function private.choices_from_variants(p_product_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  with e as (
    select v.id, v.position, x.o, x.e, v.price_fcfa
    from public.product_variants v, jsonb_array_elements(v.options) with ordinality x(e, o)
    where v.product_id = p_product_id and v.archived_at is null
  ), n as (
    select lower(e ->> 'name') as k, min(e ->> 'name') as name, min(o) as o,
           bool_or(coalesce((e ->> 'color')::boolean, false)) as color
    from e group by lower(e ->> 'name')
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'name', n.name, 'color', n.color,
    'price', (n.k = 'taille' and exists (select 1 from e where lower(e.e ->> 'name') = n.k and e.price_fcfa is not null)),
    'values', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('value', w.value, 'hex', w.hex)) order by w.pos)
               from (select min(e.e ->> 'value') as value, (array_agg(e.e ->> 'hex' order by e.position))[1] as hex, min(e.position) as pos
                     from e where lower(e.e ->> 'name') = n.k group by lower(e.e ->> 'value')) w)) order by n.o), '[]')
  from n;
$$;

-- -----------------------------------------------------------------------------
-- 3. Reprise des articles existants
-- -----------------------------------------------------------------------------
alter table public.product_variants disable trigger audit_product_variants;
alter table public.product_variants disable trigger product_variants_back_in_stock;
alter table public.product_variants disable trigger product_variants_price_drop;
alter table public.product_variants disable trigger product_variants_updated_at;
update public.product_variants set options = (select coalesce(jsonb_agg(x order by o), '[]') from (
    select 1 as o, jsonb_build_object('name', 'Taille', 'value', size) as x where size is not null
    union all
    select 2, jsonb_strip_nulls(jsonb_build_object('name', 'Couleur', 'value', color_name, 'color', true, 'hex', color_hex))
    where color_name is not null) z)
 where options = '[]'::jsonb and (size is not null or color_name is not null);
update public.product_variants set label = label where label is null and options <> '[]'::jsonb;
alter table public.product_variants enable trigger audit_product_variants;
alter table public.product_variants enable trigger product_variants_back_in_stock;
alter table public.product_variants enable trigger product_variants_price_drop;
alter table public.product_variants enable trigger product_variants_updated_at;

update public.products p set choices = private.choices_from_variants(p.id)
 where p.choices = '[]'::jsonb
   and exists (select 1 from public.product_variants v where v.product_id = p.id and v.archived_at is null and v.options <> '[]'::jsonb);

update public.order_item_lines l
   set label = nullif(concat_ws(' · ', l.size, l.color_name), '')
 where l.label is null;

-- -----------------------------------------------------------------------------
-- 4. Modèle par type de produit
-- -----------------------------------------------------------------------------
create table if not exists public.category_attributes (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.categories (id) on delete cascade,
  kind text not null check (kind in ('choice', 'feature')),
  name text not null check (char_length(btrim(name)) between 1 and 40),
  input text not null default 'list' check (input in ('list', 'color', 'text')),
  values jsonb not null default '[]' check (jsonb_typeof(values) = 'array'),
  required boolean not null default false,
  affects_price boolean not null default false,
  position integer not null default 0,
  updated_at timestamptz not null default now(),
  check (kind = 'choice' and input in ('list', 'color') and not required
         or kind = 'feature' and input in ('list', 'text') and not affects_price)
);
create unique index if not exists category_attributes_name_idx on public.category_attributes (category_id, kind, lower(name));
alter table public.category_attributes enable row level security;
revoke all on public.category_attributes from anon, authenticated;
grant select on public.category_attributes to anon, authenticated;
create policy "category_attributes: lecture publique" on public.category_attributes for select to anon, authenticated using (true);
comment on table public.category_attributes is 'Modèle d''un type de produit : choix proposés et caractéristiques (B72).';

-- Modèle d'un type : le sien, sinon celui de sa catégorie.
create or replace function public.category_template(p_category_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_from uuid;
begin
  select c.id into v_from from public.categories c
  where c.id in (p_category_id, (select parent_id from public.categories where id = p_category_id))
    and exists (select 1 from public.category_attributes a where a.category_id = c.id)
  order by (c.id = p_category_id) desc limit 1;
  return jsonb_build_object(
    'category_id', p_category_id,
    'inherited_from', case when v_from is distinct from p_category_id then (select name from public.categories where id = v_from) end,
    'choices', (select coalesce(jsonb_agg(jsonb_build_object('name', a.name, 'color', a.input = 'color', 'price', a.affects_price,
                                                          'values', a.values) order by a.position, a.name), '[]')
                from public.category_attributes a where a.category_id = v_from and a.kind = 'choice'),
    'features', (select coalesce(jsonb_agg(jsonb_build_object('name', a.name, 'list', a.input = 'list', 'required', a.required,
                                                           'values', a.values) order by a.position, a.name), '[]')
                 from public.category_attributes a where a.category_id = v_from and a.kind = 'feature'));
end;
$$;

-- Valeurs d'un choix ou d'une liste : [{value, hex}] sans doublon, 40 caractères, « · » interdit.
create or replace function private.clean_values(p_values jsonb, p_what text, p_color boolean, p_max integer)
returns jsonb
language plpgsql
immutable
set search_path to ''
as $$
declare
  v jsonb;
  v_out jsonb := '[]';
  v_value text;
  v_hex text;
  v_seen text[] := '{}';
begin
  if jsonb_typeof(coalesce(p_values, '[]')) <> 'array' then
    raise exception 'Valeurs de « % » mal formées.', p_what using errcode = '22023';
  end if;
  for v in select * from jsonb_array_elements(coalesce(p_values, '[]')) loop
    v_value := btrim(case when jsonb_typeof(v) = 'string' then v #>> '{}' else coalesce(v ->> 'value', '') end);
    v_hex := case when p_color and jsonb_typeof(v) = 'object' then nullif(upper(btrim(coalesce(v ->> 'hex', ''))), '') end;
    if v_value = '' then
      continue;
    end if;
    if char_length(v_value) > 40 or position('·' in v_value) > 0 or position('|' in v_value) > 0 then
      raise exception '« % » : 40 caractères au plus, sans « · ».', v_value using errcode = '22023';
    end if;
    if v_hex is not null and v_hex !~ '^#[0-9A-F]{6}$' then
      raise exception 'Couleur « % » : code au format #RRGGBB.', v_value using errcode = '22023';
    end if;
    if lower(v_value) = any (v_seen) then
      raise exception '« % » figure deux fois dans « % ».', v_value, p_what using errcode = '22023';
    end if;
    v_seen := v_seen || lower(v_value);
    v_out := v_out || jsonb_strip_nulls(jsonb_build_object('value', v_value, 'hex', v_hex,
               'from', case when jsonb_typeof(v) = 'object' then nullif(btrim(coalesce(v ->> 'from', '')), '') end));
  end loop;
  if jsonb_array_length(v_out) > p_max then
    raise exception '« % » : % valeurs au plus.', p_what, p_max using errcode = '22023';
  end if;
  return v_out;
end;
$$;

create or replace function public.admin_save_category_template(p_category_id uuid, p_template jsonb)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v jsonb;
  v_name text;
  v_pos integer := 0;
  v_names text[] := '{}';
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.categories where id = p_category_id) then
    raise exception 'Type de produit introuvable.' using errcode = 'P0002';
  end if;
  if p_template is null or jsonb_typeof(coalesce(p_template -> 'choices', '[]')) <> 'array'
     or jsonb_typeof(coalesce(p_template -> 'features', '[]')) <> 'array' then
    raise exception 'Modèle mal formé.' using errcode = '22023';
  end if;
  if jsonb_array_length(coalesce(p_template -> 'choices', '[]')) > 20 or jsonb_array_length(coalesce(p_template -> 'features', '[]')) > 30 then
    raise exception 'Pas plus de 20 choix et 30 caractéristiques.' using errcode = '22023';
  end if;
  delete from public.category_attributes where category_id = p_category_id;
  for v in select * from jsonb_array_elements(coalesce(p_template -> 'choices', '[]')) loop
    v_name := btrim(coalesce(v ->> 'name', ''));
    if v_name = '' or char_length(v_name) > 40 then
      raise exception 'Chaque choix a un nom (40 caractères au plus).' using errcode = '22023';
    end if;
    if lower(v_name) = any (v_names) then
      raise exception 'Deux choix s''appellent « % ».', v_name using errcode = '22023';
    end if;
    v_names := v_names || lower(v_name);
    v_pos := v_pos + 1;
    insert into public.category_attributes (category_id, kind, name, input, values, affects_price, position)
    values (p_category_id, 'choice', v_name, case when coalesce((v ->> 'color')::boolean, false) then 'color' else 'list' end,
            (select coalesce(jsonb_agg(x - 'from'), '[]') from jsonb_array_elements(
               private.clean_values(v -> 'values', v_name, coalesce((v ->> 'color')::boolean, false), 60)) x),
            coalesce((v ->> 'price')::boolean, false), v_pos);
  end loop;
  v_names := '{}';
  for v in select * from jsonb_array_elements(coalesce(p_template -> 'features', '[]')) loop
    v_name := btrim(coalesce(v ->> 'name', ''));
    if v_name = '' or char_length(v_name) > 40 then
      raise exception 'Chaque caractéristique a un nom (40 caractères au plus).' using errcode = '22023';
    end if;
    if lower(v_name) = any (v_names) then
      raise exception 'Deux caractéristiques s''appellent « % ».', v_name using errcode = '22023';
    end if;
    v_names := v_names || lower(v_name);
    v_pos := v_pos + 1;
    insert into public.category_attributes (category_id, kind, name, input, values, required, position)
    values (p_category_id, 'feature', v_name, case when coalesce((v ->> 'list')::boolean, false) then 'list' else 'text' end,
            case when coalesce((v ->> 'list')::boolean, false)
                 then (select coalesce(jsonb_agg(x - 'from' - 'hex'), '[]') from jsonb_array_elements(private.clean_values(v -> 'values', v_name, false, 60)) x)
                 else '[]' end,
            coalesce((v ->> 'required')::boolean, false), v_pos);
  end loop;
  if exists (select 1 from public.category_attributes where category_id = p_category_id and kind = 'feature' and input = 'list'
             and jsonb_array_length(values) = 0) then
    raise exception 'Une caractéristique en liste a au moins une valeur.' using errcode = '22023';
  end if;
  return public.category_template(p_category_id);
end;
$$;

-- Le type reprend le modèle de sa catégorie (suppression de son propre modèle).
create or replace function public.admin_reset_category_template(p_category_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  delete from public.category_attributes where category_id = p_category_id;
  return public.category_template(p_category_id);
end;
$$;

-- -----------------------------------------------------------------------------
-- 5. Choix et caractéristiques d'un article
-- -----------------------------------------------------------------------------
create or replace function public.set_product_choices(p_product_id uuid, p_choices jsonb, p_prices jsonb default '[]')
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_slug text;
  v_choices jsonb := '[]';
  v jsonb;
  x jsonb;
  v_name text;
  v_color boolean;
  v_values jsonb;
  v_names text[] := '{}';
  v_price_names text[] := '{}';
  v_count bigint := 1;
  v_prices jsonb := '{}';
  v_p jsonb;
  v_pkey text;
  v_price integer;
  v_combos jsonb := '[[]]'::jsonb;
  v_combo jsonb;
  v_ids uuid[] := '{}';
  v_id uuid;
  v_i integer := 0;
begin
  if not private.can_edit_product(p_product_id) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select slug into v_slug from public.products where id = p_product_id for update;
  if v_slug is null then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  if jsonb_typeof(coalesce(p_choices, '[]')) <> 'array' or jsonb_typeof(coalesce(p_prices, '[]')) <> 'array' then
    raise exception 'Choix ou prix mal formés.' using errcode = '22023';
  end if;

  -- Choix : nom unique (40 caractères), au moins une valeur ; 300 combinaisons au plus.
  for v in select * from jsonb_array_elements(coalesce(p_choices, '[]')) loop
    v_name := btrim(coalesce(v ->> 'name', ''));
    v_color := coalesce((v ->> 'color')::boolean, false);
    if v_name = '' or char_length(v_name) > 40 then
      raise exception 'Chaque choix a un nom (40 caractères au plus).' using errcode = '22023';
    end if;
    if lower(v_name) = any (v_names) then
      raise exception 'Deux choix s''appellent « % ».', v_name using errcode = '22023';
    end if;
    v_names := v_names || lower(v_name);
    v_values := private.clean_values(v -> 'values', v_name, v_color, 60);
    if jsonb_array_length(v_values) = 0 then
      raise exception 'Choisissez au moins une valeur pour « % ».', v_name using errcode = '22023';
    end if;
    v_count := v_count * jsonb_array_length(v_values);
    if v_count > 300 then
      raise exception 'Trop de combinaisons : 300 au plus. Retirez des valeurs.' using errcode = '22023';
    end if;
    if coalesce((v ->> 'price')::boolean, false) then
      v_price_names := v_price_names || lower(v_name);
    end if;
    v_choices := v_choices || jsonb_build_object('name', v_name, 'color', v_color,
                   'price', coalesce((v ->> 'price')::boolean, false), 'values', v_values);
  end loop;

  -- Prix par combinaison des choix qui changent le prix (vide : prix de l'article).
  if cardinality(v_price_names) > 0 then
    for v_p in select * from jsonb_array_elements(coalesce(p_prices, '[]')) loop
      if jsonb_typeof(v_p -> 'values') <> 'array' or jsonb_array_length(v_p -> 'values') <> cardinality(v_price_names) then
        raise exception 'Prix de combinaison mal formé.' using errcode = '22023';
      end if;
      v_price := nullif(v_p ->> 'price', '')::integer;
      if v_price is not null and (v_price < 0 or v_price > 10000000) then
        raise exception 'Prix de « % » invalide.', (select string_agg(t, ' + ') from jsonb_array_elements_text(v_p -> 'values') t)
          using errcode = '22023';
      end if;
      v_pkey := private.option_key((select jsonb_agg(jsonb_build_object('name', n, 'value', v_p -> 'values' ->> (i::integer - 1)))
                                    from unnest(v_price_names) with ordinality u(n, i)));
      v_prices := v_prices || jsonb_build_object(v_pkey, jsonb_build_object('price', v_price,
                    'available', coalesce((v_p ->> 'available')::boolean, true)));
    end loop;
  end if;

  -- Valeurs renommées : les combinaisons (et leurs photos, paniers, commandes) gardent leur place.
  for v in select * from jsonb_array_elements(v_choices) loop
    for x in select * from jsonb_array_elements(v -> 'values') where value ? 'from' loop
      update public.product_variants pv
         set options = (select jsonb_agg(case when lower(e ->> 'name') = lower(v ->> 'name') and lower(e ->> 'value') = lower(x ->> 'from')
                                              then e || jsonb_build_object('value', x ->> 'value') else e end order by o)
                        from jsonb_array_elements(pv.options) with ordinality t(e, o))
       where pv.product_id = p_product_id and pv.archived_at is null
         and exists (select 1 from jsonb_array_elements(pv.options) e
                     where lower(e ->> 'name') = lower(v ->> 'name') and lower(e ->> 'value') = lower(x ->> 'from'));
    end loop;
  end loop;
  v_choices := (select coalesce(jsonb_agg(c || jsonb_build_object('values', (select jsonb_agg(y - 'from' order by yo)
                                                                            from jsonb_array_elements(c -> 'values') with ordinality w(y, yo)))
                                          order by co), '[]')
                from jsonb_array_elements(v_choices) with ordinality z(c, co));

  -- Toutes les combinaisons, dans l'ordre des choix.
  for v in select * from jsonb_array_elements(v_choices) loop
    select coalesce(jsonb_agg(a.c || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
             'name', v ->> 'name', 'value', b.y ->> 'value',
             'color', case when (v ->> 'color')::boolean then true end, 'hex', b.y ->> 'hex'))) order by a.co, b.yo), '[]')
    into v_combos
    from jsonb_array_elements(v_combos) with ordinality a(c, co), jsonb_array_elements(v -> 'values') with ordinality b(y, yo);
  end loop;

  -- Reprise des combinaisons existantes (même archivées), retrait des autres, puis mise à jour ou création.
  for v_combo in select * from jsonb_array_elements(v_combos) loop
    select id into v_id from public.product_variants
     where product_id = p_product_id and private.option_key(options) = private.option_key(v_combo) and not (id = any (array_remove(v_ids, null)))
     order by archived_at nulls first, created_at limit 1;
    v_ids := v_ids || v_id;
  end loop;
  update public.product_variants set archived_at = now()
   where product_id = p_product_id and archived_at is null and not (id = any (array_remove(v_ids, null)));

  for v_combo in select * from jsonb_array_elements(v_combos) loop
    v_i := v_i + 1;
    v_p := case when cardinality(v_price_names) > 0 then v_prices -> private.option_key(
             (select coalesce(jsonb_agg(e), '[]') from jsonb_array_elements(v_combo) e where lower(e ->> 'name') = any (v_price_names))) end;
    v_price := (v_p ->> 'price')::integer;
    if v_ids[v_i] is null then
      insert into public.product_variants (product_id, sku, options, position, price_fcfa, availability)
      values (p_product_id,
              private.variant_sku(v_slug, (select string_agg(e ->> 'value', ' ') from jsonb_array_elements(v_combo) e), null),
              v_combo, v_i, v_price,
              case when coalesce((v_p ->> 'available')::boolean, true) then 'available' else 'unavailable' end::public.variant_availability);
    else
      update public.product_variants
         set archived_at = null, options = v_combo, position = v_i, price_fcfa = v_price,
             promo_price_fcfa = case when v_price is not null and promo_price_fcfa >= v_price then null else promo_price_fcfa end,
             availability = case when coalesce((v_p ->> 'available')::boolean, true) then 'available' else 'unavailable' end::public.variant_availability
       where id = v_ids[v_i];
    end if;
  end loop;

  update public.products set choices = v_choices where id = p_product_id;

  -- Photos rattachées à une combinaison retirée : vers une combinaison active de la même couleur, sinon communes.
  update public.product_media m
     set variant_id = (select a.id from public.product_variants a
                       join public.product_variants old on old.id = m.variant_id
                       where a.product_id = p_product_id and a.archived_at is null
                         and lower(coalesce(a.color_name, '')) = lower(coalesce(old.color_name, ''))
                       order by a.position limit 1)
   where m.product_id = p_product_id and m.variant_id is not null
     and exists (select 1 from public.product_variants x where x.id = m.variant_id and x.archived_at is not null);

  perform private.stock_lock(p_product_id);
  return private.product_options_json(p_product_id);
end;
$$;

create or replace function public.set_product_features(p_product_id uuid, p_features jsonb)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v jsonb;
  v_name text;
  v_value text;
  v_out jsonb := '[]';
  v_names text[] := '{}';
  v_category uuid;
  v_missing text;
begin
  if not private.can_edit_product(p_product_id) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select category_id into v_category from public.products where id = p_product_id for update;
  if not found then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  if jsonb_typeof(coalesce(p_features, '[]')) <> 'array' or jsonb_array_length(coalesce(p_features, '[]')) > 30 then
    raise exception 'Caractéristiques mal formées (30 au plus).' using errcode = '22023';
  end if;
  for v in select * from jsonb_array_elements(coalesce(p_features, '[]')) loop
    v_name := btrim(coalesce(v ->> 'name', ''));
    v_value := btrim(coalesce(v ->> 'value', ''));
    if v_value = '' then
      continue;
    end if;
    if v_name = '' or char_length(v_name) > 40 then
      raise exception 'Chaque caractéristique a un nom (40 caractères au plus).' using errcode = '22023';
    end if;
    if char_length(v_value) > 200 then
      raise exception '« % » : 200 caractères au plus.', v_name using errcode = '22023';
    end if;
    if lower(v_name) = any (v_names) then
      raise exception 'Deux caractéristiques s''appellent « % ».', v_name using errcode = '22023';
    end if;
    v_names := v_names || lower(v_name);
    v_out := v_out || jsonb_build_object('name', v_name, 'value', v_value);
  end loop;
  if v_category is not null then
    select f ->> 'name' into v_missing
    from jsonb_array_elements(public.category_template(v_category) -> 'features') f
    where coalesce((f ->> 'required')::boolean, false) and not (lower(f ->> 'name') = any (v_names))
    limit 1;
    if v_missing is not null then
      raise exception 'Indiquez « % » : obligatoire pour ce type de produit.', v_missing using errcode = '22023';
    end if;
  end if;
  update public.products set features = v_out where id = p_product_id;
  return v_out;
end;
$$;

create or replace function private.product_options_json(p_product_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_choices jsonb;
  v_price_names text[];
begin
  select case when p.choices <> '[]'::jsonb then p.choices else private.choices_from_variants(p.id) end into v_choices
  from public.products p where p.id = p_product_id;
  v_choices := coalesce(v_choices, '[]');
  select coalesce(array_agg(lower(c ->> 'name')), '{}') into v_price_names
  from jsonb_array_elements(v_choices) c where coalesce((c ->> 'price')::boolean, false);
  return (
  with v as (
    select * from public.product_variants where product_id = p_product_id and archived_at is null
  ), colors as (
    select min(color_name) as name, (array_agg(color_hex order by position) filter (where color_hex is not null))[1] as hex,
           min(position) as pos, lower(color_name) as k
    from v where color_name is not null group by lower(color_name)
  ), sizes as (
    select upper(size) as name, min(position) as pos,
           (array_agg(price_fcfa order by position) filter (where price_fcfa is not null))[1] as price
    from v where size is not null group by upper(size)
  ), combos as (
    select (select jsonb_agg(e ->> 'value' order by o) from jsonb_array_elements(v.options) with ordinality t(e, o)
            where lower(e ->> 'name') = any (v_price_names)) as vals,
           min(v.price_fcfa) as price, bool_or(v.availability = 'available') as available, min(v.position) as pos
    from v where cardinality(v_price_names) > 0 group by 1
  )
  select jsonb_build_object(
    'colors', coalesce((select jsonb_agg(jsonb_build_object('name', c.name, 'hex', c.hex,
              'photos', (select count(*) from public.product_media m join public.product_variants mv on mv.id = m.variant_id
                         where m.product_id = p_product_id and lower(mv.color_name) = c.k))
              order by c.pos) from colors c), '[]'),
    'sizes', coalesce((select jsonb_agg(s.name order by s.pos) from sizes s), '[]'),
    'size_prices', coalesce((select jsonb_object_agg(s.name, s.price) from sizes s where s.price is not null), '{}'),
    'choices', v_choices,
    'prices', coalesce((select jsonb_agg(jsonb_build_object('values', c.vals, 'price', c.price, 'available', c.available) order by c.pos)
                        from combos c where c.vals is not null), '[]'),
    'features', (select features from public.products where id = p_product_id),
    'stock', (select jsonb_build_object('on_hand', coalesce(st.on_hand, 0), 'reserved', coalesce(st.reserved, 0),
                                         'available', coalesce(st.on_hand, 0) - coalesce(st.reserved, 0),
                                         'reorder_threshold', coalesce(st.reorder_threshold, 0))
              from (select 1) x left join public.product_stock st on st.product_id = p_product_id)
  ));
end;
$$;

-- -----------------------------------------------------------------------------
-- 6. Saisie ancienne, création d'article, fiche publique
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.set_product_options(p_product_id uuid, p_colors jsonb, p_sizes jsonb, p_size_prices jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_slug text;
  v_colors jsonb := coalesce(p_colors, '[]');
  v_sizes text[];
  v_c jsonb;
  v_name text;
  v_hex text;
  v_from text;
  v_size text;
  v_price integer;
  v_id uuid;
  v_keep uuid[] := '{}';
  v_pos integer := 0;
  v_ci integer := 0;
  v_cs jsonb;
  v_ss text[];
begin
  if not private.can_edit_product(p_product_id) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select slug into v_slug from public.products where id = p_product_id for update;
  if v_slug is null then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  if jsonb_typeof(v_colors) <> 'array' or jsonb_typeof(coalesce(p_sizes, '[]')) <> 'array'
     or jsonb_typeof(coalesce(p_size_prices, '{}')) <> 'object' then
    raise exception 'Couleurs, tailles ou prix mal formés.' using errcode = '22023';
  end if;
  if jsonb_array_length(v_colors) > 20 or jsonb_array_length(coalesce(p_sizes, '[]')) > 30 then
    raise exception 'Pas plus de 20 couleurs et 30 tailles.' using errcode = '22023';
  end if;

  -- Tailles : majuscules, sans doublon, dans l'ordre donné.
  select coalesce(array_agg(s order by o), '{}') into v_sizes
  from (select distinct on (upper(btrim(x))) upper(btrim(x)) as s, o
        from jsonb_array_elements_text(coalesce(p_sizes, '[]')) with ordinality t(x, o)
        where btrim(x) <> '' order by upper(btrim(x)), o) d;
  if exists (select 1 from unnest(v_sizes) s where char_length(s) > 20) then
    raise exception 'Une taille fait 20 caractères au plus.' using errcode = '22023';
  end if;

  -- Couleurs : nom obligatoire (40 caractères), sans doublon, teinte #RRGGBB facultative.
  for v_c in select * from jsonb_array_elements(v_colors) loop
    v_name := btrim(coalesce(v_c ->> 'name', ''));
    v_hex := nullif(upper(btrim(coalesce(v_c ->> 'hex', ''))), '');
    if v_name = '' or char_length(v_name) > 40 then
      raise exception 'Chaque couleur a un nom (40 caractères au plus).' using errcode = '22023';
    end if;
    if v_hex is not null and v_hex !~ '^#[0-9A-F]{6}$' then
      raise exception 'Couleur « % » : code au format #RRGGBB.', v_name using errcode = '22023';
    end if;
  end loop;
  if (select count(*) from jsonb_array_elements(v_colors) e) <>
     (select count(distinct lower(btrim(e ->> 'name'))) from jsonb_array_elements(v_colors) e) then
    raise exception 'Deux couleurs portent le même nom.' using errcode = '22023';
  end if;

  -- Couleurs renommées : les combinaisons (et leurs photos) gardent leur place.
  for v_c in select * from jsonb_array_elements(v_colors) loop
    v_name := btrim(v_c ->> 'name');
    v_from := nullif(btrim(coalesce(v_c ->> 'from', '')), '');
    if v_from is not null and lower(v_from) <> lower(v_name) then
      update public.product_variants set color_name = v_name
       where product_id = p_product_id and archived_at is null and lower(color_name) = lower(v_from);
    end if;
  end loop;

  -- Une combinaison par couleur × taille : reprise (même archivée) ou créée.
  v_cs := case when jsonb_array_length(v_colors) = 0 then '[null]'::jsonb else v_colors end;
  v_ss := case when cardinality(v_sizes) = 0 then array[null::text] else v_sizes end;
  for v_c in select * from jsonb_array_elements(v_cs) loop
    v_ci := v_ci + 1;
    v_name := nullif(btrim(coalesce(v_c ->> 'name', '')), '');
    v_hex := nullif(upper(btrim(coalesce(v_c ->> 'hex', ''))), '');
    foreach v_size in array v_ss loop
      v_pos := v_pos + 1;
      v_price := case when v_size is null then null else nullif(p_size_prices ->> v_size, '')::integer end;
      if v_price is not null and (v_price < 0 or v_price > 10000000) then
        raise exception 'Prix de la taille % invalide.', v_size using errcode = '22023';
      end if;
      select id into v_id from public.product_variants
       where product_id = p_product_id
         and upper(coalesce(size, '')) = coalesce(v_size, '')
         and lower(coalesce(color_name, '')) = lower(coalesce(v_name, ''))
       order by archived_at nulls first, created_at
       limit 1;
      if v_id is null then
        insert into public.product_variants (product_id, sku, size, color_name, color_hex, position, price_fcfa)
        values (p_product_id, private.variant_sku(v_slug, v_size, v_name), v_size, v_name, v_hex, v_ci * 100 + v_pos, v_price)
        returning id into v_id;
      else
        update public.product_variants
           set archived_at = null, availability = 'available', size = v_size, color_name = v_name, color_hex = v_hex,
               position = v_ci * 100 + v_pos, price_fcfa = v_price
         where id = v_id;
      end if;
      v_keep := v_keep || v_id;
    end loop;
  end loop;

  update public.product_variants set archived_at = now()
   where product_id = p_product_id and archived_at is null and not (id = any (v_keep));

  -- Photos rattachées à une combinaison retirée : vers une combinaison active de la même couleur, sinon communes.
  update public.product_media m
     set variant_id = (select a.id from public.product_variants a
                       join public.product_variants old on old.id = m.variant_id
                       where a.product_id = p_product_id and a.archived_at is null
                         and lower(coalesce(a.color_name, '')) = lower(coalesce(old.color_name, ''))
                       order by a.position limit 1)
   where m.product_id = p_product_id and m.variant_id is not null
     and exists (select 1 from public.product_variants x where x.id = m.variant_id and x.archived_at is not null);

  -- Choix de l'article tenus à jour depuis la saisie ancienne (B72).
  update public.products set choices = private.choices_from_variants(p_product_id) where id = p_product_id;
  perform private.stock_lock(p_product_id);
  return private.product_options_json(p_product_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_product_full(p_product jsonb, p_colors jsonb DEFAULT '[]'::jsonb, p_sizes jsonb DEFAULT '[]'::jsonb, p_size_prices jsonb DEFAULT '{}'::jsonb, p_stock integer DEFAULT 0, p_threshold integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
  -- Sans boutique précisée : BurkiBuy.
  v_shop uuid := coalesce(nullif(p_product ->> 'shop_id', '')::uuid, '00000000-0000-4000-8000-000000000001');
  v_owner boolean := private.owns_shop(v_shop);
  v_slug text := nullif(btrim(coalesce(p_product ->> 'slug', '')), '');
begin
  if not (v_owner or (private.has_permission('catalog.manage') and private.staff_edits_shop(v_shop))) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if coalesce(p_stock, 0) < 0 or coalesce(p_stock, 0) > 100000 then
    raise exception 'Stock de départ entre 0 et 100 000.' using errcode = '22023';
  end if;
  if (coalesce(p_stock, 0) > 0 or coalesce(p_threshold, 0) > 0) and not (v_owner or private.has_permission('stock.manage')) then
    raise exception 'La saisie du stock demande la permission « Stock ».' using errcode = '42501';
  end if;
  perform private.check_brand(nullif(p_product ->> 'brand_id', '')::uuid);
  if v_slug is null then
    v_slug := private.new_product_slug(p_product ->> 'name');
  end if;
  insert into public.products (shop_id, brand_id, category_id, slug, name, description, product_kind, position, price_fcfa,
                               promo_price_fcfa, promo_starts_at, promo_ends_at, status)
  values (v_shop, nullif(p_product ->> 'brand_id', '')::uuid, nullif(p_product ->> 'category_id', '')::uuid,
          v_slug,
          btrim(p_product ->> 'name'),
          nullif(btrim(coalesce(p_product ->> 'description', '')), ''),
          nullif(btrim(coalesce(p_product ->> 'product_kind', '')), ''),
          coalesce((p_product ->> 'position')::integer, 0),
          (p_product ->> 'price_fcfa')::integer,
          (p_product ->> 'promo_price_fcfa')::integer,
          (p_product ->> 'promo_starts_at')::timestamptz,
          (p_product ->> 'promo_ends_at')::timestamptz,
          'draft')
  returning id into v_id;
  -- Choix du client et caractéristiques (B72) ; sinon tailles et couleurs (applications d'avant).
  if p_product ? 'choices' then
    perform public.set_product_choices(v_id, p_product -> 'choices', coalesce(p_product -> 'prices', '[]'));
  else
    perform public.set_product_options(v_id, p_colors, p_sizes, p_size_prices);
  end if;
  if p_product ? 'features' then
    perform public.set_product_features(v_id, p_product -> 'features');
  end if;
  if coalesce(p_stock, 0) > 0 then
    perform private.stock_apply(v_id, 'receipt', p_stock, 0, 'Stock de départ', null);
  end if;
  if coalesce(p_threshold, 0) > 0 then
    update public.product_stock set reorder_threshold = p_threshold where product_id = v_id;
  end if;
  -- « Publier » : en vente tout de suite (B6).
  if coalesce((p_product ->> 'publish')::boolean, false) then
    perform private.publish_product(v_id);
  end if;
  return private.product_options_json(v_id) || jsonb_build_object('id', v_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.site_product(p_slug text, p_city text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
  v jsonb;
begin
  select p.id into v_id from public.products p where p.slug = p_slug or p.id::text = p_slug limit 1;
  with i as materialized (select x as item, x.* from private.site_items(p_city) x),
  me as (select i.* from i where i.id = v_id)
  select private.site_card(me.item) || jsonb_build_object(
    'sold', case when private.setting_on('shop.sales_badge_product') and me.sold >= private.setting_int('shop.sales_badge_min', 0) then me.sold end,
    'description', p.description,
    'choices', case when p.choices <> '[]'::jsonb then p.choices else private.choices_from_variants(p.id) end, 'features', p.features, 'brand_slug', me.brand_slug, 'available', me.available, 'published_at', p.published_at,
    'path', (select coalesce(jsonb_agg(private.site_category(x.id) order by x.o desc), '[]') from unnest(me.path) with ordinality x (id, o)),
    'variants', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'options', v.options, 'label', v.label, 'size', v.size, 'color', v.color_name, 'hex', v.color_hex,
                        'material', v.material, 'available', v.availability = 'available', 'regular', pr.regular, 'price', pr.current_price)
                        order by v.position, v.id), '[]')
                 from public.product_variants v cross join lateral private.variant_price(v.id, now()) pr
                 where v.product_id = me.id and v.archived_at is null and pr.regular is not null),
    'media', (select coalesce(jsonb_agg(jsonb_build_object('path', m.path, 'alt', m.alt_text,
                     'color', (select w.color_name from public.product_variants w where w.id = m.variant_id)) order by m.position, m.created_at), '[]')
              from public.product_media m where m.product_id = me.id and m.kind::text <> 'model_3d'),
    'size_guide', (select jsonb_build_object('title', g.title, 'columns', g.columns, 'rows', g.rows, 'note', g.note) from public.size_guides g
                   where g.product_id = me.id or g.category_id = any (me.path) or (g.product_id is null and g.category_id is null)
                   order by (g.product_id is null), (g.category_id is null), array_position(me.path, g.category_id) limit 1),
    'seller', (select s.card || jsonb_build_object('is_platform', z.is_platform) from private.site_shops(array[me.shop_id]) s join public.shops z on z.id = s.id),
    'return_days', (select greatest(private.setting_int('returns.window_days', 7), coalesce(s.return_days, 0)) from public.shops s where s.id = me.shop_id),
    'pickup', me.pickup,
    'delivery_fee', private.delivery_fee_settings(p_city),
    'same_shop', (select coalesce(jsonb_agg(private.site_card(z.item) order by z.recent desc, z.published_at desc), '[]') from (
                    select i.* from i where i.shop_id = me.shop_id and i.id <> me.id and i.in_stock order by i.recent desc, i.published_at desc limit 6) z),
    'similar', (select coalesce(jsonb_agg(private.site_card(z.item) order by z.near desc, z.recent desc, z.published_at desc), '[]') from (
                  select i.*, (select count(*) from unnest(i.path) c where c = any (me.path)) as near
                  from i where i.path && me.path and i.id <> me.id and i.in_stock and i.shop_id <> me.shop_id
                  order by near desc, i.recent desc, i.published_at desc limit 6) z))
  into v from me join public.products p on p.id = me.id;
  if v is null then
    raise exception 'Cet article n''est plus en vente.' using errcode = 'P0002';
  end if;
  return v;
end;
$function$;

-- Panier : libellé de la combinaison.
CREATE OR REPLACE FUNCTION public.get_cart()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
             'color_name', v.color_name, 'color_hex', v.color_hex, 'label', v.label) order by v.position, v.size), '[]')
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
$function$;

-- -----------------------------------------------------------------------------
-- 7. Modèles de départ (validés le 27/12/2026, modifiables dans la console)
-- -----------------------------------------------------------------------------
do $$
declare
  r record;
  v jsonb;
  v_pos integer;
begin
  for r in select c.id, t.value as tpl from jsonb_each('{"smartphones": {"choices": [{"name": "Stockage", "color": false, "price": true, "values": [{"value": "16 Go"}, {"value": "32 Go"}, {"value": "64 Go"}, {"value": "128 Go"}, {"value": "256 Go"}, {"value": "512 Go"}, {"value": "1 To"}, {"value": "2 To"}]}, {"name": "RAM", "color": false, "price": true, "values": [{"value": "2 Go"}, {"value": "3 Go"}, {"value": "4 Go"}, {"value": "6 Go"}, {"value": "8 Go"}, {"value": "12 Go"}, {"value": "16 Go"}, {"value": "32 Go"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Écran", "list": false, "required": false, "values": []}]}, "tablettes": {"choices": [{"name": "Stockage", "color": false, "price": true, "values": [{"value": "16 Go"}, {"value": "32 Go"}, {"value": "64 Go"}, {"value": "128 Go"}, {"value": "256 Go"}, {"value": "512 Go"}, {"value": "1 To"}, {"value": "2 To"}]}, {"name": "RAM", "color": false, "price": true, "values": [{"value": "2 Go"}, {"value": "3 Go"}, {"value": "4 Go"}, {"value": "6 Go"}, {"value": "8 Go"}, {"value": "12 Go"}, {"value": "16 Go"}, {"value": "32 Go"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Écran", "list": false, "required": false, "values": []}]}, "ordinateurs": {"choices": [{"name": "Stockage", "color": false, "price": true, "values": [{"value": "16 Go"}, {"value": "32 Go"}, {"value": "64 Go"}, {"value": "128 Go"}, {"value": "256 Go"}, {"value": "512 Go"}, {"value": "1 To"}, {"value": "2 To"}]}, {"name": "RAM", "color": false, "price": true, "values": [{"value": "2 Go"}, {"value": "3 Go"}, {"value": "4 Go"}, {"value": "6 Go"}, {"value": "8 Go"}, {"value": "12 Go"}, {"value": "16 Go"}, {"value": "32 Go"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Écran", "list": false, "required": false, "values": []}]}, "telephones-a-touches": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Écran", "list": false, "required": false, "values": []}]}, "montres-connectees": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Écran", "list": false, "required": false, "values": []}]}, "televisions-et-video": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Écran", "list": false, "required": false, "values": []}]}, "telephone-electronique": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "casques-ecouteurs-et-enceintes": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "chargeurs-et-batteries": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "coques-et-accessoires": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "appareils-photo-et-cameras": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": true, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "vetements-femme": {"choices": [{"name": "Taille", "color": false, "price": false, "values": [{"value": "XS"}, {"value": "S"}, {"value": "M"}, {"value": "L"}, {"value": "XL"}, {"value": "XXL"}, {"value": "3XL"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}, {"name": "Fabrication", "list": true, "required": false, "values": [{"value": "Locale"}, {"value": "Importée"}]}]}, "vetements-homme": {"choices": [{"name": "Taille", "color": false, "price": false, "values": [{"value": "XS"}, {"value": "S"}, {"value": "M"}, {"value": "L"}, {"value": "XL"}, {"value": "XXL"}, {"value": "3XL"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}, {"name": "Fabrication", "list": true, "required": false, "values": [{"value": "Locale"}, {"value": "Importée"}]}]}, "vetements-enfant": {"choices": [{"name": "Taille", "color": false, "price": false, "values": [{"value": "XS"}, {"value": "S"}, {"value": "M"}, {"value": "L"}, {"value": "XL"}, {"value": "XXL"}, {"value": "3XL"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}, {"name": "Fabrication", "list": true, "required": false, "values": [{"value": "Locale"}, {"value": "Importée"}]}]}, "mode-accessoires": {"choices": [{"name": "Taille", "color": false, "price": false, "values": [{"value": "XS"}, {"value": "S"}, {"value": "M"}, {"value": "L"}, {"value": "XL"}, {"value": "XXL"}, {"value": "3XL"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}, {"name": "Fabrication", "list": true, "required": false, "values": [{"value": "Locale"}, {"value": "Importée"}]}]}, "chaussures": {"choices": [{"name": "Pointure", "color": false, "price": false, "values": [{"value": "36"}, {"value": "37"}, {"value": "38"}, {"value": "39"}, {"value": "40"}, {"value": "41"}, {"value": "42"}, {"value": "43"}, {"value": "44"}, {"value": "45"}, {"value": "46"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}, {"name": "Fabrication", "list": true, "required": false, "values": [{"value": "Locale"}, {"value": "Importée"}]}]}, "pagnes-et-tissus": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}, {"name": "Fabrication", "list": true, "required": false, "values": [{"value": "Locale"}, {"value": "Importée"}]}]}, "sacs": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}, {"name": "Fabrication", "list": true, "required": false, "values": [{"value": "Locale"}, {"value": "Importée"}]}]}, "bijoux-et-montres": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}, {"name": "Fabrication", "list": true, "required": false, "values": [{"value": "Locale"}, {"value": "Importée"}]}]}, "chapeaux-ceintures-et-lunettes": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}, {"name": "Fabrication", "list": true, "required": false, "values": [{"value": "Locale"}, {"value": "Importée"}]}]}, "beaute-sante": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "30 ml"}, {"value": "50 ml"}, {"value": "100 ml"}, {"value": "200 ml"}, {"value": "250 ml"}, {"value": "500 ml"}, {"value": "1 L"}]}], "features": [{"name": "Type de peau ou de cheveux", "list": false, "required": false, "values": []}, {"name": "Date de péremption", "list": false, "required": false, "values": []}]}, "soins-du-visage-et-du-corps": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "30 ml"}, {"value": "50 ml"}, {"value": "100 ml"}, {"value": "200 ml"}, {"value": "250 ml"}, {"value": "500 ml"}, {"value": "1 L"}]}], "features": [{"name": "Type de peau ou de cheveux", "list": false, "required": false, "values": []}, {"name": "Date de péremption", "list": false, "required": false, "values": []}]}, "cheveux-et-coiffure": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "30 ml"}, {"value": "50 ml"}, {"value": "100 ml"}, {"value": "200 ml"}, {"value": "250 ml"}, {"value": "500 ml"}, {"value": "1 L"}]}], "features": [{"name": "Type de peau ou de cheveux", "list": false, "required": false, "values": []}, {"name": "Date de péremption", "list": false, "required": false, "values": []}]}, "maquillage": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "30 ml"}, {"value": "50 ml"}, {"value": "100 ml"}, {"value": "200 ml"}, {"value": "250 ml"}, {"value": "500 ml"}, {"value": "1 L"}]}], "features": [{"name": "Type de peau ou de cheveux", "list": false, "required": false, "values": []}, {"name": "Date de péremption", "list": false, "required": false, "values": []}]}, "parfums": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "30 ml"}, {"value": "50 ml"}, {"value": "100 ml"}, {"value": "200 ml"}, {"value": "250 ml"}, {"value": "500 ml"}, {"value": "1 L"}]}], "features": [{"name": "Type de peau ou de cheveux", "list": false, "required": false, "values": []}, {"name": "Date de péremption", "list": false, "required": false, "values": []}]}, "hygiene": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "30 ml"}, {"value": "50 ml"}, {"value": "100 ml"}, {"value": "200 ml"}, {"value": "250 ml"}, {"value": "500 ml"}, {"value": "1 L"}]}], "features": [{"name": "Type de peau ou de cheveux", "list": false, "required": false, "values": []}, {"name": "Date de péremption", "list": false, "required": false, "values": []}]}, "karite-et-produits-naturels": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "30 ml"}, {"value": "50 ml"}, {"value": "100 ml"}, {"value": "200 ml"}, {"value": "250 ml"}, {"value": "500 ml"}, {"value": "1 L"}]}], "features": [{"name": "Type de peau ou de cheveux", "list": false, "required": false, "values": []}, {"name": "Date de péremption", "list": false, "required": false, "values": []}]}, "rasage-et-appareils-de-beaute": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "30 ml"}, {"value": "50 ml"}, {"value": "100 ml"}, {"value": "200 ml"}, {"value": "250 ml"}, {"value": "500 ml"}, {"value": "1 L"}]}], "features": [{"name": "Type de peau ou de cheveux", "list": false, "required": false, "values": []}, {"name": "Date de péremption", "list": false, "required": false, "values": []}]}, "maison-electromenager": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "cuisine-et-vaisselle": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "petit-electromenager": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "refrigerateurs-et-congelateurs": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "ventilateurs-et-climatiseurs": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "meubles": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "literie-et-linge-de-maison": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "decoration": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "nettoyage": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "bricolage-et-jardin": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Puissance", "list": false, "required": false, "values": []}]}, "alimentation-boisson": {"choices": [{"name": "Poids", "color": false, "price": true, "values": [{"value": "250 g"}, {"value": "500 g"}, {"value": "1 kg"}, {"value": "2 kg"}, {"value": "5 kg"}, {"value": "25 kg"}, {"value": "50 kg"}]}], "features": [{"name": "Origine", "list": false, "required": false, "values": []}, {"name": "Conservation", "list": false, "required": false, "values": []}]}, "riz-cereales-et-farines": {"choices": [{"name": "Poids", "color": false, "price": true, "values": [{"value": "250 g"}, {"value": "500 g"}, {"value": "1 kg"}, {"value": "2 kg"}, {"value": "5 kg"}, {"value": "25 kg"}, {"value": "50 kg"}]}], "features": [{"name": "Origine", "list": false, "required": false, "values": []}, {"name": "Conservation", "list": false, "required": false, "values": []}]}, "fruits-et-legumes": {"choices": [{"name": "Poids", "color": false, "price": true, "values": [{"value": "250 g"}, {"value": "500 g"}, {"value": "1 kg"}, {"value": "2 kg"}, {"value": "5 kg"}, {"value": "25 kg"}, {"value": "50 kg"}]}], "features": [{"name": "Origine", "list": false, "required": false, "values": []}, {"name": "Conservation", "list": false, "required": false, "values": []}]}, "viandes-et-poissons": {"choices": [{"name": "Poids", "color": false, "price": true, "values": [{"value": "250 g"}, {"value": "500 g"}, {"value": "1 kg"}, {"value": "2 kg"}, {"value": "5 kg"}, {"value": "25 kg"}, {"value": "50 kg"}]}], "features": [{"name": "Origine", "list": false, "required": false, "values": []}, {"name": "Conservation", "list": false, "required": false, "values": []}]}, "miel-sucre-et-confitures": {"choices": [{"name": "Poids", "color": false, "price": true, "values": [{"value": "250 g"}, {"value": "500 g"}, {"value": "1 kg"}, {"value": "2 kg"}, {"value": "5 kg"}, {"value": "25 kg"}, {"value": "50 kg"}]}], "features": [{"name": "Origine", "list": false, "required": false, "values": []}, {"name": "Conservation", "list": false, "required": false, "values": []}]}, "conserves-et-epicerie": {"choices": [{"name": "Poids", "color": false, "price": true, "values": [{"value": "250 g"}, {"value": "500 g"}, {"value": "1 kg"}, {"value": "2 kg"}, {"value": "5 kg"}, {"value": "25 kg"}, {"value": "50 kg"}]}], "features": [{"name": "Origine", "list": false, "required": false, "values": []}, {"name": "Conservation", "list": false, "required": false, "values": []}]}, "biscuits-et-gouters": {"choices": [{"name": "Poids", "color": false, "price": true, "values": [{"value": "250 g"}, {"value": "500 g"}, {"value": "1 kg"}, {"value": "2 kg"}, {"value": "5 kg"}, {"value": "25 kg"}, {"value": "50 kg"}]}], "features": [{"name": "Origine", "list": false, "required": false, "values": []}, {"name": "Conservation", "list": false, "required": false, "values": []}]}, "boissons": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "33 cl"}, {"value": "50 cl"}, {"value": "1 L"}, {"value": "1,5 L"}, {"value": "5 L"}, {"value": "20 L"}]}], "features": [{"name": "Origine", "list": false, "required": false, "values": []}, {"name": "Conservation", "list": false, "required": false, "values": []}]}, "huiles-et-condiments": {"choices": [{"name": "Contenance", "color": false, "price": true, "values": [{"value": "33 cl"}, {"value": "50 cl"}, {"value": "1 L"}, {"value": "1,5 L"}, {"value": "5 L"}, {"value": "20 L"}]}], "features": [{"name": "Origine", "list": false, "required": false, "values": []}, {"name": "Conservation", "list": false, "required": false, "values": []}]}, "energie-solaire": {"choices": [{"name": "Puissance", "color": false, "price": true, "values": [{"value": "10 W"}, {"value": "20 W"}, {"value": "50 W"}, {"value": "100 W"}, {"value": "200 W"}, {"value": "300 W"}, {"value": "500 W"}, {"value": "1000 W"}]}], "features": [{"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Tension", "list": false, "required": false, "values": []}]}, "panneaux-solaires": {"choices": [{"name": "Puissance", "color": false, "price": true, "values": [{"value": "10 W"}, {"value": "20 W"}, {"value": "50 W"}, {"value": "100 W"}, {"value": "200 W"}, {"value": "300 W"}, {"value": "500 W"}, {"value": "1000 W"}]}], "features": [{"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Tension", "list": false, "required": false, "values": []}]}, "batteries-solaires": {"choices": [{"name": "Puissance", "color": false, "price": true, "values": [{"value": "10 W"}, {"value": "20 W"}, {"value": "50 W"}, {"value": "100 W"}, {"value": "200 W"}, {"value": "300 W"}, {"value": "500 W"}, {"value": "1000 W"}]}], "features": [{"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Tension", "list": false, "required": false, "values": []}]}, "lampes-solaires": {"choices": [{"name": "Puissance", "color": false, "price": true, "values": [{"value": "10 W"}, {"value": "20 W"}, {"value": "50 W"}, {"value": "100 W"}, {"value": "200 W"}, {"value": "300 W"}, {"value": "500 W"}, {"value": "1000 W"}]}], "features": [{"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Tension", "list": false, "required": false, "values": []}]}, "kits-solaires": {"choices": [{"name": "Puissance", "color": false, "price": true, "values": [{"value": "10 W"}, {"value": "20 W"}, {"value": "50 W"}, {"value": "100 W"}, {"value": "200 W"}, {"value": "300 W"}, {"value": "500 W"}, {"value": "1000 W"}]}], "features": [{"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Tension", "list": false, "required": false, "values": []}]}, "onduleurs-et-regulateurs": {"choices": [{"name": "Puissance", "color": false, "price": true, "values": [{"value": "10 W"}, {"value": "20 W"}, {"value": "50 W"}, {"value": "100 W"}, {"value": "200 W"}, {"value": "300 W"}, {"value": "500 W"}, {"value": "1000 W"}]}], "features": [{"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Tension", "list": false, "required": false, "values": []}]}, "pompes-solaires": {"choices": [{"name": "Puissance", "color": false, "price": true, "values": [{"value": "10 W"}, {"value": "20 W"}, {"value": "50 W"}, {"value": "100 W"}, {"value": "200 W"}, {"value": "300 W"}, {"value": "500 W"}, {"value": "1000 W"}]}], "features": [{"name": "Garantie", "list": false, "required": false, "values": []}, {"name": "Tension", "list": false, "required": false, "values": []}]}, "vetements-bebe": {"choices": [{"name": "Âge", "color": false, "price": false, "values": [{"value": "0-3 mois"}, {"value": "3-6 mois"}, {"value": "6-12 mois"}, {"value": "12-18 mois"}, {"value": "18-24 mois"}, {"value": "2-3 ans"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Âge conseillé", "list": false, "required": false, "values": []}]}, "couches-et-soins": {"choices": [{"name": "Taille", "color": false, "price": true, "values": [{"value": "1"}, {"value": "2"}, {"value": "3"}, {"value": "4"}, {"value": "5"}, {"value": "6"}]}], "features": [{"name": "Âge conseillé", "list": false, "required": false, "values": []}]}, "bebe-jouets": {"choices": [], "features": [{"name": "Âge conseillé", "list": false, "required": false, "values": []}]}, "repas-du-bebe": {"choices": [], "features": [{"name": "Âge conseillé", "list": false, "required": false, "values": []}]}, "poussettes-et-porte-bebes": {"choices": [], "features": [{"name": "Âge conseillé", "list": false, "required": false, "values": []}]}, "jouets": {"choices": [], "features": [{"name": "Âge conseillé", "list": false, "required": false, "values": []}]}, "jeux-educatifs": {"choices": [], "features": [{"name": "Âge conseillé", "list": false, "required": false, "values": []}]}, "sport-loisirs": {"choices": [{"name": "Taille", "color": false, "price": false, "values": [{"value": "XS"}, {"value": "S"}, {"value": "M"}, {"value": "L"}, {"value": "XL"}, {"value": "XXL"}, {"value": "3XL"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}]}, "football": {"choices": [{"name": "Taille", "color": false, "price": false, "values": [{"value": "XS"}, {"value": "S"}, {"value": "M"}, {"value": "L"}, {"value": "XL"}, {"value": "XXL"}, {"value": "3XL"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}]}, "fitness-et-musculation": {"choices": [{"name": "Taille", "color": false, "price": false, "values": [{"value": "XS"}, {"value": "S"}, {"value": "M"}, {"value": "L"}, {"value": "XL"}, {"value": "XXL"}, {"value": "3XL"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}]}, "tenues-et-chaussures-de-sport": {"choices": [{"name": "Taille", "color": false, "price": false, "values": [{"value": "XS"}, {"value": "S"}, {"value": "M"}, {"value": "L"}, {"value": "XL"}, {"value": "XXL"}, {"value": "3XL"}]}, {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}]}, "velos": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}]}, "camping-et-plein-air": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}]}, "instruments-de-musique": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}]}, "jeux-de-societe": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Matière", "list": false, "required": false, "values": []}]}, "auto-moto": {"choices": [{"name": "Modèle compatible", "color": false, "price": false, "values": []}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "pieces-moto": {"choices": [{"name": "Modèle compatible", "color": false, "price": false, "values": []}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "pieces-auto": {"choices": [{"name": "Modèle compatible", "color": false, "price": false, "values": []}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "casques-et-protections": {"choices": [{"name": "Modèle compatible", "color": false, "price": false, "values": []}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "pneus": {"choices": [{"name": "Modèle compatible", "color": false, "price": false, "values": []}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "huiles-et-entretien": {"choices": [{"name": "Modèle compatible", "color": false, "price": false, "values": []}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "accessoires-auto-et-moto": {"choices": [{"name": "Modèle compatible", "color": false, "price": false, "values": []}], "features": [{"name": "État", "list": true, "required": false, "values": [{"value": "Neuf"}, {"value": "Reconditionné"}, {"value": "Occasion"}]}, {"name": "Garantie", "list": false, "required": false, "values": []}]}, "ecole-bureau": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Format", "list": false, "required": false, "values": []}]}, "cahiers-et-papeterie": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Format", "list": false, "required": false, "values": []}]}, "sacs-d-ecole": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Format", "list": false, "required": false, "values": []}]}, "livres": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Format", "list": false, "required": false, "values": []}]}, "calculatrices": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Format", "list": false, "required": false, "values": []}]}, "fournitures-de-bureau": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Format", "list": false, "required": false, "values": []}]}, "imprimantes-et-encre": {"choices": [{"name": "Couleur", "color": true, "price": false, "values": [{"value": "Noir", "hex": "#111827"}, {"value": "Blanc", "hex": "#F9FAFB"}, {"value": "Gris", "hex": "#9CA3AF"}, {"value": "Argent", "hex": "#C0C0C0"}, {"value": "Or", "hex": "#D4AF37"}, {"value": "Bleu", "hex": "#2563EB"}, {"value": "Rouge", "hex": "#DC2626"}, {"value": "Vert", "hex": "#16A34A"}, {"value": "Jaune", "hex": "#EAB308"}, {"value": "Rose", "hex": "#EC4899"}, {"value": "Violet", "hex": "#7C3AED"}, {"value": "Marron", "hex": "#92400E"}, {"value": "Beige", "hex": "#E7D7B5"}]}], "features": [{"name": "Format", "list": false, "required": false, "values": []}]}}'::jsonb) t
           join public.categories c on c.slug = t.key
           where not exists (select 1 from public.category_attributes a where a.category_id = c.id) loop
    v_pos := 0;
    for v in select * from jsonb_array_elements(r.tpl -> 'choices') loop
      v_pos := v_pos + 1;
      insert into public.category_attributes (category_id, kind, name, input, values, affects_price, position)
      values (r.id, 'choice', v ->> 'name', case when (v ->> 'color')::boolean then 'color' else 'list' end, v -> 'values',
              (v ->> 'price')::boolean, v_pos);
    end loop;
    for v in select * from jsonb_array_elements(r.tpl -> 'features') loop
      v_pos := v_pos + 1;
      insert into public.category_attributes (category_id, kind, name, input, values, required, position)
      values (r.id, 'feature', v ->> 'name', case when (v ->> 'list')::boolean then 'list' else 'text' end, v -> 'values',
              (v ->> 'required')::boolean, v_pos);
    end loop;
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- 8. Droits
-- -----------------------------------------------------------------------------
revoke all on function public.category_template(uuid) from public;
grant execute on function public.category_template(uuid) to anon, authenticated;
revoke all on function public.set_product_choices(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.set_product_choices(uuid, jsonb, jsonb) to authenticated;
revoke all on function public.set_product_features(uuid, jsonb) from public, anon;
grant execute on function public.set_product_features(uuid, jsonb) to authenticated;
revoke all on function public.admin_save_category_template(uuid, jsonb) from public, anon;
grant execute on function public.admin_save_category_template(uuid, jsonb) to authenticated;
revoke all on function public.admin_reset_category_template(uuid) from public, anon;
grant execute on function public.admin_reset_category_template(uuid) to authenticated;
revoke all on function private.option_key(jsonb) from public;
revoke all on function private.clean_values(jsonb, text, boolean, integer) from public;
revoke all on function private.choices_from_variants(uuid) from public;
revoke all on function private.variant_options_sync() from public;
revoke all on function private.order_line_label() from public;
