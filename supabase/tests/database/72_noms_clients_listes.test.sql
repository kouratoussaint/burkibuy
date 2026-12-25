-- Lot R1 (D110) : nom du client dans le journal des paiements et dans les retours à traiter.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
update public.profiles set first_name = 'Awa', last_name = 'Zongo', whatsapp_e164 = '+22670000001'
 where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

-- Awa commande, retire sa commande et demande un échange.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select public.place_order(gen_random_uuid(), 'pickup');
reset role;
update public.orders set status = 'collected';
insert into public.order_events (order_id, from_status, to_status, client_visible)
select id, 'ready_for_pickup', 'collected', true from public.orders;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.create_return_request((select id from public.order_items limit 1), 'size', 'exchange', 'Trop petit');
reset role;

-- Une commande dont le compte a été supprimé (anonymisée, sans propriétaire), et deux encaissements.
insert into public.orders (id, number, owner_id, status, fulfillment, contact_phone, items_total_fcfa, total_fcfa, idempotency_key)
values ('00000000-0000-0000-0000-00000000aa02', 'BB-TEST-2', null, 'collected', 'pickup', null, 5000, 5000,
        gen_random_uuid());
insert into public.payments (order_id, receipt_number, amount_fcfa, method, idempotency_key)
select id, 'REC-T1', 4000, 'cash', gen_random_uuid() from public.orders
 where owner_id = '00000000-0000-0000-0000-0000000000c1';
insert into public.payments (order_id, receipt_number, amount_fcfa, method, idempotency_key)
values ('00000000-0000-0000-0000-00000000aa02', 'REC-T2', 5000, 'cash', gen_random_uuid());

set local role authenticated;

-- Un client n'a accès à aucune des deux listes de l'équipe.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select throws_ok($$select public.admin_open_returns()$$, '42501', null, 'Client : retours de l''équipe refusés');
select throws_ok($$select public.admin_list_payments()$$, '42501', null, 'Client : journal des paiements refusé');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(
  (select i ->> 'customer_name' from jsonb_array_elements(public.admin_list_payments() -> 'items') i
    where i ->> 'receipt_number' = 'REC-T1'),
  'Zongo Awa', 'Journal : nom du client');
select is(
  (select i ->> 'customer_id' from jsonb_array_elements(public.admin_list_payments() -> 'items') i
    where i ->> 'receipt_number' = 'REC-T1'),
  '00000000-0000-0000-0000-0000000000c1', 'Journal : id du client pour l''aperçu');
select is(
  (select i ->> 'customer_name' from jsonb_array_elements(public.admin_list_payments() -> 'items') i
    where i ->> 'receipt_number' = 'REC-T2'),
  'Compte supprimé', 'Journal : compte supprimé');
select is((public.admin_list_payments() ->> 'total_fcfa')::int, 9000, 'Journal : total inchangé');

select is(jsonb_array_length(public.admin_open_returns()), 1, 'Retours : une demande ouverte');
select is(public.admin_open_returns() -> 0 ->> 'customer_name', 'Zongo Awa', 'Retours : nom du client');
select is(public.admin_open_returns() -> 0 -> 'orders' ->> 'number',
  (select number from public.orders where owner_id = '00000000-0000-0000-0000-0000000000c1'),
  'Retours : numéro de commande');
select is(public.admin_open_returns() -> 0 ->> 'description', 'Trop petit', 'Retours : précisions du client');

-- Une demande refusée sort de la liste.
select public.decide_return_request((select id from public.return_requests limit 1), 'rejected', 'Article porté');
select is(jsonb_array_length(public.admin_open_returns()), 0, 'Retours : une demande refusée sort de la liste');
reset role;

select * from finish();
rollback;
