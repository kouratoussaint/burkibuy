-- Lot 10.2 : réglages génériques, délais de livraison, suivi enrichi, racheter, préférences, file push.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'), ('00000000-0000-0000-0000-0000000000d1', 'ali@test.bf'),
  ('00000000-0000-0000-0000-0000000000e1', 'super@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000e1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000d1', id from public.roles where code = 'livraison';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa' where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set whatsapp_e164 = '+22670000009', first_name = 'Ali', last_name = 'Ouédraogo'
 where id = '00000000-0000-0000-0000-0000000000d1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 1000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Maison', 'Bobo-Dioulasso', 'Belle-ville', 'Marché');
insert into public.product_media (product_id, kind, path, position) values
  ('20000000-0000-0000-0000-000000000001', 'photo', 'products/20000000-0000-0000-0000-000000000001/a.webp', 0);

update public.app_settings set value = '{"Bobo-Dioulasso": 1000}' where key = 'delivery.city_fees';

-- Réglages génériques
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}';
select is((public.admin_get_settings() -> 'delivery.lead_hours'), '{"Ouagadougou": 6}'::jsonb, 'Délai Ouagadougou : 6 h');
select is((public.admin_get_settings() -> 'delivery.default_lead_hours'), '24'::jsonb, 'Autres villes : 24 h');
select lives_ok($$select public.admin_update_settings('{"delivery.lead_hours": {"Bobo-Dioulasso": 24, "Banfora": 36}, "orders.pickup_place": "Boutique Belle-ville"}')$$,
  'Réglage générique et réglage historique dans le même envoi');
select throws_ok($$select public.admin_update_settings('{"delivery.default_lead_hours": -2}')$$, '22023', NULL, 'Délai négatif refusé');
reset role;
select is(private.delivery_lead_hours('banfora'), 36, 'Délai par ville, sans tenir compte des majuscules');
select is(private.delivery_lead_hours('Koudougou'), 24, 'Ville sans réglage : délai par défaut');

-- Commande du client
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
create temp table o on commit drop as
  select (public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001') ->> 'id')::uuid as id;
grant select on o to authenticated;
select ok((public.get_order((select id from o)) ->> 'estimated_delivery_at') is not null, 'Arrivée estimée calculée');
select is((public.get_order((select id from o)) ->> 'lead_hours')::int, 24, 'Bobo : 24 h');
select ok((public.get_order((select id from o)) -> 'thumbs') ?| array[(select id::text from public.order_items limit 1)], 'Vignette de l''article');
select is(public.get_order((select id from o)) -> 'courier', 'null'::jsonb, 'Livreur masqué hors livraison (Q1)');
reset role;
update public.orders set courier_id = '00000000-0000-0000-0000-0000000000d1', status = 'out_for_delivery' where id = (select id from o);
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is(public.get_order((select id from o)) -> 'courier', '{"first_name": "Ali", "phone": "+22670000009"}'::jsonb,
  'En livraison : prénom et téléphone du livreur');

-- Racheter
select is(public.reorder((select id from o)), '{"added": 1, "skipped": 0}'::jsonb, 'Racheter : article remis au panier');

-- Préférences
select is(public.get_my_notification_preferences() ->> 'push', 'true', 'Push actif par défaut');
select is(public.set_my_notification_preferences('{"push": false, "whatsapp": true}') ->> 'whatsapp', 'true', 'Préférences enregistrées');
select throws_ok($$select public.set_my_notification_preferences('{"sms": true}')$$, '22023', NULL, 'Préférence inconnue refusée');
reset role;

-- File push : coupée par la préférence du client
update public.app_settings set value = '{"push": true, "whatsapp": false, "sms": false, "email": false}' where key = 'notifications.channels';
select private.notify('00000000-0000-0000-0000-0000000000c1', (select code from public.notification_templates where audience = 'client' limit 1), '{}', '{}');
select is((select count(*)::int from public.notification_outbox ob join public.notifications n on n.id = ob.notification_id
           where n.user_id = '00000000-0000-0000-0000-0000000000c1' and ob.channel = 'push'
             and n.created_at = (select max(created_at) from public.notifications where user_id = '00000000-0000-0000-0000-0000000000c1')), 0,
  'Push coupé par le client : rien en file');

select * from finish();
rollback;
