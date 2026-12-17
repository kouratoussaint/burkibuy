-- Lot 8.5 : tableau de bord (indicateurs, montants réservés à stats.finance, stock réservé à stock.read).
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
alter sequence public.payment_receipt_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000e1', 'prod@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000e1', id from public.roles where code = 'production';
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set whatsapp_e164 = '+22670000002' where id = '00000000-0000-0000-0000-0000000000c2';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000),
  ('20000000-0000-0000-0000-000000000002', 'casquette', 'Casquette', 'published', 3000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 'CA-U', 'U');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.stock_receive('30000000-0000-0000-0000-000000000001', 10);
select public.stock_receive('30000000-0000-0000-0000-000000000002', 10);
select public.stock_set_threshold('30000000-0000-0000-0000-000000000002', 10);
reset role;

-- Awa : 3 T-shirts (confirmée, payée 4 000) puis 1 casquette (annulée) ; Issa : 1 casquette.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":3}]');
create temp table o1 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select public.add_to_cart('20000000-0000-0000-0000-000000000002',
  '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]');
create temp table o2 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select public.cancel_order(id, 'Erreur') from o2;
select throws_ok($$select public.admin_dashboard()$$, '42501', null, 'Client : refusé');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000002',
  '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]');
create temp table o3 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
reset role;

-- La commande d'Issa date d'hier ; une commande ancienne hors période.
update public.orders set created_at = now() - interval '1 day' where id = (select id from o3);

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'received', 'approved') from o1;
select public.record_payment(id, 4000, 'cash', gen_random_uuid()) from o1;
create temp table d on commit drop as select public.admin_dashboard() as r;

select is((select (r -> 'orders' ->> 'placed', r -> 'orders' ->> 'cancelled', r -> 'orders' ->> 'handed_over')::text from d),
  '(3,1,0)', 'Commandes passées, annulées, remises');
select is((select r -> 'orders' -> 'by_status' from d), '{"approved": 1, "received": 1, "cancelled": 1}'::jsonb,
  'Répartition par statut');
select is((select (r -> 'to_handle' ->> 'to_confirm', r -> 'to_handle' ->> 'to_prepare')::text from d), '(1,1)',
  'À traiter : 1 à confirmer, 1 à préparer');
select is((select (r -> 'finance' ->> 'ordered_fcfa', r -> 'finance' ->> 'cashed_fcfa',
                   r -> 'finance' ->> 'average_basket_fcfa', r -> 'finance' ->> 'outstanding_fcfa')::text from d),
  '(18000,4000,9000,14000)', 'Commandé, encaissé, panier moyen, reste à encaisser (annulée exclue)');
select is((select jsonb_array_length(r -> 'days') from d), 7, 'Sept jours par défaut');
select is((select (r -> 'days' -> 6 ->> 'orders', r -> 'days' -> 6 ->> 'ordered_fcfa', r -> 'days' -> 6 ->> 'cashed_fcfa',
                   r -> 'days' -> 5 ->> 'orders')::text from d),
  '(2,15000,4000,1)', 'Par jour : aujourd''hui et hier');
select is((select jsonb_agg(t ->> 'name') from d, jsonb_array_elements(r -> 'top_products') t),
  '["T-shirt", "Casquette"]'::jsonb, 'Meilleures ventes (annulée exclue)');
select is((select r -> 'top_products' -> 0 ->> 'amount_fcfa' from d), '15000', 'Montant des ventes de l''article');
select is((select (r -> 'customers' ->> 'new', r -> 'customers' ->> 'buyers')::text from d), '(2,2)',
  'Nouveaux clients et clients acheteurs (équipe exclue)');
select is((select (r -> 'stock_alerts' ->> 'count', r -> 'stock_alerts' -> 'items' -> 0 ->> 'product_name')::text from d),
  '(1,Casquette)', 'Stock en alerte : la casquette sous son seuil');

select is((public.admin_dashboard(current_date, current_date) -> 'orders' ->> 'placed'), '2', 'Période d''un jour');
select throws_ok($$select public.admin_dashboard(current_date, current_date - 1)$$, '22023',
  'La date de début doit précéder la date de fin.', 'Période inversée refusée');
select throws_ok($$select public.admin_dashboard(current_date - 400, current_date)$$, '22023',
  'Choisissez une période d''un an au plus.', 'Période trop longue refusée');
reset role;

-- Production : commandes et stock, sans montants.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}';
create temp table p on commit drop as select public.admin_dashboard() as r;
select is((select (r ->> 'can_finance', r -> 'finance', r -> 'orders' ->> 'placed')::text from p), '(false,null,3)',
  'Production : commandes sans montants');
select ok((select not (r -> 'days' -> 0 ? 'ordered_fcfa') from p), 'Production : pas de montant par jour');
select ok((select not (r -> 'top_products' -> 0 ? 'amount_fcfa') from p), 'Production : pas de montant des ventes');
select is((select r -> 'stock_alerts' ->> 'count' from p), '1', 'Production : stock en alerte visible');
reset role;

select * from finish();
rollback;
