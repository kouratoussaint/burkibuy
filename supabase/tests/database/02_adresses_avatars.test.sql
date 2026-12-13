-- Adresse par défaut atomique et photos de profil (écrans validés le 13/12/2026).
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'alice@test.bf'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@test.bf'),
  ('00000000-0000-0000-0000-0000000000ca', 'caisse@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000ca'::uuid, id from public.roles where code = 'caissier';

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- Adresses
insert into public.addresses (id, user_id, label, city, district, sector, landmark)
values ('10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000000a', 'Maison', 'Ouagadougou', 'Tampouy', '21', 'Près du marché');
select ok((select is_default from public.addresses where id = '10000000-0000-0000-0000-000000000001'),
  'La première adresse devient automatiquement l''adresse par défaut');

insert into public.addresses (id, user_id, label, city)
values ('10000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-00000000000a', 'Bureau', 'Bobo-Dioulasso');
select ok(not (select is_default from public.addresses where id = '10000000-0000-0000-0000-000000000002'),
  'Les adresses suivantes ne sont pas par défaut');

select lives_ok($$select public.set_default_address('10000000-0000-0000-0000-000000000002')$$,
  'Changer l''adresse par défaut');
select is((select label from public.addresses where is_default), 'Bureau',
  'Une seule adresse par défaut après le changement');
select is((select count(*)::int from public.addresses where is_default), 1, 'Jamais deux adresses par défaut');

-- Bob ne peut pas agir sur les adresses d'Alice
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select throws_ok($$select public.set_default_address('10000000-0000-0000-0000-000000000001')$$,
  'P0002', null, 'Bob ne peut pas modifier l''adresse par défaut d''Alice');
reset role;
select is((select label from public.addresses where is_default and user_id = '00000000-0000-0000-0000-00000000000a'),
  'Bureau', 'L''adresse par défaut d''Alice est inchangée');

-- Photos de profil
select is((select public from storage.buckets where id = 'avatars'), false, 'Le bucket avatars est privé');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select lives_ok(
  $$insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-00000000000a/photo.jpg')$$,
  'Alice dépose sa photo dans son dossier');
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-00000000000b/photo.jpg')$$,
  '42501', null, 'Alice ne peut pas déposer dans le dossier de Bob');
select lives_ok(
  $$update public.profiles set avatar_path = '00000000-0000-0000-0000-00000000000a/photo.jpg'
    where id = '00000000-0000-0000-0000-00000000000a'$$,
  'Alice enregistre le chemin de sa photo');
select throws_ok(
  $$update public.profiles set avatar_path = '00000000-0000-0000-0000-00000000000b/photo.jpg'
    where id = '00000000-0000-0000-0000-00000000000a'$$,
  '23514', null, 'Le chemin de la photo doit être dans le dossier du client');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is((select count(*)::int from storage.objects where bucket_id = 'avatars'), 0, 'Bob ne voit pas la photo d''Alice');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000ca","role":"authenticated"}';
select is((select count(*)::int from storage.objects where bucket_id = 'avatars'), 1,
  'L''équipe (customers.read) peut afficher la photo d''un client');

-- Villes du Burkina Faso (paramètre public)
reset role;
set local role anon;
select is((select jsonb_array_length(value) from public.app_settings where key = 'address.cities'), 49,
  'Les 49 communes urbaines sont proposées, lisibles sans connexion');
select is((select value->>0 from public.app_settings where key = 'address.cities'), 'Ouagadougou',
  'Ouagadougou en tête de liste');

select * from finish();
rollback;
