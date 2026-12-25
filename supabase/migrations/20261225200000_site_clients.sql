-- =============================================================================
-- Site Web des clients (maquettes « place de marché » validées le 25/12/2026 à 17:48).
--  * Dix rayons de départ, ceux des maquettes ; la console les modifie comme les autres catégories.
--  * Marques : table et lien avec l'article. Rien n'est créé d'avance ; sans marque, le site n'en parle pas.
--  * Lecture publique par quelques fonctions qui renvoient des pages prêtes à afficher : le site ne télécharge
--    jamais tout le catalogue. Seuls les articles publics (en ligne, avec un prix, boutique ouverte) en sortent.
--  * Réglages du site dans Paramètres › Place de marché (B21).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Rayons de départ
-- -----------------------------------------------------------------------------
insert into public.categories (slug, name, position, status) values
  ('telephone-electronique', 'Téléphone et électronique', 1, 'published'),
  ('mode-accessoires', 'Mode et accessoires', 2, 'published'),
  ('beaute-sante', 'Beauté et santé', 3, 'published'),
  ('maison-electromenager', 'Maison et électroménager', 4, 'published'),
  ('alimentation-boisson', 'Alimentation et boisson', 5, 'published'),
  ('energie-solaire', 'Énergie solaire', 6, 'published'),
  ('bebe-jouets', 'Bébé et jouets', 7, 'published'),
  ('sport-loisirs', 'Sport et loisirs', 8, 'published'),
  ('auto-moto', 'Auto et moto', 9, 'published'),
  ('ecole-bureau', 'École et bureau', 10, 'published')
