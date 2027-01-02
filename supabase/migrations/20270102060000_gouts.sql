-- Articles selon les goûts (demandé par Toussaint le 02/01/2027 à 14:35, choix à 14:39) : envies gardées dans le compte,
-- application et site, mélange 5 / 3 / 2. Jamais pour un invité : ses articles vus restent sur son appareil.

------------------------------------------------------------------------------------------------------------------------
-- 1. Réglage
------------------------------------------------------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values ('reco.taste', 'json', false, 'Articles selon les goûts')
on conflict (key) do nothing;

create or replace function private.check_taste_setting() returns trigger language plpgsql set search_path to '' as $$
declare v jsonb := new.value; k text; t integer := 0;
begin
  foreach k in array array['same', 'near', 'other'] loop
    if coalesce(v ->> k, '') !~ '^\d{1,2}$' or (v ->> k)::integer > 10 then
      raise exception 'Articles selon les goûts : chaque part va de 0 à 10.' using errcode = '22023';
    end if;
    t := t + (v ->> k)::integer;
  end loop;
  if t <> 10 then raise exception 'Articles selon les goûts : le total doit faire 10 articles (% ici).', t using errcode = '22023'; end if;
  new.value := jsonb_build_object('on', coalesce((v ->> 'on')::boolean, false), 'same', (v ->> 'same')::integer, 'near', (v ->> 'near')::integer, 'other', (v ->> 'other')::integer);
  return new;
exception when invalid_text_representation then raise exception 'Réglage invalide.' using errcode = '22023';
end $$;
revoke all on function private.check_taste_setting() from public;
create trigger app_settings_taste before insert or update on public.app_settings for each row when (new.key = 'reco.taste') execute function private.check_taste_setting();
insert into public.app_settings (key, value, is_public) values ('reco.taste', '{"on": true, "same": 5, "near": 3, "other": 2}', false) on conflict (key) do nothing;

------------------------------------------------------------------------------------------------------------------------
-- 2. Goûts d'un compte : des points par catégorie, marque et niveau de prix. Pas de liste d'articles ni d'heures.
------------------------------------------------------------------------------------------------------------------------
create table private.tastes (
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('category', 'brand', 'price')),
  ref text not null check (char_length(ref) <= 40),
  score double precision not null check (score >= 0),
  at timestamptz not null default now(),
  primary key (user_id, kind, ref)
);
comment on table private.tastes is 'Goûts d''un compte : points qui baissent de moitié chaque semaine. Effaçables par la personne.';
create table private.taste_off (user_id uuid primary key references auth.users (id) on delete cascade);
revoke all on private.tastes, private.taste_off from public, anon, authenticated;
alter table private.tastes enable row level security;
alter table private.taste_off enable row level security;

create or replace function private.taste_left(p_score double precision, p_at timestamptz, p_now timestamptz default now()) returns double precision
language sql immutable set search_path to '' as $$ select p_score * power(0.5, greatest(extract(epoch from p_now - p_at), 0) / 604800.0) $$;
create or replace function private.price_level(p integer) returns text language sql immutable set search_path to '' as $$ select floor(ln(p) / ln(2))::integer::text where p > 0 $$;

create or replace function private.add_taste(p_user uuid, p_kind text, p_ref text, p_points double precision, p_at timestamptz default now()) returns void
language sql security definer set search_path to '' as $$
  insert into private.tastes as t (user_id, kind, ref, score, at) select p_user, p_kind, p_ref, p_points, p_at where p_ref is not null
  on conflict (user_id, kind, ref) do update set score = least(private.taste_left(t.score, t.at, excluded.at) + excluded.score, 100), at = greatest(t.at, excluded.at) $$;

-- Compte qui accepte que ses goûts soient gardés (fonction ouverte, compte véritable, pas coupé par la personne).
create or replace function private.taste_kept(p_user uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select (value ->> 'on')::boolean from public.app_settings where key = 'reco.taste'), false)
     and exists (select 1 from auth.users u where u.id = p_user and not coalesce(u.is_anonymous, false))
     and not exists (select 1 from private.taste_off o where o.user_id = p_user) $$;

create or replace function private.product_taste(p_user uuid, p_product uuid, p_points double precision, p_at timestamptz default now()) returns void
language plpgsql security definer set search_path to '' as $$
declare p public.products;
begin
  select * into p from public.products where id = p_product;
  if p.id is null or not private.taste_kept(p_user) then return; end if;
  perform private.add_taste(p_user, 'category', p.category_id::text, p_points, p_at);
  perform private.add_taste(p_user, 'brand', p.brand_id::text, p_points, p_at);
  perform private.add_taste(p_user, 'price', private.price_level(coalesce(p.promo_price_fcfa, p.price_fcfa)), p_points, p_at);
