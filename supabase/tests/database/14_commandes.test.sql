-- Lot 6.4 : tunnel de commande (place_order idempotent, livraison par ville ou retrait).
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
select is(public.delivery_quote('Bobo-Dioulasso'), 2500, 'Frais de la ville');
select is(public.delivery_quote('Ouagadougou'), 1000, 'Frais par défaut pour une autre ville');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup')$$, '22023', 'Votre panier est vide.',
  'Panier vide : refus');

select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_id => '60000000-0000-4000-8000-000000000001', p_techniques => '{"poitrine":"dtf"}');
-- Ligne : 3 000 + 1 512 + 500 + 300 + préparation DTF 1 000 = 6 312.
select throws_ok($$select public.place_order(gen_random_uuid(), 'delivery')$$, '22023',
  'Choisissez une adresse de livraison.', 'Livraison sans adresse : refus');
select throws_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000003')$$,
  '22023', 'Choisissez une adresse de livraison.', 'Adresse d''un autre client : refus');
select throws_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001',
  p_expected_total_fcfa => 8000)$$, '22023', null, 'Total différent de celui affiché : refus (prix revu)');
select is((select count(*)::int from public.orders), 0, 'Aucune commande créée par les refus');

create temp table o1 on commit drop as
select public.place_order('a0000000-0000-4000-8000-000000000001', 'delivery', '70000000-0000-4000-8000-000000000001',
  'Livrer après 17 h', 8812) as r;
select is((select r ->> 'number' from o1), 'BB-000001', 'Numéro de commande (format provisoire M8)');
select ok(not (select (r ->> 'replayed')::boolean from o1), 'Première validation');
select is((select (items_total_fcfa, delivery_fee_fcfa, total_fcfa)::text from public.orders), '(6312,2500,8812)',
  'Total : articles recalculés par le serveur + livraison Bobo-Dioulasso');
select is((select address ->> 'city' from public.orders), 'Bobo-Dioulasso', 'Adresse figée dans la commande');
select is((select contact_phone from public.orders), '+22670000001', 'Contact : WhatsApp du profil');
select is((select (status, is_sample_pricing)::text from public.orders), '(received,t)', 'Statut « reçue », tarifs fictifs notés');
select is((select techniques from public.order_items), '{"poitrine":"dtf"}'::jsonb, 'Technique figée');
select is((select (size, color_name, quantity)::text from public.order_item_lines), '(M,Noir,1)', 'Variante figée');
select ok((select q.expires_at > now() from public.order_items i join public.price_quotes q on q.id = i.quote_id),
  'Devis enregistré lié à la ligne');
select is((select to_status from public.order_events), 'received'::public.order_status, 'Événement « reçue » journalisé');
select is((select count(*)::int from public.cart_items), 0, 'Panier vidé');

-- Rejeu (coupure réseau) : même commande, aucun doublon.
select is((public.place_order('a0000000-0000-4000-8000-000000000001', 'pickup') ->> 'number'), 'BB-000001',
  'Rejeu avec la même clé : même commande');
select is((select count(*)::int from public.orders), 1, 'Toujours une seule commande');

select throws_ok($$delete from public.creations$$, '22023', null, 'Création commandée non supprimable');
select throws_ok($$update public.orders set total_fcfa = 0$$, '42501', null, 'Commande non modifiable par le client');
reset role;

-- Confidentialité ----------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select is((select count(*)::int from public.orders) + (select count(*)::int from public.order_items), 0,
  'Un autre client ne voit rien');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select count(*)::int from public.orders), 1, 'L''équipe (orders.read) voit la commande');
reset role;

-- Mode désactivé et retrait --------------------------------------------------------------------
update public.app_settings set value = 'false' where key = 'orders.pickup_enabled';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_id => '60000000-0000-4000-8000-000000000001');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup')$$, '22023', null,
  'Retrait désactivé par l''atelier : refus');
reset role;
update public.app_settings set value = 'true' where key = 'orders.pickup_enabled';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
create temp table o2 on commit drop as select public.place_order(gen_random_uuid(), 'pickup') as r;
select is((select (fulfillment, delivery_fee_fcfa, address is null)::text from public.orders
  where id = (select (r ->> 'id')::uuid from o2)), '(pickup,0,t)', 'Retrait : sans frais ni adresse');
reset role;

select * from finish();
rollback;