on conflict (slug) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Marques
-- -----------------------------------------------------------------------------
create table public.brands (
  id         uuid primary key default gen_random_uuid(),
  slug       text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  name       text not null check (char_length(btrim(name)) between 1 and 60),
  logo_path  text,
  status     public.publication_status not null default 'published',
  position   integer not null default 0,
  created_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index brands_name_idx on public.brands (lower(btrim(name)));
create index brands_created_by_idx on public.brands (created_by);
alter table public.products add column brand_id uuid references public.brands (id) on delete set null;
create index products_brand_idx on public.products (brand_id);

create trigger brands_updated_at before update on public.brands for each row execute function private.set_updated_at();
create trigger audit_brands after insert or update or delete on public.brands for each row execute function private.audit_row();

alter table public.brands enable row level security;
revoke all on public.brands from anon, authenticated;
grant select on public.brands to anon;
grant select, insert, update, delete on public.brands to authenticated;
create policy "brands: lecture publique des publiées" on public.brands for select to anon, authenticated using (status = 'published');
create policy "brands: lecture complète catalog.manage" on public.brands for select to authenticated
  using ((select private.has_permission('catalog.manage')));
create policy "brands: création catalog.manage" on public.brands for insert to authenticated
  with check ((select private.has_permission('catalog.manage')));
create policy "brands: modification catalog.manage" on public.brands for update to authenticated
  using ((select private.has_permission('catalog.manage'))) with check ((select private.has_permission('catalog.manage')));
create policy "brands: suppression catalog.manage" on public.brands for delete to authenticated
  using ((select private.has_permission('catalog.manage')));

-- -----------------------------------------------------------------------------
-- 3. Réglages du site
-- -----------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values
  ('site.sections', 'string_list', true, 'Sections de l''accueil du site'),
  ('site.hero_banners', 'integer', true, 'Bannières dans le grand cadre'),
  ('site.flash_days', 'integer', true, 'Vente flash : promotion qui finit dans (jours)'),
  ('site.budget_price', 'money', true, 'Raccourci « Moins de »'),
  ('site.rayon_blocks', 'integer', true, 'Rayons détaillés sur l''accueil'),
  ('site.page_size', 'integer', true, 'Articles par page'),
  ('site.android_app', 'boolean', true, 'Lien vers l''application Android')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('site.sections', '["shortcuts", "flash", "categories", "brands", "best", "banners", "blocks", "shops", "reco", "trending"]', true),
  ('site.hero_banners', '3', true),
  ('site.flash_days', '7', true),
  ('site.budget_price', '5000', true),
  ('site.rayon_blocks', '3', true),
  ('site.page_size', '20', true),
  ('site.android_app', 'false', true)
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 4. Articles du site : une ligne par article public vendable
-- -----------------------------------------------------------------------------
create type private.site_item as (
  id uuid, slug text, name text, words text, name_words text, category_id uuid, path uuid[], brand_id uuid, brand_slug text, brand_name text,
  shop_id uuid, shop_name text, shop_city text, verified boolean, pickup boolean, published_at timestamptz, pos integer,
  regular integer, price integer, on_promo boolean, varies boolean, starts_at timestamptz, ends_at timestamptz, flash boolean,
  available integer, in_stock boolean, variants integer, variant_id uuid, colors text[],
  rating numeric, reviews integer, sold integer, recent integer, lead_hours integer, today boolean, quick boolean
);

-- Catégorie et ses parentes, de la plus précise à la racine (6 niveaux au plus).
create function private.category_path(p_id uuid)
returns uuid[] language sql stable security definer set search_path = '' as $$
  with recursive t as (
    select c.id, c.parent_id, 1 as depth from public.categories c where c.id = p_id
    union all
    select c.id, c.parent_id, t.depth + 1 from t join public.categories c on c.id = t.parent_id where t.depth < 6
  )
  select coalesce(array_agg(id order by depth), '{}') from t;
$$;

-- p_ids et p_shops : seulement ces articles, seulement ces boutiques.
create function private.site_items(p_city text default null, p_ids uuid[] default null, p_shops uuid[] default null)
returns setof private.site_item language sql stable security definer set search_path = '' as $$
  -- « materialized » : réglages, boutiques et rayons lus une seule fois, et non une fois par article.
  with cfg as materialized (
    select private.setting_on('orders.limit_qty_to_stock') as by_stock, private.delivery_lead_hours(null) as usual_lead,
           make_interval(days => greatest(private.setting_int('site.flash_days', 7), 1)) as flash,
           private.setting_on('marketplace.pickup_enabled') as pickup,
           private.setting_on('orders.pickup_enabled') as own_pickup
  ),
  shop as materialized (
    select s.*, l.lead, ((now() + make_interval(hours => l.lead)) at time zone 'Africa/Ouagadougou')::date = (now() at time zone 'Africa/Ouagadougou')::date as today
    from public.shops s cross join lateral (select private.delivery_lead_hours(p_city, s.id) as lead) l where s.status = 'open'
  ),
  cat as materialized (select c.id, c.name, private.category_path(c.id) as path from public.categories c where c.status = 'published'),
  sales as (
    select i.product_id, sum(i.quantity)::integer as sold,
           coalesce(sum(i.quantity) filter (where o.created_at >= now() - interval '90 days'), 0)::integer as recent
    from public.order_items i join public.orders o on o.id = i.order_id
    where o.status <> 'cancelled' and i.product_id is not null group by i.product_id
  ),
  notes as (
    select r.product_id, round(avg(r.rating), 1) as rating, count(*)::integer as reviews
    from public.product_reviews r where r.status = 'visible' group by r.product_id
  )
  select p.id, p.slug, p.name,
         ' ' || private.fold_text(concat_ws(' ', p.name, b.name, cat.name, s.name, left(p.description, 2000))),
         ' ' || private.fold_text(concat_ws(' ', p.name, b.name)),
         p.category_id, coalesce(cat.path, '{}'), b.id, b.slug, b.name,
         s.id, s.name, s.city, s.verified_at is not null,
         case when s.is_platform then cfg.own_pickup else s.pickup_enabled and cfg.pickup end,
         p.published_at, p.position,
         v.regular, v.price, v.price < v.regular, v.varies,
         case when v.price < v.regular then p.promo_starts_at end, case when v.price < v.regular then p.promo_ends_at end,
         v.price < v.regular and p.promo_ends_at is not null and p.promo_ends_at <= now() + cfg.flash,
         coalesce(st.n, 0), v.n > 0 and (coalesce(st.n, 0) > 0 or not cfg.by_stock), v.n, v.only_one, v.colors,
         notes.rating, coalesce(notes.reviews, 0), coalesce(sales.sold, 0), coalesce(sales.recent, 0), s.lead,
         s.today,
         -- Livraison rapide : plus vite que le délai commun (vendeur de la même ville, délai propre à cette ville).
         s.lead < cfg.usual_lead
  from public.products p
  cross join cfg
  join shop s on s.id = p.shop_id
  left join cat on cat.id = p.category_id
  left join public.brands b on b.id = p.brand_id and b.status = 'published'
  left join lateral (select greatest(x.on_hand - x.reserved, 0) as n from public.product_stock x where x.product_id = p.id) st on true
  left join sales on sales.product_id = p.id
  left join notes on notes.product_id = p.id
  join lateral (
    select (array_agg(y.regular order by y.open desc, y.price, y.position))[1] as regular,
           (array_agg(y.price order by y.open desc, y.price, y.position))[1] as price,
           count(distinct y.price) filter (where y.open) > 1 as varies,
           (count(*) filter (where y.open))::integer as n,
           case when count(*) filter (where y.open) = 1 then (array_agg(y.id) filter (where y.open))[1] end as only_one,
           coalesce(array_agg(distinct private.fold_text(y.color_name)) filter (where y.color_name is not null and y.open), '{}') as colors
    from (
      select x.id, x.position, x.color_name, x.open, x.regular,
             case when x.promo < x.regular and (p.promo_starts_at is null or p.promo_starts_at <= now())
                       and (p.promo_ends_at is null or p.promo_ends_at > now()) then x.promo else x.regular end as price
      from (
        select w.id, w.position, w.color_name, w.availability = 'available' as open,
               coalesce(w.price_fcfa, p.price_fcfa) as regular, coalesce(w.promo_price_fcfa, p.promo_price_fcfa) as promo
        from public.product_variants w where w.product_id = p.id and w.archived_at is null
      ) x where x.regular is not null
    ) y
  ) v on v.price is not null
  where p.status = 'published' and (p.category_id is null or cat.id is not null)
    and (p_ids is null or p.id = any (p_ids)) and (p_shops is null or p.shop_id = any (p_shops));
$$;

-- Carte d'un article, telle que le site l'affiche.
create function private.site_card(i private.site_item)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', i.id, 'slug', i.slug, 'name', i.name, 'brand', i.brand_name, 'thumb', private.product_thumb(i.id),
    'shop_id', i.shop_id, 'shop', i.shop_name, 'shop_city', i.shop_city, 'verified', i.verified,
    'price', i.price, 'regular', i.regular, 'on_promo', i.on_promo, 'varies', i.varies,
    'ends_at', case when i.flash then i.ends_at end,
    -- Part déjà vendue depuis le début de la vente flash ; rien tant que rien n'est vendu.
    'sold_percent', case when i.flash then (
      select case when x.n > 0 then least(round(x.n * 100.0 / (x.n + i.available)), 100)::integer end
      from (select sum(l.quantity) as n from public.order_items l join public.orders o on o.id = l.order_id
            where l.product_id = i.id and o.status <> 'cancelled' and o.created_at >= coalesce(i.starts_at, i.published_at)) x) end,
    'rating', i.rating, 'reviews', i.reviews,
    'sold', case when i.sold >= greatest(private.setting_int('shop.sales_badge_min', 10), 1) then i.sold end,
    'in_stock', i.in_stock, 'variant_id', i.variant_id, 'today', i.today, 'lead_hours', i.lead_hours);
