-- Guide de démarrage (20261231010000) : lisible par tous, réglé par la console, remontré à la demande.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()), ('00000000-0000-0000-0000-0000000000c1', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
create function pg_temp.be(p text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true) $$;
create function pg_temp.g() returns jsonb language sql as $$ select value from public.app_settings where key = 'app.guide' $$;
create function pg_temp.save(p jsonb) returns void language sql as $$ select public.admin_update_settings(jsonb_build_object('app.guide', p)) $$;

set local role anon;
select is(pg_temp.g() #>> '{order,title}', 'Suivez votre commande pas à pas', 'Visiteur : le guide se lit sans compte');
select throws_ok($$select public.admin_show_guide_again()$$, '42501', NULL, 'Visiteur : ne remontre pas le guide');
set local role authenticated;
select pg_temp.be('c1');
select throws_ok($$select public.admin_show_guide_again()$$, '42501', 'Permission insuffisante.', 'Client : ne remontre pas le guide');
select throws_ok($$select pg_temp.save(pg_temp.g())$$, '42501', NULL, 'Client : ne modifie pas le guide');
select pg_temp.be('a1');
select is(pg_temp.g() ->> 'version', '1', 'Version de départ : 1');
select is(public.admin_show_guide_again(), 2, 'Montrer de nouveau : version 2');
select lives_ok($$select pg_temp.save(jsonb_set(jsonb_set(pg_temp.g(), '{version}', '1'), '{order,title}', '"Ma commande"'))$$, 'Textes modifiés');
select is(pg_temp.g() ->> 'version', '2', 'Une page ouverte avant ne fait pas reculer la version');
select is(pg_temp.g() #>> '{order,title}', 'Ma commande', 'Titre enregistré');
select throws_ok($$select pg_temp.save(jsonb_set(pg_temp.g(), '{order,items,0,text}', '" "'))$$, '22023', NULL, 'Texte vide refusé');
select throws_ok($$select pg_temp.save(pg_temp.g() #- '{bubbles,items,3}')$$, '22023', NULL, 'Quatre bulles, pas moins');
select throws_ok($$select pg_temp.save(jsonb_set(pg_temp.g(), '{protection,warning}', '""'))$$, '22023', NULL, 'L''avertissement reste obligatoire');
select throws_ok($$select pg_temp.save('[]')$$, '22023', NULL, 'Autre forme refusée');
reset role;
select is(private.audit_setting_label('app.guide'), 'Guide de démarrage', 'Journal : nom du réglage');
select * from finish();
rollback;
