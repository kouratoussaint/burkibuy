-- Inviter l'équipe depuis l'application : dates, auteur et message de chaque invitation.
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.profiles set first_name = 'Awa', last_name = 'Kaboré' where id = '00000000-0000-0000-0000-0000000000a1';
create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.inv() returns jsonb language sql as $$ select public.admin_team_invitations() -> 0 $$;
set local role authenticated;

select pg_temp.as_user('c1');
select throws_ok($$select public.admin_team_invitations()$$, '42501', NULL, 'Client : pas de liste');
select throws_ok($$select public.cancel_team_invitation(gen_random_uuid())$$, '42501', NULL, 'Client : pas d''annulation');
select throws_ok($$select private.team_invitation_message('x@test.bf', array['livraison'], now())$$, '42501', NULL, 'Message non lisible directement');

select pg_temp.as_user('a1');
select lives_ok($$select public.invite_team_member('issouf@test.bf', array['livraison'])$$, 'Invitation');
select is(pg_temp.inv() ->> 'invited_by', 'Kaboré Awa', 'Auteur de l''invitation');
select is(((pg_temp.inv() ->> 'expires_at')::timestamptz - (pg_temp.inv() ->> 'created_at')::timestamptz), interval '7 days', 'Fin après la durée réglée');
select is(pg_temp.inv() ->> 'message',
  'Bonjour, BurkiBuy vous invite dans son équipe comme Livreur. Ouvrez l’application avec l’adresse issouf@test.bf, puis Compte, et acceptez avant le '
    || to_char(now() + interval '7 days', 'DD/MM/YYYY') || '.', 'Message prêt à envoyer');

select lives_ok($$select public.admin_update_settings('{"team.invitation_message": "{{email}} : {{roles}}", "team.invitation_days": 3}')$$, 'Message et durée réglables');
select lives_ok($$select public.invite_team_member('issouf@test.bf', array['livraison', 'caissier'])$$, 'Renvoyer avec d''autres rôles');
select is(pg_temp.inv() ->> 'message', 'issouf@test.bf : Caissier(ère) et Livreur', 'Message réglé, rôles réunis');
select lives_ok($$select public.admin_update_settings('{"team.invitation_message": ""}')$$, 'Message vidé');
select ok(pg_temp.inv() ->> 'message' like 'Bonjour, BurkiBuy vous invite%', 'Vide : texte de départ');
select * from finish();
rollback;
