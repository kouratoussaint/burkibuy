-- Lot 6.6 : notifications (modèles, événements de commande, file d'envoi, jetons).
begin;
create extension if not exists pgtap with schema extensions;
select plan(27);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

-- La séquence ne suit pas les transactions : numérotation repartie de 1 pour ce fichier.
alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Maison', 'Bobo-Dioulasso', 'Sarfalao', 'Portail bleu'),
  ('70000000-0000-4000-8000-000000000002', '00000000-0000-0000-0000-0000000000c1', 'Bureau', 'Ouagadougou', 'Gounghin', 'Près du marché'),
  ('70000000-0000-4000-8000-000000000003', '00000000-0000-0000-0000-0000000000c2', 'Issa', 'Koudougou', 'Centre', 'Gare');

insert into public.products (id, slug, name, status) values
  ('20000000-0000-0000-0000-000000000001', 't-shirt', 'T-shirt', 'published');
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M', 'Noir');
insert into public.personalization_zones (id, product_id, code, name, face, width_mm, height_mm, status) values
  ('40000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'poitrine', 'Poitrine', 'front', 280, 360, 'active');
insert into public.zone_techniques (zone_id, technique_code) values ('40000000-0000-0000-0000-000000000001', 'dtf');
insert into public.creations (id, owner_id, product_id, variant_id, title, document, schema_version) values
  ('60000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1',
   '20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 'Maillot BF',
   '{"schema_version":1,"product_id":"20000000-0000-0000-0000-000000000001","variant_id":"30000000-0000-0000-0000-000000000001","zones":[{"zone_id":"40000000-0000-0000-0000-000000000001","zone_code":"poitrine","width_mm":280,"height_mm":360,"safe_margin_mm":0,"elements":[{"id":"i","type":"image","box":{"x":0.5,"y":0.5,"w":0.4,"h":0.4,"rotation":0}}]}]}', 1);
insert into public.creation_versions (id, creation_id, version_no, document, schema_version)
select '61000000-0000-4000-8000-000000000001', id, 1, document, 1 from public.creations;
update public.creations set current_version_id = '61000000-0000-4000-8000-000000000001';


set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.publish_pricing_rule_set(id) from public.pricing_rule_sets where version_no = 1;
reset role;

select is(private.render_template('Commande {{numero}} : {{total}}', '{"numero":"BB-1","total":"5 FCFA"}'),
  'Commande BB-1 : 5 FCFA', 'Modèle : variables remplacées');
select is((select count(*)::int from public.notifications
  where user_id = '00000000-0000-0000-0000-0000000000a1' and template_code = 'team.customer.created'), 2,
  'Équipe (clients) prévenue des inscriptions, sans donnée personnelle');

-- Canal push activé (expéditeur à venir) : file d'envoi alimentée.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.set_notification_channels('{"push": true}')$$, '42501', null,
  'Canaux : réservé à notifications.manage');
select is(public.get_notification_channels(), null, 'Canaux invisibles pour un client');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.set_notification_channels('{"fax": true}')$$, '22023', null, 'Canal inconnu refusé');
select is(public.set_notification_channels('{"push": true}'),
  '{"push": true, "whatsapp": false, "sms": false, "email": false}'::jsonb, 'Push activé');
reset role;

-- Commande passée ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_id => '60000000-0000-4000-8000-000000000001', p_techniques => '{"poitrine":"dtf"}');
create temp table o on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select is((select (title, body, push_body, category, data ->> 'route')::text from public.notifications),
  (select ('Commande reçue', 'Votre commande BB-000001 a bien été reçue. La boutique va la confirmer.',
           'Votre commande a bien été reçue.', 'orders', '/commandes/' || id)::text from o),
  'Client : « Commande reçue » avec lien vers le suivi ; texte push neutre');
select is((select count(*)::int from public.notifications), 1, 'Le client ne voit que ses notifications');
select is((select count(*)::int from public.notification_outbox), 0, 'File d''envoi invisible pour le client');
select throws_ok($$update public.notifications set read_at = now()$$, '42501', null, 'Écriture directe interdite');
select is(public.mark_notifications_read(), 1, 'Tout marquer comme lu');
select is(public.mark_notifications_read(), 0, 'Déjà lu : rien à faire');
select lives_ok($$select public.register_device_token('fcm-token-0123456789abcdef', 'android')$$, 'Jeton enregistré');
select is((select count(*)::int from public.device_tokens), 1, 'Jeton visible par son propriétaire');
select lives_ok($$select public.unregister_device_token('fcm-token-0123456789abcdef')$$, 'Jeton retiré à la déconnexion');
reset role;

select is((select body from public.notifications where template_code = 'team.order.received'),
  'La commande BB-000001 vient d''être passée (6' || U&'\202F' || '312' || U&'\202F' || 'FCFA).',
  'Équipe (orders.manage) : nouvelle commande avec son montant');
select is((select count(*)::int from public.notification_outbox where channel = 'push' and status = 'pending'), 2,
  'Push en file pour le client et l''équipe');

-- Étapes : un message par étape client (pas de doublon contrôle → revue) ----------------------
insert into public.order_events (order_id, from_status, to_status) select id, 'received', 'technical_check' from o;
insert into public.order_events (order_id, from_status, to_status) select id, 'technical_check', 'human_review' from o;
insert into public.order_events (order_id, from_status, to_status, client_visible)
select id, 'human_review', 'approved', false from o;
select is((select count(*)::int from public.notifications where template_code = 'order.checking'), 1,
  'Vérification : un seul message pour deux statuts internes');
select is((select count(*)::int from public.notifications where template_code = 'order.approved'), 0,
  'Événement non visible du client : pas de notification');

-- Modèle modifié puis désactivé par l'équipe ------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
update public.notification_templates set title_tpl = 'Piraté';
select is((select count(*)::int from public.notification_templates where title_tpl = 'Piraté'), 0,
  'Un client ne modifie pas les modèles');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$update public.notification_templates set title_tpl = 'Commande en route', body_tpl = 'En route : {{numero}}.'
  where code = 'order.out_for_delivery'$$, 'L''équipe modifie un modèle');
select lives_ok($$update public.notification_templates set active = false where code = 'order.ready'$$,
  'L''équipe désactive un modèle');
reset role;
insert into public.order_events (order_id, from_status, to_status) select id, 'quality_control', 'ready' from o;
insert into public.order_events (order_id, from_status, to_status) select id, 'ready', 'out_for_delivery' from o;
select is((select count(*)::int from public.notifications where template_code = 'order.ready'), 0, 'Modèle désactivé : rien');
select is((select title || ' / ' || body from public.notifications where template_code = 'order.out_for_delivery'),
  'Commande en route / En route : BB-000001.', 'Modèle modifié utilisé');

-- Annulation et demande de modification par le client ------------------------------------------
update public.orders set status = 'received';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.request_order_change(id, 'Merci de vérifier la taille.') from o;
select public.cancel_order(id) from o;
reset role;
select is((select count(*)::int from public.notifications where template_code = 'team.change_request'), 1,
  'Équipe prévenue de la demande');
select is((select count(*)::int from public.notifications where template_code in ('order.cancelled', 'team.order.cancelled')), 2,
  'Annulation : client et équipe prévenus');
select is((select count(*)::int from public.notifications n where template_code like 'team.%'
  and user_id = '00000000-0000-0000-0000-0000000000c1'), 0, 'Le client ne reçoit pas les alertes d''équipe');

select * from finish();
rollback;
