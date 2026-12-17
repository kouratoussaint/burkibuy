-- Photos d'article : suppression groupée et ordre par glisser-déposer.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'gerant@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'draft', 5000),
  ('20000000-0000-0000-0000-000000000002', 'polo', 'Polo', 'draft', 8000);
insert into public.product_media (id, product_id, path, position) values
  ('40000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'products/20000000-0000-0000-0000-000000000001/a.webp', 1),
  ('40000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'products/20000000-0000-0000-0000-000000000001/b.webp', 2),
  ('40000000-0000-0000-0000-000000000003', '20000000-0000-0000-0000-000000000001', 'products/20000000-0000-0000-0000-000000000001/c.webp', 3),
  ('40000000-0000-0000-0000-000000000004', '20000000-0000-0000-0000-000000000001', 'products/20000000-0000-0000-0000-000000000001/d.webp', 4),
  ('40000000-0000-0000-0000-000000000009', '20000000-0000-0000-0000-000000000002', 'products/20000000-0000-0000-0000-000000000002/z.webp', 1);

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.admin_reorder_media('20000000-0000-0000-0000-000000000001', '{}')$$, '42501',
  'Permission insuffisante.', 'vendeur : refusé');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select public.admin_reorder_media('20000000-0000-0000-0000-000000000001',
  '{40000000-0000-0000-0000-000000000003,40000000-0000-0000-0000-000000000001,40000000-0000-0000-0000-000000000004,40000000-0000-0000-0000-000000000002}')$$,
  'nouvel ordre');
select is((select string_agg(right(path, 6), ',' order by position) from public.product_media
           where product_id = '20000000-0000-0000-0000-000000000001'), 'c.webp,a.webp,d.webp,b.webp', 'ordre enregistré');
select throws_ok($$select public.admin_reorder_media('20000000-0000-0000-0000-000000000001',
  '{40000000-0000-0000-0000-000000000003,40000000-0000-0000-0000-000000000001}')$$, '22023',
  'Les photos de l''article ont changé : rechargez la page.', 'liste incomplète refusée');

select throws_ok($$select public.admin_delete_media('20000000-0000-0000-0000-000000000001',
  '{40000000-0000-0000-0000-000000000003,40000000-0000-0000-0000-000000000009}')$$, '22023', null,
  'photo d''un autre article refusée');
select is((public.admin_delete_media('20000000-0000-0000-0000-000000000001',
  '{40000000-0000-0000-0000-000000000003,40000000-0000-0000-0000-000000000004}') ->> 'deleted')::int, 2,
  'deux photos supprimées en une fois');
select is((select string_agg(right(path, 6) || ':' || position, ',' order by position) from public.product_media
           where product_id = '20000000-0000-0000-0000-000000000001'), 'a.webp:1,b.webp:2', 'positions sans trou');
select is((select count(*)::int from public.product_media where product_id = '20000000-0000-0000-0000-000000000002'), 1,
  'autre article intact');
select throws_ok($$select public.admin_delete_media('20000000-0000-0000-0000-000000000001', '{}')$$, '22023',
  'Choisissez de 1 à 200 photos.', 'sélection vide');

select * from finish();
rollback;