$$;

create function private.site_category(p_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'slug', c.slug, 'name', c.name) from public.categories c where c.id = p_id;
$$;

-- -----------------------------------------------------------------------------
-- 5. Menu : rayons, marques et réglages publics, demandé une fois par visite
-- -----------------------------------------------------------------------------
create function public.site_menu()
returns jsonb language sql stable security definer set search_path = '' as $$
  with i as materialized (select x.id, x.path, x.brand_id, x.recent, x.published_at from private.site_items() x),
  c as (
    select c.id, c.parent_id, c.slug, c.name, c.image_path, c.description, c.position,
           (select count(*) from i where c.id = any (i.path)) as n,
           -- Sous-rayon sans image : la photo de son article le plus vendu.
           case when c.parent_id is not null and c.image_path is null then
             (select private.product_thumb(i.id) from i where c.id = any (i.path) order by i.recent desc, i.published_at desc limit 1) end as thumb
    from public.categories c where c.status = 'published'
  )
  select jsonb_build_object(
    'categories', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'parent_id', c.parent_id, 'slug', c.slug, 'name', c.name,
                     'image_path', coalesce(c.image_path, c.thumb), 'description', c.description, 'count', c.n) order by c.position, c.name), '[]') from c),
    'brands', (select coalesce(jsonb_agg(jsonb_build_object('slug', b.slug, 'name', b.name, 'logo_path', b.logo_path, 'count', x.n,
                      'categories', x.cats) order by b.position, x.n desc, b.name), '[]')
               from public.brands b
               join lateral (select count(*) as n, coalesce(jsonb_agg(distinct i.path[array_upper(i.path, 1)]) filter (where i.path <> '{}'), '[]') as cats
                             from i where i.brand_id = b.id) x on x.n > 0
               where b.status = 'published'),
    'settings', (select coalesce(jsonb_object_agg(s.key, s.value), '{}') from public.app_settings s
                 where s.is_public and (s.key like 'site.%' or s.key in ('address.cities', 'delivery.lead_hours', 'delivery.default_lead_hours',
                   'orders.delivery_enabled', 'orders.pickup_enabled', 'orders.pickup_place', 'orders.max_qty_per_item', 'returns.window_days',
                   'returns.enabled', 'returns.conditions', 'shop.identity', 'support.whatsapp_e164', 'payments.mobile_money',
                   'payments.proofs_enabled', 'share.app_url', 'help.faq', 'marketplace.reports_enabled', 'marketplace.open_enabled',
                   'product.low_stock_note', 'legal.terms_version'))),
    'loyalty', coalesce((private.loyalty_cfg() ->> 'enabled')::boolean, false),
    'delivery_from', private.delivery_fee_settings(null));
