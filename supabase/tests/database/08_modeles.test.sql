-- Lot 4.6 : modèles prédéfinis versionnés, collections, D12, éléments figés.
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'cliente@test.bf'),
  ('00000000-0000-0000-0000-0000000000d1', 'designer@test.bf'),
  ('00000000-0000-0000-0000-0000000000d2', 'concepteur@test.bf');
insert into public.roles (id, code, name, description, is_system)
values ('70000000-0000-4000-8000-000000000001', 'concepteur_test', 'Concepteur', 'Modèles sans publication', false);
insert into public.role_permissions (role_id, permission_code)
values ('70000000-0000-4000-8000-000000000001', 'templates.manage');
insert into public.user_roles (user_id, role_id)
select u, r.id from (values
  ('00000000-0000-0000-0000-0000000000d1'::uuid, 'designer'),
  ('00000000-0000-0000-0000-0000000000d2'::uuid, 'concepteur_test')
) as x(u, code) join public.roles r on r.code = x.code;

insert into public.products (id, slug, name, status) values
  ('20000000-0000-0000-0000-000000000001', 't-shirt', 'T-shirt', 'published');
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TS-L', 'L');
insert into public.personalization_zones (id, product_id, code, name, face, width_mm, height_mm, status) values
  ('40000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'poitrine', 'Poitrine', 'front', 280, 360, 'active');

-- Document : un texte figé (drapeau) et un texte modifiable (prénom). Annulé avec la transaction.
create function public.test_tpl_doc(p_variant text, p_name text default 'Prénom', p_flag text default 'BF')
returns jsonb language sql as $$
  select jsonb_build_object('schema_version', 1, 'product_id', '20000000-0000-0000-0000-000000000001',
    'variant_id', p_variant, 'zones', jsonb_build_array(jsonb_build_object(
      'zone_id', '40000000-0000-0000-0000-000000000001', 'zone_code', 'poitrine', 'width_mm', 280, 'height_mm', 360,
      'safe_margin_mm', 0, 'elements', jsonb_build_array(
        jsonb_build_object('id', 'flag', 'type', 'text', 'text', p_flag, 'editable', false, 'locked', false,
          'visible', true, 'box', jsonb_build_object('x', 0.5, 'y', 0.3, 'w', 0.4, 'h', 0.1, 'rotation', 0)),
        jsonb_build_object('id', 'name', 'type', 'text', 'text', p_name, 'editable', true, 'locked', false,
          'visible', true, 'box', jsonb_build_object('x', 0.5, 'y', 0.6, 'w', 0.4, 'h', 0.1, 'rotation', 0))))))
$$;
grant execute on function public.test_tpl_doc(text, text, text) to authenticated;

-- Équipe : collection et modèle -----------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d2","role":"authenticated"}';
select lives_ok($$insert into public.template_collections (id, name, status) values
  ('80000000-0000-4000-8000-000000000001', 'Africa Style', 'published')$$, 'Collection créée (templates.manage)');
select lives_ok($$insert into public.templates (id, collection_id, product_id, code, name, draft_document) values
  ('90000000-0000-4000-8000-000000000001', '80000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
   'drapeau-prenom', 'Drapeau et prénom', public.test_tpl_doc('30000000-0000-0000-0000-000000000001'))$$,
  'Modèle créé en brouillon');
select throws_ok($$select public.publish_template('90000000-0000-4000-8000-000000000001')$$, '42501', null,
  'Publier demande templates.publish');
select throws_ok($$update public.templates set status = 'published' where id = '90000000-0000-4000-8000-000000000001'$$,
  '22023', 'Publiez d''abord une version du modèle.', 'Statut « publié » impossible sans version');
select throws_ok($$update public.templates set current_version_id = null$$, '42501', null,
  'La version courante ne se pose que par publication');
reset role;

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select count(*)::int from public.templates), 0, 'Brouillon invisible du public');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select is((public.publish_template('90000000-0000-4000-8000-000000000001') ->> 'version_no'), '1', 'Version 1 publiée');
select is((select status::text from public.templates where id = '90000000-0000-4000-8000-000000000001'), 'published',
  'Modèle publié');
