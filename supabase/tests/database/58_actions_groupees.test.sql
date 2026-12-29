-- Lot C6 : actions groupées sur les articles.
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'gerant@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
insert into public.categories (id, slug, name, status) values ('10000000-0000-0000-0000-000000000001', 'hauts', 'Hauts', 'published'),
  ('10000000-0000-0000-0000-000000000002', 'bas', 'Bas', 'published');
insert into public.products (id, slug, name, status, price_fcfa, category_id) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'draft', 5000, '10000000-0000-0000-0000-000000000002'),
  ('20000000-0000-0000-0000-000000000002', 'polo', 'Polo', 'draft', null, '10000000-0000-0000-0000-000000000002'),
  ('20000000-0000-0000-0000-000000000003', 'casquette', 'Casquette', 'published', 3000, null);
insert into public.product_variants (product_id, sku, size, color_name) values
  ('20000000-0000-0000-0000-000000000001', 'TS-M', 'M', 'Noir'), ('20000000-0000-0000-0000-000000000001', 'TS-L', 'L', 'Noir');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.admin_bulk_products(array['20000000-0000-0000-0000-000000000001'::uuid], 'publish')$$, '42501',
  'Permission insuffisante.', 'vendeur : refusé');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(public.admin_bulk_products(array['20000000-0000-0000-0000-000000000001'::uuid, '20000000-0000-0000-0000-000000000002'],
  'publish'), '{"done": 1, "skipped": ["Polo"]}'::jsonb, 'publier : article sans prix ignoré');
select is((select status::text from public.products where slug = 'tshirt'), 'published', 'T-shirt publié');
select is((public.admin_bulk_products(array['20000000-0000-0000-0000-000000000001'::uuid, '20000000-0000-0000-0000-000000000003'],
  'category', '10000000-0000-0000-0000-000000000001') ->> 'done')::int, 2, 'catégorie changée pour 2');
select is((public.admin_bulk_products(array['20000000-0000-0000-0000-000000000003'::uuid], 'archive') ->> 'done')::int, 1, 'archivé');
select is((public.admin_bulk_products(array['20000000-0000-0000-0000-000000000001'::uuid], 'duplicate') ->> 'done')::int, 1,
  'dupliqué');
select is((select name || ' / ' || status || ' / ' || slug from public.products where slug like 'tshirt-copie%'),
  'Copie de T-shirt / draft / tshirt-copie', 'copie en brouillon');
select is((select count(*)::int from public.product_variants v join public.products p on p.id = v.product_id
           where p.slug = 'tshirt-copie'), 2, 'couleurs et tailles copiées');
select lives_ok($$select public.admin_bulk_products(array['20000000-0000-0000-0000-000000000001'::uuid], 'duplicate')$$,
  'deuxième copie');
select throws_ok($$select public.admin_bulk_products('{}'::uuid[], 'draft')$$, '22023', 'Sélectionnez au moins un article.',
  'sélection vide');

select * from finish();
rollback;
