-- Lot 7.4 : parcours simplifié d'une commande de la boutique, stock (S2, S3) et messages.
begin;
create extension if not exists pgtap with schema extensions;
select plan(27);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';

insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt-burkina', 'T-shirt Burkina', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TB-M', 'M', 'Noir');

-- Une seule pièce en stock.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.stock_receive('30000000-0000-0000-0000-000000000001', 1);
reset role;

-- Le client commande deux pièces, à retirer à la boutique.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
create temp table o on commit drop as
select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
reset role;

select ok(private.is_shop_order(id), 'Commande d''articles de la boutique reconnue') from o;
select is((select body from public.notifications where template_code = 'order.received'),
  'Votre commande BB-000001 a bien été reçue. La boutique va la confirmer.', 'Client : message de la boutique');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select jsonb_agg(t ->> 'to_status' order by t ->> 'to_status')
           from o, jsonb_array_elements(public.admin_get_order(o.id) -> 'transitions') t),
  '["approved", "cancelled"]'::jsonb, 'Reçue : confirmer ou annuler, sans vérification');
select is((select public.transition_order(id, 'received', 'approved') from o), 'approved'::public.order_status,
  'Confirmée par la boutique');
reset role;

select is((select (on_hand, reserved)::text from public.product_stock where product_id = (select product_id from public.product_variants where id = '30000000-0000-0000-0000-000000000001')),
  '(1,2)', 'S2 : deux pièces réservées à la confirmation (S3 : malgré le manque)');
select is((select body from public.notifications where template_code = 'team.stock.shortage'),
  'La commande BB-000001 est confirmée mais des articles manquent en stock : T-shirt Burkina · Noir · M (manque 1).',
  'S3 : l''équipe stock est alertée du manque');
select is((select title from public.notifications where template_code = 'order.approved'), 'Commande confirmée',
  'Client prévenu de la confirmation');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select public.transition_order(id, 'approved', 'production_preparation') from o),
  'production_preparation'::public.order_status, 'En préparation, même sans tout le stock (décision du 15/12)');
reset role;

select is((select (on_hand, reserved)::text from public.product_stock where product_id = (select product_id from public.product_variants where id = '30000000-0000-0000-0000-000000000001')),
  '(0,0)', 'La pièce en stock sort, la pièce manquante est libérée');
select is((select body from public.notifications where template_code = 'team.stock.prepared_short'),
  'La commande BB-000001 est en préparation alors que le stock enregistré ne la couvre pas : T-shirt Burkina · Noir · M (manque 1). Pensez à mettre le stock à jour.',
  'L''équipe stock est alertée');
select is((select title from public.notifications where template_code = 'order.in_production'), 'En préparation',
  'Client prévenu de la préparation');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.transition_order(id, 'production_preparation', 'in_production') from o$$, '22023',
  'Cette étape concerne les créations personnalisées.', 'Pas de fabrication pour un article de la boutique');
select throws_ok($$select public.transition_order(id, 'production_preparation', 'out_for_delivery') from o$$, '22023',
  'Cette étape ne correspond pas au mode de remise de la commande.', 'Commande à retirer : pas de livraison');
select is((select jsonb_agg(t ->> 'to_status' order by t ->> 'to_status')
           from o, jsonb_array_elements(public.admin_get_order(o.id) -> 'transitions') t),
  '["cancelled", "ready_for_pickup"]'::jsonb, 'En préparation : prête au retrait ou annulation');
select is((select public.transition_order(id, 'production_preparation', 'ready_for_pickup') from o),
  'ready_for_pickup'::public.order_status, 'Prête au retrait');
select is((select public.transition_order(id, 'ready_for_pickup', 'collected') from o),
  'collected'::public.order_status, 'Retirée');
reset role;
select is((select count(*)::int from public.notifications
           where user_id = '00000000-0000-0000-0000-0000000000c1' and template_code like 'order.%'), 5,
  'Client : reçue, confirmée, en préparation, prête, retirée');

-- Livraison, puis annulation après confirmation : réservation libérée -------------------------------
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Maison', 'Ouagadougou', 'Gounghin', 'Marché');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.stock_receive('30000000-0000-0000-0000-000000000001', 3);
reset role;
-- Pas de grille de livraison publiée dans ce fichier : seconde commande au retrait aussi.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
create temp table o2 on commit drop as
select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'received', 'approved') from o2;
reset role;
select is((select (on_hand, reserved)::text from public.product_stock where product_id = (select product_id from public.product_variants where id = '30000000-0000-0000-0000-000000000001')),
  '(3,1)', 'Seconde commande : une pièce réservée');
select is((select count(*)::int from public.notifications where template_code = 'team.stock.shortage'), 1,
  'Aucune alerte quand le stock couvre la commande');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'approved', 'production_preparation') from o2;
reset role;
select is((select (on_hand, reserved)::text from public.product_stock where product_id = (select product_id from public.product_variants where id = '30000000-0000-0000-0000-000000000001')),
  '(2,0)', 'Seconde commande préparée : une pièce sortie');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select public.transition_order(id, 'production_preparation', 'cancelled', 'Client injoignable') from o2),
  'cancelled'::public.order_status, 'Annulée par la boutique après préparation');
reset role;
select is((select (on_hand, reserved)::text from public.product_stock where product_id = (select product_id from public.product_variants where id = '30000000-0000-0000-0000-000000000001')),
  '(3,0)', 'Annulation après préparation : la pièce est réintégrée automatiquement (décision du 15/12)');
select is((select note from public.stock_movements m join o2 on m.order_id = o2.id where kind = 'receipt'),
  'Réintégration : commande BB-000002 annulée', 'Réintégration journalisée avec la commande');
select is((select count(*)::int from o2, private.order_consumed(o2.id)), 0, 'Plus rien à réintégrer');
select is((select comment from public.order_events e join o2 on e.order_id = o2.id where to_status = 'cancelled'),
  'Annulée par la boutique : Client injoignable', 'Motif d''annulation conservé');

-- Annulation d'une commande confirmée (pas encore préparée) : réservation libérée.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
create temp table o3 on commit drop as
select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'received', 'approved') from o3;
select public.transition_order(id, 'approved', 'cancelled', 'Doublon') from o3;
reset role;
select is((select (on_hand, reserved)::text from public.product_stock where product_id = (select product_id from public.product_variants where id = '30000000-0000-0000-0000-000000000001')),
  '(3,0)', 'Annulation avant préparation : réservation libérée, stock inchangé');

-- Une création personnalisée garde son parcours.
select ok((select count(*) from public.order_status_transitions
           where from_status = 'production_preparation' and to_status = 'in_production' and precondition = 'custom_order') = 1,
  'Fabrication réservée aux créations personnalisées');

select * from finish();
rollback;
