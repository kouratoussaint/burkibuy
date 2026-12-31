-- Marques proposées par les vendeurs et types de produits de départ (20261225220000).
begin;
-- Liste de marques vide pour ce test (102 marques de départ, B105).
delete from public.brands;
create extension if not exists pgtap with schema extensions;
select plan(49);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'faso@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.shop(p text) returns uuid language sql security definer as
$$ select id from public.shops where owner_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
create function pg_temp.brand(p text) returns uuid language sql security definer as $$ select id from public.brands where name = p $$;
create function pg_temp.brand_of(p text) returns text language sql security definer as
$$ select b.name from public.products p2 left join public.brands b on b.id = p2.brand_id where p2.name = p $$;
create function pg_temp.notes(p text, c text) returns integer language sql security definer as
$$ select count(*)::integer from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c $$;
create function pg_temp.body(p text, c text) returns text language sql security definer as
$$ select body from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c order by created_at desc, id desc limit 1 $$;
create function pg_temp.set(k text, v jsonb) returns void language sql security definer as $$ update public.app_settings set value = v where key = k $$;

-- Types de produits
select is((select count(*)::integer from public.categories where parent_id is not null and status = 'published'), 74, 'types de départ et consoles (B90)');
select is((select count(*)::integer from public.categories r where r.parent_id is null and not exists (select 1 from public.categories t where t.parent_id = r.id)), 0, 'chaque groupe de produits a ses types');
select is((select name from public.categories where slug = 'sacs-d-ecole'), 'Sacs d’école', 'nom affiché');

-- Droits
select ok(not has_function_privilege('anon', 'public.propose_brand(text)', 'execute'), 'proposer : connexion demandée');
select ok(not has_function_privilege('anon', 'public.admin_brands()', 'execute'), 'liste : connexion demandée');
select ok(not has_function_privilege('anon', 'public.admin_decide_brand(uuid, text, text, uuid, text)', 'execute'), 'décision : connexion demandée');

set local role authenticated;
select pg_temp.as_user('c3');
select throws_ok($$select public.propose_brand('Zindo')$$, '42501', null, 'sans boutique : pas de proposition');
select throws_ok($$select public.admin_brands()$$, '42501', null, 'un client ne lit pas la liste de l’équipe');
select pg_temp.as_user('a1');
insert into public.brands (slug, name) values ('samsung', 'Samsung');
insert into public.brands (slug, name, status) values ('cachee', 'Cachée', 'draft');
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true);
select throws_ok(format('select public.admin_decide_brand(%L, %L)', pg_temp.brand('Samsung'), 'accept'), '42501', null, 'un vendeur ne décide pas');
select throws_ok($$insert into public.brands (slug, name) values ('pirate', 'Pirate')$$, '42501', null, 'un vendeur n’écrit pas dans la table');

-- Proposer
select throws_ok($$select public.propose_brand('  ')$$, '22023', null, 'nom vide refusé');
select throws_ok($$select public.propose_brand('***')$$, '22023', null, 'nom sans lettre refusé');
select throws_ok($$select public.propose_brand('cachee')$$, '22023', 'Cette marque n''est pas proposée sur BurkiBuy.', 'marque retirée par l’équipe');
select is(public.propose_brand('SAMSUNG') ->> 'pending', 'false', 'marque connue : rendue telle quelle');
select is(public.propose_brand('  Faso   Dan  ') - 'id', '{"name": "Faso Dan", "pending": true}'::jsonb, 'nouvelle marque : en attente, espaces nettoyés');
select is((public.propose_brand('faso dan') ->> 'id')::uuid, pg_temp.brand('Faso Dan'), 'proposée deux fois : une seule marque');
select is((select name from public.brands where pending), 'Faso Dan', 'son vendeur la lit');
select is(pg_temp.notes('a1', 'team.brand.proposed'), 1, 'équipe prévenue une fois');
select is(pg_temp.body('a1', 'team.brand.proposed'), 'Awa Mode propose la marque « Faso Dan ».', 'message de l’équipe');

-- Dans la fiche article
select lives_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Pagne', 'price_fcfa', 9000, 'shop_id', pg_temp.shop('c1'), 'publish', true, 'brand_id', pg_temp.brand('Faso Dan')), '[]', '[]', '{}', 5, 1)$$, 'article avec une marque en attente');
select is(pg_temp.brand_of('Pagne'), 'Faso Dan', 'marque enregistrée');
select throws_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'X', 'price_fcfa', 9000, 'shop_id', pg_temp.shop('c1'), 'brand_id', pg_temp.brand('Cachée')), '[]', '[]', '{}', 5, 1)$$, 'P0002', null, 'marque retirée refusée');
select lives_ok($$select public.save_shop_product(pg_temp.prod('Pagne'), jsonb_build_object('brand_id', pg_temp.brand('Samsung')))$$, 'marque changée');
select is(pg_temp.brand_of('Pagne'), 'Samsung', 'nouvelle marque');
select lives_ok($$select public.save_shop_product(pg_temp.prod('Pagne'), jsonb_build_object('name', 'Pagne'))$$, 'modification sans la marque');
select is(pg_temp.brand_of('Pagne'), 'Samsung', 'marque gardée');
select public.save_shop_product(pg_temp.prod('Pagne'), jsonb_build_object('brand_id', pg_temp.brand('Faso Dan')));