$$;

-- -----------------------------------------------------------------------------
-- 6. Boutiques
-- -----------------------------------------------------------------------------
create function private.site_shops(p_ids uuid[] default null)
returns table (id uuid, card jsonb, sold bigint, reviews bigint, created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  with i as materialized (select * from private.site_items(null, null, p_ids)),
  g as (
    select i.shop_id, count(*) as n, sum(i.sold) as sold, sum(i.reviews) as reviews,
           round(sum(i.rating * i.reviews) / nullif(sum(i.reviews), 0), 1) as rating, bool_or(i.on_promo) as promo, bool_or(i.pickup) as pickup,
           coalesce(jsonb_agg(distinct i.path[array_upper(i.path, 1)]) filter (where i.path <> '{}'), '[]') as cats
    from i group by i.shop_id
  )
  select s.id, jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'district', s.district, 'logo_path', s.logo_path,
           'verified', s.verified_at is not null, 'products', coalesce(g.n, 0), 'rating', g.rating, 'reviews', coalesce(g.reviews, 0),
           'sold', coalesce(g.sold, 0), 'promo', coalesce(g.promo, false), 'pickup', coalesce(g.pickup, false), 'categories', coalesce(g.cats, '[]'),
           'created_at', s.created_at,
           'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                        select private.product_thumb(i.id) as path from i where i.shop_id = s.id
                        order by i.recent desc, i.published_at desc limit 3) t where t.path is not null)),
         coalesce(g.sold, 0), coalesce(g.reviews, 0), s.created_at
  from public.shops s left join g on g.shop_id = s.id
  where s.status = 'open' and (p_ids is null or s.id = any (p_ids));
$$;

create function public.site_shops()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x.card order by x.sold desc, x.reviews desc, x.created_at), '[]')
  from (select * from private.site_shops() s where (s.card ->> 'products')::integer > 0 order by s.sold desc, s.reviews desc, s.created_at limit 300) x;
$$;

create function public.site_shop(p_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select x.card || jsonb_build_object(
    'description', s.description, 'is_platform', s.is_platform,
    'return_days', greatest(private.setting_int('returns.window_days', 7), coalesce(s.return_days, 0)),
    'rayons', (select coalesce(jsonb_agg(private.site_category(c.id) || jsonb_build_object('count', c.n) order by c.n desc), '[]')
               from (select i.category_id as id, count(*) as n from private.site_items(null, null, array[p_id]) i
                     where i.category_id is not null group by i.category_id) c),
    'avis', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
               select r.id, r.rating, r.comment, r.created_at, r.reply, private.review_author(r.user_id) as author, p.name as product, p.slug
               from public.product_reviews r join public.products p on p.id = r.product_id
               where p.shop_id = p_id and r.status = 'visible' and private.product_is_public(p.id)
               order by r.created_at desc limit 30) r))
  from private.site_shops(array[p_id]) x join public.shops s on s.id = x.id;
