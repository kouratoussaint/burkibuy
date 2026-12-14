-- Lot 4.2 : zones de personnalisation.
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'cliente@test.bf'),
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'production@test.bf');
insert into public.user_roles (user_id, role_id)
select u, r.id from (values
  ('00000000-0000-0000-0000-0000000000a1'::uuid, 'manager'),
  ('00000000-0000-0000-0000-0000000000b1'::uuid, 'production')
) as x(u, code) join public.roles r on r.code = x.code;

insert into public.products (id, slug, name, status) values
  ('20000000-0000-0000-0000-000000000001', 't-shirt', 'T-shirt', 'published'),
  ('20000000-0000-0000-0000-000000000002', 'polo', 'Polo', 'draft');
insert into public.product_variants (id, product_id, sku) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M'),
  ('30000000-0000-0000-0000-000000000009', '20000000-0000-0000-0000-000000000002', 'PO-M');

select is((select array_agg(code order by position) from public.techniques),
  array['sublimation', 'dtf', 'screen_print', 'flex'], 'Les 4 techniques du dossier sont présentes');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$
  insert into public.personalization_zones (id, product_id, code, name, face, width_mm, height_mm, safe_margin_mm, status) values
    ('40000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'poitrine-centre', 'Poitrine (centrale)', 'front', 280, 360, 10, 'active'),
    ('40000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'dos', 'Dos (complet)', 'back', 300, 400, 10, 'draft'),
    ('40000000-0000-0000-0000-000000000003', '20000000-0000-0000-0000-000000000002', 'poitrine-gauche', 'Poitrine (gauche)', 'front', 100, 100, 5, 'active')
$$, 'zones.manage crée des zones (dimensions saisies par l''atelier)');
select lives_ok($$select public.set_zone_techniques('40000000-0000-0000-0000-000000000001', array['sublimation', 'dtf'])$$,
  'Techniques de la zone');
select is((select count(*)::int from public.zone_techniques where zone_id = '40000000-0000-0000-0000-000000000001'), 2,
  'Deux techniques enregistrées');
select lives_ok($$select public.set_zone_techniques('40000000-0000-0000-0000-000000000001', array['dtf'])$$,
  'Remplacement de la liste des techniques');
select results_eq($$select technique_code from public.zone_techniques where zone_id = '40000000-0000-0000-0000-000000000001'$$,
  $$values ('dtf')$$, 'La liste est remplacée, pas complétée');
select throws_ok($$select public.set_zone_techniques('40000000-0000-0000-0000-000000000001', array['laser'])$$, '22023', null,
  'Technique inconnue refusée');

select is((select version from public.personalization_zones where code = 'poitrine-centre'), 1, 'Version 1 à la création');
update public.personalization_zones set name = 'Poitrine centre' where code = 'poitrine-centre';
select is((select version from public.personalization_zones where code = 'poitrine-centre'), 1, 'Renommer ne change pas la version');
update public.personalization_zones set width_mm = 270 where code = 'poitrine-centre';
select is((select version from public.personalization_zones where code = 'poitrine-centre'), 2,
  'Changer une dimension incrémente la version');

select throws_ok($$
  insert into public.personalization_zones (product_id, code, name, width_mm, height_mm, safe_margin_mm)
  values ('20000000-0000-0000-0000-000000000001', 'trop-petite', 'Trop petite', 20, 20, 10)
$$, '23514', null, 'La marge de sécurité doit laisser une surface imprimable');
select throws_ok($$
  insert into public.personalization_zones (product_id, variant_id, code, name, width_mm, height_mm)
  values ('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000009', 'x', 'X', 10, 10)
$$, '23503', null, 'Une zone de variante appartient au même produit');
select throws_ok($$
  insert into public.personalization_zones (product_id, code, name, width_mm, height_mm, allowed_element_types)
  values ('20000000-0000-0000-0000-000000000001', 'y', 'Y', 10, 10, array['video'])
$$, '23514', null, 'Types d''éléments limités à texte, image, forme');
select is_empty($$delete from public.personalization_zones where code = 'poitrine-centre' returning id$$,
  'Une zone active ne se supprime pas (elle s''archive)');
reset role;

-- Visiteur / cliente : zones actives des produits publiés uniquement
set local role anon;
select results_eq($$select code from public.personalization_zones$$, $$values ('poitrine-centre')$$,
  'Public : ni brouillon, ni zone d''un produit non publié');
select is((select count(*)::int from public.zone_techniques), 1, 'Public : techniques des zones visibles');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$
  insert into public.personalization_zones (product_id, code, name, width_mm, height_mm)
  values ('20000000-0000-0000-0000-000000000001', 'pirate', 'Pirate', 10, 10)
$$, '42501', null, 'Cliente : aucune écriture');
reset role;

select ok((select count(*) from private.audit_logs where entity = 'public.personalization_zones') >= 4,
  'Créations et modifications de zones journalisées');

select * from finish();
rollback;
