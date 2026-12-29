-- Choix du client et caractéristiques selon le type de produit (B72).
begin;
create extension if not exists pgtap with schema extensions;
select plan(43);
alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'faso@test.bf', now()),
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
create function pg_temp.cat(p text) returns uuid language sql security definer as $$ select id from public.categories where slug = p $$;
create function pg_temp.labels(p text) returns text language sql security definer as
$$ select string_agg(coalesce(v.label, '-') || '=' || coalesce(v.price_fcfa::text, 'base') || case when v.availability = 'available' then '' else ' (indispo)' end,
                     ', ' order by v.position)
   from public.product_variants v where v.product_id = pg_temp.prod(p) and v.archived_at is null $$;
create function pg_temp.vid(p text, l text) returns uuid language sql security definer as
$$ select id from public.product_variants where product_id = pg_temp.prod(p) and label = l and archived_at is null $$;
create function pg_temp.phone() returns jsonb language sql as $$ select '[
  {"name": "Stockage", "price": true, "values": [{"value": "256 Go"}, {"value": "512 Go"}]},
  {"name": "RAM", "price": true, "values": ["8 Go", "12 Go"]},
  {"name": "Couleur", "color": true, "values": [{"value": "Noir", "hex": "#111827"}]}]'::jsonb $$;
create function pg_temp.prices() returns jsonb language sql as $$ select '[
  {"values": ["512 Go", "12 Go"], "price": 340000},
  {"values": ["512 Go", "8 Go"], "price": 300000},
  {"values": ["256 Go", "8 Go"], "available": false}]'::jsonb $$;

-- 1. Modèles de départ
select is((select count(*)::int from public.categories c where c.parent_id is not null and c.status = 'published'
           and exists (select 1 from public.category_attributes a where a.category_id = c.id)), 73, 'chaque type a son modèle');
select is((select jsonb_agg(c ->> 'name') from jsonb_array_elements(public.category_template(pg_temp.cat('smartphones')) -> 'choices') c),
          '["Stockage", "RAM", "Couleur"]', 'smartphones : Stockage, RAM, Couleur');
select is((select jsonb_agg(c ->> 'name') from jsonb_array_elements(public.category_template(pg_temp.cat('smartphones')) -> 'choices') c
           where (c ->> 'price')::boolean), '["Stockage", "RAM"]', 'le prix suit Stockage et RAM');
select is((select f ->> 'required' from jsonb_array_elements(public.category_template(pg_temp.cat('smartphones')) -> 'features') f
           where f ->> 'name' = 'État'), 'true', 'État obligatoire en électronique');
select is((select jsonb_agg(c ->> 'name') from jsonb_array_elements(public.category_template(pg_temp.cat('riz-cereales-et-farines')) -> 'choices') c),
          '["Poids"]', 'alimentation : le poids, sans taille ni couleur');
select is(jsonb_array_length(public.category_template(pg_temp.cat('jouets')) -> 'choices'), 0, 'jouets : aucun choix proposé');
select ok(has_function_privilege('anon', 'public.category_template(uuid)', 'execute'), 'modèle lisible sans connexion');
select ok(not has_function_privilege('anon', 'public.set_product_choices(uuid, jsonb, jsonb)', 'execute'), 'choix : connexion demandée');
select ok(not has_function_privilege('anon', 'public.admin_save_category_template(uuid, jsonb)', 'execute'), 'modèle : connexion demandée');

-- 2. Console : modèle d'un type
set local role authenticated;
select pg_temp.as_user('c3');
select throws_ok($$select public.admin_save_category_template(pg_temp.cat('jouets'), '{"choices": []}')$$, '42501', null, 'un client ne change pas un modèle');
select pg_temp.as_user('a1');
select throws_ok($$select public.admin_save_category_template(pg_temp.cat('jouets'), '{"choices": [{"name": "Âge", "values": ["3 ans", "3 ANS"]}]}')$$,
  '22023', null, 'valeur en double refusée');