select throws_ok($$update public.template_versions set document = '{}'$$, '42501', null,
  'Version publiée non modifiable');
select lives_ok($$update public.templates set draft_document = public.test_tpl_doc('30000000-0000-0000-0000-000000000001', 'Prénom', 'BF 2')
  where id = '90000000-0000-4000-8000-000000000001'$$, 'Le brouillon continue après publication');
reset role;

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select count(*)::int from public.templates), 1, 'Modèle publié visible du public');
select is((select (document -> 'zones' -> 0 -> 'elements' -> 0 ->> 'text') from public.template_versions),
  'BF', 'Le public voit la version publiée, pas le brouillon');
reset role;

-- Cliente : création depuis le modèle ------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is(public.save_creation('60000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000002', 'Pour Awa', public.test_tpl_doc('30000000-0000-0000-0000-000000000002', 'Awa'),
  0, false, (select current_version_id from public.templates where id = '90000000-0000-4000-8000-000000000001')) ->> 'status',
  'saved', 'Création issue du modèle, prénom modifié, autre variante');
select isnt((select template_version_id from public.creations where id = '60000000-0000-4000-8000-000000000001'), null,
  'La création garde sa version de modèle');
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000002', 'Pour Awa', public.test_tpl_doc('30000000-0000-0000-0000-000000000002', 'Awa', 'XX'), 1)$$,
  '22023', 'Les éléments figés du modèle ne peuvent pas être modifiés.', 'Élément figé modifié : refusé');
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000002', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000002', 'Sans drapeau',
  public.test_tpl_doc('30000000-0000-0000-0000-000000000002', 'Awa') #- '{zones,0,elements,0}', 0, false,
  (select current_version_id from public.templates where id = '90000000-0000-4000-8000-000000000001'))$$,
  '22023', 'Les éléments figés du modèle ne peuvent pas être modifiés.', 'Élément figé supprimé : refusé');
reset role;

-- Nouvelle version : les créations existantes ne changent pas.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select is((public.publish_template('90000000-0000-4000-8000-000000000001') ->> 'version_no'), '2', 'Version 2 publiée');
reset role;
select is((select document -> 'zones' -> 0 -> 'elements' -> 0 ->> 'text' from public.creations
  where id = '60000000-0000-4000-8000-000000000001'), 'BF', 'La création existante garde son document');
select is((select tv.version_no from public.creations c join public.template_versions tv on tv.id = c.template_version_id
  where c.id = '60000000-0000-4000-8000-000000000001'), 1, '… et sa version 1 du modèle');

-- D12 : modèle non personnalisable : « Commander » seul, pas de création.
update public.templates set customizable = false where id = '90000000-0000-4000-8000-000000000001';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000003', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'Non perso', public.test_tpl_doc('30000000-0000-0000-0000-000000000001'), 0, false,
  (select current_version_id from public.templates where id = '90000000-0000-4000-8000-000000000001'))$$,
  '22023', 'Modèle indisponible ou non personnalisable.', 'D12 : modèle non personnalisable, pas de création');
select throws_ok($$insert into public.template_collections (name) values ('Pirate')$$, '42501', null,
  'Une cliente ne crée pas de collection');
reset role;

-- Collection retirée : ses modèles disparaissent du public.
update public.template_collections set status = 'archived';
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select count(*)::int from public.templates), 0, 'Collection archivée : modèles masqués');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select is_empty($$delete from public.templates returning id$$, 'Un modèle déjà publié ne se supprime pas (archivage)');
reset role;
select ok(exists (select 1 from private.audit_logs where entity = 'public.template_versions'), 'Publication journalisée');

select * from finish();
rollback;
