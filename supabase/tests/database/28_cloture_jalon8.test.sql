-- Lot 8.6 : clôture du jalon 8. Une commande livrée menée jusqu'à « Clôturée » par l'encaissement ;
-- tableau de bord et rapport distinguent montant commandé et montant encaissé.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
alter sequence public.payment_receipt_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'caisse@test.bf'),
  ('00000000-0000-0000-0000-0000000000d1', 'ali@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'caissier';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000d1', id from public.roles where code = 'livraison';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa', last_name = 'Zongo'
where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Maison', 'Ouagadougou', 'Gounghin', 'Marché');
update public.app_settings set value = '{"Ouagadougou": 1000}' where key = 'delivery.city_fees';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.stock_receive('30000000-0000-0000-0000-000000000001', 5);
reset role;

-- 1. Le client commande deux T-shirts livrés à Ouagadougou (frais 1 000).
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
create temp table o on commit drop as
select (public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001') ->> 'id')::uuid as id;
select is((select total_fcfa from public.orders), 11000, 'Commande : 2 × 5 000 + 1 000 de livraison');
reset role;

-- 2. Le responsable confirme, prépare et confie la livraison à Ali.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'received', 'approved') from o;
select public.transition_order(id, 'approved', 'production_preparation') from o;
select public.set_order_delivery(id, '00000000-0000-0000-0000-0000000000d1', current_date) from o;
reset role;
select is((select (on_hand, reserved)::text from public.product_stock), '(3,0)', 'Stock sorti à la préparation');

-- 3. Ali part, livre et encaisse un acompte à la livraison (décision P2 du 15/12/2026).
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select public.transition_order(id, 'production_preparation', 'out_for_delivery') from o;
select is((select public.transition_order(id, 'out_for_delivery', 'delivered', 'Remis en main propre') from o),
  'delivered'::public.order_status, 'Livrée par Ali');
select is((select public.record_payment(id, 6000, 'orange_money', gen_random_uuid(), 'OM-1') ->> 'receipt_number' from o),
  'REC-000001', 'Livreur : acompte encaissé à la livraison');
reset role;

-- 4. Le caissier encaisse le reste : la commande se clôture au solde.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select is((select status from public.orders), 'delivered'::public.order_status, 'Acompte : la commande reste livrée');
create temp table d1 on commit drop as select public.admin_dashboard() as r;
select is((select (r -> 'finance' ->> 'ordered_fcfa', r -> 'finance' ->> 'cashed_fcfa', r -> 'finance' ->> 'handed_over_unpaid_fcfa')::text from d1),
  '(10000,6000,4000)', 'Tableau de bord : commandé 10 000 d''articles, encaissé 6 000, remis non soldé 4 000 (la livraison va au livreur)');
select public.record_payment(id, 4000, 'cash', gen_random_uuid()) from o;
select is((select status from public.orders), 'closed'::public.order_status, 'Solde : commande clôturée');
create temp table d2 on commit drop as select public.admin_dashboard() as r;
select is((select (r -> 'orders' ->> 'handed_over', r -> 'finance' ->> 'cashed_fcfa', r -> 'finance' ->> 'outstanding_fcfa')::text from d2),
  '(1,10000,0)', 'Tableau de bord : remise, tout encaissé, plus rien à encaisser');

-- 5. Rapport par commande.
create temp table rep on commit drop as select public.admin_orders_report(current_date, current_date) as r;
select is((select (r -> 0 ->> 'number', r -> 0 ->> 'customer', r -> 0 ->> 'status', r -> 0 ->> 'ordered_fcfa',
                   r -> 0 ->> 'paid_fcfa', r -> 0 ->> 'balance_fcfa')::text from rep),
  '(BB-000001,"Zongo Awa",closed,10000,10000,0)', 'Rapport : commandé et encaissé distincts par commande');
reset role;

-- 6. Le client voit sa commande clôturée et ses deux reçus.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select (r ->> 'status', jsonb_array_length(r -> 'payments'), r ->> 'balance_fcfa')::text
           from (select public.get_order(id) as r from o) x), '(closed,2,0)', 'Client : clôturée, deux reçus, rien à payer');
select throws_ok($$select public.admin_orders_report(current_date, current_date)$$, '42501', null, 'Client : rapport refusé');
reset role;

-- 7. Le livreur (sans stats.finance) n'a pas le rapport ; une période inversée est refusée.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select throws_ok($$select public.admin_orders_report(current_date, current_date)$$, '42501', null, 'Livreur : rapport refusé');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.admin_orders_report(current_date, current_date - 1)$$, '22023', null, 'Période inversée refusée');
select ok(exists (select 1 from public.order_events e join o on o.id = e.order_id where e.to_status = 'closed'),
  'Clôture inscrite à l''historique');
reset role;

select * from finish();
rollback;
