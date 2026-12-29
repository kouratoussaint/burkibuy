-- Écrans v4 : stock par lot, fiche client enrichie, avis, équipe, « mes commandes ».
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-0000000004a1', 'gerant4@test.bf', false),
  ('00000000-0000-0000-0000-0000000004c1', 'cliente4@test.bf', false),
  ('00000000-0000-0000-0000-0000000004e1', null, true);
insert into public.user_roles (user_id, role_id)
  select '00000000-0000-0000-0000-0000000004a1', id from public.roles where code = 'super_admin';
insert into public.products (id, slug, name, status) values
  ('40000000-0000-0000-0000-000000000001', 'tee-v4', 'Tee v4', 'published');
insert into public.product_variants (id, product_id, sku, size) values
  ('40000000-0000-0000-0000-000000000011', '40000000-0000-0000-0000-000000000001', 'TV4-S', 'S'),
  ('40000000-0000-0000-0000-000000000012', '40000000-0000-0000-0000-000000000001', 'TV4-M', 'M');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000004a1","role":"authenticated"}';

-- Stock : plusieurs articles en une opération (stock global par article depuis D73).
insert into public.products (id, slug, name, status, category_id) values
  ('40000000-0000-0000-0000-000000000002', 'tote-v4', 'Tote v4', 'published', (select id from public.categories order by position, id limit 1));
select is(public.stock_apply_many(
  '[{"product_id":"40000000-0000-0000-0000-000000000001","mode":"add","quantity":10},
    {"product_id":"40000000-0000-0000-0000-000000000002","mode":"add","quantity":10}]'::jsonb), 2,
  'stock : ajout sur les deux articles');
select is(public.stock_apply_many(
  '[{"product_id":"40000000-0000-0000-0000-000000000001","mode":"set","quantity":4},
    {"variant_id":"40000000-0000-0000-0000-000000000012","mode":"set","quantity":4},
    {"product_id":"40000000-0000-0000-0000-000000000002","mode":"set","quantity":10}]'::jsonb), 1,
  'stock : inventaire ; quantité déjà juste ignorée (identifiant d''une combinaison accepté)');
select is((select on_hand from public.product_stock where product_id = '40000000-0000-0000-0000-000000000001'), 4,
  'stock : quantité fixée');
select is((select count(*)::int from public.stock_movements m
           where m.product_id = '40000000-0000-0000-0000-000000000001'), 2, 'stock : chaque réglage est journalisé');
select throws_ok($$select public.stock_apply_many('[{"variant_id":"40000000-0000-0000-0000-000000000011","mode":"x","quantity":1}]')$$,
  '22023', null, 'stock : mode inconnu refusé');
select throws_ok($$select public.stock_apply_many('[]')$$, '22023', null, 'stock : liste vide refusée');

-- Fiche client : invité ou compte, profil calculé.
select is(public.admin_get_customer('00000000-0000-0000-0000-0000000004e1') ->> 'is_guest', 'true', 'fiche client : invité reconnu');
select ok(public.admin_get_customer('00000000-0000-0000-0000-0000000004c1') -> 'insights' ? 'sizes', 'fiche client : profil calculé');

-- Avis : statistiques ; équipe : compteurs et filtres.
select ok(public.admin_review_stats() ? 'by_rating', 'avis : répartition par note');
select ok(public.admin_team_overview() ? 'guests', 'équipe : invités ayant commandé comptés');
select is((select count(*)::int from public.admin_list_users(p_filter => 'clients')
           where user_id = '00000000-0000-0000-0000-0000000004e1'), 0, 'équipe : invités hors du filtre « Clients »');
select ok((select bool_and(cardinality(roles) > 0) from public.admin_list_users(p_staff_only => true)), 'équipe : filtre « Équipe »');

-- Mes commandes : réservé aux connectés ; refusé à la cliente pour le stock.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000004c1","role":"authenticated"}';
select is(jsonb_array_length(public.my_orders()), 0, 'mes commandes : liste vide pour une nouvelle cliente');
select throws_ok($$select public.stock_apply_many('[{"variant_id":"40000000-0000-0000-0000-000000000011","mode":"add","quantity":1}]')$$,
  '42501', null, 'stock : réservé à stock.manage');

select * from finish();
rollback;
