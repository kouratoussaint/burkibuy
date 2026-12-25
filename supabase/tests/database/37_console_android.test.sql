-- Lot 10.6 : accueil de la console, ordre de tournée.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'), ('00000000-0000-0000-0000-0000000000d1', 'ali@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'caisse@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000d1', id from public.roles where code = 'livraison';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'caissier';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select public.place_order(gen_random_uuid(), 'pickup');
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select public.place_order(gen_random_uuid(), 'pickup');
select throws_ok($$select public.console_overview()$$, '42501', NULL, 'Client : pas d''accueil de console');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((public.console_overview() ->> 'to_confirm')::int, 2, 'Manager : 2 commandes à confirmer');
select is(jsonb_array_length(public.console_overview() -> 'recent'), 2, 'Dernières commandes');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select ok(public.console_overview() ? 'cashed_today' and public.console_overview() ? 'proofs', 'Caisse : encaissé du jour et captures');
select ok(not (public.console_overview() ? 'my_deliveries'), 'Caisse : pas de tournée');
reset role;

update public.orders set courier_id = '00000000-0000-0000-0000-0000000000d1', status = 'out_for_delivery', fulfillment = 'delivery',
  address = '{"label": "Maison", "city": "Bobo-Dioulasso", "district": "Belle-ville"}';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select public.set_route_order(array(select id from public.orders order by number desc));
select is((select array_agg(d ->> 'number') from jsonb_array_elements(public.courier_deliveries()) d),
  '{BB-000002,BB-000001}', 'Tournée dans l''ordre choisi par le livreur');
select is((public.console_overview() ->> 'my_deliveries')::int, 2, 'Livreur : 2 livraisons en cours');
reset role;

select * from finish();
rollback;
