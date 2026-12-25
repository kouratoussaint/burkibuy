-- Lot 8.3 : encaissements à la réception, reçus, reste à payer, annulation, clôture automatique.
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
alter sequence public.payment_receipt_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'caisse@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'caissier';
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
create temp table o on commit drop as
select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select throws_ok($$select public.record_payment(id, 1000, 'cash', gen_random_uuid()) from o$$, '42501', null,
  'Client : encaissement refusé');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.record_payment(id, 11000, 'cash', gen_random_uuid()) from o$$, '22023',
  'Montant supérieur au reste à payer (10000 FCFA).', 'Pas plus que le reste à payer');
create temp table k on commit drop as select gen_random_uuid() as key;
select is((select public.record_payment(o.id, 4000, 'mobile_money', k.key, 'OM-123') ->> 'receipt_number' from o, k),
  'REC-000001', 'Caissier : acompte de 4 000, reçu numéroté');
select is((select public.record_payment(o.id, 4000, 'mobile_money', k.key) ->> 'replayed' from o, k), 'true',
  'Rejeu : aucun doublon');
select is((select count(*)::int from public.payments), 1, 'Un seul encaissement');
select throws_ok($$select public.void_payment(id, 'Erreur') from public.payments$$, '42501', null,
  'Caissier : annulation refusée (payments.void)');
reset role;

select is((select body from public.notifications where template_code = 'order.payment_received'),
  'Nous avons reçu 4' || U&'\202F' || '000' || U&'\202F' || 'FCFA pour la commande BB-000001 (reçu REC-000001). Merci !',
  'Client prévenu avec son reçu');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select (r ->> 'paid_fcfa', r ->> 'balance_fcfa', jsonb_array_length(r -> 'payments'))::text
           from (select public.get_order(id) as r from o) x), '(4000,6000,1)', 'Client : payé, reste à payer, reçus');
select is((select count(*)::int from public.payments), 1, 'Client : voit les encaissements de sa commande');
reset role;

-- Remise puis solde : clôture automatique.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'received', 'approved') from o;
select public.transition_order(id, 'approved', 'production_preparation') from o;
select public.transition_order(id, 'production_preparation', 'ready_for_pickup') from o;
select public.transition_order(id, 'ready_for_pickup', 'collected') from o;
select is((select status from public.orders), 'collected'::public.order_status, 'Retirée mais pas soldée : reste ouverte');
select is((select public.record_payment(id, 6000, 'cash', gen_random_uuid()) ->> 'balance_fcfa' from o), '0', 'Solde encaissé');
select is((select status from public.orders), 'closed'::public.order_status, 'Retirée et payée : clôturée');
select is((select to_status from public.order_events order by created_at desc, id desc limit 1),
  'closed'::public.order_status, 'Clôture dans l''historique, après la remise');
select is((public.admin_list_payments() ->> 'total_fcfa'), '10000', 'Journal : total du jour');
select is((public.admin_list_payments() -> 'by_method'), '{"cash": 6000, "mobile_money": 4000}'::jsonb, 'Journal : par moyen');
select throws_ok($$select public.void_payment(id, ' ') from public.payments where receipt_number = 'REC-000002'$$,
  '22023', 'Indiquez le motif de l''annulation.', 'Motif obligatoire');
select lives_ok($$select public.void_payment(id, 'Billet refusé') from public.payments where receipt_number = 'REC-000002'$$,
  'Responsable : annulation avec motif');
select is((select status from public.orders), 'collected'::public.order_status, 'Encaissement annulé : commande rouverte');
select is((public.admin_list_payments() ->> 'total_fcfa'), '4000', 'Journal : l''encaissement annulé ne compte plus');
reset role;

select is((select count(*)::int from public.payments where voided_at is not null), 1, 'Annulation tracée');

select * from finish();
rollback;