end $$;

-- Mot cherché : 3 points partagés entre les catégories des articles trouvés.
create or replace function private.search_taste(p_user uuid, p_term text) returns void language plpgsql security definer set search_path to '' as $$
declare v_words text[] := array(select case when char_length(w) > 3 then regexp_replace(w, '[sx]$', '') else w end from unnest(string_to_array(private.fold_text(left(p_term, 100)), ' ')) w where char_length(w) >= 2 limit 8);
begin
  if p_user is null or cardinality(v_words) = 0 or not private.taste_kept(p_user) then return; end if;
  perform private.add_taste(p_user, 'category', x.category_id::text, 3 * x.part)
  from (select p.category_id, count(*)::double precision / sum(count(*)) over () as part
        from public.products p left join public.categories c on c.id = p.category_id left join public.brands b on b.id = p.brand_id
        where p.status = 'published' and p.category_id is not null
          and not exists (select 1 from unnest(v_words) w where strpos(' ' || private.fold_text(concat_ws(' ', p.name, c.name, b.name)), ' ' || w) = 0)
        group by p.category_id order by count(*) desc limit 5) x;
end $$;

-- Un geste compté ne doit jamais empêcher une commande, un panier ou un favori.
create or replace function private.taste_from_row() returns trigger language plpgsql security definer set search_path to '' as $$
declare v_user uuid := auth.uid();
begin
  begin
    -- Conditions séparées : « new » n'a pas les mêmes colonnes d'une table à l'autre.
    if tg_table_name = 'favorites' then
      if new.user_id = v_user then perform private.product_taste(v_user, new.product_id, 4); end if;
    elsif tg_table_name = 'cart_items' then
      if new.owner_id = v_user then perform private.product_taste(v_user, new.product_id, 5); end if;
    elsif new.product_id is not null and exists (select 1 from public.orders o where o.id = new.order_id and o.owner_id = v_user) then
      perform private.product_taste(v_user, new.product_id, 6);
    end if;
  exception when others then raise warning 'goûts : %', sqlerrm;
  end;
  return null;
end $$;
create trigger favorites_taste after insert on public.favorites for each row execute function private.taste_from_row();
create trigger cart_items_taste after insert on public.cart_items for each row execute function private.taste_from_row();
create trigger order_items_taste after insert on public.order_items for each row execute function private.taste_from_row();

-- Article ouvert (1 point) ou catégorie ouverte (2 points).
create or replace function public.log_interest(p_product uuid default null, p_category uuid default null) returns void language plpgsql security definer set search_path to '' as $$
declare v_user uuid := auth.uid();
begin
  if v_user is null or not private.taste_kept(v_user) then return; end if;
  if p_product is not null and private.product_is_public(p_product) then perform private.product_taste(v_user, p_product, 1); end if;
  if p_category is not null and exists (select 1 from public.categories where id = p_category and status = 'published') then perform private.add_taste(v_user, 'category', p_category::text, 2); end if;
end $$;

-- Recherche : le compteur anonyme des tendances ne change pas ; la catégorie compte pour le compte connecté.
do $$ begin
  execute replace(pg_get_functiondef('public.log_search(text)'::regprocedure), $q$  if v_who is null or exists$q$, $q$  perform private.search_taste((select auth.uid()), v);
  if v_who is null or exists$q$);
end $$;

-- Ce que la personne voit et décide.
create or replace function public.my_tastes() returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object(
    'open', coalesce((select (value ->> 'on')::boolean from public.app_settings where key = 'reco.taste'), false),
    'on', not exists (select 1 from private.taste_off o where o.user_id = auth.uid()),
    'names', (select coalesce(jsonb_agg(x.name order by x.s desc, x.name), '[]') from (
                select c.name, private.taste_left(t.score, t.at) as s from private.tastes t join public.categories c on c.id::text = t.ref
                where t.user_id = auth.uid() and t.kind = 'category' and c.status = 'published' and private.taste_left(t.score, t.at) >= 0.5 order by 2 desc limit 6) x)) $$;
create or replace function public.clear_my_tastes() returns void language sql security definer set search_path to '' as $$ delete from private.tastes where user_id = auth.uid() $$;
create or replace function public.set_my_tastes(p_on boolean) returns void language plpgsql security definer set search_path to '' as $$
begin
  if auth.uid() is null or private.is_guest() then raise exception 'Connectez-vous pour changer ce réglage.' using errcode = '42501'; end if;
  if p_on then delete from private.taste_off where user_id = auth.uid();
  else
    insert into private.taste_off (user_id) values (auth.uid()) on conflict do nothing;
    delete from private.tastes where user_id = auth.uid();
  end if;
