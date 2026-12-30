-- Lot 1 (20261230190000) : toutes les promotions, réglages, « demande de vérification ».
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.shops (id, owner_id, name, seller_type, city) values
  ('50000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Awa Mode', 'individual', 'Ouagadougou');
insert into public.categories (id, slug, name, status) values ('c0000000-0000-4000-8000-000000000001', 'lot1', 'Lot 1', 'published');
insert into public.products (id, shop_id, slug, name, category_id, price_fcfa, promo_price_fcfa, promo_ends_at, status, published_at)
select ('70000000-0000-4000-8000-00000000000' || n)::uuid, '50000000-0000-4000-8000-000000000001', 'lot1-' || n, nom, 'c0000000-0000-4000-8000-000000000001', 5000, promo, fin, 'published', now() - make_interval(days => n)
from (values (1, 'Sans fin', 4000, null::timestamptz), (2, 'Tard', 4000, now() + interval '50 days'), (3, 'Bientôt', 4000, now() + interval '5 hours'), (4, 'Plein tarif', null, null)) v (n, nom, promo, fin);
insert into public.product_variants (product_id, sku) select id, 'LOT1-' || right(id::text, 1) from public.products where slug like 'lot1-%';
insert into public.product_stock (product_id, on_hand) select id, 5 from public.products where slug like 'lot1-%'
on conflict (product_id) do update set on_hand = 5;
create function pg_temp.names(p jsonb) returns text language sql as
$$ select string_agg(x ->> 'name', ', ' order by o) from jsonb_array_elements(p) with ordinality t (x, o) $$;

select is(pg_temp.names(public.site_search('{"promo": true, "category": "lot1"}') -> 'items'), 'Bientôt, Tard, Sans fin', 'Promo : la première à finir d''abord, celles sans date après');
select is(pg_temp.names(public.site_search('{"promo": true, "category": "lot1", "sort": "new"}') -> 'items'), 'Sans fin, Tard, Bientôt', 'Un autre tri reste possible');
select ok(pg_temp.names(public.site_home() -> 'flash') like '%Bientôt%Tard%Sans fin%', 'Accueil : toutes les promotions');
select ok(pg_temp.names(public.site_home() -> 'flash') not like '%Plein tarif%', 'Accueil : pas les articles sans promotion');
select isnt(public.site_search('{"promo": true, "category": "lot1"}') #>> '{items,1,ends_at}', null, 'Compte à rebours, même loin de la fin');
select is((select count(*)::integer from public.app_settings where key in ('promo.blink', 'product.image_download') and is_public and value = 'true'), 2, 'Clignotement et téléchargement : publics, allumés');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true);
select lives_ok($$select public.admin_update_settings('{"promo.blink": false, "product.image_download": false}')$$, 'La console les coupe');
select is((select count(*)::integer from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public', 'private') and p.prosrc ~ 'emandes? de badge'), 0, 'Plus de « demande de badge » dans les messages');
select is((select title_tpl from public.notification_templates where code = 'shop.badge_rejected'), 'Demande de vérification refusée', 'Avis au vendeur');
select * from finish();
rollback;
