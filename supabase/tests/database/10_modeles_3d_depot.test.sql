-- Lot 5.5 : dépôt d'un vrai modèle 3D (GLB) par l'admin.
begin;
create extension if not exists pgtap with schema extensions;
select plan(15);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'cliente@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', r.id from public.roles r where r.code = 'manager';
insert into public.products (id, slug, name, status) values
  ('20000000-0000-0000-0000-000000000001', 'tee-shirt', 'Tee-shirt', 'published'),
  ('20000000-0000-0000-0000-000000000002', 'mug', 'Mug', 'published');

-- Client : aucun dépôt ------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$insert into storage.objects (bucket_id, name) values
  ('models-3d', '20000000-0000-0000-0000-000000000001/a0000000-0000-4000-8000-000000000001.glb')$$,
  '42501', null, 'Un client ne dépose pas de modèle');
reset role;

-- Manager (zones.manage) --------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$insert into storage.objects (bucket_id, name) values
  ('models-3d', '20000000-0000-0000-0000-000000000001/a0000000-0000-4000-8000-000000000001.glb')$$,
  'Dépôt dans le dossier du produit');
select throws_ok($$insert into storage.objects (bucket_id, name) values
  ('models-3d', '20000000-0000-0000-0000-000000000001/modele.obj')$$, '42501', null, 'Fichier .glb nommé par uuid seulement');
select throws_ok($$insert into storage.objects (bucket_id, name) values
  ('models-3d', '20000000-0000-0000-0000-0000000000ff/a0000000-0000-4000-8000-000000000002.glb')$$, '42501', null,
  'Dossier d''un produit existant seulement');

select throws_ok($$insert into public.product_3d_models (product_id, model_key, storage_path, file_name, file_size) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt',
   '20000000-0000-0000-0000-000000000001/a0000000-0000-4000-8000-0000000000ee.glb', 'tshirt.glb', 1000)$$,
  '22023', 'Fichier du modèle 3D introuvable : déposez-le d''abord.', 'Le fichier doit exister dans le bucket');
select throws_ok($$insert into public.product_3d_models (product_id, model_key, storage_path, file_name, file_size) values
  ('20000000-0000-0000-0000-000000000002', 'mug',
   '20000000-0000-0000-0000-000000000001/a0000000-0000-4000-8000-000000000001.glb', 'tshirt.glb', 1000)$$,
  '23514', null, 'Le fichier d''un autre produit est refusé');
select throws_ok($$insert into public.product_3d_models (product_id, model_key, storage_path, file_name, file_size, layout) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt',
   '20000000-0000-0000-0000-000000000001/a0000000-0000-4000-8000-000000000001.glb', 'tshirt.glb', 1000,
   '{"default_face":"front","faces":{"front":{"uv":[0,0,1.5,1],"mm":[500,700],"center":[0.5,0.4]}}}')$$,
  '23514', null, 'Disposition des faces invalide refusée (uv hors 0..1)');
select lives_ok($$insert into public.product_3d_models (product_id, model_key, storage_path, file_name, file_size, layout) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt',
   '20000000-0000-0000-0000-000000000001/a0000000-0000-4000-8000-000000000001.glb', 'tshirt-atelier.glb', 834512,
   '{"default_face":"front","texture":[2048,1024],"faces":{"front":{"uv":[0,0,0.5,1],"mm":[520,700],"center":[0.5,0.35]},"back":{"uv":[0.5,0,1,1],"mm":[520,700],"center":[0.5,0.3]}}}')
  on conflict (product_id) do update set product_id = excluded.product_id, model_key = excluded.model_key,
    storage_path = excluded.storage_path, file_name = excluded.file_name, file_size = excluded.file_size,
    layout = excluded.layout$$,
  'Modèle de l''atelier associé (upsert PostgREST, disposition décrite par le fichier)');
select lives_ok($$update public.product_3d_models set credit =
  '{"title":"T Shirt","author":"funlab117 (https://sketchfab.com/funlab117)","license":"CC-BY-4.0"}'$$,
  'Crédit du fichier enregistré');
select throws_ok($$update public.product_3d_models set credit = '{"auteur":"x"}'$$, '23514', null,
  'Crédit : champs connus seulement');
select throws_ok($$update public.product_3d_models set file_name = null$$, '23514', null,
  'Nom et taille vont avec le fichier');
select lives_ok($$insert into public.product_3d_models (product_id, model_key, storage_path, file_name, file_size, layout, credit) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', null, null, null, null, null)
  on conflict (product_id) do update set product_id = excluded.product_id, model_key = excluded.model_key,
    storage_path = excluded.storage_path, file_name = excluded.file_name, file_size = excluded.file_size,
    layout = excluded.layout, credit = excluded.credit$$,
  'Retour au modèle provisoire');
-- Comme l'API Storage : suppression directe permise avec ce réglage (pile Supabase réelle) ; RLS toujours appliquée.
select set_config('storage.allow_delete_query', 'true', true);
select lives_ok($$delete from storage.objects
  where bucket_id = 'models-3d' and name = '20000000-0000-0000-0000-000000000001/a0000000-0000-4000-8000-000000000001.glb'$$,
  'Ancien fichier supprimé');
reset role;

-- Lecture publique ----------------------------------------------------------------------
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select storage_path from public.product_3d_models where product_id = '20000000-0000-0000-0000-000000000001'),
  null, 'Visiteur : modèle provisoire après retour');
select ok(not private.valid_model_layout('{"default_face":"back","faces":{"front":{"uv":[0,0,1,1],"mm":[1,1],"center":[0.5,0.5]}}}'),
  'Face principale absente de la disposition : refusée');
reset role;

select * from finish();
rollback;