$$;

-- -----------------------------------------------------------------------------
-- 7. Recherche, rayons, marques et raccourcis : une seule fonction, filtres et compteurs compris
-- -----------------------------------------------------------------------------
create function public.site_search(p jsonb default '{}')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_words text[] := array(select case when char_length(w) > 3 then regexp_replace(w, '[sx]$', '') else w end
                          from unnest(string_to_array(private.fold_text(left(p ->> 'q', 100)), ' ')) w where w <> '' limit 8);
  v_cat uuid := (select c.id from public.categories c where c.slug = p ->> 'category' and c.status = 'published');
  v_shop uuid := case when p ->> 'shop' ~ '^[0-9a-f-]{36}$' then (p ->> 'shop')::uuid end;
  v_brands text[] := array(select jsonb_array_elements_text(case when jsonb_typeof(p -> 'brands') = 'array' then p -> 'brands' else '[]' end) limit 50);
  v_min integer := case when p ->> 'min' ~ '^\d{1,9}$' then (p ->> 'min')::integer end;
  v_max integer := case when p ->> 'max' ~ '^\d{1,9}$' then (p ->> 'max')::integer end;
  v_rating integer := case when p ->> 'rating' ~ '^[1-5]$' then (p ->> 'rating')::integer end;
  v_color text := nullif(private.fold_text(p ->> 'color'), '');
  v_sort text := coalesce(p ->> 'sort', 'relevance');
  v_size integer := least(greatest(case when p ->> 'size' ~ '^\d{1,6}$' then (p ->> 'size')::integer
                                        else private.setting_int('site.page_size', 20) end, 1), 60);
  v_page integer := greatest(case when p ->> 'page' ~ '^\d{1,4}$' then (p ->> 'page')::integer else 1 end, 1);
