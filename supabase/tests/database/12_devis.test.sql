-- Lot 6.2 : devis serveur (compute_quote), devis figés et reproductibles.
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';

insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 't-shirt', 'T-shirt', 'published', 3000),
  ('20000000-0000-0000-0000-000000000002', 'mug', 'Mug', 'published', 1000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TS-L', 'L'),
  ('30000000-0000-0000-0000-000000000009', '20000000-0000-0000-0000-000000000002', 'MUG', null);
insert into public.personalization_zones (id, product_id, code, name, face, width_mm, height_mm, status) values
  ('40000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'poitrine', 'Poitrine', 'front', 280, 360, 'active');
insert into public.zone_techniques (zone_id, technique_code) values
  ('40000000-0000-0000-0000-000000000001', 'dtf'),
  ('40000000-0000-0000-0000-000000000001', 'sublimation');

-- Création d'Awa : une image de 40 % × 40 % sur la poitrine (280 × 360 mm), version figée n° 1.
insert into public.creations (id, owner_id, product_id, variant_id, title, document, schema_version) values
  ('60000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1',
   '20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 'BF',
   '{"schema_version":1,"product_id":"20000000-0000-0000-0000-000000000001","variant_id":"30000000-0000-0000-0000-000000000001","zones":[{"zone_id":"40000000-0000-0000-0000-000000000001","zone_code":"poitrine","width_mm":280,"height_mm":360,"safe_margin_mm":0,"elements":[{"id":"i","type":"image","box":{"x":0.5,"y":0.5,"w":0.4,"h":0.4,"rotation":0}},{"id":"t","type":"text","visible":false,"box":{"x":0.5,"y":0.9,"w":0.2,"h":0.1,"rotation":0}}]}]}',
   1);
insert into public.creation_versions (id, creation_id, version_no, document, schema_version)
select '61000000-0000-4000-8000-000000000001', id, 1, document, 1 from public.creations;

-- Modèle publié non personnalisable (D12 « Commander ») sur le t-shirt, sans élément visible.
insert into public.templates (id, product_id, code, name, customizable) values
  ('90000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001', 'uni', 'Uni', false);
insert into public.template_versions (id, template_id, version_no, document, schema_version) values
  ('91000000-0000-4000-8000-000000000001', '90000000-0000-4000-8000-000000000001', 1,
   '{"schema_version":1,"product_id":"20000000-0000-0000-0000-000000000001","variant_id":"30000000-0000-0000-0000-000000000001","zones":[]}', 1);
select set_config('burkibuy.publishing_template', '90000000-0000-4000-8000-000000000001', true);
update public.templates set current_version_id = '91000000-0000-4000-8000-000000000001', status = 'published';

-- Surface de la boîte englobante (M2) ----------------------------------------------------------------
select is(private.design_area_cm2('{"width_mm":280,"height_mm":360,"elements":[{"type":"text","box":{"x":0.5,"y":0.5,"w":0.4,"h":0.2,"rotation":90}}]}'),
  80.64, 'Boîte englobante : rotation de 90° prise en compte (72 × 112 mm)');
select is(private.design_area_cm2('{"width_mm":280,"height_mm":360,"elements":[{"type":"text","box":{"x":0,"y":0.5,"w":0.4,"h":0.4,"rotation":0}}]}'),
  80.64, 'Boîte englobante : limitée à la zone');

-- Aucune grille publiée -----------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_version_id => '61000000-0000-4000-8000-000000000001')$$, '55000', null,
  'Création sans grille publiée : prix indisponibles');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select public.publish_pricing_rule_set(id) from public.pricing_rule_sets where version_no = 1$$,
  'Grille d''essai publiée');
reset role;

-- Calculs (grille d'essai : base 3 000 ; 1,5 FCFA/cm² sur la zone ; 500 par zone ; image 300 ;
-- préparation sublimation 1 500 / DTF 1 000 ; −5 % dès 10 ; minimum 2 000) ---------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';

select is((public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]') ->> 'total_fcfa')::int, 3000,
  'Article de la boutique : son prix (D20)');
select is(public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":6},{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":6}]',
  p_creation_version_id => '61000000-0000-4000-8000-000000000001') - 'rule_set' - 'variants' - 'zones' - 'setup' - 'product_id',
  '{"quantity":12,"unit_fcfa":5171,"total_fcfa":62057,"setup_fcfa":1500,"articles_fcfa":63744,"discount_fcfa":3187,"discount_percent":5,"minimum_adjustment_fcfa":0}'::jsonb,
  'Création, 6 M + 6 L : (3 000 + 1 512 + 500 + 300) × 12 + 1 500 − 5 % des articles');
