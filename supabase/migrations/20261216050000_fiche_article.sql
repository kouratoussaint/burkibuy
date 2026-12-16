-- =============================================================================
-- Jalon 10 · Lot 10.4 — Fiche article v2
-- 1. Guides des tailles : un guide général (exemple, modifiable dans la console) et, au besoin, un guide par
--    catégorie ou par article.
-- 2. Stock restant affiché quand il est faible (5 pièces ou moins), sans révéler les quantités au-delà.
-- 3. Alertes : « me prévenir du retour en stock » et « baisse de prix » (favoris, lot 10.7), notifiées une fois.
-- =============================================================================

create table public.size_guides (
  id          uuid primary key default gen_random_uuid(),
  scope       text not null check (scope in ('default', 'category', 'product')),
  category_id uuid references public.categories (id) on delete cascade,
  product_id  uuid references public.products (id) on delete cascade,
  title       text not null check (char_length(btrim(title)) between 1 and 80),
  columns     jsonb not null check (jsonb_typeof(columns) = 'array' and jsonb_array_length(columns) between 1 and 8),
  rows        jsonb not null check (jsonb_typeof(rows) = 'array' and jsonb_array_length(rows) <= 20),
  note        text check (char_length(note) <= 300),
  updated_at  timestamptz not null default now(),
  check ((scope = 'default' and category_id is null and product_id is null)
      or (scope = 'category' and category_id is not null and product_id is null)
      or (scope = 'product' and product_id is not null and category_id is null))
);
create unique index size_guides_default_uq on public.size_guides ((true)) where scope = 'default';
create unique index size_guides_category_uq on public.size_guides (category_id) where scope = 'category';
create unique index size_guides_product_uq on public.size_guides (product_id) where scope = 'product';
create trigger size_guides_updated_at before update on public.size_guides
  for each row execute function private.set_updated_at();
create trigger audit_size_guides after insert or update or delete on public.size_guides
  for each row execute function private.audit_row();
alter table public.size_guides enable row level security;
create policy size_guides_read on public.size_guides for select to anon, authenticated using (true);
create policy size_guides_write on public.size_guides for all to authenticated
  using ((select private.has_permission('catalog.manage')))
  with check ((select private.has_permission('catalog.manage')));
grant select on public.size_guides to anon, authenticated;
grant insert, update, delete on public.size_guides to authenticated;

-- Guide général d'exemple (mesures courantes d'un t-shirt à plat) : à vérifier et corriger par la boutique.
insert into public.size_guides (scope, title, columns, rows, note) values (
  'default', 'Guide des tailles',
  '["Taille", "Tour de poitrine (cm)", "Longueur (cm)"]',
  '[["S", "88 – 94", "68"], ["M", "94 – 100", "71"], ["L", "100 – 106", "74"], ["XL", "106 – 112", "77"], ["XXL", "112 – 118", "80"]]',
  'Mesures indicatives. Entre deux tailles, choisissez la plus grande.');

-- -----------------------------------------------------------------------------
-- Stock faible
-- -----------------------------------------------------------------------------
create or replace function public.product_low_stock(p_product_id uuid)
returns table (variant_id uuid, remaining integer)
language sql
stable
security definer
set search_path = ''
as $$
  select v.id, (s.on_hand - s.reserved)::integer
  from public.product_variants v
  join public.stock_levels s on s.variant_id = v.id
  where v.product_id = p_product_id and v.archived_at is null and v.availability = 'available'
    and private.product_is_public(p_product_id)
    and s.on_hand - s.reserved between 1 and 5;
$$;
revoke all on function public.product_low_stock(uuid) from public;
grant execute on function public.product_low_stock(uuid) to anon, authenticated;