begin
  if p ->> 'category' is not null and v_cat is null then
    raise exception 'Rayon introuvable.' using errcode = 'P0002';
  end if;
  return (
    with a as materialized (
      select i as item, i.id, i.path, i.price, i.rating, i.reviews, i.recent, i.sold, i.published_at, i.pos, i.brand_slug, i.brand_name,
             i.quick, i.pickup, i.verified, i.on_promo, i.in_stock, i.colors, i.name_words,
             v_cat is null or v_cat = any (i.path) as m_cat,
             cardinality(v_brands) = 0 or i.brand_slug = any (v_brands) as m_brand,
             (v_min is null or i.price >= v_min) and (v_max is null or i.price <= v_max) as m_price,
             v_rating is null or i.rating >= v_rating as m_rating,
             (p ->> 'quick') is distinct from 'true' or i.quick as m_quick,
             (p ->> 'pickup') is distinct from 'true' or i.pickup as m_pickup,
             (p ->> 'verified') is distinct from 'true' or i.verified as m_verified,
             (p ->> 'promo') is distinct from 'true' or i.on_promo as m_promo,
             (p ->> 'stock') is distinct from 'true' or i.in_stock as m_stock,
             v_color is null or v_color = any (i.colors) as m_color
      from private.site_items(p ->> 'city', null, case when v_shop is not null then array[v_shop] end) i
      where ((p ->> 'flash') is distinct from 'true' or i.flash)
        and not exists (select 1 from unnest(v_words) w where strpos(i.words, ' ' || w) = 0)
    ),
    -- Pour compter un choix, on applique tous les autres filtres : « 12 » est ce qu'on verra en le cochant.
    f as materialized (
      select a.*, (not m_cat)::int + (not m_brand)::int + (not m_price)::int + (not m_rating)::int + (not m_quick)::int + (not m_pickup)::int
                  + (not m_verified)::int + (not m_promo)::int + (not m_stock)::int + (not m_color)::int as miss from a
    ),
    r as (
      select f.*, row_number() over (order by
        f.in_stock desc,
        case when v_sort = 'relevance' and cardinality(v_words) > 0
             then (select count(*) from unnest(v_words) w where strpos(f.name_words, ' ' || w) > 0) end desc nulls last,
        case v_sort when 'price_asc' then f.price when 'price_desc' then -f.price end,
        case when v_sort = 'rated' then f.rating end desc nulls last,
        case when v_sort = 'rated' then f.reviews end desc nulls last,
        case when v_sort = 'new' then f.published_at end desc nulls last,
        f.recent desc, f.pos, f.published_at desc, f.id) as rn
      from f where f.miss = 0
    )
    select jsonb_build_object(
      'total', (select count(*) from r), 'page', v_page, 'size', v_size,
      'items', (select coalesce(jsonb_agg(private.site_card(r.item) order by r.rn), '[]') from r
                where r.rn > (v_page - 1) * v_size and r.rn <= v_page * v_size),
      'category', case when v_cat is not null then (
        select private.site_category(c.id) || jsonb_build_object('description', c.description,
                 'path', (select jsonb_agg(private.site_category(x.id) order by x.o desc)
                          from unnest(private.category_path(c.id)) with ordinality x (id, o)))
        from public.categories c where c.id = v_cat) end,
      'facets', jsonb_build_object(
        'categories', (select coalesce(jsonb_agg(private.site_category(c.id) || jsonb_build_object('count', c.n) order by c.position, c.name), '[]')
                       from (select c.id, c.position, c.name, count(f.id) as n
                             from public.categories c left join f on c.id = any (f.path) and f.miss = (not f.m_cat)::int
                             where c.status = 'published' and c.parent_id is not distinct from v_cat
                             group by c.id having count(f.id) > 0) c),
        'brands', (select coalesce(jsonb_agg(jsonb_build_object('slug', b.brand_slug, 'name', b.brand_name, 'count', b.n) order by b.n desc, b.brand_name), '[]')
                   from (select f.brand_slug, f.brand_name, count(*) as n from f
                         where f.brand_slug is not null and f.miss = (not f.m_brand)::int group by 1, 2) b),
        'colors', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'hex', x.hex, 'count', x.n) order by x.n desc, x.name), '[]')
                   from (select min(v.color_name) as name, min(v.color_hex) as hex, count(distinct f.id) as n
                         from f join public.product_variants v on v.product_id = f.id and v.archived_at is null and v.color_hex is not null
                         where f.miss = (not f.m_color)::int group by private.fold_text(v.color_name) order by 3 desc limit 12) x),
        'price', (select jsonb_build_object('min', min(f.price), 'max', max(f.price)) from f where f.miss = (not f.m_price)::int),
        'rating4', (select count(*) from f where f.miss = (not f.m_rating)::int and f.rating >= 4),
        'rating3', (select count(*) from f where f.miss = (not f.m_rating)::int and f.rating >= 3),
        'quick', (select count(*) from f where f.miss = (not f.m_quick)::int and f.quick),
        'pickup', (select count(*) from f where f.miss = (not f.m_pickup)::int and f.pickup),
        'verified', (select count(*) from f where f.miss = (not f.m_verified)::int and f.verified),
        'promo', (select count(*) from f where f.miss = (not f.m_promo)::int and f.on_promo),
        'stock', (select count(*) from f where f.miss = (not f.m_stock)::int and f.in_stock)))
  );
end;
$$;

-- Cartes d'articles précis (favoris, vus récemment, panier), dans l'ordre demandé.
create function public.site_products(p_ids uuid[], p_city text default null)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.site_card(i) order by array_position(p_ids[1:60], i.id)), '[]')
  from private.site_items(p_city, coalesce(p_ids[1:60], '{}')) i;
$$;

