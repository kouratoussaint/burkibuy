-- « Ma boutique » sur le Web : données ajoutées aux écrans du vendeur (20261225210000).
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);
-- Ces boutiques prennent le paiement à la livraison (réglage du 29/12/2026 : coupé par défaut pour les nouvelles).
update public.app_settings set value = 'true' where key = 'payments.cod_default';
alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'faso@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now());
update public.profiles set whatsapp_e164 = '+22670000003', first_name = 'Mariam', last_name = 'Zongo' where id = '00000000-0000-0000-0000-0000000000c3';
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c3', 'Maison', 'Ouagadougou', 'Gounghin', 'Pharmacie');
create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.shop(p text) returns uuid language sql security definer as
$$ select id from public.shops where owner_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
create function pg_temp.lines(p text, q integer) returns jsonb language sql security definer as
$$ select jsonb_build_array(jsonb_build_object('variant_id', v.id, 'quantity', q)) from public.product_variants v join public.products p2 on p2.id = v.product_id
   where p2.name = p order by v.position, v.id limit 1 $$;
create function pg_temp.names(p jsonb) returns text language sql as $$ select string_agg(x ->> 'name', ', ' order by o) from jsonb_array_elements(p -> 'items') with ordinality t(x, o) $$;

select ok(not has_function_privilege('anon', 'public.my_shop_month(date)', 'execute'), 'mois : connexion demandée');
select ok(not has_function_privilege('anon', 'public.my_shop_products(text, text, integer, integer, text)', 'execute'), 'articles : connexion demandée');
select ok(not has_function_privilege('anon', 'public.my_shop_orders(text, integer, integer, text)', 'execute'), 'commandes : connexion demandée');

set local role authenticated;
select pg_temp.as_user('c3');
select throws_ok($$select public.my_shop_month('2026-12-01')$$, 'P0002', null, 'sans boutique : pas de mois');
select throws_ok($$select public.my_shop_products(p_sort => 'sold')$$, '42501', null, 'sans boutique : pas d’articles');
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true, 'Belleville', null, true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Robe', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c1'), 'publish', true,
  'category_id', (select id from public.categories where slug = 'mode-accessoires')), '[{"name": "Vert"}, {"name": "Bleu"}]', '["S", "M", "L"]', '{}', 8, 2);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Sac', 'price_fcfa', 9000, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[]', '[]', '{}', 3, 1);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Foulard', 'price_fcfa', 2000, 'shop_id', pg_temp.shop('c1')), '[]', '[]', '{}', 20, 1);
select pg_temp.as_user('c2');
select public.open_shop('Faso Électro', 'company', 'Ouagadougou', '+22670000002', true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Bouilloire', 'price_fcfa', 12500, 'shop_id', pg_temp.shop('c2'), 'publish', true), '[]', '[]', '{}', 5, 1);

-- Un client achète chez les deux vendeurs.
select pg_temp.as_user('c3');
select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.lines('Robe', 2));
select public.add_to_cart(pg_temp.prod('Sac'), pg_temp.lines('Sac', 1));
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 1));
select lives_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001')$$, 'commande passée');

select pg_temp.as_user('c1');
-- Articles
select is(pg_temp.names(public.my_shop_products(p_sort => 'sold')), 'Robe, Sac, Foulard', 'tri : les plus vendus');
select is(pg_temp.names(public.my_shop_products(p_sort => 'stock')), 'Sac, Robe, Foulard', 'tri : stock le plus bas');
select is(pg_temp.names(public.my_shop_products(p_sort => 'price_asc')), 'Foulard, Sac, Robe', 'tri : prix croissant');
select throws_ok($$select public.my_shop_products(p_sort => 'pirate')$$, '22023', 'Tri inconnu.', 'tri inconnu refusé');
select is(public.my_shop_products(p_sort => 'sold') #>> '{items,0,sold}', '2', 'ventes de l’article');
select is(public.my_shop_products(p_sort => 'sold') #>> '{items,0,sizes}', '3', 'nombre de tailles');
select is(public.my_shop_products(p_sort => 'sold') #>> '{items,0,colors}', '2', 'nombre de couleurs');
select is(public.my_shop_products(p_sort => 'sold') #>> '{items,0,category}', 'Mode et accessoires', 'nom des produits');
select ok(public.my_shop_products(p_sort => 'sold') #>> '{items,0,slug}' like 'robe-%', 'adresse sur le site');
select is(public.my_shop_products('draft') #>> '{items,0,was_published}', 'false', 'brouillon jamais publié : peut être supprimé');
select is(jsonb_array_length(public.my_shop_products(p_limit => 2) -> 'items'), 2, 'la limite reste respectée');
select ok(public.my_shop_products()::text not like '%Bouilloire%', 'jamais les articles d’un autre vendeur');

-- Commandes
select is(public.my_shop_orders() #>> '{items,0,items_fcfa}', '45000', 'montant des articles, sans la livraison');
select is(jsonb_typeof(public.my_shop_orders() #> '{items,0,thumbs}'), 'array', 'photos des articles');
select is(jsonb_array_length(public.my_shop_orders(p_search => 'zongo') -> 'items'), 1, 'recherche par client');
select is(jsonb_array_length(public.my_shop_orders(p_search => 'robe') -> 'items'), 1, 'recherche par article');
select is(jsonb_array_length(public.my_shop_orders(p_search => 'BB-000001') -> 'items'), 1, 'recherche par numéro');
select is(jsonb_array_length(public.my_shop_orders(p_search => 'bouilloire') -> 'items'), 0, 'rien de l’autre vendeur');

-- Argent, par mois
reset role;
insert into public.shop_ledger (shop_id, kind, amount_fcfa, sales_fcfa, delivery_fcfa, commission_fcfa, order_id, created_at, available_at)
select shop_id, 'order', 43750, 45000, 1000, 2250, id, '2026-11-15 10:00+00', '2026-11-22 10:00+00' from public.orders where shop_id = pg_temp.shop('c1');
set local role authenticated;
select is(public.my_shop_month('2026-11-20') #>> '{month,earnings_fcfa}', '43750', 'mois choisi : gains');
select is(public.my_shop_month('2026-11-20') #>> '{month,from}', '2026-11-01', 'mois choisi : premier jour');
select is(jsonb_array_length(public.my_shop_month('2026-11-01') -> 'movements'), 1, 'mois choisi : mouvements');
select is(jsonb_array_length(public.my_shop_month('2026-10-01') -> 'movements'), 0, 'un autre mois est vide');
select throws_ok($$select public.my_shop_month(null)$$, '22023', 'Mois inconnu.', 'mois demandé');
select pg_temp.as_user('c2');
select is(jsonb_array_length(public.my_shop_month('2026-11-01') -> 'movements'), 0, 'jamais l’argent d’un autre vendeur');
select * from finish();
rollback;
