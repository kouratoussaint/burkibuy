-- Article créé avec ses tailles, couleurs et stock initial en une seule opération (16/12/2026, D72).
-- Demande : « pendant l'ajout d'un article on définisse la quantité (le stock) et les couleurs disponibles en même
-- temps ». Une variante par combinaison taille × couleur ; la quantité saisie entre en stock comme une réception
-- (mouvement « receipt » journalisé, note « Stock initial »). Tout est fait dans une transaction : si une ligne est
-- refusée, ni l'article ni ses variantes ne sont créés.
-- Droits : catalog.manage ; une quantité supérieure à 0 demande aussi stock.manage.

-- Référence lisible et unique : SLUG-TAILLE-COULEUR (même règle que create_size_variants).
create or replace function private.variant_sku(p_slug text, p_size text, p_color text)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_sku text := upper(left(regexp_replace(p_slug, '[^a-zA-Z0-9]+', '', 'g'), 16))
    || coalesce('-' || nullif(upper(regexp_replace(p_size, '[^a-zA-Z0-9]+', '', 'g')), ''), '')
    || coalesce('-' || nullif(upper(left(regexp_replace(p_color, '[^a-zA-Z0-9]+', '', 'g'), 6)), ''), '');
begin
  if v_sku = upper(left(regexp_replace(p_slug, '[^a-zA-Z0-9]+', '', 'g'), 16)) then
    v_sku := v_sku || '-U';
  end if;
  while exists (select 1 from public.product_variants where sku = v_sku) loop
    v_sku := v_sku || '-' || upper(substr(md5(random()::text), 1, 3));
  end loop;
  return v_sku;
end;
$$;
revoke all on function private.variant_sku(text, text, text) from public, anon, authenticated;

-- Ajoute des variantes { size, color_name, color_hex, quantity } ; ignore les combinaisons déjà présentes.
create or replace function private.add_variants_with_stock(p_product_id uuid, p_variants jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_slug text;
  v_pos integer;
  v_item jsonb;
  v_size text;
  v_color text;
  v_hex text;
  v_qty integer;
  v_id uuid;
  v_added integer := 0;
  v_skipped integer := 0;
  v_units integer := 0;
begin
  if jsonb_typeof(p_variants) is distinct from 'array' or jsonb_array_length(p_variants) = 0 then
    raise exception 'Indiquez au moins une taille ou une couleur.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_variants) > 120 then
    raise exception 'Pas plus de 120 combinaisons taille × couleur à la fois.' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_array_elements(p_variants) e where coalesce((e ->> 'quantity')::integer, 0) > 0)
     and not private.has_permission('stock.manage') then
    raise exception 'La saisie du stock demande la permission « Stock ».' using errcode = '42501';
  end if;
  select slug into v_slug from public.products where id = p_product_id;
  if v_slug is null then raise exception 'Article introuvable.' using errcode = 'P0002'; end if;
  select coalesce(max(position), 0) into v_pos from public.product_variants where product_id = p_product_id;

  for v_item in select * from jsonb_array_elements(p_variants) loop
    v_size := nullif(upper(btrim(coalesce(v_item ->> 'size', ''))), '');
    v_color := nullif(btrim(coalesce(v_item ->> 'color_name', '')), '');
    v_hex := nullif(upper(btrim(coalesce(v_item ->> 'color_hex', ''))), '');
    v_qty := coalesce((v_item ->> 'quantity')::integer, 0);
    if v_qty < 0 or v_qty > 100000 then
      raise exception 'Quantité entre 0 et 100 000.' using errcode = '22023';
    end if;
    if v_hex is not null and v_hex !~ '^#[0-9A-F]{6}$' then
      raise exception 'Couleur « % » : code au format #RRGGBB.', coalesce(v_color, v_hex) using errcode = '22023';
    end if;
    if exists (select 1 from public.product_variants
               where product_id = p_product_id and archived_at is null
                 and upper(coalesce(size, '')) = coalesce(v_size, '')
                 and lower(coalesce(color_name, '')) = lower(coalesce(v_color, ''))) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    v_pos := v_pos + 1;
    insert into public.product_variants (product_id, sku, size, color_name, color_hex, position)
    values (p_product_id, private.variant_sku(v_slug, v_size, v_color), v_size, v_color, v_hex, v_pos)
    returning id into v_id;
    v_added := v_added + 1;
    if v_qty > 0 then
      perform private.stock_apply(v_id, 'receipt', v_qty, 0, 'Stock initial', null);
      v_units := v_units + v_qty;
    end if;
  end loop;
  return jsonb_build_object('added', v_added, 'skipped', v_skipped, 'units', v_units);
end;
$$;
revoke all on function private.add_variants_with_stock(uuid, jsonb) from public, anon, authenticated;

-- Nouvel article (brouillon) avec ses variantes et son stock initial.
create or replace function public.create_product_with_variants(p_product jsonb, p_variants jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_result jsonb;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  insert into public.products (category_id, slug, name, description, product_kind, position, price_fcfa,
                               promo_price_fcfa, promo_starts_at, promo_ends_at, status)
  values (nullif(p_product ->> 'category_id', '')::uuid,
          p_product ->> 'slug',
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
  v_result := private.add_variants_with_stock(v_id, p_variants);
  return v_result || jsonb_build_object('id', v_id);
end;
$$;
revoke all on function public.create_product_with_variants(jsonb, jsonb) from public, anon;
grant execute on function public.create_product_with_variants(jsonb, jsonb) to authenticated;

-- Article existant : ajouter d'autres tailles × couleurs (bouton « Ajouter tailles et couleurs »).
create or replace function public.add_variants(p_product_id uuid, p_variants jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.add_variants_with_stock(p_product_id, p_variants);
end;
$$;
revoke all on function public.add_variants(uuid, jsonb) from public, anon;
grant execute on function public.add_variants(uuid, jsonb) to authenticated;