-- -----------------------------------------------------------------------------
-- 8. Accueil
-- -----------------------------------------------------------------------------
create function public.site_home(p_city text default null)
returns jsonb language sql stable security definer set search_path = '' as $$
  with toutes as materialized (select x as item, x.* from private.site_items(p_city) x),
  i as (select * from toutes where toutes.in_stock),
  best as (select i.item, row_number() over (order by i.recent desc, i.id) as rn from i where i.recent > 0),
  flash as (select i.item, i.ends_at, row_number() over (order by i.ends_at, i.recent desc, i.id) as rn from i where i.flash),
  fresh as (select i.item, row_number() over (order by i.published_at desc nulls last, i.id) as rn from i),
  -- Recommandés : bien notés et vendus d'abord, sans dépasser deux articles d'une même boutique.
  reco as (
    select y.item, row_number() over (order by y.score desc, y.published_at desc nulls last, y.id) as rn
    from (select i.item, i.id, i.published_at, i.recent + coalesce(i.rating, 0) * least(i.reviews, 20) as score,
                 row_number() over (partition by i.shop_id order by i.recent + coalesce(i.rating, 0) * least(i.reviews, 20) desc, i.published_at desc nulls last, i.id) as by_shop
          from i) y where y.by_shop <= 2
  ),
  root as (
    select c.id, c.slug, c.name, c.position, count(*) as n, row_number() over (order by count(*) desc, c.position) as rn
    from public.categories c join i on c.id = i.path[array_upper(i.path, 1)] group by c.id
  )
  select jsonb_build_object(
    'banners', (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'title', b.title, 'subtitle', b.subtitle, 'image_path', b.image_path,
                       'background', b.background, 'link_kind', b.link_kind,
                       'link_value', case b.link_kind when 'category' then (select c.slug from public.categories c where c.id::text = b.link_value)
                                                      when 'product' then (select p.slug from public.products p where p.id::text = b.link_value) end)
                       order by b.position, b.created_at), '[]')
                from public.home_banners b
                where b.active and (b.starts_at is null or b.starts_at <= now()) and (b.ends_at is null or b.ends_at > now())),
    'flash', (select coalesce(jsonb_agg(private.site_card(flash.item) order by flash.rn), '[]') from flash where flash.rn <= 6),
    'best', (select coalesce(jsonb_agg(private.site_card(best.item) order by best.rn), '[]') from best where best.rn <= 6),
    'new', (select coalesce(jsonb_agg(private.site_card(fresh.item) order by fresh.rn), '[]') from fresh where fresh.rn <= 6),
    'reco', (select coalesce(jsonb_agg(private.site_card(reco.item) order by reco.rn), '[]') from reco where reco.rn <= 12),
    'blocks', (select coalesce(jsonb_agg(jsonb_build_object('slug', root.slug, 'name', root.name,
                      'items', (select jsonb_agg(private.site_card(z.item) order by z.rn) from (
                                  select i.item, row_number() over (order by i.recent desc, i.published_at desc nulls last, i.id) as rn
                                  from i where root.id = any (i.path)) z where z.rn <= 5)) order by root.rn), '[]')
               from root where root.rn <= least(private.setting_int('site.rayon_blocks', 3), 10)),
    'shops', (select coalesce(jsonb_agg(s.card order by s.sold desc, s.reviews desc, s.created_at), '[]') from (
                select * from private.site_shops(array(select t.shop_id from toutes t group by t.shop_id
                                                       order by sum(t.sold) desc, sum(t.reviews) desc, min(t.published_at) limit 4))) s),
    'trending', (select coalesce(jsonb_agg(t), '[]') from public.trending_searches(12) t),
    'total', (select count(*) from i));
$$;

-- -----------------------------------------------------------------------------
-- 9. Fiche article
-- -----------------------------------------------------------------------------
create function public.site_product(p_slug text, p_city text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id uuid;
  v jsonb;
begin
  select p.id into v_id from public.products p where p.slug = p_slug or p.id::text = p_slug limit 1;
  with i as materialized (select x as item, x.* from private.site_items(p_city) x),
  me as (select i.* from i where i.id = v_id)
  select private.site_card(me.item) || jsonb_build_object(
    'description', p.description, 'brand_slug', me.brand_slug, 'available', me.available, 'published_at', p.published_at,
    'path', (select coalesce(jsonb_agg(private.site_category(x.id) order by x.o desc), '[]') from unnest(me.path) with ordinality x (id, o)),
    'variants', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'size', v.size, 'color', v.color_name, 'hex', v.color_hex,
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
$$;

-- -----------------------------------------------------------------------------
-- 10. Droits
-- -----------------------------------------------------------------------------
do $$
declare
  f record;
begin
  for f in select p.oid::regprocedure as sig, n.nspname as ns from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where (n.nspname = 'public' and p.proname in ('site_menu', 'site_shops', 'site_shop', 'site_search', 'site_products', 'site_home', 'site_product'))
              or (n.nspname = 'private' and p.proname in ('category_path', 'site_items', 'site_card', 'site_category', 'site_shops')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.ns = 'public' then
      execute format('grant execute on function %s to anon, authenticated', f.sig);
    end if;
  end loop;
end;
$$;
