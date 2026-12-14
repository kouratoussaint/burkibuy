-- Lot 4.4 : imports d'images (M14).
begin;
create extension if not exists pgtap with schema extensions;
select plan(21);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');

select results_eq($$select public, file_size_limit, allowed_mime_types from storage.buckets where id = 'user-uploads'$$,
  $$values (false, 15728640::bigint, array['image/jpeg', 'image/png', 'image/webp'])$$,
  'Bucket privé, 15 Mo, JPEG / PNG / WebP (M14)');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select lives_ok($$
  insert into storage.objects (bucket_id, name, metadata) values
    ('user-uploads', '00000000-0000-0000-0000-0000000000c1/50000000-0000-4000-8000-000000000001/original.jpg', '{"size": 2400000}'),
    ('user-uploads', '00000000-0000-0000-0000-0000000000c1/50000000-0000-4000-8000-000000000001/apercu.jpg', '{"size": 180000}'),
    ('user-uploads', '00000000-0000-0000-0000-0000000000c1/50000000-0000-4000-8000-000000000002/original.png', '{"size": 900000}')
$$, 'Dépôt dans son dossier <client>/<asset>/');
select throws_ok($$
  insert into storage.objects (bucket_id, name) values
    ('user-uploads', '00000000-0000-0000-0000-0000000000c2/50000000-0000-4000-8000-000000000009/original.jpg')
$$, '42501', null, 'Dépôt dans le dossier d''un autre client refusé');
select throws_ok($$
  insert into storage.objects (bucket_id, name) values ('user-uploads', '00000000-0000-0000-0000-0000000000c1/photo.jpg')
$$, '42501', null, 'Dépôt hors d''un dossier d''asset refusé');

select throws_ok($$select public.register_upload('50000000-0000-4000-8000-000000000001', 'image/jpeg', 'image/jpeg',
  3000, 2000, 2400000, repeat('a', 64), false)$$, '22023', 'Confirmez que vous détenez les droits sur cette image.',
  'Case des droits obligatoire');
select throws_ok($$select public.register_upload('50000000-0000-4000-8000-000000000001', 'image/gif', 'image/jpeg',
  3000, 2000, 2400000, repeat('a', 64), true)$$, '22023', null, 'GIF refusé');
select throws_ok($$select public.register_upload('50000000-0000-4000-8000-000000000001', 'image/jpeg', 'image/jpeg',
  3000, 299, 2400000, repeat('a', 64), true)$$, '22023', null, 'Moins de 300 px refusé');
select throws_ok($$select public.register_upload('50000000-0000-4000-8000-000000000001', 'image/jpeg', 'image/jpeg',
  8001, 2000, 2400000, repeat('a', 64), true)$$, '22023', null, 'Plus de 8 000 px refusé');
select throws_ok($$select public.register_upload('50000000-0000-4000-8000-000000000001', 'image/jpeg', 'image/jpeg',
  3000, 2000, 16000000, repeat('a', 64), true)$$, '22023', null, 'Plus de 15 Mo refusé');
select throws_ok($$select public.register_upload('50000000-0000-4000-8000-000000000001', 'image/jpeg', 'image/jpeg',
  3000, 2000, 2400001, repeat('a', 64), true)$$, '22023', null, 'Taille déclarée différente du fichier reçu');
select throws_ok($$select public.register_upload('50000000-0000-4000-8000-000000000002', 'image/png', 'image/png',
  1000, 1000, 900000, repeat('b', 64), true)$$, 'P0002', null, 'Copie allégée manquante');

select is((select path from public.register_upload('50000000-0000-4000-8000-000000000001', 'image/jpeg', 'image/jpeg',
  3000, 2000, 2400000, repeat('a', 64), true)),
  '00000000-0000-0000-0000-0000000000c1/50000000-0000-4000-8000-000000000001/original.jpg', 'Import enregistré');
select throws_ok($$select public.register_upload('50000000-0000-4000-8000-000000000001', 'image/jpeg', 'image/jpeg',
  3000, 2000, 2400000, repeat('a', 64), true)$$, '23505', null, 'Un import ne s''enregistre qu''une fois');
select throws_ok($$insert into public.assets (id, owner_id, path, preview_path, mime, preview_mime, width_px, height_px,
  bytes, sha256, rights_confirmed_at) values ('50000000-0000-4000-8000-000000000004', '00000000-0000-0000-0000-0000000000c2',
  '00000000-0000-0000-0000-0000000000c2/50000000-0000-4000-8000-000000000004/original.png',
  '00000000-0000-0000-0000-0000000000c2/50000000-0000-4000-8000-000000000004/apercu.png', 'image/png', 'image/png',
  400, 400, 1, repeat('c', 64), now())$$, '42501', null, 'Enregistrement au nom d''un autre client refusé');
select throws_ok($$update public.assets set width_px = 10$$, '42501', null, 'Un import enregistré ne se modifie pas');
select throws_ok($$insert into public.assets (id, path, preview_path, mime, preview_mime, width_px, height_px, bytes, sha256,
  rights_confirmed_at) values ('50000000-0000-4000-8000-000000000003', 'x', 'y', 'image/png', 'image/png', 400, 400, 1,
  repeat('c', 64), now())$$, '42501', null, 'Enregistrement sans fichiers déposés refusé, même en direct');
-- Comme l'API Storage : la suppression directe n'est permise qu'avec ce réglage (pile Supabase réelle) ;
-- les règles RLS s'appliquent toujours.
select set_config('storage.allow_delete_query', 'true', true);
select is_empty($$delete from storage.objects
  where name like '00000000-0000-0000-0000-0000000000c1/50000000-0000-4000-8000-000000000001/%' returning name$$,
  'L''original d''un import enregistré ne se supprime pas');
select isnt_empty($$delete from storage.objects
  where name like '00000000-0000-0000-0000-0000000000c1/50000000-0000-4000-8000-000000000002/%' returning name$$,
  'Un import abandonné peut être nettoyé');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select is((select count(*)::int from public.assets), 0, 'Issa ne voit pas les imports d''Awa');
select is((select count(*)::int from storage.objects where bucket_id = 'user-uploads'), 0,
  'Issa ne voit pas les fichiers d''Awa');
reset role;

select ok(exists (select 1 from private.audit_logs where entity = 'public.assets'), 'Import journalisé');

select * from finish();
rollback;
