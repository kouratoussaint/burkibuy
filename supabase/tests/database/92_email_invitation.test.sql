-- E-mail d'invitation dans l'équipe : mis en file à l'invitation et au renvoi, retiré à l'annulation, réglable.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.app_settings set value = '"contact@test.bf"' where key = 'admin_email.sender';
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true);
create function pg_temp.mails() returns setof private.client_email_outbox language sql as $$
  select * from private.client_email_outbox where event = 'team.invitation' order by id $$;
create function pg_temp.inv() returns jsonb language sql as $$ select public.admin_team_invitations() -> 0 $$;

set local role authenticated;
select lives_ok($$select public.invite_team_member('Issouf@Test.bf', array['livraison'])$$, 'Invitation');
reset role;
select is((select count(*)::int from pg_temp.mails()), 1, 'Un e-mail en file');
select is((select test_to from pg_temp.mails()), '["issouf@test.bf"]'::jsonb, 'Vers la personne invitée');
select is((select category from pg_temp.mails()), 'orders', 'Envoyé avec les e-mails de commande');
select ok((select vars ->> 'body' from pg_temp.mails()) like 'Bonjour, BurkiBuy vous invite dans son équipe comme Livreur.%', 'Texte du réglage');
set local role authenticated;
select is(pg_temp.inv() ->> 'email_status', 'pending', 'La liste montre l''e-mail en attente');
select is(pg_temp.inv() ->> 'email', 'issouf@test.bf', 'Et toujours l''adresse');
reset role;

select is((public.client_email_claim('orders', 10) -> 'items' -> 0 ->> 'subject'), 'BurkiBuy vous invite dans son équipe', 'Pris en charge par l''expéditeur');
select is((select recipient from pg_temp.mails()), 'issouf@test.bf', 'Adresse notée');
select lives_ok($$select public.client_email_done((select jsonb_agg(jsonb_build_object('id', id, 'status', 'sent')) from pg_temp.mails()))$$, 'Envoyé');
set local role authenticated;
select is(pg_temp.inv() ->> 'email_status', 'sent', 'La liste montre l''e-mail parti');

select lives_ok($$select public.invite_team_member('issouf@test.bf', array['livraison', 'caissier'])$$, 'Renvoi');
select lives_ok($$select public.invite_team_member('issouf@test.bf', array['caissier'])$$, 'Second renvoi');
reset role;
select is((select array_agg(status order by id) from pg_temp.mails()), array['sent', 'skipped', 'pending'], 'Un seul e-mail en attente par adresse');

select set_config('t.inv', (select id::text from public.team_invitations where email = 'issouf@test.bf'), true);
set local role authenticated;
select lives_ok($$select public.cancel_team_invitation(current_setting('t.inv')::uuid)$$, 'Annulation');
reset role;
select is((select count(*)::int from pg_temp.mails() where status = 'pending'), 0, 'E-mail pas encore parti retiré');

update public.app_settings set value = 'false' where key = 'team.invitation_email';
set local role authenticated;
select public.invite_team_member('awa@test.bf', array['livraison']);
reset role;
select is((select count(*)::int from pg_temp.mails() where test_to ->> 0 = 'awa@test.bf'), 0, 'Réglage coupé : pas d''e-mail');
select * from finish();
rollback;
