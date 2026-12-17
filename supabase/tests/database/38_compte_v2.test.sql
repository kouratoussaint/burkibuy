-- Lot 10.7 : retours, FAQ.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

set local role anon;
select ok(jsonb_array_length((select value from public.app_settings where key = 'help.faq')) >= 5, 'FAQ publique');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select public.place_order(gen_random_uuid(), 'pickup');
create temp table it on commit drop as select id from public.order_items;
grant select on it to authenticated;
select throws_ok($$select public.create_return_request((select id from it), 'size', 'exchange')$$, '22023', NULL,
  'Pas de retour avant la réception');
reset role;

update public.orders set status = 'collected';
insert into public.order_events (order_id, from_status, to_status, client_visible)
select id, 'ready_for_pickup', 'collected', true from public.orders;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select lives_ok($$select public.create_return_request((select id from it), 'size', 'exchange', 'Trop petit')$$, 'Demande de retour');
select throws_ok($$select public.create_return_request((select id from it), 'size', 'refund')$$, '22023', NULL, 'Une seule demande en cours');
select throws_ok($$select public.decide_return_request((select id from public.return_requests), 'accepted')$$, '42501', NULL,
  'Le client ne décide pas');
reset role;

select is((select count(*)::int from public.notifications where template_code = 'team.return_request'), 1, 'Équipe prévenue');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.decide_return_request((select id from public.return_requests), 'rejected')$$, '22023', NULL,
  'Refus sans raison refusé');
select lives_ok($$select public.decide_return_request((select id from public.return_requests), 'accepted', 'Rapportez-le à la boutique.')$$,
  'Retour accepté');
reset role;
select is((select body from public.notifications where template_code = 'return.decided'),
  'Commande MM-000001 : votre demande de retour est acceptée. Rapportez-le à la boutique.', 'Client prévenu');

select * from finish();
rollback;
