-- Lot 10.1 : nombre de ventes public, commandes annulées exclues ; seuil réglé dans la console (0 au départ).
begin;
create extension if not exists pgtap with schema extensions;
select plan(4);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 1000),
  ('20000000-0000-0000-0000-000000000002', 'casquette', 'Casquette', 'published', 1000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 'CA-U', 'U');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":12}]');
select public.place_order(gen_random_uuid(), 'pickup');
select public.add_to_cart('20000000-0000-0000-0000-000000000002', '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":9}]');
select public.place_order(gen_random_uuid(), 'pickup');
select public.add_to_cart('20000000-0000-0000-0000-000000000002', '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":5}]');
create temp table c on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select public.cancel_order(id, 'Erreur') from c;
reset role;

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select sold from public.product_sales_counts() where product_id = '20000000-0000-0000-0000-000000000001'), 12::bigint,
  'Visiteur : 12 vendus affichés');
select is((select sold from public.product_sales_counts() where product_id = '20000000-0000-0000-0000-000000000002'), 9::bigint,
  'Commande annulée non comptée : 9');
reset role;
update public.app_settings set value = '10' where key = 'shop.sales_badge_min';
set local role anon;
select is((select count(*)::int from public.product_sales_counts() where product_id = '20000000-0000-0000-0000-000000000002'), 0,
  'Seuil réglé à 10 : 9 ventes ne s''affichent pas');
reset role;
update public.products set status = 'archived' where id = '20000000-0000-0000-0000-000000000001';
set local role anon;
select is((select count(*)::int from public.product_sales_counts()), 0, 'Article retiré : rien d''affiché');
reset role;

select * from finish();
rollback;
