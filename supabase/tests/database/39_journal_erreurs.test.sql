-- Lot 10.9 : journal des erreurs de l'application.
begin;
create extension if not exists pgtap with schema extensions;
select plan(4);
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.report_app_error('Null check operator', '#0 main', '1.0.0+42', 'android');
select public.report_app_error(repeat('x', 5000));
select throws_ok($$select public.recent_app_errors()$$, '42501', NULL, 'Client : journal illisible');
select throws_ok($$select * from private.app_errors$$, '42501', NULL, 'Table privée');
reset role;
select is((select max(char_length(message)) from private.app_errors), 1000, 'Message tronqué');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(jsonb_array_length(public.recent_app_errors()), 2, 'Équipe : erreurs regroupées');
reset role;
select * from finish();
rollback;