select is(public.admin_save_category_template(pg_temp.cat('jouets'),
  '{"choices": [{"name": "Âge", "price": true, "values": ["3 ans", "5 ans"]}], "features": [{"name": "Piles", "list": true, "required": true, "values": ["Fournies", "Non fournies"]}]}')
  #>> '{choices,0,values,1,value}', '5 ans', 'modèle enregistré');
select is(public.category_template(pg_temp.cat('decoration')) ->> 'inherited_from', null, 'un type a son propre modèle');
select lives_ok($$select public.admin_reset_category_template(pg_temp.cat('decoration'))$$, 'modèle du type retiré');
select is(public.category_template(pg_temp.cat('decoration')) ->> 'inherited_from', 'Maison et électroménager', 'il reprend celui de sa catégorie');

-- 3. Article à choix multiples, prix par combinaison
select pg_temp.as_user('c2');
select public.open_shop('Faso Électro', 'company', 'Ouagadougou', '+22670000002', true);
select throws_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'S22', 'price_fcfa', 250000, 'shop_id', pg_temp.shop('c2'),
  'category_id', pg_temp.cat('smartphones'), 'choices', pg_temp.phone(), 'prices', pg_temp.prices(), 'features', '[{"name": "Garantie", "value": "12 mois"}]'::jsonb), '[]', '[]', '{}', 4)$$,
  '22023', 'Indiquez « État » : obligatoire pour ce type de produit.', 'caractéristique obligatoire manquante');
select lives_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'S22', 'price_fcfa', 250000, 'shop_id', pg_temp.shop('c2'),
  'category_id', pg_temp.cat('smartphones'), 'publish', true, 'choices', pg_temp.phone(), 'prices', pg_temp.prices(),
  'features', '[{"name": "État", "value": "Neuf"}, {"name": "Garantie", "value": "12 mois"}, {"name": "Écran", "value": " "}]'::jsonb), '[]', '[]', '{}', 4)$$, 'article créé');
reset role;
select is(pg_temp.labels('S22'), '256 Go · 8 Go · Noir=base (indispo), 256 Go · 12 Go · Noir=base, 512 Go · 8 Go · Noir=300000, 512 Go · 12 Go · Noir=340000',
          'une combinaison par valeur, prix et indisponibilité');
select is((select size || ' / ' || color_name || ' ' || color_hex from public.product_variants where id = pg_temp.vid('S22', '512 Go · 12 Go · Noir')),
          '512 Go · 12 Go / Noir #111827', 'taille et couleur toujours remplies');
select is((select features from public.products where name = 'S22'), '[{"name": "État", "value": "Neuf"}, {"name": "Garantie", "value": "12 mois"}]',
          'caractéristiques vides retirées');
select is((select on_hand from public.product_stock where product_id = pg_temp.prod('S22')), 4, 'un seul stock pour l''article');
set local role authenticated;
select pg_temp.as_user('c2');
select is(public.set_product_choices(pg_temp.prod('S22'), pg_temp.phone(), pg_temp.prices()) -> 'prices',
          '[{"price": null, "values": ["256 Go", "8 Go"], "available": false}, {"price": null, "values": ["256 Go", "12 Go"], "available": true},
            {"price": 300000, "values": ["512 Go", "8 Go"], "available": true}, {"price": 340000, "values": ["512 Go", "12 Go"], "available": true}]',
          'prix relus pour la saisie');
select pg_temp.as_user('c1');
select throws_ok($$select public.set_product_choices(pg_temp.prod('S22'), '[]', '[]')$$, '42501', null, 'article d''une autre boutique');
select throws_ok($$select public.set_product_features(pg_temp.prod('S22'), '[]')$$, '42501', null, 'caractéristiques d''une autre boutique');
reset role;

-- 4. Fiche publique et panier
select is((select jsonb_agg(c ->> 'name') from jsonb_array_elements(public.site_product((select slug from public.products where name = 'S22')) -> 'choices') c),
          '["Stockage", "RAM", "Couleur"]', 'la fiche publique donne les choix');
