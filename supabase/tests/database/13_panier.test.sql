-- Lot 6.3 : panier (création figée ou modèle, tailles, techniques, devis recalculé).
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.products (id, slug, name, status) values
  ('20000000-0000-0000-0000-000000000001', 't-shirt', 'T-shirt', 'published');
insert into public.product_variants (id, product_id, sku, size, position) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M', 1),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TS-L', 'L', 2);
insert into public.personalization_zones (id, product_id, code, name, face, width_mm, height_mm, status) values
  ('40000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'poitrine', 'Poitrine', 'front', 280, 360, 'active');
insert into public.zone_techniques (zone_id, technique_code) values
  ('40000000-0000-0000-0000-000000000001', 'dtf'), ('40000000-0000-0000-0000-000000000001', 'sublimation');
insert into public.creations (id, owner_id, product_id, variant_id, title, document, schema_version) values
  ('60000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1',
   '20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 'Maillot BF',
   '{"schema_version":1,"product_id":"20000000-0000-0000-0000-000000000001","variant_id":"30000000-0000-0000-0000-000000000001","zones":[{"zone_id":"40000000-0000-0000-0000-000000000001","zone_code":"poitrine","width_mm":280,"height_mm":360,"safe_margin_mm":0,"elements":[{"id":"i","type":"image","box":{"x":0.5,"y":0.5,"w":0.4,"h":0.4,"rotation":0}}]}]}',
   1),
  ('60000000-0000-4000-8000-000000000002', '00000000-0000-0000-0000-0000000000c1',
   '20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 'Brouillon',
   '{"schema_version":1,"product_id":"20000000-0000-0000-0000-000000000001","variant_id":"30000000-0000-0000-0000-000000000001","zones":[]}', 1);
insert into public.creation_versions (id, creation_id, version_no, document, schema_version)
select '61000000-0000-4000-8000-000000000001', id, 1, document, 1 from public.creations
where id = '60000000-0000-4000-8000-000000000001';
update public.creations set current_version_id = '61000000-0000-4000-8000-000000000001'
where id = '60000000-0000-4000-8000-000000000001';
insert into public.templates (id, product_id, code, name, customizable) values
  ('90000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001', 'uni', 'T-shirt uni', false);
insert into public.template_versions (id, template_id, version_no, document, schema_version) values
  ('91000000-0000-4000-8000-000000000001', '90000000-0000-4000-8000-000000000001', 1,
   '{"schema_version":1,"product_id":"20000000-0000-0000-0000-000000000001","variant_id":"30000000-0000-0000-0000-000000000001","zones":[]}', 1);
select set_config('burkibuy.publishing_template', '90000000-0000-4000-8000-000000000001', true);
update public.templates set current_version_id = '91000000-0000-4000-8000-000000000001', status = 'published';

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.publish_pricing_rule_set(id) from public.pricing_rule_sets where version_no = 1;
reset role;

-- Ajouts ----------------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select lives_ok($$select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_id => '60000000-0000-4000-8000-000000000001')$$, 'Création ajoutée (sa dernière version)');
select is((select creation_version_id from public.cart_items), '61000000-0000-4000-8000-000000000001'::uuid,
  'La ligne pointe la version figée');
select is((select techniques from public.cart_items), '{"poitrine":"sublimation"}'::jsonb,
  'Technique résolue enregistrée (M1)');
select lives_ok($$select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":2}]',
  p_template_version_id => '91000000-0000-4000-8000-000000000001')$$, 'Modèle « Commander » ajouté (D12)');
select throws_ok($$select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_id => '60000000-0000-4000-8000-000000000002')$$, '22023', null,
  'Création jamais enregistrée : refus');
select throws_ok($$select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]')$$, '22023', null,
  'Ni création ni modèle : refus');
select throws_ok($$select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_id => '60000000-0000-4000-8000-000000000001', p_techniques => '{"poitrine":"flex"}')$$,
  '22023', null, 'Technique non prévue : refus');
select throws_ok($$insert into public.cart_items (product_id, template_version_id, title)
  values ('20000000-0000-0000-0000-000000000001', '91000000-0000-4000-8000-000000000001', 'x')$$, '42501', null,
  'Écriture directe interdite (RPC seulement)');

-- Panier chiffré -------------------------------------------------------------------------------
select is(jsonb_array_length(public.get_cart() -> 'items'), 2, 'Deux lignes');
select is((public.get_cart() ->> 'total_fcfa')::int, 5312 + 1500 + 6000,
  'Total : création (5 312 + préparation 1 500) + modèle 2 × 3 000');
select is((public.get_cart() -> 'items' -> 0 -> 'zones' -> 0 -> 'techniques'),
  '[{"code":"sublimation","name":"Sublimation"},{"code":"dtf","name":"DTF"}]'::jsonb,
  'Techniques possibles de la zone proposées');
select ok((public.get_cart() ->> 'is_sample')::boolean and (public.get_cart() ->> 'complete')::boolean,
  'Tarifs fictifs signalés ; panier complet');

-- Modification : tailles et technique ------------------------------------------------------------
select lives_ok($$select public.update_cart_item(id,
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":6},{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":6}]',
  '{"poitrine":"dtf"}') from public.cart_items where creation_version_id is not null$$, 'Répartition 6 M + 6 L, DTF');
select is((select sum(quantity)::int from public.cart_item_lines l join public.cart_items i on i.id = l.cart_item_id
  where i.creation_version_id is not null), 12, 'Quantités enregistrées par taille');
select is((public.get_cart() -> 'items' -> 0 -> 'quote' ->> 'total_fcfa')::int, 61557, 'Devis recalculé (DTF, −5 %)');
select throws_ok($$select public.update_cart_item(id, '[]') from public.cart_items limit 1$$, '22023', null,
  'Ligne vide refusée');
reset role;

-- Autre client : rien -------------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select is(jsonb_array_length(public.get_cart() -> 'items'), 0, 'Un autre client ne voit pas le panier');
select throws_ok($$select public.update_cart_item('00000000-0000-0000-0000-000000000000', '[]')$$, 'P0002', null,
  'Ligne d''un autre introuvable');
reset role;

-- Article retiré : la ligne reste, avec le motif ; suppression ------------------------------------
update public.products set status = 'draft';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((public.get_cart() -> 'items' -> 0 ->> 'error'), 'Produit indisponible.', 'Motif affiché sur la ligne');
select lives_ok($$delete from public.cart_items$$, 'Le client vide son panier');
reset role;

select * from finish();
rollback;
