-- Lot 8.2 : livraisons (livreur, date prévue, actions réservées au livreur de la commande).
begin;
create extension if not exists pgtap with schema extensions;
select plan(21);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000d1', 'ali@test.bf'),
  ('00000000-0000-0000-0000-0000000000d2', 'moussa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id)
select u, r.id from unnest(array['00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000d2']::uuid[]) u,
  public.roles r where r.code = 'livraison';
update public.profiles set first_name = 'Ali', last_name = 'Ouédraogo' where id = '00000000-0000-0000-0000-0000000000d1';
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
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
create temp table o on commit drop as
select (public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001') ->> 'id')::uuid as id;
select throws_ok($$select public.set_order_delivery(id, null, null) from o$$, 'P0002', null, 'Client : refusé');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'received', 'approved') from o;
select public.transition_order(id, 'approved', 'production_preparation') from o;
select throws_ok($$select public.set_order_delivery(id, '00000000-0000-0000-0000-0000000000c1', null) from o$$, '22023',
  'Choisissez un membre de l''équipe chargé des livraisons.', 'Seul un livreur peut être choisi');
select throws_ok($$select public.set_order_delivery(id, '00000000-0000-0000-0000-0000000000d1', current_date - 1) from o$$,
  '22023', 'La date prévue ne peut pas être passée.', 'Date passée refusée');
select lives_ok($$select public.set_order_delivery(id, '00000000-0000-0000-0000-0000000000d1', current_date + 1) from o$$,
  'Livraison confiée à Ali pour demain');
select is((select public.admin_get_order(id) -> 'delivery' ->> 'courier_name' from o), 'Ouédraogo Ali', 'Fiche : livreur');
select ok((select jsonb_array_length(public.admin_get_order(id) -> 'delivery' -> 'couriers') from o) >= 2,
  'Fiche : livreurs proposés');
select is(jsonb_array_length(public.courier_deliveries(true)), 1, 'Responsable : toutes les livraisons');
select ok(jsonb_array_length(public.delivery_couriers()) >= 2, 'Livreurs proposés à l''affectation');
reset role;

select is((select body from public.notifications where template_code = 'team.delivery.assigned'),
  'La commande BB-000001 vous est confiée pour livraison le ' || to_char(current_date + 1, 'DD/MM/YYYY') || '.',
  'Le livreur est prévenu');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select public.get_order(id) ->> 'delivery_date' from o), (current_date + 1)::text, 'Client : date prévue');
reset role;

-- Un autre livreur ne voit ni ne mène cette livraison.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d2","role":"authenticated"}';
select is(public.courier_deliveries(), '[]'::jsonb, 'Autre livreur : rien dans sa liste');
select is(public.courier_deliveries(true), '[]'::jsonb, 'Autre livreur : pas de vue « toutes »');
select throws_ok($$select public.transition_order(id, 'production_preparation', 'out_for_delivery') from o$$, '42501',
  'Cette livraison est confiée à un autre livreur.', 'Autre livreur : départ refusé');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select is((select public.courier_deliveries() -> 0 ->> 'customer_name'), 'Zongo Awa', 'Livreur : sa livraison et le client');
select is((select public.transition_order(id, 'production_preparation', 'out_for_delivery') from o),
  'out_for_delivery'::public.order_status, 'Livreur : en livraison');
select is((select public.transition_order(id, 'out_for_delivery', 'delivery_failed', 'Client absent') from o),
  'delivery_failed'::public.order_status, 'Échec noté avec son motif');
select throws_ok($$select public.set_order_delivery(id, '00000000-0000-0000-0000-0000000000d2', current_date + 2) from o$$,
  '42501', null, 'Le livreur ne confie pas sa livraison à un autre');
select lives_ok($$select public.set_order_delivery(id, '00000000-0000-0000-0000-0000000000d1', current_date + 2) from o$$,
  'Le livreur reporte la date');
select public.transition_order(id, 'delivery_failed', 'out_for_delivery') from o;
select is((select public.transition_order(id, 'out_for_delivery', 'delivered', 'Remis à sa sœur') from o),
  'delivered'::public.order_status, 'Livrée, avec une note');
select is(jsonb_array_length(public.courier_deliveries()), 1, 'Livrée aujourd''hui : encore visible dans la liste du jour');
select throws_ok($$select public.set_order_delivery(id, '00000000-0000-0000-0000-0000000000d1', current_date + 3) from o$$,
  '22023', 'Cette commande est déjà terminée.', 'Commande livrée : plus de changement');
reset role;

select * from finish();
rollback;
