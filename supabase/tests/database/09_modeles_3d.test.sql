-- Lot 5.4 : modèle 3D (provisoire) associé à un produit.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000d1', 'designer@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'cliente@test.bf');
insert into public.user_roles (user_id, role_id)
select u, r.id from (values
  ('00000000-0000-0000-0000-0000000000a1'::uuid, 'manager'),
  ('00000000-0000-0000-0000-0000000000d1'::uuid, 'designer')
) as x(u, code) join public.roles r on r.code = x.code;

insert into public.products (id, slug, name, status) values
  ('20000000-0000-0000-0000-000000000001', 'mug-blanc', 'Mug blanc', 'published'),
  ('20000000-0000-0000-0000-000000000002', 'gourde-brouillon', 'Gourde', 'draft');

-- Équipe sans zones.manage (designer) ----------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select throws_ok($$insert into public.product_3d_models (product_id, model_key)
  values ('20000000-0000-0000-0000-000000000001', 'mug')$$, '42501', null, 'Associer un modèle demande zones.manage');
reset role;

-- Client ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$insert into public.product_3d_models (product_id, model_key)
  values ('20000000-0000-0000-0000-000000000001', 'mug')$$, '42501', null, 'Un client ne peut pas associer de modèle');
reset role;

-- Manager (zones.manage) -------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$insert into public.product_3d_models (product_id, model_key) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt'),
  ('20000000-0000-0000-0000-000000000002', 'gourde')$$, 'Modèles associés (zones.manage)');
select throws_ok($$insert into public.product_3d_models (product_id, model_key)
  values ('20000000-0000-0000-0000-000000000001', 'chapeau')$$, '23514', null, 'Seuls les modèles embarqués sont acceptés');
select throws_ok($$insert into public.product_3d_models (product_id, model_key, updated_by)
  values ('20000000-0000-0000-0000-000000000001', 'mug', '00000000-0000-0000-0000-0000000000c1')$$, '42501', null,
  'L''auteur ne se choisit pas');
-- Requête exacte d'un upsert PostgREST (supabase-js .upsert) : le SET reprend toutes les colonnes envoyées.
select lives_ok($$insert into public.product_3d_models (product_id, model_key)
  values ('20000000-0000-0000-0000-000000000001', 'mug')
  on conflict (product_id) do update set product_id = excluded.product_id, model_key = excluded.model_key$$,
  'Changement de modèle (upsert PostgREST)');
select lives_ok($$insert into public.product_3d_models (product_id, model_key)
  values ('20000000-0000-0000-0000-000000000001', 'mug')
  on conflict (product_id) do update set product_id = excluded.product_id, model_key = excluded.model_key$$,
  'Upsert répété (même modèle)');
select is((select model_key from public.product_3d_models where product_id = '20000000-0000-0000-0000-000000000001'),
  'mug', 'Le nouveau modèle est enregistré');
select is((select updated_by from public.product_3d_models where product_id = '20000000-0000-0000-0000-000000000001'),
  '00000000-0000-0000-0000-0000000000a1'::uuid, 'Auteur posé par le serveur');
select throws_ok($$update public.product_3d_models set updated_by = null$$, '42501', null,
  'Auteur non modifiable directement');
reset role;

-- Lecture publique : produit publié seulement ------------------------------------------
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select array_agg(model_key) from public.product_3d_models), array['mug'],
  'Visiteur : modèle du produit publié seulement (pas du brouillon)');
reset role;

-- Suppression ------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$delete from public.product_3d_models where product_id = '20000000-0000-0000-0000-000000000001'$$,
  'Retour à l''aperçu 2D (association supprimée)');
reset role;

delete from public.products where id = '20000000-0000-0000-0000-000000000002';
select is((select count(*)::int from public.product_3d_models), 0, 'Suppression du produit : association supprimée');
select ok((select count(*) from private.audit_logs where entity = 'public.product_3d_models') >= 4,
  'Associations journalisées');

select * from finish();
rollback;