-- Un visiteur ne voit pas la marque en attente, mais l'article est en vente.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select string_agg(name, ',') from public.brands), 'Samsung', 'marque en attente invisible');
select is(public.site_search('{}') ->> 'total', '1', 'article en vente tout de suite');
select is(public.site_search('{}') #>> '{items,0,brand}', null, 'sans marque affichée');
set local role authenticated;

-- L'équipe décide
select pg_temp.as_user('c2');
select public.open_shop('Faso Électro', 'company', 'Ouagadougou', '+22670000002', true);
select is((public.propose_brand('Faso Dan') ->> 'pending'), 'true', 'un autre vendeur reprend la même proposition');
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Nappe', 'price_fcfa', 4000, 'shop_id', pg_temp.shop('c2'), 'publish', true, 'brand_id', (public.propose_brand('Faso Dan') ->> 'id')), '[]', '[]', '{}', 5, 1);
select public.propose_brand('Samsumg');
select public.save_shop_product(pg_temp.prod('Nappe'), jsonb_build_object('brand_id', pg_temp.brand('Samsumg')));
select pg_temp.as_user('a1');
select is(public.console_header() ->> 'brands_pending', '2', 'compteur de la console');
select is(public.admin_brands() #>> '{0,shop}', 'Awa Mode', 'à vérifier d’abord, avec la boutique');
select is(public.admin_brands() #>> '{0,products}', '1', 'nombre d’articles');
select throws_ok(format('select public.admin_decide_brand(%L, %L, %L)', pg_temp.brand('Samsumg'), 'accept', 'samsung'), '22023', null, 'nom corrigé déjà pris : à réunir');
select lives_ok(format('select public.admin_decide_brand(%L, %L, null, %L)', pg_temp.brand('Samsumg'), 'merge', pg_temp.brand('Samsung')), 'réunie avec la bonne marque');
select is(pg_temp.brand_of('Nappe'), 'Samsung', 'ses articles suivent');
select is(pg_temp.body('c2', 'shop.brand_accepted'), 'La marque « Samsung » s''affiche maintenant sur vos articles.', 'vendeur prévenu avec le nom retenu');
select lives_ok(format('select public.admin_decide_brand(%L, %L, %L)', pg_temp.brand('Faso Dan'), 'accept', 'Faso Dan Fani'), 'acceptée, nom corrigé');
select is((select slug || ':' || status from public.brands where name = 'Faso Dan Fani'), 'faso-dan-fani:published', 'en ligne');
select throws_ok(format('select public.admin_decide_brand(%L, %L)', pg_temp.brand('Faso Dan Fani'), 'accept'), '22023', 'Cette marque a déjà été traitée.', 'pas deux fois');
select pg_temp.as_user('c1');
select public.propose_brand('Inconnue');
select public.save_shop_product(pg_temp.prod('Pagne'), jsonb_build_object('brand_id', pg_temp.brand('Inconnue')));
select pg_temp.as_user('a1');
select throws_ok(format('select public.admin_decide_brand(%L, %L)', pg_temp.brand('Inconnue'), 'refuse'), '22023', null, 'refus : motif demandé');
select lives_ok(format('select public.admin_decide_brand(%L, %L, null, null, %L)', pg_temp.brand('Inconnue'), 'refuse', 'Ce n’est pas une marque'), 'refusée');
select is(pg_temp.brand_of('Pagne'), null, 'article gardé, sans marque');
select is(pg_temp.notes('c1', 'shop.brand_refused'), 1, 'vendeur prévenu du refus');

-- Promotion sur une catégorie : les articles rangés dans un de ses types en font partie.
select public.save_shop_product(pg_temp.prod('Pagne'), jsonb_build_object('category_id', (select id from public.categories where slug = 'pagnes-et-tissus')))
from (select pg_temp.as_user('c1')) x;
select pg_temp.set('marketplace.staff_edits_products', 'true');
select pg_temp.as_user('a1');
select lives_ok($$select public.admin_create_promotion('Test types', 'percent', 10, p_category_id => (select id from public.categories where slug = 'mode-accessoires'))$$, 'promotion : types compris');

-- Réglages
select pg_temp.set('marketplace.brand_pending_max', '1');
select pg_temp.as_user('c1');
select public.propose_brand('Une');
select throws_ok($$select public.propose_brand('Deux')$$, '22023', null, 'trop de marques en attente');
select pg_temp.set('marketplace.brand_auto', 'true');
select is(public.propose_brand('Deux') ->> 'pending', 'false', 'acceptation sans contrôle si l’équipe le choisit');
select pg_temp.set('marketplace.brand_proposals', 'false');
select throws_ok($$select public.propose_brand('Trois')$$, '22023', 'Choisissez une marque de la liste.', 'propositions fermées');
select is(public.marketplace_info() ->> 'brand_proposals', 'false', 'option lue par l’écran du vendeur');
select * from finish();
rollback;
