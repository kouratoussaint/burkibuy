-- Lot 4.5 : créations (brouillons synchronisés, versions immuables).
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.products (id, slug, name, status) values
  ('20000000-0000-0000-0000-000000000001', 't-shirt', 'T-shirt', 'published'),
  ('20000000-0000-0000-0000-000000000002', 'polo', 'Polo', 'draft');
insert into public.product_variants (id, product_id, sku) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M'),
  ('30000000-0000-0000-0000-000000000009', '20000000-0000-0000-0000-000000000002', 'PO-M');
insert into public.personalization_zones (id, product_id, code, name, face, width_mm, height_mm, status) values
  ('40000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'poitrine', 'Poitrine', 'front', 280, 360, 'active'),
  ('40000000-0000-0000-0000-000000000009', '20000000-0000-0000-0000-000000000002', 'poitrine', 'Poitrine', 'front', 100, 100, 'active');
insert into public.assets (id, owner_id, path, preview_path, mime, preview_mime, width_px, height_px, bytes, sha256, rights_confirmed_at) values
  ('50000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1',
   '00000000-0000-0000-0000-0000000000c1/50000000-0000-4000-8000-000000000001/original.png',
   '00000000-0000-0000-0000-0000000000c1/50000000-0000-4000-8000-000000000001/apercu.png',
   'image/png', 'image/png', 1000, 1000, 1000, repeat('a', 64), now()),
  ('50000000-0000-4000-8000-000000000002', '00000000-0000-0000-0000-0000000000c2',
   '00000000-0000-0000-0000-0000000000c2/50000000-0000-4000-8000-000000000002/original.png',
   '00000000-0000-0000-0000-0000000000c2/50000000-0000-4000-8000-000000000002/apercu.png',
   'image/png', 'image/png', 1000, 1000, 1000, repeat('b', 64), now());

-- Document de création minimal (contrat v1). Fonctions d'aide annulées avec la transaction.
create function public.test_doc(p_product text, p_variant text, p_zone text, p_elements jsonb default '[]')
returns jsonb language sql as $$
  select jsonb_build_object('schema_version', 1, 'product_id', p_product, 'variant_id', p_variant,
    'zones', jsonb_build_array(jsonb_build_object('zone_id', p_zone, 'zone_code', 'poitrine',
      'width_mm', 280, 'height_mm', 360, 'safe_margin_mm', 0, 'elements', p_elements)))
$$;
create function public.test_image(p_asset text) returns jsonb language sql as $$
  select jsonb_build_object('id', 'image-1', 'type', 'image', 'asset_id', p_asset,
    'box', jsonb_build_object('x', 0.5, 'y', 0.5, 'w', 0.4, 'h', 0.4, 'rotation', 0))
$$;
grant execute on function public.test_doc(text, text, text, jsonb), public.test_image(text) to authenticated;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';

select is(public.save_creation('60000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'T-shirt BF',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001'),
  0) ->> 'revision', '1', 'Premier envoi : brouillon créé en révision 1');
select is(public.save_creation('60000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'T-shirt BF',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001',
    jsonb_build_array(public.test_image('50000000-0000-4000-8000-000000000001'))),
  1) ->> 'revision', '2', 'Sauvegarde sur la bonne révision : révision 2, image de la cliente acceptée');

select is(public.save_creation('60000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'Autre téléphone',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001'),
  1) ->> 'status', 'conflict', 'Révision dépassée : conflit, rien n''est écrasé');
select is((select title from public.creations where id = '60000000-0000-4000-8000-000000000001'), 'T-shirt BF',
  'Le brouillon du serveur est intact après un conflit');

select is(public.save_creation('60000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'T-shirt BF',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001'),
  2, true) ->> 'version_no', '1', '« Enregistrer » : version 1');
select is(public.save_creation('60000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'T-shirt BF',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001'),
  3, true) ->> 'version_no', '2', 'Puis version 2');
select is((select v.version_no from public.creations c join public.creation_versions v on v.id = c.current_version_id
  where c.id = '60000000-0000-4000-8000-000000000001'), 2, 'Dernière version enregistrée référencée');
select throws_ok($$update public.creation_versions set document = '{}'$$, '42501', null,
  'Versions non modifiables par le client');
reset role;
select throws_ok($$update public.creation_versions set document = '{}'$$, '42501', 'Une version enregistrée ne se modifie pas.',
  'Versions immuables, même pour l''administrateur de la base');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000002', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'Image volée',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001',
    jsonb_build_array(public.test_image('50000000-0000-4000-8000-000000000002'))), 0)$$,
  '22023', 'Image introuvable parmi vos imports.', 'Image importée par un autre client refusée');
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000002', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'Zone d''un autre produit',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000009'), 0)$$,
  '22023', 'Zone inconnue pour ce produit.', 'Zone d''un autre produit refusée');
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000002', '20000000-0000-0000-0000-000000000002',
  '30000000-0000-0000-0000-000000000009', 'Produit brouillon',
  public.test_doc('20000000-0000-0000-0000-000000000002', '30000000-0000-0000-0000-000000000009', '40000000-0000-0000-0000-000000000009'), 0)$$,
  '22023', 'Produit indisponible.', 'Nouvelle création sur un produit non publié refusée');
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000002', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'Autre produit dans le document',
  public.test_doc('20000000-0000-0000-0000-000000000002', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001'), 0)$$,
  '22023', 'Le document ne correspond pas au produit.', 'Document incohérent avec le produit refusé');
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000002', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'Version future',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001')
    || '{"schema_version": 2}', 0)$$,
  '22023', 'Version de document non prise en charge.', 'Version de document inconnue refusée');
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000002', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', '   ',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001'), 0)$$,
  '22023', null, 'Titre vide refusé');
select throws_ok($$insert into public.creations (id, product_id, variant_id, title, document, schema_version)
  values ('60000000-0000-4000-8000-000000000003', '20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001',
  'Direct', '{}', 1)$$, '42501', null, 'Écriture directe refusée (save_creation uniquement)');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select is((select count(*)::int from public.creations), 0, 'Issa ne voit pas les créations d''Awa');
select is((select count(*)::int from public.creation_versions), 0, 'ni leurs versions');
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'Piratage',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001'), 4)$$,
  'P0002', 'Création introuvable.', 'Issa ne peut pas écrire dans la création d''Awa');
select is_empty($$delete from public.creations returning id$$, 'Issa ne peut pas la supprimer');
reset role;

-- Décision du 14/12/2026 : l'admin peut supprimer le produit ; la création est conservée, « article retiré ».
update public.products set status = 'draft' where id = '20000000-0000-0000-0000-000000000001';
select lives_ok($$delete from public.products where id = '20000000-0000-0000-0000-000000000001'$$,
  'Produit avec des créations de clients supprimable');
select ok((select private.creation_withdrawn(c) from public.creations c where id = '60000000-0000-4000-8000-000000000001'),
  'Création conservée, article retiré');
select is((select count(*)::int from public.creation_versions where creation_id = '60000000-0000-4000-8000-000000000001'), 2,
  'Versions conservées');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.save_creation('60000000-0000-4000-8000-000000000001', '20000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001', 'T-shirt BF',
  public.test_doc('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001'), 3)$$,
  '22023', 'Cet article a été retiré du catalogue : la création ne peut plus être modifiée.',
  'Création d''un article retiré : plus modifiable');
select isnt_empty($$delete from public.creations where id = '60000000-0000-4000-8000-000000000001' returning id$$,
  'Awa supprime sa création');
reset role;
select is((select count(*)::int from public.creation_versions), 0, 'Ses versions partent avec elle');

select * from finish();
rollback;
