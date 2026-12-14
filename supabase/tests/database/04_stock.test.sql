-- Lot 3.4 : stock des articles vierges (règles S1 à S5).
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'cliente@test.bf'),
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'production@test.bf'),
  ('00000000-0000-0000-0000-0000000000d1', 'designer@test.bf');
insert into public.user_roles (user_id, role_id)
select u, r.id from (values
  ('00000000-0000-0000-0000-0000000000a1'::uuid, 'manager'),
  ('00000000-0000-0000-0000-0000000000b1'::uuid, 'production'),
  ('00000000-0000-0000-0000-0000000000d1'::uuid, 'designer')
) as x(u, code) join public.roles r on r.code = x.code;

insert into public.products (id, slug, name, status) values
  ('20000000-0000-0000-0000-000000000001', 't-shirt', 'T-shirt', 'published');
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M-BLANC', 'M', 'Blanc'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TS-L-BLANC', 'L', 'Blanc');

-- ---------------------------------------------------------------------------
-- Responsable production (stock.manage) : entrée, inventaire, seuil
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';

select is((select on_hand from public.stock_receive('30000000-0000-0000-0000-000000000001', 20, 'Réception fournisseur')), 20,
  'Entrée de stock : 20 articles');
select throws_ok($$select public.stock_receive('30000000-0000-0000-0000-000000000001', 0)$$, '22023', null,
  'Une entrée doit être positive');
select is((select on_hand from public.stock_count('30000000-0000-0000-0000-000000000001', 18, 'Inventaire')), 18,
  'Inventaire : le stock compté remplace le stock théorique');
select is((select quantity from public.stock_movements where kind = 'adjustment'), -2, 'L''écart d''inventaire est journalisé (-2)');
select is((select reorder_threshold from public.stock_set_threshold('30000000-0000-0000-0000-000000000001', 5)), 5,
  'Seuil d''alerte réglé par variante (S5)');
select is(
  (select count(*)::int from public.stock_overview()), 2,
  'Vue d''ensemble : toutes les variantes actives, même sans stock enregistré');
select is(
  (select alert from public.stock_overview() where sku = 'TS-L-BLANC'), 'out',
  'Variante jamais reçue : en rupture');
select is((select count(*)::int from public.stock_overview(null, true)), 1, 'Filtre « à réapprovisionner »');
select is((select available from public.stock_by_product()), 18, 'Stock disponible par produit');
reset role;

-- ---------------------------------------------------------------------------
-- Commandes (jalon 6) : réservation, manque, sortie, libération
-- ---------------------------------------------------------------------------
select is(private.stock_reserve('30000000-0000-0000-0000-000000000001', 10, null), 0,
  'Réservation couverte par le stock : aucun manque');
select is((select reserved from public.stock_levels where variant_id = '30000000-0000-0000-0000-000000000001'), 10,
  'S2 : la confirmation réserve les articles');
select is(private.stock_reserve('30000000-0000-0000-0000-000000000001', 12, null), 4,
  'S3 : réservation au-delà du stock acceptée, manque signalé (4)');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select is((select available from public.stock_overview() where sku = 'TS-M-BLANC'), -4,
  'Disponible négatif = articles à commander');
select is((select alert from public.stock_overview() where sku = 'TS-M-BLANC'), 'shortage',
  'Alerte « commandes en attente d''articles » en tête de liste');
select is((select sku from public.stock_overview() limit 1), 'TS-M-BLANC', 'Les manques sont listés en premier');
reset role;

select lives_ok($$select private.stock_consume('30000000-0000-0000-0000-000000000001', 10, null)$$,
  'S2 : le lancement en production sort les articles réservés');
select results_eq(
  $$select on_hand, reserved from public.stock_levels where variant_id = '30000000-0000-0000-0000-000000000001'$$,
  $$values (8, 12)$$, 'Après sortie : 8 en stock, 12 encore réservés');
select throws_ok($$select private.stock_consume('30000000-0000-0000-0000-000000000001', 12, null)$$, '22023', null,
  'Pas de production lancée sans les articles physiques');
select lives_ok($$select private.stock_release('30000000-0000-0000-0000-000000000001', 2, null)$$,
  'Libération (commande annulée ou réduite)');
select throws_ok($$select private.stock_release('30000000-0000-0000-0000-000000000001', 50, null)$$, '22023', null,
  'On ne libère pas plus que le réservé');

-- ---------------------------------------------------------------------------
-- Droits et intégrité
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.stock_receive('30000000-0000-0000-0000-000000000001', 5)$$, '42501', null,
  'Cliente : aucune écriture de stock');
select throws_ok($$select * from public.stock_overview()$$, '42501', null, 'Cliente : pas de consultation du stock');
select is((select count(*)::int from public.stock_movements), 0, 'Cliente : mouvements invisibles (RLS)');
select throws_ok($$select private.stock_reserve('30000000-0000-0000-0000-000000000001', 1, null)$$, '42501', null,
  'Les fonctions internes de réservation ne sont pas appelables par un client');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select throws_ok($$select * from public.stock_overview()$$, '42501', null, 'Designer (sans stock.read) : refusé');
reset role;

select throws_ok($$update public.stock_movements set quantity = 999$$, '42501', null,
  'Le journal des mouvements est en ajout seul');

select * from finish();
rollback;
