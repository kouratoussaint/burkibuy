-- D72 : article créé avec ses tailles, couleurs et stock initial, en une transaction.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'catalogue@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
-- Rôle de test : catalogue sans stock.
insert into public.roles (id, code, name) values ('90000000-0000-0000-0000-000000000001', 'catalogue_seul', 'Catalogue seul');
insert into public.role_permissions (role_id, permission_code) values ('90000000-0000-0000-0000-000000000001', 'catalog.manage');
insert into public.user_roles (user_id, role_id) values ('00000000-0000-0000-0000-0000000000b1', '90000000-0000-0000-0000-000000000001');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
create temp table r on commit drop as select public.create_product_with_variants(
  '{"name":"T-shirt Faso","slug":"t-shirt-faso","price_fcfa":5000}',
  '[{"size":"m","color_name":"Noir","color_hex":"#111827","quantity":5},
    {"size":"L","color_name":"Noir","color_hex":"#111827","quantity":3},
    {"size":"M","color_name":"Blanc","quantity":0},
    {"size":"L","color_name":"Blanc","quantity":2},
    {"size":"M","color_name":"noir","quantity":9}]') as j;
select is((select (j ->> 'added')::int from r), 4, '4 variantes créées');
select is((select (j ->> 'skipped')::int from r), 1, 'doublon ignoré (même taille, même couleur)');
select is((select (j ->> 'units')::int from r), 10, '10 pièces entrées en stock');
select is((select status::text from public.products where id = (select (j ->> 'id')::uuid from r)), 'draft', 'article en brouillon');
select is((select sku from public.product_variants where product_id = (select (j ->> 'id')::uuid from r) and size = 'M' and color_name = 'Noir'),
  'TSHIRTFASO-M-NOIR', 'référence lisible');
select is((select on_hand from public.stock_levels s join public.product_variants v on v.id = s.variant_id
           where v.product_id = (select (j ->> 'id')::uuid from r) and v.size = 'L' and v.color_name = 'Blanc'), 2, 'stock initial par variante');
select is((select count(*)::int from public.stock_movements m join public.product_variants v on v.id = m.variant_id
           where v.product_id = (select (j ->> 'id')::uuid from r) and m.kind = 'receipt' and m.note = 'Stock initial'), 3,
  'réceptions journalisées');

-- Couleurs sans taille, puis ajout à un article existant.
select is((public.create_product_with_variants('{"name":"Sac","slug":"sac-faso"}',
  '[{"color_name":"Rouge","quantity":1},{"color_name":"Vert"}]') ->> 'added')::int, 2, 'couleurs sans taille');
select is((select sku from public.product_variants v join public.products p on p.id = v.product_id
           where p.slug = 'sac-faso' and v.color_name = 'Rouge'), 'SACFASO-ROUGE', 'référence sans taille');
select is((public.add_variants((select (j ->> 'id')::uuid from r), '[{"size":"XL","color_name":"Noir","quantity":4},{"size":"M","color_name":"Noir"}]') ->> 'added')::int,
  1, 'article existant : seule la nouvelle combinaison est ajoutée');

-- Tout ou rien : une couleur mal écrite annule l'article.
select throws_ok($$select public.create_product_with_variants('{"name":"Polo","slug":"polo-faso"}',
  '[{"size":"M","color_name":"Bleu","color_hex":"bleu"}]')$$, '22023', null, 'code couleur refusé');
select is((select count(*)::int from public.products where slug = 'polo-faso'), 0, 'rien n''est créé');
reset role;

-- Catalogue sans permission « Stock » : variantes oui, quantité non.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.create_product_with_variants('{"name":"Casquette","slug":"casquette-faso"}',
  '[{"size":"U","quantity":3}]')$$, '42501', null, 'stock initial : permission « Stock » requise');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.create_product_with_variants('{"name":"X","slug":"x-faso"}', '[{"size":"M"}]')$$,
  '42501', null, 'client : refusé');
reset role;

select * from finish();
rollback;
