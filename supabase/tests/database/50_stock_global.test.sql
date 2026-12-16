-- D73 : un article = un stock global, des couleurs, des tailles (prix par taille facultatif, photos par couleur).
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'catalogue@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.roles (id, code, name) values ('90000000-0000-0000-0000-000000000001', 'catalogue_seul', 'Catalogue seul');
insert into public.role_permissions (role_id, permission_code) values ('90000000-0000-0000-0000-000000000001', 'catalog.manage');
insert into public.user_roles (user_id, role_id) values ('00000000-0000-0000-0000-0000000000b1', '90000000-0000-0000-0000-000000000001');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';

-- Création : couleurs, tailles, prix par taille et stock de départ en une fois.
create temp table r on commit drop as select public.create_product_full(
  '{"name":"T-shirt Faso","slug":"t-shirt-faso","price_fcfa":5000}',
  '[{"name":"Noir","hex":"#111827"},{"name":"Blanc","hex":"#ffffff"}]',
  '["s","M","XXL","m"]', '{"XXL":5500}', 30, 5) as j;
select is((select j -> 'sizes' from r), '["S", "M", "XXL"]'::jsonb, 'tailles en majuscules, sans doublon, dans l''ordre');
select is((select j -> 'colors' -> 1 ->> 'hex' from r), '#FFFFFF', 'teinte normalisée');
select is((select j -> 'stock' ->> 'on_hand' from r), '30', 'stock de départ');
select is((select j -> 'stock' ->> 'reorder_threshold' from r), '5', 'seuil d''alerte');
select is((select count(*)::int from public.product_variants where product_id = (select (j ->> 'id')::uuid from r) and archived_at is null),
  6, 'une combinaison par couleur × taille (invisible pour l''équipe)');
select is((select price_fcfa from public.product_variants where product_id = (select (j ->> 'id')::uuid from r) and size = 'XXL' and color_name = 'Blanc'),
  5500, 'prix par taille');
select is((select price_fcfa from public.product_variants where product_id = (select (j ->> 'id')::uuid from r) and size = 'M' and color_name = 'Noir'),
  null, 'taille sans prix propre : prix de l''article');
select is((select status::text from public.products where id = (select (j ->> 'id')::uuid from r)), 'draft', 'article en brouillon');

-- Photo rattachée à une couleur, qui la suit quand la couleur est renommée.
insert into public.product_media (id, product_id, kind, path, position) values
  ('70000000-0000-0000-0000-000000000001', (select (j ->> 'id')::uuid from r), 'photo', 'products/' || (select j ->> 'id' from r) || '/noir.webp', 0);
select lives_ok($$select public.set_media_color('70000000-0000-0000-0000-000000000001', 'noir')$$, 'photo rattachée à « Noir »');
select is((select j -> 'colors' -> 0 ->> 'photos' from (select public.product_options((select (j ->> 'id')::uuid from r)) as j) x), '1',
  'la couleur compte sa photo');
select throws_ok($$select public.set_media_color('70000000-0000-0000-0000-000000000001', 'Rouge')$$, '22023', null,
  'couleur absente refusée');

-- Modifier : renommer Noir en Noir mat, retirer S, ajouter Vert ; prix XXL retiré.
create temp table r2 on commit drop as select public.set_product_options((select (j ->> 'id')::uuid from r),
  '[{"name":"Noir mat","hex":"#111827","from":"Noir"},{"name":"Blanc","hex":"#FFFFFF"},{"name":"Vert","hex":"#10B981"}]',
  '["M","XXL"]', '{}') as j;
select is((select jsonb_agg(c ->> 'name') from r2, jsonb_array_elements(j -> 'colors') c), '["Noir mat", "Blanc", "Vert"]'::jsonb,
  'couleurs dans l''ordre donné');
select is((select j -> 'colors' -> 0 ->> 'photos' from r2), '1', 'la photo suit la couleur renommée');
select is((select count(*)::int from public.product_variants where product_id = (select (j ->> 'id')::uuid from r) and archived_at is null),
  6, '3 couleurs × 2 tailles');
select ok((select archived_at is not null from public.product_variants where product_id = (select (j ->> 'id')::uuid from r)
           and size = 'S' and color_name = 'Noir mat'), 'taille retirée : combinaison archivée, jamais effacée');
select is((select j -> 'size_prices' from r2), '{}'::jsonb, 'prix par taille retiré');
select is((select j -> 'stock' ->> 'on_hand' from r2), '30', 'le stock de l''article ne bouge pas');

-- Une commande puise dans le stock de l'article, quelle que soit la combinaison.
reset role;
select private.stock_reserve((select id from public.product_variants where product_id = (select (j ->> 'id')::uuid from r)
                               and size = 'M' and color_name = 'Vert'), 2, null);
select private.stock_reserve((select id from public.product_variants where product_id = (select (j ->> 'id')::uuid from r)
                               and size = 'XXL' and color_name = 'Blanc'), 1, null);
select results_eq($$select on_hand, reserved from public.product_stock where product_id = (select (j ->> 'id')::uuid from r)$$,
  $$values (30, 3)$$, 'deux combinaisons, un seul stock réservé');
select is((select variant_label from public.stock_history((select (j ->> 'id')::uuid from r)) where kind = 'reservation' limit 1)
           is not null, true, 'le journal garde la couleur et la taille commandées');

-- Contrôles.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.set_product_options((select (j ->> 'id')::uuid from r), '[{"name":"Rouge"},{"name":"rouge"}]', '[]')$$,
  '22023', null, 'deux couleurs du même nom refusées');
select throws_ok($$select public.set_product_options((select (j ->> 'id')::uuid from r), '[{"name":"Rouge","hex":"rouge"}]', '[]')$$,
  '22023', null, 'teinte mal écrite refusée');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.create_product_full('{"name":"Sac","slug":"sac-faso"}', '[]', '[]', '{}', 3)$$,
  '42501', null, 'stock de départ : permission « Stock » requise');
select is((public.create_product_full('{"name":"Sac","slug":"sac-faso"}', '[{"name":"Rouge"}]', '[]') -> 'stock' ->> 'on_hand'), '0',
  'catalogue seul : article créé, stock à 0');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.set_product_options((select id from public.products limit 1), '[]', '[]')$$, '42501', null,
  'client : refusé');
reset role;

select * from finish();
rollback;
