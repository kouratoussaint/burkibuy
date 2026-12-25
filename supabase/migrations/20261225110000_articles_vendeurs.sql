-- =============================================================================
-- Lot V1-B : droits des vendeurs sur leurs articles, leur stock et leurs photos (B5, B6, B15, B21 ; 25/12/2026).
--  * Le propriétaire d'une boutique crée, modifie, publie (sans vérification), archive ses articles ; il tient son
--    stock et ses photos. Il ne voit ni ne touche ceux d'une autre boutique.
--  * L'équipe BurkiBuy gère les articles de BurkiBuy. Elle ne modifie ceux des vendeurs que si le réglage le permet ;
--    elle peut toujours les retirer (V1-A).
--  * Options réglables : mots refusés, nombre d'articles et de photos, intervention de l'équipe.
-- Les fonctions existantes gardent leurs règles : seul le contrôle des droits change.
-- =============================================================================
insert into private.setting_specs (key, kind, is_public, label) values
  ('marketplace.blocked_words', 'string_list', false, 'Mots refusés dans un article'),
  ('marketplace.max_products', 'integer', true, 'Articles par boutique (0 = sans limite)'),
  ('marketplace.max_photos', 'integer', true, 'Photos par article d''un vendeur'),
  ('marketplace.staff_edits_products', 'boolean', false, 'L''équipe BurkiBuy peut modifier les articles des vendeurs')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('marketplace.blocked_words', '[]', false),
  ('marketplace.max_products', '0', true),
  ('marketplace.max_photos', '10', true),
  ('marketplace.staff_edits_products', 'false', false)
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 1. Qui peut quoi
-- -----------------------------------------------------------------------------
create or replace function private.my_shop_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select s.id from public.shops s join public.profiles me on me.id = s.owner_id and me.status = 'active'
  where s.owner_id = (select auth.uid()) and s.status <> 'closed';
