-- Lot 9.2 et décisions du 15/12/2026 : livreurs encaisseurs, moyens de paiement détaillés, suppression de compte
-- avec anonymisation.
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
alter sequence public.payment_receipt_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000d1', 'ali@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000d1', id from public.roles where code = 'livraison';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa', last_name = 'Zongo',
  avatar_path = '00000000-0000-0000-0000-0000000000c1/photo.webp'
where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set whatsapp_e164 = '+22670000002' where id = '00000000-0000-0000-0000-0000000000c2';
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Maison', 'Ouagadougou', 'Gounghin', 'Près du marché');
update public.app_settings set value = '{"Ouagadougou": 1000}' where key = 'delivery.city_fees';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.stock_receive('30000000-0000-0000-0000-000000000001', 10);
reset role;

-- Awa : une commande livrée et payée (gardée), une commande en préparation (annulée à la suppression), un avis.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
create temp table o1 on commit drop as
select (public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001', 'Appeler avant') ->> 'id')::uuid as id;
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
create temp table o2 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'received', 'approved') from o1;
select public.transition_order(id, 'approved', 'production_preparation') from o1;
select public.set_order_delivery(id, '00000000-0000-0000-0000-0000000000d1', current_date) from o1;
select public.transition_order(id, 'received', 'approved') from o2;
select public.transition_order(id, 'approved', 'production_preparation') from o2;
reset role;

-- P2 : le livreur encaisse ; P1 : Orange Money et Moov Money.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select public.transition_order(id, 'production_preparation', 'out_for_delivery') from o1;
select public.transition_order(id, 'out_for_delivery', 'delivered') from o1;
select is((select public.record_payment(id, 3000, 'orange_money', gen_random_uuid(), 'OM-77') ->> 'receipt_number' from o1),
  'REC-000001', 'Livreur : encaissement Orange Money');
select is((select public.record_payment(id, 3000, 'moov_money', gen_random_uuid()) ->> 'receipt_number' from o1),
  'REC-000002', 'Livreur : encaissement Moov Money, commande soldée');
select throws_ok($$select public.void_payment(id, 'Erreur') from public.payments limit 1$$, '42501', null,
  'Livreur : annulation toujours réservée au manager');
reset role;
select is((select status from public.orders where id = (select id from o1)), 'closed'::public.order_status,
  'Commande livrée et soldée : clôturée');
select is((select (on_hand, reserved)::text from public.product_stock), '(7,0)', 'Stock : 1 + 2 pièces sorties');

-- Avis d'Awa sur la commande clôturée.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.submit_review(i.id, 5, 'Très beau tissu, merci Awa') from public.order_items i where i.order_id = (select id from o1);
select is((public.account_deletion_preview() ->> 'open_orders')::int, 1, 'Aperçu : une commande en cours');
select is((public.account_deletion_preview() ->> 'kept_orders')::int, 1, 'Aperçu : une commande gardée');
select throws_ok($$select public.delete_my_account('oui')$$, '22023', 'Tapez SUPPRIMER pour confirmer.',
  'Confirmation exigée');
select is(public.delete_my_account('SUPPRIMER'), '{"done_orders": 1, "open_orders_kept": 1}'::jsonb,
  'Compte supprimé : 1 commande terminée anonymisée, 1 commande en cours gardée');
reset role;

select is((select count(*)::int from auth.users where id = '00000000-0000-0000-0000-0000000000c1'), 0, 'Compte effacé');
select is((select count(*)::int from public.profiles where id = '00000000-0000-0000-0000-0000000000c1')
        + (select count(*)::int from public.addresses where user_id = '00000000-0000-0000-0000-0000000000c1')
        + (select count(*)::int from public.product_reviews)
        + (select count(*)::int from public.notifications where user_id = '00000000-0000-0000-0000-0000000000c1'), 0,
  'Profil, adresses, avis et notifications effacés');
select is((select (status, owner_id is null, contact_phone is null, note is null, address)::text
           from public.orders where id = (select id from o1)),
  '(closed,t,t,t,"{""city"": ""Ouagadougou""}")', 'Commande gardée, anonymisée (la ville reste)');
select is((select (status, owner_id is null, contact_phone, note is null, address ->> 'landmark', anonymize_when_done)::text
           from public.orders where id = (select id from o2)),
  '(production_preparation,t,+22670000001,t,,t)', 'Commande en cours gardée avec son contact, pour être remise');
select is((select (on_hand, reserved)::text from public.product_stock), '(7,0)', 'Stock inchangé : rien n''est annulé');
select is((select count(*)::int from public.payments), 2, 'Paiements gardés pour la comptabilité');
select is((select array_agg(bucket || '/' || path) from private.pending_file_erasure),
  array['avatars/00000000-0000-0000-0000-0000000000c1/photo.webp'], 'Photo de profil à effacer par la tâche serveur');
select is((select count(*)::int from private.audit_logs
           where coalesce(before::text, '') || coalesce(after::text, '') ~ '(Gounghin|Appeler avant|merci Awa)'), 0,
  'Journal d''audit : plus d''adresse, de note ni d''avis du compte');
select is((select after from private.audit_logs where action = 'account_deleted'),
  '{"done_orders": 1, "open_orders_kept": 1}'::jsonb, 'Suppression journalisée, sans donnée personnelle');
select throws_ok($$update private.audit_logs set action = 'x'$$, '42501', null, 'Journal toujours en ajout seul');

-- Rapport : la commande d'un compte supprimé reste comptée.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select r -> 0 ->> 'customer' from (select public.admin_orders_report(current_date, current_date) as r) x),
  'Compte supprimé', 'Rapport : « Compte supprimé »');
select throws_ok($$select public.delete_my_account('SUPPRIMER')$$, '22023', null,
  'Un compte de l''équipe ne se supprime pas depuis l''application');
reset role;

-- La commande gardée est retirée à la boutique : elle s'anonymise d'elle-même, journal compris.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'production_preparation', 'ready_for_pickup') from o2;
select public.transition_order(id, 'ready_for_pickup', 'collected') from o2;
reset role;
select is((select (status, contact_phone is null, anonymize_when_done)::text from public.orders where id = (select id from o2)),
  '(collected,t,f)', 'Commande terminée : contact effacé automatiquement');
select is((select count(*)::int from private.audit_logs
           where coalesce(before::text, '') || coalesce(after::text, '') ~ '\+22670000001'), 0,
  'Journal d''audit : plus aucun téléphone du compte');
select is((select count(*)::int from public.orders where contact_phone is not null and owner_id is null), 0,
  'Aucune commande sans compte ne garde de contact une fois terminée');

-- Tâche serveur : réservée à la clé serveur.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select throws_ok($$select public.pending_file_erasures()$$, '42501', null, 'Client : tâche d''effacement refusée');
reset role;
set local role service_role;
select is(public.file_erasures_done(array(select (e ->> 'id')::bigint from jsonb_array_elements(public.pending_file_erasures()) e)), 1,
  'Clé serveur : fichiers marqués effacés');
reset role;

select * from finish();
rollback;
