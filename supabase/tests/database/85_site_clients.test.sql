-- Site Web des clients : rayons, marques, recherche et filtres, accueil, fiche article, boutiques.
begin;
-- Liste de marques vide pour ce test (102 marques de départ, B105).
delete from public.brands;
create extension if not exists pgtap with schema extensions;
select plan(68);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'kadi@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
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
create function pg_temp.slug(p text) returns text language sql security definer as $$ select slug from public.products where name = p $$;
create function pg_temp.cat(p text) returns uuid language sql security definer as $$ select id from public.categories where slug = p $$;
-- Noms trouvés par une recherche, dans l'ordre.
create function pg_temp.names(p jsonb) returns text language sql as
$$ select coalesce(string_agg(e ->> 'name', ', ' order by o), '') from jsonb_array_elements(public.site_search(p) -> 'items') with ordinality x (e, o) $$;

-- 1. Rayons de départ.
select is((select count(*)::integer from public.categories where parent_id is null and status = 'published'), 10, 'dix rayons');
select is((select count(*)::integer from jsonb_array_elements(public.site_menu() -> 'categories') c where c ->> 'parent_id' is null), 10, 'menu : les dix rayons, même vides');
select is(public.site_menu() -> 'brands', '[]'::jsonb, 'menu : aucune marque inventée');
select is(public.site_home('Ouagadougou') -> 'reco', '[]'::jsonb, 'accueil sans article : rien d''inventé');
select is(jsonb_array_length(public.site_shops()), 0, 'une boutique sans article ne s''affiche pas dans la liste');

-- 2. Deux vendeurs, leurs articles, des marques.
set local role authenticated;
select pg_temp.as_user('c1');
select public.open_shop('Kadi Sport', 'company', 'Ouagadougou', '+22670000001', true, 'Gounghin', null, true);
select public.create_product_full(jsonb_build_object('name', 'Baskets de course légères', 'price_fcfa', 32000, 'shop_id', pg_temp.shop('c1'), 'publish', true, 'category_id', pg_temp.cat('mode-accessoires')),
  '[{"name": "Blanc", "hex": "#FFFFFF"}, {"name": "Noir", "hex": "#111827"}]', '["41", "42"]', '{}', 8, 2);
