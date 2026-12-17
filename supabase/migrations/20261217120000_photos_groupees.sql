-- Photos d'article (17/12/2026, demande : « sélectionner des images à supprimer en même temps » et « déplacer les
-- images par glisser-déposer ») : suppression groupée et nouvel ordre enregistrés en une seule opération serveur
-- (permission « Catalogue »). Les fichiers du stockage sont effacés ensuite par la console avec les chemins renvoyés.

-- Supprime plusieurs photos d'un même article ; renvoie les chemins des fichiers à effacer du stockage.
create or replace function public.admin_delete_media(p_product_id uuid, p_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_paths text[];
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if coalesce(cardinality(p_ids), 0) = 0 or cardinality(p_ids) > 200 then
    raise exception 'Choisissez de 1 à 200 photos.' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(p_ids) i
             where not exists (select 1 from public.product_media m where m.id = i and m.product_id = p_product_id)) then
    raise exception 'Une photo choisie n''existe plus ou n''appartient pas à cet article : rechargez la page.'
      using errcode = '22023';
  end if;
  with gone as (
    delete from public.product_media where product_id = p_product_id and id = any(p_ids) returning path
  )
  select array_agg(path) into v_paths from gone;
  -- Positions recalculées sans trou (la première photo reste la vignette).
  update public.product_media m set position = o.n
  from (select id, row_number() over (order by position, created_at, id) as n
        from public.product_media where product_id = p_product_id) o
  where m.id = o.id and m.position <> o.n;
  return jsonb_build_object('deleted', cardinality(v_paths), 'paths', to_jsonb(coalesce(v_paths, '{}')));
end;
$$;
revoke all on function public.admin_delete_media(uuid, uuid[]) from public, anon;
grant execute on function public.admin_delete_media(uuid, uuid[]) to authenticated;

-- Nouvel ordre de toutes les photos d'un article (la première sert de vignette dans la boutique).
create or replace function public.admin_reorder_media(p_product_id uuid, p_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if coalesce(cardinality(p_ids), 0) <> (select count(*) from public.product_media where product_id = p_product_id)
     or cardinality(p_ids) <> (select count(distinct x) from unnest(p_ids) x)
     or exists (select 1 from unnest(p_ids) i
                where not exists (select 1 from public.product_media m where m.id = i and m.product_id = p_product_id)) then
    raise exception 'Les photos de l''article ont changé : rechargez la page.' using errcode = '22023';
  end if;
  update public.product_media m set position = o.n
  from unnest(p_ids) with ordinality o(id, n)
  where m.id = o.id and m.position <> o.n;
end;
$$;
revoke all on function public.admin_reorder_media(uuid, uuid[]) from public, anon;
grant execute on function public.admin_reorder_media(uuid, uuid[]) to authenticated;
