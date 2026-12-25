-- Lot 6.7 : module Commandes de l'administration (transitions, décisions, notes, liste).
begin;
create extension if not exists pgtap with schema extensions;
select plan(35);
-- Frais de départ (1 000 F, V2) retirés : l'essai règle les siens.
update public.app_settings set value = 'null' where key = 'delivery.default_fee';
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

-- La séquence ne suit pas les transactions : numérotation repartie de 1 pour ce fichier.
alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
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

-- Grille d'essai publiée + frais propres à Bobo-Dioulasso (Ouagadougou : frais par défaut 1 000).
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.publish_pricing_rule_set(id) from public.pricing_rule_sets where version_no = 1;
select public.create_pricing_draft(null, 'v2');
insert into public.pricing_rules (rule_set_id, kind, city, amount_fcfa, position)
select id, 'delivery', 'Bobo-Dioulasso', 2500, 50 from public.pricing_rule_sets where version_no = 2;
select public.publish_pricing_rule_set(id) from public.pricing_rule_sets where version_no = 2;
reset role;


set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_id => '60000000-0000-4000-8000-000000000001', p_techniques => '{"poitrine":"dtf"}');
create temp table o on commit drop as
select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;

reset role;

-- Rôle livraison (deliveries.manage sans orders.cancel ni orders.manage).
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000d1', 'livreur@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000d1', id from public.roles where code = 'livraison';
update public.profiles set first_name = 'Awa', last_name = 'Zongo' where id = '00000000-0000-0000-0000-0000000000c1';
reset role;

-- Liste et fiche équipe -----------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.admin_list_orders()$$, '42501', null, 'Liste équipe : refusée à un client');
select throws_ok($$select public.admin_get_order(id) from o$$, '42501', null, 'Fiche équipe : refusée à un client');
select throws_ok($$select public.transition_order(id, 'received', 'cancelled', 'x') from o$$, 'P0002', null,
  'Transition : refusée à un client');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select public.admin_list_orders() -> 'items' -> 0 ->> 'customer_name'), 'Zongo Awa', 'Liste : nom du client');
select is((select public.admin_list_orders(p_search => 'zongo') -> 'items' -> 0 ->> 'number'), 'BB-000001', 'Recherche par nom');
select is((select jsonb_array_length(public.admin_list_orders(p_status => 'cancelled') -> 'items')), 0, 'Filtre par statut');
select is((select public.admin_list_orders() -> 'counts' ->> 'received'), '1', 'Compteurs par statut');
select is((select public.admin_get_order(id) -> 'customer' ->> 'email' from o), 'awa@test.bf', 'Fiche : contact du client');
select is((select public.admin_get_order(id) -> 'transitions' from o),
  '[{"to_status":"cancelled","requires_comment":true,"blocked_reason":null}]'::jsonb,
  'Reçue : seule l''annulation est permise à l''équipe (contrôle technique : système)');

-- Transitions -------------------------------------------------------------------------------------
select throws_ok($$select public.transition_order(id, 'received', 'technical_check') from o$$, '42501', null,
  'Étape réservée au système refusée');
select throws_ok($$select public.transition_order(id, 'received', 'delivered') from o$$, '22023', 'Transition interdite.',
  'Transition hors table refusée');
reset role;
update public.orders set status = 'human_review';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.transition_order(id, 'received', 'cancelled', 'x') from o$$, '40001', null,
  'Statut changé entre-temps : refus (verrou optimiste)');
select is((select t ->> 'blocked_reason' from o, jsonb_array_elements(public.admin_get_order(o.id) -> 'transitions') t
  where t ->> 'to_status' = 'approved'),
  'Validation après revue humaine (module de revue, jalon 7).', 'Validation affichée comme bloquée');
select throws_ok($$select public.transition_order(id, 'human_review', 'approved') from o$$, '22023',
  'La validation exige une revue humaine approuvée.', 'Aucune validation sans revue humaine');
select throws_ok($$select public.transition_order(id, 'human_review', 'correction_requested') from o$$, '22023',
  'Indiquez un motif.', 'Correction : motif obligatoire');
