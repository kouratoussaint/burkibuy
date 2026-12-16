-- Variantes de taille en une fois (16/12/2026) : S à XXXXL, éventuellement pour une couleur. Les tailles déjà
-- présentes (même taille, même couleur) sont ignorées ; références (SKU) générées depuis le slug de l'article.
create or replace function public.create_size_variants(p_product_id uuid, p_sizes text[],
                                                       p_color_name text default null, p_color_hex text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_slug text;
  v_size text;
  v_color text := nullif(btrim(coalesce(p_color_name, '')), '');
  v_pos integer;
  v_sku text;
  v_added integer := 0;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select upper(left(regexp_replace(slug, '[^a-zA-Z0-9]+', '', 'g'), 16)) into v_slug
  from public.products where id = p_product_id;
  if v_slug is null then raise exception 'Article introuvable.' using errcode = 'P0002'; end if;
  if coalesce(array_length(p_sizes, 1), 0) = 0 or array_length(p_sizes, 1) > 12 then
    raise exception 'Choisissez de 1 à 12 tailles.' using errcode = '22023';
  end if;
  select coalesce(max(position), 0) into v_pos from public.product_variants where product_id = p_product_id;
  foreach v_size in array p_sizes loop
    v_size := upper(btrim(v_size));
    continue when v_size = '' or exists (
      select 1 from public.product_variants
      where product_id = p_product_id and archived_at is null and upper(coalesce(size, '')) = v_size
        and coalesce(lower(color_name), '') = coalesce(lower(v_color), ''));
    v_sku := v_slug || '-' || v_size || coalesce('-' || upper(left(regexp_replace(v_color, '[^a-zA-Z0-9]+', '', 'g'), 6)), '');
    while exists (select 1 from public.product_variants where sku = v_sku) loop
      v_sku := v_sku || '-' || upper(substr(md5(random()::text), 1, 3));
    end loop;
    v_pos := v_pos + 1;
    insert into public.product_variants (product_id, sku, size, color_name, color_hex, position)
    values (p_product_id, v_sku, v_size, v_color, upper(p_color_hex), v_pos);
    v_added := v_added + 1;
  end loop;
  return v_added;
end;
$$;
revoke all on function public.create_size_variants(uuid, text[], text, text) from public, anon;
grant execute on function public.create_size_variants(uuid, text[], text, text) to authenticated;
