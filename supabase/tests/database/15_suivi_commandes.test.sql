-- Lot 6.5 : suivi de commande, annulation (M6 en réglage), demandes de modification.
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);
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

-- Suivi ------------------------------------------------------------------------------------------
select is((select public.get_order(id) - 'items' - 'events' - 'change_requests' - 'created_at' - 'id' - 'payments' - 'paid_fcfa' - 'balance_fcfa' - 'thumbs' - 'courier' - 'lead_hours' - 'estimated_delivery_at' - 'step_messages' - 'discount_fcfa' - 'promo_code' - 'loyalty_earned' - 'loyalty_pending' - 'loyalty_points_used' - 'loyalty_discount_fcfa' - 'loyalty_reward'
    - 'shop' - 'handed_by' - 'group_id' - 'group_number' - 'part' - 'parts' - 'late' - 'reminded_at'
    - 'cod_enabled' - 'pay_first' - 'awaiting_payment' - 'part_proof_fcfa' - 'received_confirmed_at' - 'can_confirm_receipt' - 'cash_to_confirm_fcfa' - 'delivery_offered_fcfa' - 'delivery_offered_by' from o),
  '{"number":"BB-000001","status":"received","fulfillment":"pickup","address":null,"contact_phone":"+22670000001",
    "note":null,"items_total_fcfa":6312,"delivery_fee_fcfa":0,"total_fcfa":6312,"is_sample_pricing":true,
    "pickup_place":null,"delivery_date":null,"due_fcfa":6312,"delivery_apart":true,"can_cancel":true,"can_request_change":true}'::jsonb,
  'Suivi : commande, totaux et actions permises (M6 provisoire)');
select is((select public.get_order(id) -> 'items' -> 0 -> 'lines' from o),
  '[{"size":"M","color_name":"Noir","quantity":1}]'::jsonb, 'Suivi : variantes figées');
select is((select public.get_order(id) -> 'events' -> 0 ->> 'to_status' from o), 'received', 'Suivi : historique');
select is((select public.get_order(id) -> 'items' -> 0 -> 'newer_version_no' from o), 'null'::jsonb,
  'Pas de version plus récente de la création');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select throws_ok($$select public.get_order(id) from o$$, 'P0002', null, 'Commande d''un autre client introuvable');
select throws_ok($$select public.cancel_order(id) from o$$, 'P0002', null, 'Un autre client ne peut pas annuler');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select (public.get_order(id) ->> 'can_cancel')::boolean from o), false,
  'L''équipe consulte, l''annulation client ne la concerne pas');
reset role;

-- Demandes de modification -------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.request_order_change(id, 'ok') from o$$, '22023', null, 'Message trop court refusé');
select throws_ok($$select public.request_order_change(o.id, 'Nouvelle version', i.id, true)
  from o join public.order_items i on i.order_id = o.id$$, '22023', null,
  'Pas de nouvelle version enregistrée : proposition refusée');
select lives_ok($$select public.request_order_change(id, 'Merci d''écrire « BF » plus grand.') from o$$,
  'Demande de modification envoyée');
select is((select (public.get_order(id) ->> 'can_request_change')::boolean from o), false, 'Une seule demande en attente');
select throws_ok($$select public.request_order_change(id, 'Autre demande') from o$$, '22023', null,
  'Deuxième demande en attente refusée');
select is((select jsonb_array_length(public.get_order(id) -> 'events') from o), 2, 'Demande visible dans l''historique');
select lives_ok($$select public.withdraw_change_request(id) from public.change_requests$$, 'Demande retirée');
select throws_ok($$select public.withdraw_change_request(id) from public.change_requests$$, 'P0002', null,
  'Retrait d''une demande déjà retirée : refus');
select throws_ok($$insert into public.change_requests (order_id, requested_by, message)
  select id, '00000000-0000-0000-0000-0000000000c1', 'direct' from o$$, '42501', null, 'Écriture directe interdite');
reset role;

-- Nouvelle version de la création (sans impression) : proposée avec l'écart de prix.
insert into public.creation_versions (id, creation_id, version_no, document, schema_version)
values ('61000000-0000-4000-8000-000000000002', '60000000-0000-4000-8000-000000000001', 2,
  '{"schema_version":1,"product_id":"20000000-0000-0000-0000-000000000001","variant_id":"30000000-0000-0000-0000-000000000001","zones":[]}', 1);
update public.creations set current_version_id = '61000000-0000-4000-8000-000000000002';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select public.get_order(id) -> 'items' -> 0 ->> 'newer_version_no' from o), '2', 'Version 2 proposable');
select lives_ok($$select public.request_order_change(o.id, 'Finalement sans impression.', i.id, true)
  from o join public.order_items i on i.order_id = o.id$$, 'Version 2 proposée');
select is((select (price_delta_fcfa, proposed_creation_version_id)::text from public.change_requests where status = 'pending'),
  '(-3312,61000000-0000-4000-8000-000000000002)', 'Écart de prix calculé par le serveur (3 000 − 6 312)');
reset role;

-- Fabrication commencée : plus d'annulation ni de demande depuis l'app.
update public.orders set status = 'in_production';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.cancel_order(id) from o$$, '22023', null, 'En fabrication : annulation refusée');
select is((select (public.get_order(id) ->> 'can_cancel')::boolean from o), false, 'Bouton Annuler masqué');
reset role;
update public.orders set status = 'received';

-- Annulation --------------------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select public.cancel_order(id, 'Erreur de taille') from o), 'cancelled'::public.order_status, 'Commande annulée');
select is((select count(*)::int from public.change_requests where status = 'pending'), 0, 'Demande en attente retirée');
select is((select public.get_order(id) -> 'events' -> -1 ->> 'comment' from o), 'Annulée par le client : Erreur de taille',
  'Annulation journalisée avec le motif');
select is((select public.cancel_order(id) from o), 'cancelled'::public.order_status, 'Rejeu de l''annulation sans effet');
select is((select (public.get_order(id) ->> 'can_cancel')::boolean from o), false, 'Plus d''action sur une commande annulée');
reset role;

select * from finish();
rollback;
