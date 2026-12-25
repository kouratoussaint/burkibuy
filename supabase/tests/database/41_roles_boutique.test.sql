-- Rôles de la boutique (16/12/2026).
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000e1', 'super@test.bf'),
  ('00000000-0000-0000-0000-0000000000f1', 'vendeuse@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000e1', id from public.roles where code = 'super_admin';

select is((select string_agg(name, ', ' order by name) from public.roles where active),
  'Administrateur, Caissier(ère), Gérant(e), Livreur, Vendeur(se)', 'Cinq rôles actifs');
select is((select count(*)::int from public.roles where not active), 2, 'Designer et production désactivés');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}';
select throws_ok($$select public.set_user_roles('00000000-0000-0000-0000-0000000000f1', array['vendeur'])$$, '22023', NULL, 'Pas de rôle sans invitation (B20)');
reset role;
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000f1', id from public.roles where code = 'caissier';
set local role authenticated;
select lives_ok($$select public.set_user_roles('00000000-0000-0000-0000-0000000000f1', array['vendeur'])$$, 'Vendeuse nommée');
select throws_ok($$select public.set_user_roles('00000000-0000-0000-0000-0000000000f1', array['designer'])$$, '22023', NULL,
  'Rôle désactivé refusé');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000f1","role":"authenticated"}';
select ok(private.has_permission('orders.manage') and private.has_permission('stock.manage'), 'Vendeuse : commandes et stock');
select ok(not private.has_permission('catalog.manage') and not private.has_permission('users.manage'), 'Vendeuse : ni catalogue ni équipe');
reset role;
select * from finish();
rollback;