$$;
create or replace function private.my_product_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$ select p.id from public.products p where p.shop_id in (select private.my_shop_ids()) $$;
create or replace function private.owns_product(p_product_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select exists (select 1 from public.products p where p.id = p_product_id and private.owns_shop(p.shop_id)) $$;
create or replace function private.staff_edits_shop(p_shop_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_shop_id = '00000000-0000-4000-8000-000000000001'::uuid or private.setting_on('marketplace.staff_edits_products');
$$;
create or replace function private.can_edit_product(p_product_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case when p.id is null then private.has_permission('catalog.manage')
              else (private.has_permission('catalog.manage') and private.staff_edits_shop(p.shop_id)) or private.owns_shop(p.shop_id) end
  from (select 1) one left join public.products p on p.id = p_product_id;
$$;
create or replace function private.can_manage_stock(p_product_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.products p where p.id = p_product_id
    and ((private.has_permission('stock.manage') and private.staff_edits_shop(p.shop_id)) or private.owns_shop(p.shop_id)));
$$;
do $$
declare
  f text;
begin
  foreach f in array array['my_shop_ids()', 'my_product_ids()', 'owns_product(uuid)', 'staff_edits_shop(uuid)',
                           'can_edit_product(uuid)', 'can_manage_stock(uuid)'] loop
    execute 'revoke all on function private.' || f || ' from public, anon';
    execute 'grant execute on function private.' || f || ' to authenticated';
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. RLS : lecture par le vendeur, écriture directe de l'équipe limitée à ses boutiques
-- -----------------------------------------------------------------------------
create policy "products: lecture par son vendeur" on public.products
  for select to authenticated using (shop_id in (select private.my_shop_ids()));
create policy "variants: lecture par son vendeur" on public.product_variants
  for select to authenticated using (product_id in (select private.my_product_ids()));
create policy "product_stock: lecture par son vendeur" on public.product_stock
  for select to authenticated using (product_id in (select private.my_product_ids()));

alter policy "products: création catalog.manage" on public.products
  with check ((select private.has_permission('catalog.manage')) and private.staff_edits_shop(shop_id));
alter policy "products: modification catalog.manage" on public.products
  using ((select private.has_permission('catalog.manage')) and private.staff_edits_shop(shop_id))
  with check ((select private.has_permission('catalog.manage')) and private.staff_edits_shop(shop_id));
alter policy "products: suppression des brouillons catalog.manage" on public.products
  using (status = 'draft' and (select private.has_permission('catalog.manage')) and private.staff_edits_shop(shop_id));
alter policy "variants: écriture catalog.manage" on public.product_variants
  using ((select private.has_permission('catalog.manage')) and private.can_edit_product(product_id))
  with check ((select private.has_permission('catalog.manage')) and private.can_edit_product(product_id));
alter policy "media: écriture catalog.manage" on public.product_media
  using ((select private.has_permission('catalog.manage')) and private.can_edit_product(product_id))
  with check ((select private.has_permission('catalog.manage')) and private.can_edit_product(product_id));

-- Photos : le vendeur les dépose et les range lui-même ; il n'ajoute pas de modèle 3D.
create policy "media: écriture par son vendeur" on public.product_media
  for all to authenticated
  using (product_id in (select private.my_product_ids()))
  with check (product_id in (select private.my_product_ids()) and kind = 'photo');
create policy "catalog-public: photos de ses articles" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'catalog-public' and (storage.foldername(name))[1] = 'products'
              and name ~* '\.(jpe?g|png|webp)$'
              and private.shop_of_path((storage.foldername(name))[2]) in (select private.my_product_ids()));
create policy "catalog-public: lecture de ses photos" on storage.objects
  for select to authenticated
  using (bucket_id = 'catalog-public' and (storage.foldername(name))[1] = 'products'
         and private.shop_of_path((storage.foldername(name))[2]) in (select private.my_product_ids()));
create policy "catalog-public: retrait de ses photos" on storage.objects
  for delete to authenticated
  using (bucket_id = 'catalog-public' and (storage.foldername(name))[1] = 'products'
         and private.shop_of_path((storage.foldername(name))[2]) in (select private.my_product_ids()));

-- -----------------------------------------------------------------------------
-- 3. Limites réglables et mots refusés
-- -----------------------------------------------------------------------------
create or replace function private.blocked_word_in(p_text text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select w.word
  from public.app_settings s
  cross join lateral jsonb_array_elements_text(case when jsonb_typeof(s.value) = 'array' then s.value else '[]' end) w(word)
  where s.key = 'marketplace.blocked_words' and private.fold_text(w.word) <> ''
    and strpos(' ' || private.fold_text(p_text) || ' ', ' ' || private.fold_text(w.word) || ' ') > 0
  limit 1;
$$;
revoke all on function private.blocked_word_in(text) from public, anon, authenticated;

create or replace function private.products_market_limits()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_max integer;
  v_word text;
begin
  if tg_op = 'INSERT' and new.shop_id <> '00000000-0000-4000-8000-000000000001'::uuid then
    v_max := private.setting_int('marketplace.max_products', 0);
    if v_max > 0 and (select count(*) from public.products where shop_id = new.shop_id and status <> 'archived') >= v_max then
      raise exception 'Votre boutique a atteint % articles, le maximum. Archivez-en un pour en ajouter.', v_max using errcode = '22023';
    end if;
  end if;
  if new.status = 'published' then
    v_word := private.blocked_word_in(concat_ws(' ', new.name, new.description));
    if v_word is not null then
      raise exception 'Le mot « % » n''est pas accepté : cet article ne peut pas être mis en vente.', v_word using errcode = '22023';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.products_market_limits() from public, anon, authenticated;
create trigger products_market_limits before insert or update of status, name, description on public.products
  for each row execute function private.products_market_limits();

create or replace function private.media_market_limits()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_max integer := greatest(private.setting_int('marketplace.max_photos', 10), 1);
begin
  if private.owns_product(new.product_id)
     and (select count(*) from public.product_media where product_id = new.product_id and kind = 'photo') >= v_max then
    raise exception 'Au plus % photos par article.', v_max using errcode = '22023';
  end if;
  return new;
end;
$$;
revoke all on function private.media_market_limits() from public, anon, authenticated;
create trigger product_media_market_limits before insert on public.product_media
  for each row execute function private.media_market_limits();

-- -----------------------------------------------------------------------------
-- 4. Publier, modifier, supprimer, lister ses articles
-- -----------------------------------------------------------------------------
create or replace function private.new_product_slug(p_name text)
returns text
language sql
volatile
set search_path = ''
as $$
  select coalesce(nullif(btrim(left(replace(private.fold_text(p_name), ' ', '-'), 60), '-'), ''), 'article')
         || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8);
$$;
revoke all on function private.new_product_slug(text) from public, anon, authenticated;

create or replace function private.publish_product(p_product_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.products p where p.id = p_product_id
                 and (p.price_fcfa is not null or exists (select 1 from public.product_variants v
                      where v.product_id = p.id and v.archived_at is null and v.price_fcfa is not null))) then
    raise exception 'Indiquez un prix pour mettre l''article en vente.' using errcode = '22023';
  end if;
  update public.products set status = 'published' where id = p_product_id;
end;
$$;
revoke all on function private.publish_product(uuid) from public, anon, authenticated;

-- Champs absents de p_changes : inchangés. « status » : published, draft ou archived.
create or replace function public.save_shop_product(p_product_id uuid, p_changes jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.products;
  v_status text := p_changes ->> 'status';
begin
  if not private.can_edit_product(p_product_id) then
    raise exception 'Cet article n''est pas à vous.' using errcode = '42501';
  end if;
  if p_changes is null or jsonb_typeof(p_changes) <> 'object'
     or exists (select 1 from jsonb_object_keys(p_changes) k
                where k not in ('name', 'description', 'category_id', 'price_fcfa', 'promo_price_fcfa', 'promo_starts_at',
                                'promo_ends_at', 'status')) then
    raise exception 'Modification inconnue.' using errcode = '22023';
  end if;
  if p_changes ? 'status' and (v_status is null or v_status not in ('published', 'draft', 'archived')) then
    raise exception 'État inconnu.' using errcode = '22023';
  end if;
  select * into p from public.products where id = p_product_id for update;
  if not found then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  if p_changes ? 'name' and char_length(btrim(coalesce(p_changes ->> 'name', ''))) not between 1 and 120 then
    raise exception 'Le nom doit avoir entre 1 et 120 caractères.' using errcode = '22023';
  end if;
  if p_changes ? 'category_id' and p_changes ->> 'category_id' is not null
     and not exists (select 1 from public.categories where id = (p_changes ->> 'category_id')::uuid and status = 'published') then
    raise exception 'Catégorie introuvable.' using errcode = 'P0002';
  end if;
  update public.products set
    name = case when p_changes ? 'name' then btrim(p_changes ->> 'name') else p.name end,
    description = case when p_changes ? 'description' then nullif(btrim(p_changes ->> 'description'), '') else p.description end,
    category_id = case when p_changes ? 'category_id' then (p_changes ->> 'category_id')::uuid else p.category_id end,
    price_fcfa = case when p_changes ? 'price_fcfa' then (p_changes ->> 'price_fcfa')::integer else p.price_fcfa end,
    promo_price_fcfa = case when p_changes ? 'promo_price_fcfa' then (p_changes ->> 'promo_price_fcfa')::integer else p.promo_price_fcfa end,
    promo_starts_at = case when p_changes ? 'promo_starts_at' then (p_changes ->> 'promo_starts_at')::timestamptz else p.promo_starts_at end,
    promo_ends_at = case when p_changes ? 'promo_ends_at' then (p_changes ->> 'promo_ends_at')::timestamptz else p.promo_ends_at end,
    status = case when v_status in ('draft', 'archived') then v_status::public.publication_status else p.status end,
    hidden_by_shop = case when p_changes ? 'status' then false else p.hidden_by_shop end
  where id = p_product_id;
  if coalesce(v_status, p.status::text) = 'published' then
    perform private.publish_product(p_product_id);
  end if;
end;
$$;

-- Seul un brouillon jamais mis en vente se supprime ; les autres s'archivent (les commandes y font référence).
create or replace function public.delete_shop_product(p_product_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.can_edit_product(p_product_id) then
    raise exception 'Cet article n''est pas à vous.' using errcode = '42501';
  end if;
  insert into private.pending_file_erasure (bucket, path)
  select 'catalog-public', m.path from public.product_media m join public.products p on p.id = m.product_id
  where p.id = p_product_id and p.status = 'draft' and p.published_at is null
  on conflict do nothing;
  delete from public.products where id = p_product_id and status = 'draft' and published_at is null;
  if not found then
    raise exception 'Cet article a déjà été en vente : archivez-le.' using errcode = '22023';
  end if;
end;
$$;

create or replace function public.my_shop_products(p_filter text default 'all', p_search text default null, p_limit integer default 50,
                                                   p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_shop uuid := (select s.id from public.shops s where s.owner_id = auth.uid() and s.status <> 'closed');
  v_search text := nullif(private.fold_text(p_search), '');
begin
  if v_shop is null or not private.owns_shop(v_shop) then
    raise exception 'Vous n''avez pas de boutique.' using errcode = '42501';
  end if;
  if p_filter is null or p_filter not in ('all', 'published', 'draft', 'archived', 'withdrawn', 'low_stock') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return (
    with rows as (
      select p.id, p.name, p.price_fcfa, p.promo_price_fcfa, p.promo_starts_at, p.promo_ends_at, p.category_id, p.withdrawn_reason,
             p.updated_at, p.hidden_by_shop, private.product_thumb(p.id) as thumb_path,
             case when p.withdrawn_at is not null then 'withdrawn' else p.status::text end as state,
             coalesce(k.on_hand, 0) - coalesce(k.reserved, 0) as available,
             p.status <> 'archived' and coalesce(k.on_hand, 0) - coalesce(k.reserved, 0) <= coalesce(k.reorder_threshold, 0) as low_stock
      from public.products p left join public.product_stock k on k.product_id = p.id
      where p.shop_id = v_shop)
    select jsonb_build_object(
      'counts', (select jsonb_build_object('all', count(*) filter (where state <> 'archived'), 'published', count(*) filter (where state = 'published'),
                   'draft', count(*) filter (where state = 'draft'), 'archived', count(*) filter (where state = 'archived'),
                   'withdrawn', count(*) filter (where state = 'withdrawn'), 'low_stock', count(*) filter (where low_stock)) from rows),
      'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
        select * from rows r
        where case p_filter when 'all' then r.state <> 'archived' when 'low_stock' then r.low_stock else r.state = p_filter end
          and (v_search is null or strpos(private.fold_text(r.name), v_search) > 0)
        order by (r.state = 'withdrawn') desc, r.updated_at desc, r.id
        limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x)));
end;
$$;

-- -----------------------------------------------------------------------------
-- 5. Fonctions existantes : contrôle des droits étendu au vendeur, limité pour l'équipe
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_delete_media(p_product_id uuid, p_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_paths text[];
begin
  if not private.can_edit_product(p_product_id) then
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
$function$;

CREATE OR REPLACE FUNCTION public.admin_reorder_media(p_product_id uuid, p_ids uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.can_edit_product(p_product_id) then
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
$function$;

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

  perform private.stock_lock(p_product_id);
  return private.product_options_json(p_product_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_media_color(p_media_id uuid, p_color text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_product uuid;
  v_variant uuid;
begin
  select product_id into v_product from public.product_media where id = p_media_id;
  if not private.can_edit_product(v_product) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_product is null then
    raise exception 'Photo introuvable.' using errcode = 'P0002';
  end if;
  if nullif(btrim(coalesce(p_color, '')), '') is not null then
    select id into v_variant from public.product_variants
     where product_id = v_product and archived_at is null and lower(color_name) = lower(btrim(p_color))
     order by position limit 1;
    if v_variant is null then
      raise exception 'Couleur « % » absente de l''article.', p_color using errcode = '22023';
    end if;
  end if;
  update public.product_media set variant_id = v_variant where id = p_media_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.product_options(p_product_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not (private.has_permission('catalog.manage') or private.has_permission('stock.read')
          or private.owns_product(p_product_id)) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.products where id = p_product_id) then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  return private.product_options_json(p_product_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_set_threshold(p_product_id uuid, p_threshold integer)
 RETURNS product_stock
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_product uuid := private.product_of(p_product_id);
  v_row public.product_stock;
begin
  if not (private.has_permission('stock.manage') and v_product is null) and not private.can_manage_stock(v_product) then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if p_threshold is null or p_threshold < 0 or p_threshold > 100000 then
    raise exception 'Indiquez un seuil d''alerte de 0 ou plus.' using errcode = '22023';
  end if;
  if v_product is null then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  perform private.stock_lock(v_product);
  update public.product_stock set reorder_threshold = p_threshold where product_id = v_product returning * into v_row;
  return v_row;
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_count(p_product_id uuid, p_counted integer, p_note text DEFAULT NULL::text)
 RETURNS product_stock
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_product uuid := private.product_of(p_product_id);
  v_row public.product_stock;
begin
  if not (private.has_permission('stock.manage') and v_product is null) and not private.can_manage_stock(v_product) then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if p_counted is null or p_counted < 0 or p_counted > 1000000 then
    raise exception 'Indiquez la quantité comptée (0 ou plus).' using errcode = '22023';
  end if;
  if v_product is null then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  v_row := private.stock_lock(v_product);
  return private.stock_apply(v_product, 'adjustment', p_counted - v_row.on_hand, 0, p_note, null);
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_receive(p_product_id uuid, p_quantity integer, p_note text DEFAULT NULL::text, p_supplier_id uuid DEFAULT NULL::uuid, p_unit_cost integer DEFAULT NULL::integer, p_invoice_ref text DEFAULT NULL::text, p_invoice_path text DEFAULT NULL::text)
 RETURNS product_stock
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_product uuid := private.product_of(p_product_id);
  v_before integer;
  v_old integer;
  v_new integer;
  v_row public.product_stock;
begin
  if not (private.has_permission('stock.manage') and v_product is null) and not private.can_manage_stock(v_product) then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if p_quantity is null or p_quantity <= 0 or p_quantity > 100000 then
    raise exception 'Indiquez une quantité reçue entre 1 et 100 000.' using errcode = '22023';
  end if;
  if p_unit_cost is not null then
    if not private.has_permission('stats.finance') then
      raise exception 'Le coût d''achat demande la permission « Statistiques financières ».' using errcode = '42501';
    end if;
    if p_unit_cost < 0 or p_unit_cost > 100000000 then
      raise exception 'Coût unitaire invalide.' using errcode = '22023';
    end if;
  end if;
  if (p_supplier_id is not null or p_invoice_ref is not null or p_invoice_path is not null)
     and not private.has_permission('stock.manage') then
    raise exception 'Les fournisseurs et factures sont réservés à l''équipe de BurkiBuy.' using errcode = '42501';
  end if;
  if p_supplier_id is not null and not exists (select 1 from public.suppliers where id = p_supplier_id) then
    raise exception 'Fournisseur introuvable.' using errcode = 'P0002';
  end if;
  if p_invoice_path is not null and p_invoice_path !~ '^invoices/[A-Za-z0-9._-]+$' then
    raise exception 'Photo de facture invalide.' using errcode = '22023';
  end if;
  v_before := greatest(0, (private.stock_lock(v_product)).on_hand);
  v_old := (select cost_fcfa from public.product_costs where product_id = v_product);
  v_row := private.stock_apply(v_product, 'receipt', p_quantity, 0,
             coalesce(nullif(btrim(p_note), ''),
                      'Réception' || coalesce(' · ' || (select name from public.suppliers where id = p_supplier_id), '')), null);
  if p_unit_cost is not null then
    v_new := case when v_old is null or v_before = 0 then p_unit_cost
                  else round((v_before::numeric * v_old + p_quantity::numeric * p_unit_cost) / (v_before + p_quantity))::integer end;
    insert into public.product_costs (product_id, cost_fcfa) values (v_product, v_new)
    on conflict (product_id) do update set cost_fcfa = excluded.cost_fcfa, updated_at = now(), updated_by = auth.uid();
    perform private.fill_unknown_costs(v_product);
  end if;
  insert into public.stock_receipts (product_id, supplier_id, quantity, unit_cost_fcfa, cost_before, cost_after,
                                     invoice_ref, invoice_path, note)
  values (v_product, p_supplier_id, p_quantity, p_unit_cost, v_old, coalesce(v_new, v_old),
          nullif(btrim(p_invoice_ref), ''), p_invoice_path, nullif(btrim(p_note), ''));
  return v_row;
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_apply_many(p_items jsonb, p_note text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_item jsonb;
  v_count integer := 0;
  v_mode text;
  v_qty integer;
  v_product uuid;
begin
  -- Chaque article est contrôlé par stock_receive et stock_count ; refus d'emblée sans aucun droit sur le stock.
  if not (private.has_permission('stock.manage') or exists (select private.my_shop_ids())) then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Aucun article à régler.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_items) > 200 then
    raise exception 'Trop d''articles en une fois (200 au plus).' using errcode = '22023';
  end if;
  for v_item in select * from jsonb_array_elements(p_items) loop
    v_product := private.product_of(coalesce(v_item ->> 'product_id', v_item ->> 'variant_id')::uuid);
    v_mode := v_item ->> 'mode';
    v_qty := (v_item ->> 'quantity')::integer;
    if v_product is null then
      raise exception 'Article introuvable.' using errcode = 'P0002';
    end if;
    if v_mode = 'add' then
      if v_qty <> 0 then
        perform public.stock_receive(v_product, v_qty, coalesce(p_note, 'Réception'));
        v_count := v_count + 1;
      end if;
    elsif v_mode = 'set' then
      if v_qty is distinct from (select on_hand from public.product_stock where product_id = v_product) then
        perform public.stock_count(v_product, v_qty, coalesce(p_note, 'Inventaire'));
        v_count := v_count + 1;
      end if;
    else
      raise exception 'Mode inconnu : %.', v_mode using errcode = '22023';
    end if;
  end loop;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_history(p_product_id uuid, p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, kind stock_movement_kind, quantity integer, on_hand_after integer, reserved_after integer, note text, order_id uuid, order_number text, variant_label text, actor_name text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not (private.has_permission('stock.read') or private.owns_product(private.product_of(p_product_id))) then
    raise exception 'Permission stock.read requise.' using errcode = '42501';
  end if;
  return query
  select m.id, m.kind, m.quantity, m.on_hand_after, m.reserved_after, m.note, m.order_id, o.number,
         nullif(concat_ws(' · ', v.color_name, v.size), ''),
         nullif(btrim(concat_ws(' ', pr.last_name, pr.first_name)), '') as actor_name,
         m.created_at
  from public.stock_movements m
  left join public.orders o on o.id = m.order_id
  left join public.product_variants v on v.id = m.variant_id
  left join public.profiles pr on pr.id = m.actor_id
  where m.product_id = private.product_of(p_product_id)
  order by m.created_at desc, m.id
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$function$;

drop function public.stock_overview(text, boolean);
CREATE OR REPLACE FUNCTION public.stock_overview(p_search text DEFAULT NULL::text, p_alert_only boolean DEFAULT false, p_shop_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(product_id uuid, product_name text, status text, thumb_path text, colors integer, sizes integer, on_hand integer, reserved integer, available integer, reorder_threshold integer, alert text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  -- Sans boutique précisée : le stock de BurkiBuy.
  v_shop uuid := coalesce(p_shop_id, '00000000-0000-4000-8000-000000000001');
begin
  if not (private.has_permission('stock.read') or private.owns_shop(v_shop)) then
    raise exception 'Permission stock.read requise.' using errcode = '42501';
  end if;
  return query
  with rows as (
    select p.id, p.name, p.status::text as status, private.product_thumb(p.id) as thumb,
           (select count(distinct lower(v.color_name)) from public.product_variants v
            where v.product_id = p.id and v.archived_at is null and v.color_name is not null)::integer as colors,
           (select count(distinct upper(v.size)) from public.product_variants v
            where v.product_id = p.id and v.archived_at is null and v.size is not null)::integer as sizes,
           coalesce(s.on_hand, 0) as on_hand,
           coalesce(s.reserved, 0) as reserved,
           coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) as available,
           coalesce(s.reorder_threshold, 0) as reorder_threshold
    from public.products p
    left join public.product_stock s on s.product_id = p.id
    where p.status <> 'archived' and p.shop_id = v_shop
      and (p_search is null or btrim(p_search) = '' or p.name ilike '%' || btrim(p_search) || '%')
  )
  select r.id, r.name, r.status, r.thumb, r.colors, r.sizes, r.on_hand, r.reserved, r.available, r.reorder_threshold,
         case
           when r.available < 0 then 'shortage'
           when r.available = 0 then 'out'
           when r.available <= r.reorder_threshold then 'reorder'
           else 'ok'
         end
  from rows r
  where not p_alert_only or r.available <= r.reorder_threshold
  order by
    case when r.available < 0 then 0 when r.available = 0 then 1 when r.available <= r.reorder_threshold then 2 else 3 end,
    r.name;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_create_promotion(p_name text, p_kind text, p_value integer, p_product_ids uuid[] DEFAULT NULL::uuid[], p_category_id uuid DEFAULT NULL::uuid, p_starts_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ids uuid[];
  v_promo public.promotions;
  v_skipped integer;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_kind not in ('percent', 'amount') or p_value is null or p_value <= 0 or (p_kind = 'percent' and p_value > 90) then
    raise exception 'Réduction invalide : pourcentage de 1 à 90, ou montant positif.' using errcode = '22023';
  end if;
  if p_ends_at is not null and p_ends_at <= coalesce(p_starts_at, now()) then
    raise exception 'La fin de la promotion doit suivre son début.' using errcode = '22023';
  end if;
  select coalesce(array_agg(p.id), '{}') into v_ids from public.products p
  where p.status <> 'archived' and p.price_fcfa is not null
    and private.staff_edits_shop(p.shop_id)
    and (p.id = any(coalesce(p_product_ids, '{}')) or (p_category_id is not null and p.category_id = p_category_id));
  if cardinality(v_ids) = 0 then
    raise exception 'Choisissez au moins un article avec un prix (ou une catégorie qui en contient).' using errcode = '22023';
  end if;
  -- Un montant supérieur ou égal au prix ne laisse pas de prix promotionnel valable : article ignoré.
  select count(*) into v_skipped from public.products p
  where p.id = any(v_ids) and private.promo_price(p.price_fcfa, p_kind, p_value) not between 1 and p.price_fcfa - 1;

  insert into public.promotions (name, kind, value, category_id, product_ids, starts_at, ends_at, created_by)
  values (btrim(p_name), p_kind, p_value, p_category_id, v_ids, p_starts_at, p_ends_at, auth.uid())
  returning * into v_promo;

  update public.products p
     set promo_price_fcfa = private.promo_price(p.price_fcfa, p_kind, p_value),
         promo_starts_at = p_starts_at, promo_ends_at = p_ends_at
   where p.id = any(v_ids)
     and private.promo_price(p.price_fcfa, p_kind, p_value) between 1 and p.price_fcfa - 1;
  -- Prix propre par taille : sa promotion suit la même règle.
  update public.product_variants v
     set promo_price_fcfa = case when private.promo_price(v.price_fcfa, p_kind, p_value) between 1 and v.price_fcfa - 1
                                 then private.promo_price(v.price_fcfa, p_kind, p_value) end
   where v.product_id = any(v_ids) and v.price_fcfa is not null;

  return jsonb_build_object('id', v_promo.id, 'products', cardinality(v_ids) - v_skipped, 'skipped', v_skipped);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_bulk_products(p_ids uuid[], p_action text, p_category_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_done integer := 0;
  v_skipped text[] := '{}';
  r public.products;
  v_new uuid;
  v_slug text;
  v_n integer;
begin
  if not private.has_permission('catalog.manage') and not exists (select private.my_shop_ids()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_ids is null or cardinality(p_ids) = 0 then
    raise exception 'Sélectionnez au moins un article.' using errcode = '22023';
  end if;
  if cardinality(p_ids) > 200 then
    raise exception 'Au plus 200 articles à la fois.' using errcode = '22023';
  end if;
  if exists (select 1 from public.products p where p.id = any(p_ids) and not private.can_edit_product(p.id)) then
    raise exception 'Un article choisi n''est pas à vous.' using errcode = '42501';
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
        if r.withdrawn_at is not null then
          v_skipped := v_skipped || r.name;
        elsif r.price_fcfa is null and not exists (select 1 from public.product_variants v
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
        -- Un article retiré par BurkiBuy ne se recopie pas.
        if r.withdrawn_at is not null then
          v_skipped := v_skipped || r.name;
          continue;
        end if;
        v_n := 1;
        loop
          v_slug := left(r.slug, 70) || '-copie' || case when v_n > 1 then '-' || v_n else '' end;
          exit when not exists (select 1 from public.products where slug = v_slug);
          v_n := v_n + 1;
        end loop;
        insert into public.products (category_id, slug, name, description, product_kind, position, status, price_fcfa,
                                     promo_price_fcfa, promo_starts_at, promo_ends_at, is_test, shop_id)
        values (r.category_id, v_slug, left('Copie de ' || r.name, 120), r.description, r.product_kind, r.position,
                'draft', r.price_fcfa, r.promo_price_fcfa, r.promo_starts_at, r.promo_ends_at, r.is_test, r.shop_id)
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
  if v_slug is null then
    v_slug := private.new_product_slug(p_product ->> 'name');
  end if;
  insert into public.products (shop_id, category_id, slug, name, description, product_kind, position, price_fcfa,
                               promo_price_fcfa, promo_starts_at, promo_ends_at, status)
  values (v_shop, nullif(p_product ->> 'category_id', '')::uuid,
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
  perform public.set_product_options(v_id, p_colors, p_sizes, p_size_prices);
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

-- -----------------------------------------------------------------------------
-- 6. Droits d'appel
-- -----------------------------------------------------------------------------
revoke all on function public.save_shop_product(uuid, jsonb) from public, anon;
revoke all on function public.delete_shop_product(uuid) from public, anon;
revoke all on function public.my_shop_products(text, text, integer, integer) from public, anon;
revoke all on function public.stock_overview(text, boolean, uuid) from public, anon;
grant execute on function public.save_shop_product(uuid, jsonb), public.delete_shop_product(uuid),
  public.my_shop_products(text, text, integer, integer), public.stock_overview(text, boolean, uuid) to authenticated;