-- -----------------------------------------------------------------------------
-- Alertes
-- -----------------------------------------------------------------------------
create table public.product_alerts (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  product_id  uuid not null references public.products (id) on delete cascade,
  variant_id  uuid references public.product_variants (id) on delete cascade,
  kind        text not null check (kind in ('stock', 'price')),
  price_ref   integer,
  created_at  timestamptz not null default now()
);
create unique index product_alerts_uq on public.product_alerts
  (user_id, product_id, kind, coalesce(variant_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index product_alerts_product_idx on public.product_alerts (product_id, kind);
alter table public.product_alerts enable row level security;
create policy product_alerts_own_read on public.product_alerts for select to authenticated
  using (user_id = (select auth.uid()));
create policy product_alerts_own_insert on public.product_alerts for insert to authenticated
  with check (user_id = (select auth.uid()) and private.product_is_public(product_id));
create policy product_alerts_own_delete on public.product_alerts for delete to authenticated
  using (user_id = (select auth.uid()));
grant select, insert, delete on public.product_alerts to authenticated;

-- Prix actuel le plus bas d'un article (promotion en cours comprise).
create or replace function private.product_current_price(p_product uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select min(case
               when coalesce(v.promo_price_fcfa, p.promo_price_fcfa) is not null
                    and (p.promo_starts_at is null or p.promo_starts_at <= now())
                    and (p.promo_ends_at is null or p.promo_ends_at > now())
                 then coalesce(v.promo_price_fcfa, p.promo_price_fcfa)
               else coalesce(v.price_fcfa, p.price_fcfa)
             end)
  from public.products p join public.product_variants v on v.product_id = p.id and v.archived_at is null
  where p.id = p_product;
$$;
revoke all on function private.product_current_price(uuid) from public, anon;

-- Prix de référence d'une alerte de prix : le prix au moment de l'abonnement.
create or replace function private.stamp_price_alert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.kind = 'price' then
    new.price_ref := private.product_current_price(new.product_id);
  end if;
  return new;
end;
$$;
revoke all on function private.stamp_price_alert() from public, anon;
create trigger product_alerts_stamp before insert on public.product_alerts
  for each row execute function private.stamp_price_alert();

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('alert.back_in_stock', 'promotions', 'client', 'De retour en stock',
   '« {{article}} » est de nouveau disponible. Les quantités peuvent être limitées.',
   'Un article que vous attendiez est de retour.', 'Retour en stock d''un article suivi par le client'),
  ('alert.price_drop', 'promotions', 'client', 'Baisse de prix',
   '« {{article}} » passe à {{prix}} FCFA (au lieu de {{ancien_prix}} FCFA).',
   'Un article de vos favoris baisse de prix.', 'Baisse de prix d''un article suivi par le client')
on conflict (code) do nothing;

-- Retour en stock : une variante redevient disponible, ou son stock repasse au-dessus du réservé.
create or replace function private.notify_back_in_stock(p_product uuid, p_variant uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  a record;
  v_name text := (select name from public.products where id = p_product);
begin
  for a in delete from public.product_alerts
           where product_id = p_product and kind = 'stock' and (variant_id is null or variant_id = p_variant)
           returning user_id loop
    perform private.notify(a.user_id, 'alert.back_in_stock', jsonb_build_object('article', v_name),
                           jsonb_build_object('route', '/boutique/produit/' || p_product));
  end loop;
end;
$$;
revoke all on function private.notify_back_in_stock(uuid, uuid) from public, anon;

create or replace function private.on_variant_available()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.availability = 'available' and old.availability = 'unavailable' and new.archived_at is null then
    perform private.notify_back_in_stock(new.product_id, new.id);
  end if;
  return null;
end;
$$;
revoke all on function private.on_variant_available() from public, anon;
create trigger product_variants_back_in_stock after update of availability on public.product_variants
  for each row execute function private.on_variant_available();

create or replace function private.on_stock_back()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.on_hand - new.reserved > 0 and old.on_hand - old.reserved <= 0 then
    perform private.notify_back_in_stock((select product_id from public.product_variants where id = new.variant_id),
                                         new.variant_id);
  end if;
  return null;
end;
$$;
revoke all on function private.on_stock_back() from public, anon;
create trigger stock_levels_back_in_stock after update on public.stock_levels
  for each row execute function private.on_stock_back();

-- Baisse de prix : notifiée quand le prix actuel passe sous le prix de référence de l'alerte.
create or replace function private.notify_price_drop(p_product uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_price integer := private.product_current_price(p_product);
  v_name text := (select name from public.products where id = p_product);
  a record;
begin
  if v_price is null then return; end if;
  for a in with prev as (
             select id, user_id, price_ref as old_ref from public.product_alerts
             where product_id = p_product and kind = 'price' and price_ref is not null and v_price < price_ref
           ), upd as (
             update public.product_alerts t set price_ref = v_price from prev where t.id = prev.id
             returning prev.user_id, prev.old_ref
           ) select * from upd loop
    perform private.notify(a.user_id, 'alert.price_drop',
                           jsonb_build_object('article', v_name, 'prix', v_price, 'ancien_prix', a.old_ref),
                           jsonb_build_object('route', '/boutique/produit/' || p_product));
  end loop;
end;
$$;
revoke all on function private.notify_price_drop(uuid) from public, anon;

create or replace function private.on_price_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Pas d'expression commune aux deux tables : le champ est lu selon la table du déclencheur.
  if tg_table_name = 'products' then
    perform private.notify_price_drop((to_jsonb(new) ->> 'id')::uuid);
  else
    perform private.notify_price_drop((to_jsonb(new) ->> 'product_id')::uuid);
  end if;
  return null;
end;
$$;
revoke all on function private.on_price_change() from public, anon;
create trigger products_price_drop after update of price_fcfa, promo_price_fcfa, promo_starts_at, promo_ends_at
  on public.products for each row execute function private.on_price_change();
create trigger product_variants_price_drop after update of price_fcfa, promo_price_fcfa
  on public.product_variants for each row execute function private.on_price_change();