select is(public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":12}]',
  p_creation_version_id => '61000000-0000-4000-8000-000000000001') -> 'zones' -> 0 ->> 'technique_code', 'sublimation',
  'Technique par défaut : la première prévue pour la zone (M1)');
select is((public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":12}]',
  p_creation_version_id => '61000000-0000-4000-8000-000000000001',
  p_techniques => '{"poitrine":"dtf"}') ->> 'total_fcfa')::int, 61557, 'Technique choisie : préparation DTF');
select is(public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_id => '60000000-0000-4000-8000-000000000001') -> 'zones' -> 0 -> 'element_types', '["image"]'::jsonb,
  'Aperçu sur le dernier état : les éléments masqués ne comptent pas (M4)');
select is((public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]',
  p_template_version_id => '91000000-0000-4000-8000-000000000001') ->> 'total_fcfa')::int, 6000,
  'Modèle « Commander » sans impression : prix de base');

select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_version_id => '61000000-0000-4000-8000-000000000001', p_techniques => '{"poitrine":"flex"}')$$,
  '22023', null, 'Technique non prévue pour la zone refusée');
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000009","quantity":1}]')$$, '22023', null,
  'Variante d''un autre article refusée');
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1},{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]')$$,
  '22023', null, 'Variante en double refusée');
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":0}]')$$, '22023', null, 'Quantité nulle refusée');
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000002',
  '[{"variant_id":"30000000-0000-0000-0000-000000000009","quantity":1}]',
  p_creation_version_id => '61000000-0000-4000-8000-000000000001')$$, '22023', null,
  'Création d''un autre article refusée');
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_id => '60000000-0000-4000-8000-000000000001', p_save => true)$$, '22023', null,
  'Devis enregistré seulement sur une version figée');

-- Devis enregistré : figé, daté (M5), privé --------------------------------------------------------
create temp table q on commit drop as
select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":12}]',
  p_creation_version_id => '61000000-0000-4000-8000-000000000001', p_save => true) as r;
select ok((select (r ->> 'quote_id') is not null and (r ->> 'expires_at')::timestamptz
  between now() + interval '47 hours' and now() + interval '49 hours' from q), 'Devis enregistré, valable 48 h (réglage M5)');
select throws_ok($$update public.price_quotes set total_fcfa = 1$$, '42501', null, 'Devis non modifiable');
select throws_ok($$delete from public.price_quotes$$, '42501', null, 'Devis non supprimable');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select is((select count(*)::int from public.price_quotes), 0, 'Un autre client ne voit pas le devis');
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]',
  p_creation_version_id => '61000000-0000-4000-8000-000000000001')$$, 'P0002', null,
  'La création d''un autre client est inaccessible');
reset role;

-- Quantité minimale (M3, réglage) --------------------------------------------------------------
update public.app_settings set value = '5' where key = 'orders.min_quantity';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":4}]')$$, '22023', null,
  'Sous la quantité minimale réglée : refus');
reset role;
update public.app_settings set value = '1' where key = 'orders.min_quantity';

-- Nouvelle grille : prix propre à l'article et minimum ; l'ancien devis reste reproductible ----------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$
  with d as (select public.create_pricing_draft(null, 'v2') as id)
  insert into public.pricing_rules (rule_set_id, kind, product_id, amount_fcfa, position)
  select id, 'base_price', '20000000-0000-0000-0000-000000000002', 1000, 0 from d$$,
  'Grille v2 : prix de base propre au mug');
select lives_ok($$select public.publish_pricing_rule_set(id) from public.pricing_rule_sets where version_no = 2$$,
  'Grille v2 publiée');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is(public.compute_quote('20000000-0000-0000-0000-000000000002',
  '[{"variant_id":"30000000-0000-0000-0000-000000000009","quantity":1}]') - 'rule_set' - 'variants' - 'zones' - 'setup' - 'product_id' - 'promo_savings_fcfa' - 'priced_at',
  '{"quantity":1,"unit_fcfa":1000,"total_fcfa":1000,"setup_fcfa":0,"articles_fcfa":1000,"discount_fcfa":0,"discount_percent":0,"minimum_adjustment_fcfa":0}'::jsonb,
  'Article de la boutique : son prix, sans minimum ni règle de la grille');
reset role;

select is((select private.quote_compute(p.rule_set_id, p.product_id, p.input -> 'lines', p.input -> 'document',
  p.input -> 'techniques') from public.price_quotes p), (select p.result from public.price_quotes p),
  'Devis recalculé avec sa grille (retirée) : même résultat');

select * from finish();
rollback;