select is(public.site_product((select slug from public.products where name = 'S22')) #>> '{features,0,value}', 'Neuf', 'et les caractéristiques');
select is((select v -> 'options' -> 1 ->> 'value' from jsonb_array_elements(public.site_product((select slug from public.products where name = 'S22')) -> 'variants') v
           where v ->> 'label' = '512 Go · 12 Go · Noir'), '12 Go', 'chaque combinaison donne ses valeurs');
select is((select (v ->> 'price')::int from jsonb_array_elements(public.site_product((select slug from public.products where name = 'S22')) -> 'variants') v
           where v ->> 'label' = '512 Go · 8 Go · Noir'), 300000, 'et son prix');
set local role authenticated;
select pg_temp.as_user('c3');
select lives_ok($$select public.add_to_cart(pg_temp.prod('S22'), jsonb_build_array(jsonb_build_object('variant_id', pg_temp.vid('S22', '512 Go · 12 Go · Noir'), 'quantity', 1)))$$,
                'ajout au panier');
select is((public.get_cart() #>> '{total_fcfa}')::int, 340000, 'prix de la combinaison au panier');
select throws_ok($$select public.add_to_cart(pg_temp.prod('S22'), jsonb_build_array(jsonb_build_object('variant_id', pg_temp.vid('S22', '256 Go · 8 Go · Noir'), 'quantity', 1)))$$,
                 null, null, 'combinaison indisponible refusée');
select lives_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001')$$, 'commande passée');
reset role;
select is((select l.label from public.order_item_lines l join public.order_items i on i.id = l.order_item_id
           where i.product_id = pg_temp.prod('S22')), '512 Go · 12 Go · Noir', 'libellé gardé dans la commande');

-- 5. Modification : valeurs renommées et retirées
set local role authenticated;
select pg_temp.as_user('c2');
select set_config('t.v', pg_temp.vid('S22', '512 Go · 12 Go · Noir')::text, true);
select lives_ok($$select public.set_product_choices(pg_temp.prod('S22'), '[
  {"name": "Stockage", "price": true, "values": ["512 Go"]},
  {"name": "RAM", "price": true, "values": ["8 Go", {"value": "12Go", "from": "12 Go"}]},
  {"name": "Couleur", "color": true, "values": [{"value": "Noir", "hex": "#111827"}]}]',
  '[{"values": ["512 Go", "12Go"], "price": 345000}, {"values": ["512 Go", "8 Go"], "price": 300000}]')$$, 'choix modifiés');
reset role;
select is(pg_temp.labels('S22'), '512 Go · 8 Go · Noir=300000, 512 Go · 12Go · Noir=345000', 'valeur retirée, valeur renommée');
select is(pg_temp.vid('S22', '512 Go · 12Go · Noir')::text, current_setting('t.v'), 'la combinaison renommée garde sa place');
set local role authenticated;
select pg_temp.as_user('c2');
select throws_ok($$select public.set_product_choices(pg_temp.prod('S22'), '[{"name": "Poids", "values": []}]', '[]')$$,
                 '22023', 'Choisissez au moins une valeur pour « Poids ».', 'choix sans valeur refusé');
select throws_ok($$select public.set_product_choices(pg_temp.prod('S22'), (select jsonb_agg(jsonb_build_object('name', 'C' || i,
                   'values', jsonb_build_array('a', 'b', 'c', 'd'))) from generate_series(1, 5) i), '[]')$$,
                 '22023', 'Trop de combinaisons : 300 au plus. Retirez des valeurs.', 'nombre de combinaisons limité');
select lives_ok($$select public.set_product_choices(pg_temp.prod('S22'), (select jsonb_agg(jsonb_build_object('name', 'C' || i,
                   'values', jsonb_build_array('a', 'b'))) from generate_series(1, 6) i), '[]')$$, 'six choix acceptés');
select is((select count(*)::int from public.product_variants where product_id = pg_temp.prod('S22') and archived_at is null), 64, 'sans limite de choix');

-- 6. Articles d'avant et saisie ancienne
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Robe', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c1')),
                                  '[{"name": "Vert", "hex": "#16A34A"}]', '["M", "L"]', '{"L": 19000}', 3);
reset role;
select is(pg_temp.labels('Robe'), 'M · Vert=base, L · Vert=19000', 'tailles et couleurs : libellé');
select is((select choices from public.products where name = 'Robe'),
          '[{"name": "Taille", "color": false, "price": true, "values": [{"value": "M"}, {"value": "L"}]},
            {"name": "Couleur", "color": true, "price": false, "values": [{"value": "Vert", "hex": "#16A34A"}]}]', 'choix Taille et Couleur déduits');
select is((select options from public.product_variants where id = pg_temp.vid('Robe', 'M · Vert')),
          '[{"name": "Taille", "value": "M"}, {"name": "Couleur", "hex": "#16A34A", "color": true, "value": "Vert"}]', 'combinaison déduite');
select * from finish();
rollback;