select is((select public.transition_order(id, 'human_review', 'correction_requested', 'Image trop floue') from o),
  'correction_requested'::public.order_status, 'Correction demandée par l''équipe');
reset role;
select is((select count(*)::int from public.notifications where template_code = 'order.correction_requested'), 1,
  'Client prévenu de la correction');
update public.orders set status = 'ready';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select throws_ok($$select public.transition_order(id, 'ready', 'out_for_delivery') from o$$, '22023', null,
  'Commande à retirer : pas de livraison');
select is((select public.transition_order(id, 'ready', 'ready_for_pickup') from o), 'ready_for_pickup'::public.order_status,
  'Livraison (deliveries.manage) : prête au retrait');
select throws_ok($$select public.transition_order(id, 'ready_for_pickup', 'cancelled', 'x') from o$$, '42501', null,
  'Annulation refusée sans orders.cancel');
select throws_ok($$select public.decide_change_request(gen_random_uuid(), true)$$, '42501', null,
  'Décision refusée sans orders.manage');
reset role;

-- Notes internes ------------------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select public.add_order_note(id, 'Client appelé, retrait jeudi.') from o$$, 'Note interne ajoutée');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select count(*)::int from public.order_notes), 0, 'Notes invisibles du client');
select ok((select not (public.get_order(id) ? 'notes') from o), 'Suivi client sans notes internes');
reset role;

-- Demandes de modification : refus motivé, acceptation avec nouvelle version ------------------------
update public.orders set status = 'received';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.request_order_change(id, 'Changer la couleur du texte.') from o;
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.decide_change_request(id, false) from public.change_requests$$, '22023',
  'Indiquez au client le motif du refus.', 'Refus : motif obligatoire');
select lives_ok($$select public.decide_change_request(id, false, 'Couleur indisponible en DTF.') from public.change_requests$$,
  'Demande refusée avec motif');
select throws_ok($$select public.decide_change_request(id, true) from public.change_requests$$, '22023', null,
  'Demande déjà traitée');
reset role;
select is((select body from public.notifications where template_code = 'order.change_rejected'),
  'Votre demande de modification sur la commande BB-000001 n''a pas pu être acceptée.', 'Client prévenu du refus');

insert into public.creation_versions (id, creation_id, version_no, document, schema_version)
values ('61000000-0000-4000-8000-000000000002', '60000000-0000-4000-8000-000000000001', 2,
  '{"schema_version":1,"product_id":"20000000-0000-0000-0000-000000000001","variant_id":"30000000-0000-0000-0000-000000000001","zones":[]}', 1);
update public.creations set current_version_id = '61000000-0000-4000-8000-000000000002';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.request_order_change(o.id, 'Sans impression finalement.', i.id, true)
from o join public.order_items i on i.order_id = o.id;
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select public.decide_change_request(id, true) from public.change_requests where status = 'pending'$$,
  'Nouvelle version acceptée');
select is((select (i.creation_version_id, i.total_fcfa, o.items_total_fcfa, o.total_fcfa)::text
  from public.order_items i join public.orders o on o.id = i.order_id),
  '(61000000-0000-4000-8000-000000000002,3000,3000,3000)', 'Ligne et commande recalculées avec le devis accepté');
select is((select public.get_order(id) -> 'events' -> -1 ->> 'comment' from o), 'Modification acceptée',
  'Acceptation dans l''historique');
reset role;

-- Annulation par l'équipe ------------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select public.transition_order(id, 'received', 'cancelled', 'Rupture de tissu') from o),
  'cancelled'::public.order_status, 'Annulée par l''atelier');
reset role;
select is((select body from public.notifications where template_code = 'order.cancelled'),
  E'La commande BB-000001 a été annulée.\n« Annulée par la boutique : Rupture de tissu »', 'Client prévenu de l''annulation, avec le motif');
select is((select push_body from public.notifications where template_code = 'order.cancelled'),
  'BB-000001 : Annulée par la boutique : Rupture de tissu', 'Notification : le message de l''équipe');
select is((select comment from public.order_events order by id desc limit 1), 'Annulée par la boutique : Rupture de tissu',
  'Motif visible du client');

select * from finish();
rollback;
