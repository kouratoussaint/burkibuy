-- Un e-mail mis en file réveille l'expéditeur par net.http_post, avec le secret interne.
begin;
create extension if not exists pgtap with schema extensions;
select plan(6);
-- Même signature que pg_net, absent de la base de test.
create schema if not exists net;
create table public.t_appels (url text, headers jsonb);
create or replace function net.http_post(url text, body jsonb default '{}', params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds integer default 5000)
returns bigint language plpgsql security definer set search_path = '' as $$
begin
  if url like '%panne%' then raise exception 'panne'; end if;
  insert into public.t_appels values (url, headers);
  return 1;
end $$;
insert into private.security_secrets (name, value) values ('wake', 'secret-essai') on conflict (name) do update set value = excluded.value;
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.app_settings set value = '"https://exemple.test/admin-mailer"' where key = 'admin_email.sender_url';
update public.app_settings set value = '["equipe@test.bf"]' where key = 'admin_email.recipients';
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true);
set local role authenticated;
select lives_ok('select public.admin_email_test()', 'E-mail de test demandé depuis la console');
reset role;
select is((select count(*)::int from public.t_appels), 1, 'L''expéditeur est appelé une fois');
select is((select url from public.t_appels), 'https://exemple.test/admin-mailer', 'À la bonne adresse');
select is((select headers ->> 'x-mm-wake' from public.t_appels), 'secret-essai', 'Avec le secret interne');
update public.app_settings set value = '"https://exemple.test/panne"' where key = 'admin_email.sender_url';
set local role authenticated;
select lives_ok('select public.admin_email_test()', 'Expéditeur en panne : l''action continue');
reset role;
select is((select count(*)::int from private.admin_email_outbox where status = 'pending'), 2, 'Les e-mails restent en file');
select * from finish();
rollback;