end $$;

------------------------------------------------------------------------------------------------------------------------
-- 3. L'ordre des articles. Sur 10 : « same » dans les catégories aimées, « near » dans la même grande catégorie,
--    « other » ailleurs (meilleures ventes, nouveautés, promos). Un seul calcul pour l'application et le site.
--    p_seen : articles vus sur l'appareil, utilisés sans être gardés tant que le compte n'a pas assez de goûts.
------------------------------------------------------------------------------------------------------------------------
create or replace function private.feed(p_user uuid, p_seen uuid[] default null) returns uuid[] language sql stable security definer set search_path to '' as $$
  with cfg as materialized (select value as v from public.app_settings where key = 'reco.taste' and (value ->> 'on')::boolean),
  i as materialized (select x.id, x.category_id, x.path, x.brand_id, x.price, x.recent, x.published_at, x.on_promo, x.in_stock, x.path[array_upper(x.path, 1)] as root
                     from private.site_items() x where exists (select 1 from cfg)),
  off as (select exists (select 1 from private.taste_off o where o.user_id = p_user) as v),
  mine as materialized (select t.kind, t.ref, private.taste_left(t.score, t.at) as s from private.tastes t, off where t.user_id = p_user and not off.v),
  enough as materialized (select coalesce(sum(s), 0) >= 3 as v from mine where kind = 'category'),
  seen as (select i.* from i, off where not off.v and i.id = any (p_seen[1:12])),
  taste as materialized (
    select m.kind, m.ref, m.s from mine m, enough where enough.v
    union all
    select z.kind, z.ref, count(*) from seen cross join lateral (values ('category', seen.category_id::text), ('brand', seen.brand_id::text), ('price', private.price_level(seen.price))) z (kind, ref), enough
    where not enough.v and z.ref is not null and (select count(*) from seen) >= 3 group by 1, 2
  ),
  liked as materialized (select t.ref::uuid as id, t.s, (private.category_path(t.ref::uuid))[array_upper(private.category_path(t.ref::uuid), 1)] as root from taste t where t.kind = 'category' and t.s >= 0.3),
  roots as (select root, sum(s) as s from liked group by root),
  tot as (select greatest(sum(s) filter (where kind = 'brand'), 1) as brand, greatest(sum(s) filter (where kind = 'price'), 1) as price from taste),
  bought as (select distinct l.product_id from public.order_items l join public.orders o on o.id = l.order_id
             where o.owner_id = p_user and o.status <> 'cancelled' and o.created_at > now() - interval '30 days'),
  a as (
    select i.*, best.id as likes, best.s as weight, r.root as near, r.s as near_weight, b.product_id is not null as done,
           2 * coalesce((select t.s from taste t where t.kind = 'brand' and t.ref = i.brand_id::text), 0) / tot.brand
           + coalesce((select t.s from taste t where t.kind = 'price' and t.ref = private.price_level(i.price)), 0) / tot.price
           + ln(1 + i.recent) / 5 as fit,
           -- Un peu de nouveauté chaque jour, entre articles équivalents.
           ('x' || substr(md5(i.id::text || current_date::text || coalesce(p_user::text, '')), 1, 6))::bit(24)::integer / 16777216.0 * 0.2 as turn
    from i cross join tot
    left join lateral (select l.id, l.s from liked l where l.id = any (i.path) order by l.s desc, l.id limit 1) best on true
    left join roots r on r.root = i.root
    left join bought b on b.product_id = i.id
  ),
  -- Entre deux catégories aimées, chacune a des places selon ses points (20 et 10 points : deux contre un).
  g as (
    select a.*, case when likes is not null then 1 when near is not null then 2 else 3 end as tier,
           row_number() over (partition by likes, case when likes is null then near end order by in_stock desc, done, fit + turn desc, published_at desc nulls last, id) as n,
           row_number() over (order by recent desc, id) as by_sales, row_number() over (order by published_at desc nulls last, id) as by_date, row_number() over (order by on_promo desc, recent desc, id) as by_promo
    from a
  ),
  o as (
    select g.*, row_number() over (partition by in_stock and not done, tier order by
             case tier when 1 then (n - 0.5) / weight when 2 then (n - 0.5) / near_weight
                       else least(case when recent > 0 then by_sales end, by_date, case when on_promo then by_promo end) end, by_date, id) as k
    from g
  ),
  s as (select o.*, (cfg.v ->> case tier when 1 then 'same' when 2 then 'near' else 'other' end)::integer as part from o, cfg)
  select coalesce(array_agg(id order by in_stock desc, done, case when part > 0 then (k - 1) / part + ((k - 1) % part + 0.5) / part else 1000000 + k end, tier, k), '{}') from s $$;

