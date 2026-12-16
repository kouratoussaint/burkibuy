-- Identité « Nom Prénom » partout ; identité en une partie acceptée.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public', 'private')
             and p.prosrc ~ 'concat_ws\(''\s*''\s*,\s*([a-z_]+\.)?first_name\s*,\s*([a-z_]+\.)?last_name\s*\)'),
  0, 'plus aucune fonction n''assemble « prénom nom »');

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000008a1', 'np1@test.bf'),
  ('00000000-0000-0000-0000-0000000008a2', 'np2@test.bf');
update public.profiles set first_name = 'Awa', last_name = 'Zongo' where id = '00000000-0000-0000-0000-0000000008a1';
select is(private.person_name('00000000-0000-0000-0000-0000000008a1'), 'Zongo Awa', 'nom puis prénom');

update public.profiles set last_name = 'Kaboré', first_name = null, whatsapp_e164 = '+22670000002'
  where id = '00000000-0000-0000-0000-0000000008a2';
select isnt((select profile_completed_at from public.profiles where id = '00000000-0000-0000-0000-0000000008a2'), null,
  'identité en une partie + WhatsApp : profil complet');
select is(private.person_name('00000000-0000-0000-0000-0000000008a2'), 'Kaboré', 'identité en une partie affichée');

update public.profiles set last_name = null where id = '00000000-0000-0000-0000-0000000008a2';
select is((select profile_completed_at from public.profiles where id = '00000000-0000-0000-0000-0000000008a2'), null,
  'sans aucune identité : profil incomplet');

select * from finish();
rollback;
