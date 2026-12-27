-- Bouton des e-mails aux clients : lien et texte réglables (B73).
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;

select is(private.client_email_button_url(), 'https://github.com/kouratoussaint/burkibuy/releases/download/apk-staging/BURKIBUY-staging.apk', 'lien de l''APK par défaut');
select is(private.client_email_button_label(), 'Télécharger l’application', 'texte par défaut');
select is((select value from public.app_settings where key = 'client_email.enabled'), 'false'::jsonb, 'e-mails aux clients toujours coupés');
select is((select value from public.app_settings where key = 'client_email.attach_receipt'), 'true'::jsonb, 'reçu PDF joint');
select is((select is_public from public.app_settings where key = 'client_email.button_url'), false, 'réglage non public');

set local role authenticated;
select pg_temp.as_user('a1');
select is(public.client_email_settings() ->> 'button_label', 'Télécharger l’application', 'réglages : texte du bouton');
select is(public.client_email_preview('order.received', 'Objet', 'Texte') ->> 'button', 'Télécharger l’application', 'aperçu : texte');
select alike(public.client_email_preview('order.received', 'Objet', 'Texte') ->> 'link', '%BURKIBUY-staging.apk', 'aperçu : lien');
select throws_ok($$select public.client_email_save('{"button_url": "http://exemple.bf"}'::jsonb)$$, '22023', 'Lien du bouton : adresse https:// de 300 caractères au plus.', 'lien en https seulement');
select throws_ok($$select public.client_email_save('{"button_label": " "}'::jsonb)$$, '22023', 'Texte du bouton : 1 à 40 caractères.', 'texte obligatoire');
select lives_ok($$select public.client_email_save('{"button_url": "", "button_label": "Ouvrir BurkiBuy"}'::jsonb)$$, 'lien vidé, texte changé');
reset role;
select is(private.client_email_button_url(), 'https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy', 'lien vide : celui de l''application');
select is(public.client_email_claim('orders', 5) ->> 'button', 'Ouvrir BurkiBuy', 'envoi : texte du bouton');
set local role authenticated;
select pg_temp.as_user('c3');
select throws_ok($$select public.client_email_save('{"button_label": "X"}'::jsonb)$$, '42501', null, 'un client ne règle pas le bouton');
select * from finish();
rollback;