-- Application : l'ordre des articles, du premier au dernier (500 au plus). Vide : rien à personnaliser, l'ordre habituel reste.
create or replace function public.my_feed(p_seen uuid[] default null) returns uuid[] language sql stable security definer set search_path to '' as $$
  select (private.feed(auth.uid(), p_seen))[1:500] $$;
-- Site : « Recommandés » de l'accueil.
create or replace function public.site_feed(p_city text default null, p_seen uuid[] default null, p_limit integer default 12) returns jsonb language sql stable security definer set search_path to '' as $$
  with f as materialized (select (private.feed(auth.uid(), p_seen))[1:least(greatest(p_limit, 1), 60)] as ids)
  select case when cardinality(f.ids) > 0 then public.site_products(f.ids, p_city) else '[]' end from f $$;

-- Site : « Tous les articles » sans filtre ni tri suit le même ordre.
do $$
declare d text := pg_get_functiondef('public.site_search(jsonb)'::regprocedure); n text;
begin
  n := replace(d, $q$  v_page integer := greatest($q$, $q$  v_feed uuid[] := case when v_sort = 'relevance' and cardinality(v_words) = 0 and v_cat is null and v_shop is null and cardinality(v_brands) = 0 and v_min is null and v_max is null
                                 and v_rating is null and v_color is null and not (p ?| array['quick', 'pickup', 'verified', 'promo', 'flash'])
    then private.feed(auth.uid(), array(select x::uuid from jsonb_array_elements_text(case when jsonb_typeof(p -> 'seen') = 'array' then p -> 'seen' else '[]' end) x where x ~ '^[0-9a-f-]{36}$' limit 12)) end;
  v_page integer := greatest($q$);
  n := replace(n, $q$        case when v_sort = 'relevance' and cardinality(v_words) > 0$q$, $q$        case when cardinality(v_feed) > 0 then array_position(v_feed, f.id) end asc nulls last,
        case when v_sort = 'relevance' and cardinality(v_words) > 0$q$);
  if n not like '%private.feed%' or n not like '%array_position(v_feed%' then raise exception 'site_search : texte attendu introuvable'; end if;
  execute n;
end $$;

-- Goûts trop vieux : effacés (six mois sans geste).
create or replace function private.clean_tastes() returns void language sql security definer set search_path to '' as $$ delete from private.tastes where at < now() - interval '6 months' $$;
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then perform cron.schedule('burkibuy-gouts', '20 3 * * *', 'select private.clean_tastes()'); end if;
end $$;

revoke all on function private.taste_left(double precision, timestamptz, timestamptz), private.price_level(integer), private.add_taste(uuid, text, text, double precision, timestamptz), private.taste_kept(uuid),
  private.product_taste(uuid, uuid, double precision, timestamptz), private.search_taste(uuid, text), private.taste_from_row(), private.feed(uuid, uuid[]), private.clean_tastes() from public;
revoke all on function public.log_interest(uuid, uuid), public.my_tastes(), public.clear_my_tastes(), public.set_my_tastes(boolean) from public, anon;
grant execute on function public.log_interest(uuid, uuid), public.my_tastes(), public.clear_my_tastes(), public.set_my_tastes(boolean) to authenticated;
revoke all on function public.my_feed(uuid[]), public.site_feed(text, uuid[], integer) from public;
grant execute on function public.my_feed(uuid[]), public.site_feed(text, uuid[], integer) to anon, authenticated;

-- Départ : favoris, paniers et achats des trois derniers mois, pour que les comptes existants ne partent pas de zéro.
do $$ declare r record; begin
  for r in select * from (
      select f.user_id as u, f.product_id as p, 4 as n, f.created_at as t from public.favorites f
      union all select c.owner_id, c.product_id, 5, c.created_at from public.cart_items c
      union all select o.owner_id, l.product_id, 6, o.created_at from public.order_items l join public.orders o on o.id = l.order_id where o.status <> 'cancelled' and l.product_id is not null and o.owner_id is not null) x
    where x.t > now() - interval '3 months' order by x.t loop
    perform private.product_taste(r.u, r.p, r.n, r.t);
  end loop;
end $$;
