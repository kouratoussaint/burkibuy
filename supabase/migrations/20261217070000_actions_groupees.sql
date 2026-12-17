-- Lot C6 (17/12/2026) : actions groupées sur les articles (publier, passer en brouillon, archiver, changer de
-- catégorie, dupliquer). Une seule fonction serveur, permission catalog.manage, chaque article journalisé par
-- l'audit des produits. Publier refuse les articles sans prix (non vendables, D20) : ils sont listés et ignorés.
-- Dupliquer crée un brouillon « Copie de … » avec les mêmes couleurs, tailles et prix (sans photos ni stock :
-- les photos restent celles de l'original, à reprendre sur la copie).

create or replace function public.admin_bulk_products(p_ids uuid[], p_action text, p_category_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_done integer := 0;
  v_skipped text[] := '{}';
  r public.products;
  v_new uuid;
  v_slug text;
  v_n integer;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_ids is null or cardinality(p_ids) = 0 then
    raise exception 'Sélectionnez au moins un article.' using errcode = '22023';
  end if;
  if cardinality(p_ids) > 200 then
    raise exception 'Au plus 200 articles à la fois.' using errcode = '22023';
  end if;
  if p_action not in ('publish', 'draft', 'archive', 'category', 'duplicate') then
    raise exception 'Action inconnue.' using errcode = '22023';
  end if;
  if p_action = 'category' and p_category_id is not null
     and not exists (select 1 from public.categories where id = p_category_id) then
    raise exception 'Catégorie introuvable.' using errcode = 'P0002';
  end if;

  for r in select * from public.products where id = any(p_ids) order by name for update loop
    case p_action
      when 'publish' then
        if r.price_fcfa is null and not exists (select 1 from public.product_variants v
                                                where v.product_id = r.id and v.price_fcfa is not null) then
          v_skipped := v_skipped || r.name;
        elsif r.status <> 'published' then
          update public.products set status = 'published' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'draft' then
        if r.status <> 'draft' then
          update public.products set status = 'draft' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'archive' then
        if r.status <> 'archived' then
          update public.products set status = 'archived' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'category' then
        if r.category_id is distinct from p_category_id then
          update public.products set category_id = p_category_id where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'duplicate' then
        v_n := 1;
        loop
          v_slug := left(r.slug, 70) || '-copie' || case when v_n > 1 then '-' || v_n else '' end;
          exit when not exists (select 1 from public.products where slug = v_slug);
          v_n := v_n + 1;
        end loop;
        insert into public.products (category_id, slug, name, description, product_kind, position, status, price_fcfa,
                                     promo_price_fcfa, promo_starts_at, promo_ends_at, is_test)
        values (r.category_id, v_slug, left('Copie de ' || r.name, 120), r.description, r.product_kind, r.position,
                'draft', r.price_fcfa, r.promo_price_fcfa, r.promo_starts_at, r.promo_ends_at, r.is_test)
        returning id into v_new;
        insert into public.product_variants (product_id, sku, size, color_name, color_hex, material, availability,
                                             position, price_fcfa, promo_price_fcfa)
        select v_new, v.sku || '-C' || upper(substr(replace(v_new::text, '-', ''), 1, 6)), v.size, v.color_name,
               v.color_hex, v.material, v.availability, v.position, v.price_fcfa, v.promo_price_fcfa
        from public.product_variants v
        where v.product_id = r.id and v.archived_at is null;
        v_done := v_done + 1;
    end case;
  end loop;
  return jsonb_build_object('done', v_done, 'skipped', to_jsonb(v_skipped));
end;
$$;
revoke all on function public.admin_bulk_products(uuid[], text, uuid) from public, anon;
grant execute on function public.admin_bulk_products(uuid[], text, uuid) to authenticated;