select public.create_product_full(jsonb_build_object('name', 'Casque sans fil', 'price_fcfa', 14900, 'shop_id', pg_temp.shop('c1'), 'publish', true, 'category_id', pg_temp.cat('telephone-electronique')), '[]', '[]', '{}', 5, 1);
select public.create_product_full(jsonb_build_object('name', 'Ballon caché', 'price_fcfa', 7000, 'shop_id', pg_temp.shop('c1'), 'publish', false, 'category_id', pg_temp.cat('sport-loisirs')), '[]', '[]', '{}', 5, 1);
select pg_temp.as_user('c2');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000002', true);
select public.create_product_full(jsonb_build_object('name', 'Robe longue brodée', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c2'), 'publish', true, 'category_id', pg_temp.cat('mode-accessoires')), '[{"name": "Vert", "hex": "#306E35"}]', '[]', '{}', 3, 1);
select public.create_product_full(jsonb_build_object('name', 'Savon noir', 'price_fcfa', 3000, 'shop_id', pg_temp.shop('c2'), 'publish', true, 'category_id', pg_temp.cat('beaute-sante')), '[]', '[]', '{}', 0, 1);

select throws_ok($$insert into public.brands (slug, name) values ('pirate', 'Pirate')$$, '42501', null, 'vendeur : ne crée pas de marque');
select pg_temp.as_user('a1');
select lives_ok($$insert into public.brands (slug, name) values ('zindo', 'Zindo'), ('faabo', 'Faabo'), ('vide', 'Vide')$$, 'équipe catalogue : crée des marques');
select throws_ok($$insert into public.brands (slug, name) values ('zindo-2', ' zindo ')$$, '23505', null, 'pas deux fois le même nom');
select lives_ok($$insert into public.categories (slug, name, parent_id, status) values ('bottes', 'Bottes', pg_temp.cat('mode-accessoires'), 'published')$$, 'sous-rayon');
reset role;
update public.products set brand_id = (select id from public.brands where slug = 'zindo'), category_id = pg_temp.cat('bottes') where name = 'Baskets de course légères';
update public.products set brand_id = (select id from public.brands where slug = 'faabo') where name = 'Robe longue brodée';
update public.products set promo_price_fcfa = 24500, promo_starts_at = now() - interval '1 day', promo_ends_at = now() + interval '2 days' where name = 'Baskets de course légères';
update public.products set promo_price_fcfa = 12000 where name = 'Casque sans fil';
update public.shops set verified_at = now() where id = pg_temp.shop('c1');

-- 3. Un visiteur sans compte lit le site.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from private.site_items()$$, '42501', null, 'les articles bruts restent internes');
select is((select string_agg(slug, ',' order by slug) from public.brands), 'faabo,vide,zindo', 'marques publiées lisibles');
select is((select string_agg((b ->> 'slug') || ':' || (b ->> 'count'), ',' order by b ->> 'slug') from jsonb_array_elements(public.site_menu() -> 'brands') b), 'faabo:1,zindo:1',
  'menu : seulement les marques qui ont un article');
select is((select c ->> 'count' from jsonb_array_elements(public.site_menu() -> 'categories') c where c ->> 'slug' = 'mode-accessoires'), '2', 'un rayon compte ses sous-rayons');
select is(public.site_menu() #>> '{settings,site.budget_price}', '5000', 'réglages publics du site');
select ok(not (public.site_menu() -> 'settings' ? 'delivery.default_carrier'), 'aucun réglage interne');
select is(public.site_search('{}') ->> 'total', '4', 'tout le catalogue, sans le brouillon');
select is(pg_temp.names('{"sort": "price_asc", "city": "Ouagadougou"}'), 'Casque sans fil, Robe longue brodée, Baskets de course légères, Savon noir', 'prix croissant ; épuisés à la fin');
select is(pg_temp.names('{"sort": "price_desc", "stock": true}'), 'Baskets de course légères, Robe longue brodée, Casque sans fil', 'disponibles seulement, prix décroissant');
select is(pg_temp.names('{"category": "mode-accessoires", "sort": "price_asc"}'), 'Robe longue brodée, Baskets de course légères', 'rayon et ses sous-rayons');
select is(pg_temp.names('{"category": "bottes"}'), 'Baskets de course légères', 'sous-rayon');
select throws_ok($$select public.site_search('{"category": "inconnu"}')$$, 'P0002', null, 'rayon inconnu');
select is(pg_temp.names('{"q": "BASKET legere"}'), 'Baskets de course légères', 'recherche sans accents, pluriel ou singulier');
select is(pg_temp.names('{"q": "faabo"}'), 'Robe longue brodée', 'recherche par marque');
select is(pg_temp.names('{"q": "kadi sport", "sort": "price_asc"}'), 'Casque sans fil, Baskets de course légères', 'recherche par boutique');
select is(public.site_search('{"q": "%"}') ->> 'total', '4', 'un signe seul ne filtre rien');
select is(pg_temp.names('{"brands": ["zindo"]}'), 'Baskets de course légères', 'filtre marque');
select is(pg_temp.names('{"max": "13000", "stock": true}'), 'Casque sans fil', 'filtre prix : le prix promo compte');
select is(pg_temp.names('{"promo": true, "sort": "price_asc"}'), 'Casque sans fil, Baskets de course légères', 'en promotion');
select is(pg_temp.names('{"flash": true}'), 'Baskets de course légères', 'vente flash : promotion qui finit bientôt');
select is(pg_temp.names('{"pickup": true, "sort": "price_asc"}'), 'Casque sans fil, Baskets de course légères', 'retrait possible');
select is(pg_temp.names('{"quick": true, "city": "Ouagadougou", "sort": "price_asc"}'), 'Casque sans fil, Baskets de course légères', 'livraison rapide : vendeurs de la ville');
select is(public.site_search('{"quick": true, "city": "Banfora"}') ->> 'total', '0', 'pas de livraison rapide dans une ville sans délai propre');
select is(public.site_search('{"city": "Ouagadougou"}') #>> '{facets,quick}', '2', 'compteur de la livraison rapide');
select is(pg_temp.names('{"color": "noir"}'), 'Baskets de course légères', 'couleur');
select is(public.site_search('{"verified": true}') ->> 'total', '2', 'boutique vérifiée');
select is(public.site_search('{"brands": ["zindo"]}') #>> '{facets,brands,1,count}', '1', 'les autres marques gardent leur nombre');
select is(public.site_search('{"size": "2", "page": "2", "sort": "price_asc"}') #>> '{items,0,name}', 'Baskets de course légères', 'page 2');
select is(public.site_search('{"size": "9999"}') ->> 'size', '60', 'taille de page plafonnée');
select is(public.site_search(jsonb_build_object('shop', pg_temp.shop('c2'))) ->> 'total', '2', 'articles d''une boutique');
select is((select e ->> 'lead_hours' from jsonb_array_elements(public.site_search('{"city": "Ouagadougou", "q": "robe"}') -> 'items') e), '24', 'vendeur d''une autre ville : 24 h');
select is((select e ->> 'lead_hours' from jsonb_array_elements(public.site_search('{"city": "Ouagadougou", "q": "casque"}') -> 'items') e), '6', 'vendeur de la ville : 6 h');

-- 4. Fiche article.
select is(public.site_product(pg_temp.slug('Baskets de course légères'), 'Ouagadougou') ->> 'price', '24500', 'fiche : prix promo');
select is(jsonb_array_length(public.site_product(pg_temp.slug('Baskets de course légères')) -> 'variants'), 4, 'fiche : combinaisons');
select is((select string_agg(e ->> 'slug', '>' order by o) from jsonb_array_elements(public.site_product(pg_temp.slug('Baskets de course légères')) -> 'path') with ordinality x (e, o)),
  'mode-accessoires>bottes', 'fiche : chemin du rayon');
select is(public.site_product(pg_temp.slug('Baskets de course légères')) #>> '{same_shop,0,name}', 'Casque sans fil', 'fiche : même boutique');
select is(public.site_product(pg_temp.slug('Baskets de course légères')) #>> '{similar,0,name}', 'Robe longue brodée', 'fiche : articles proches d''autres vendeurs');
select is(public.site_product(pg_temp.slug('Baskets de course légères')) ->> 'delivery_fee', '1000', 'fiche : frais de livraison');
select is(public.site_product(pg_temp.slug('Baskets de course légères')) ->> 'sold', '0', 'fiche : ventes montrées même à zéro');
select throws_ok($$select public.site_product(pg_temp.slug('Ballon caché'))$$, 'P0002', null, 'un brouillon n''a pas de fiche');
select ok(public.site_product(pg_temp.slug('Baskets de course légères'))::text !~ '22670000001', 'le numéro du vendeur ne sort jamais');

-- 5. Boutiques.
select is(jsonb_array_length(public.site_shops()), 2, 'deux boutiques avec des articles');
select is(public.site_shop(pg_temp.shop('c1')) ->> 'products', '2', 'boutique : nombre d''articles');
select ok(public.site_shop(pg_temp.shop('c1'))::text !~ '22670000001', 'boutique : pas de numéro');

-- 6. Ventes, avis, accueil.
reset role;
set local role authenticated;
select pg_temp.as_user('c3');
select lives_ok($$select public.add_to_cart(pg_temp.prod('Casque sans fil'), (select jsonb_build_array(jsonb_build_object('variant_id', id, 'quantity', 2)) from public.product_variants where product_id = pg_temp.prod('Casque sans fil')))$$, 'ajout au panier');
select lives_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001')$$, 'commande');
select is(public.site_home('Ouagadougou') #>> '{best,0,name}', 'Casque sans fil', 'accueil : meilleures ventes');
select is(public.site_home('Ouagadougou') #>> '{best,0,sold}', '2', 'carte : nombre de ventes');
select is(public.site_home('Ouagadougou') #>> '{flash,0,name}', 'Baskets de course légères', 'accueil : la promotion qui finit bientôt en premier');
select is((select count(*)::integer from jsonb_array_elements(public.site_home() -> 'reco') e where e ->> 'name' = 'Savon noir'), 0, 'accueil : pas d''article épuisé');
select is(jsonb_array_length(public.site_home() -> 'blocks'), 2, 'accueil : un bloc par rayon rempli');
select is((select string_agg(e ->> 'name', ', ' order by o) from jsonb_array_elements(public.site_products(array[pg_temp.prod('Robe longue brodée'), pg_temp.prod('Casque sans fil'), pg_temp.prod('Ballon caché')])) with ordinality x (e, o)),
  'Robe longue brodée, Casque sans fil', 'articles demandés : ordre gardé, brouillon écarté');

-- 7. Une boutique suspendue ou une marque masquée disparaît du site ; les réglages se changent dans la console.
select pg_temp.as_user('a1');
select lives_ok($$select public.admin_update_settings('{"site.flash_days": 1, "site.rayon_blocks": 1}')$$, 'réglages du site depuis la console');
select lives_ok($$select public.admin_update_settings('{"shop.sales_badge_min": 5, "shop.sales_badge_cards": false}')$$, 'réglage des ventes affichées');
select is(public.site_products(array[pg_temp.prod('Casque sans fil')]) #>> '{0,sold}', null, 'carte : ventes masquées par le réglage');
select is(public.site_product(pg_temp.slug('Casque sans fil')) ->> 'sold', null, 'fiche : 2 ventes sous le seuil de 5');
select is(jsonb_array_length(public.site_home() -> 'flash') || '/' || jsonb_array_length(public.site_home() -> 'blocks'), '2/1', 'réglages appliqués ; Promo montre toutes les promotions (B98)');
reset role;
update public.brands set status = 'draft' where slug = 'zindo';
update public.shops set status = 'suspended' where id = pg_temp.shop('c2');
select is(public.site_product(pg_temp.slug('Baskets de course légères')) ->> 'brand', null, 'marque masquée');
select is(public.site_search('{}') ->> 'total', '2', 'boutique suspendue : ses articles disparaissent');

select * from finish();
rollback;
