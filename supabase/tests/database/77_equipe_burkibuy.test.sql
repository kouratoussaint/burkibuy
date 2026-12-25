-- Équipe de BurkiBuy : invitation par e-mail et droits par rôle (B20).
begin;
create extension if not exists pgtap with schema extensions;
select plan(23);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'gerant@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf', null);
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a2', id from public.roles where code = 'manager';
insert into public.role_permissions (role_id, permission_code) select id, 'users.manage' from public.roles where code = 'manager';
create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;
set local role authenticated;

-- Rôles.
select pg_temp.as_user('c1');
select throws_ok($$select public.admin_roles()$$, '42501', NULL, 'Client : pas de rôles');
select throws_ok($$select public.invite_team_member('x@test.bf', array['vendeur'])$$, '42501', NULL, 'Client : pas d''invitation');
select throws_ok($$select * from public.team_invitations$$, '42501', NULL, 'Invitations non lisibles directement');
select pg_temp.as_user('a2');
select throws_ok($$select public.admin_save_role(null, 'Modérateur')$$, '42501', NULL, 'Sans « rôles » : pas de création');
select ok(not (public.admin_roles() ->> 'can_edit')::boolean, 'Gérant(e) : lecture des rôles');
select is((public.admin_roles() ->> 'invitation_days')::int, 7, 'Durée d''une invitation montrée');
select pg_temp.as_user('a1');
select is(public.admin_save_role(null, 'Modérateur', 'Signalements'), 'moderateur', 'Nouveau rôle');
select throws_ok($$select public.admin_save_role(null, 'modérateur')$$, '22023', NULL, 'Nom de rôle unique');
select throws_ok($$select public.admin_save_role('super_admin', 'Chef')$$, '22023', NULL, 'Administrateur non modifiable');
select results_eq($$select public.set_role_permissions('moderateur', array['shops.read', 'shops.manage'])$$, array['shops.manage', 'shops.read'],
  'Droits des boutiques donnés à un autre profil');
select throws_ok($$select public.admin_save_role('manager', 'Gérant(e)', null, false)$$, '22023', NULL, 'Rôle encore donné : pas de désactivation');

-- Invitations.
select throws_ok($$select public.invite_team_member('x@test.bf', array['inconnu'])$$, '42501', NULL, 'Rôle inconnu refusé');
select lives_ok($$select public.invite_team_member(' Awa@test.bf ', array['moderateur'])$$, 'Invitation par l''administrateur');
select pg_temp.as_user('a2');
select throws_ok($$select public.invite_team_member('autre@test.bf', array['moderateur'])$$, '42501', NULL, 'On ne donne pas plus que ses droits');
select throws_ok($$select public.invite_team_member('autre@test.bf', array['super_admin'])$$, '42501', NULL, 'Ni le rôle Administrateur');
select lives_ok($$select public.invite_team_member('issa@test.bf', array['vendeur'])$$, 'Rôle plus petit accepté');
select pg_temp.as_user('c2');
select is(public.my_team_invitation(), null, 'Adresse non confirmée : invitation invisible');
select pg_temp.as_user('c1');
select is(public.my_team_invitation() -> 'roles', '["Modérateur"]'::jsonb, 'Invitation vue par la personne');
select is((select count(*)::int from public.my_permissions()), 0, 'Aucun droit avant d''accepter');
select lives_ok($$select public.answer_team_invitation((public.my_team_invitation() ->> 'id')::uuid, true)$$, 'Invitation acceptée');
select results_eq($$select * from public.my_permissions()$$, array['shops.manage', 'shops.read'], 'Droits du rôle reçus');
reset role;
update public.team_invitations set created_at = now() - interval '8 days';
update auth.users set email_confirmed_at = now() where email = 'issa@test.bf';
set local role authenticated;
select pg_temp.as_user('c2');
select is(public.my_team_invitation(), null, 'Invitation expirée après 7 jours');
select pg_temp.as_user('c1');
select ok(public.console_header() ? 'reports_open' and (public.console_header() ->> 'reports_open') = '0', 'Compteur des signalements dans le menu');
select * from finish();
rollback;
