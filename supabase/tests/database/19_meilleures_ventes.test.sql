-- Lot 7.2 : meilleures ventes (totaux publics, commandes annulées exclues).
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt-a', 'T-shirt A', 'published', 5000),
  ('20000000-0000-0000-0000-000000000002', 'tshirt-b', 'T-shirt B', 'published', 6000),
  ('20000000-0000-0000-0000-000000000003', 'tshirt-c', 'T-shirt C', 'published', 7000);
insert into public.product_variants (id, product_id, sku) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TA'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 'TB'),
  ('30000000-0000-0000-0000-000000000003', '20000000-0000-0000-0000-000000000003', 'TC');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
-- Commande 1 : 2 A + 5 B ; commande 2 : 3 A ; commande 3 (annulée ensuite) : 10 C.
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
select public.add_to_cart('20000000-0000-0000-0000-000000000002', '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":5}]');
select public.place_order(gen_random_uuid(), 'pickup');
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":3}]');
select public.place_order(gen_random_uuid(), 'pickup');
select public.add_to_cart('20000000-0000-0000-0000-000000000003', '[{"variant_id":"30000000-0000-0000-0000-000000000003","quantity":10}]');
create temp table c on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select public.cancel_order(id) from c;
reset role;

set local role anon;
select is((select array_agg(row(product_id, quantity)::text order by quantity desc) from public.shop_best_sellers()),
  array['(20000000-0000-0000-0000-000000000001,5)', '(20000000-0000-0000-0000-000000000002,5)'],
  'Visiteur : totaux par article, commande annulée exclue');
select is((select count(*)::int from public.shop_best_sellers(p_limit => 1)), 1, 'Limite respectée');
reset role;

update public.orders set created_at = now() - interval '120 days'
  where id = (select id from public.orders where number = 'MM-000002');
select is((select quantity from public.shop_best_sellers() where product_id = '20000000-0000-0000-0000-000000000001'), 2::bigint,
  'Commandes de plus de 90 jours exclues');
select is((select quantity from public.shop_best_sellers(p_days => 365) where product_id = '20000000-0000-0000-0000-000000000001'),
  5::bigint, 'Période réglable');

update public.products set status = 'archived' where slug = 'tshirt-b';
select is((select count(*)::int from public.shop_best_sellers() where product_id = '20000000-0000-0000-0000-000000000002'), 0,
  'Article retiré : absent');

select * from finish();
rollback;
