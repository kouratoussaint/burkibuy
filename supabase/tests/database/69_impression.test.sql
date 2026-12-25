-- Lot P2-C : données des bons et étiquettes, commandes à préparer, passage à « En préparation ».
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa', last_name = 'Zongo'
  where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt Burkina Fière', 'published', 4000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TB-M', 'M', 'Noir');
insert into public.customer_notes (customer_id, author_id, body)
values ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1', 'Préfère être livrée après 17 h.');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
select public.place_order(gen_random_uuid(), 'pickup');
select throws_ok($$select public.admin_print_orders(array[(select id from public.orders)])$$, '42501', 'Permission insuffisante.',
  'client : refusé');
reset role;
update public.orders set status = 'approved';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
create temp table p on commit drop as select public.admin_print_orders(public.admin_orders_to_prepare()) -> 0 as j;
grant select on p to authenticated;
select is((select j ->> 'number' from p), 'BB-000001', 'commande à préparer trouvée');
select is((select j ->> 'customer' from p), 'Zongo Awa', 'client');
select is((select j -> 'items' -> 0 ->> 'size' from p), 'M', 'taille de l''article');
select is((select (j -> 'items' -> 0 ->> 'quantity')::int from p), 2, 'quantité');
select is((select j -> 'team_notes' ->> 0 from p), 'Préfère être livrée après 17 h.', 'note de l''équipe');
select is((select (j ->> 'balance_fcfa')::int from p), 8000, 'reste à encaisser');
select is(public.admin_mark_preparing(public.admin_orders_to_prepare()), 1, 'passage à « En préparation »');
select is((select status::text from public.orders), 'production_preparation', 'étape changée');

select * from finish();
rollback;
