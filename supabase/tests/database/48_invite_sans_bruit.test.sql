-- Session invitée : pas de « Nouveau client » ; notification quand elle devient un vrai compte.
begin;
create extension if not exists pgtap with schema extensions;
select plan(3);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000009a1', 'gerant9@test.bf');
insert into public.user_roles (user_id, role_id)
  select '00000000-0000-0000-0000-0000000009a1', id from public.roles where code = 'manager';
delete from public.notifications where user_id = '00000000-0000-0000-0000-0000000009a1';

insert into auth.users (id, email, is_anonymous) values ('00000000-0000-0000-0000-0000000009b1', null, true);
select is((select count(*)::int from public.notifications
           where user_id = '00000000-0000-0000-0000-0000000009a1' and template_code = 'team.customer.created'), 0,
  'session invitée : pas de notification « Nouveau client »');

update auth.users set is_anonymous = false, email = 'invite9@test.bf' where id = '00000000-0000-0000-0000-0000000009b1';
select is((select count(*)::int from public.notifications
           where user_id = '00000000-0000-0000-0000-0000000009a1' and template_code = 'team.customer.created'), 1,
  'session invitée devenue compte : l''équipe est prévenue');

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000009c1', 'direct9@test.bf');
select is((select count(*)::int from public.notifications
           where user_id = '00000000-0000-0000-0000-0000000009a1' and template_code = 'team.customer.created'), 2,
  'inscription directe : l''équipe est prévenue');

select * from finish();
rollback;
