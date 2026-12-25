-- Matrice RLS et RPC du module identité / rôles / permissions (jalon 2).
-- Critères couverts : Lot 08 §16 (un client ne voit que ses données, un rôle sans
-- permission échoue par appel API direct), Lot 06 §7 (rôles jamais lus depuis
-- une donnée client), audit des changements de rôles.
begin;
create extension if not exists pgtap with schema extensions;
select plan(41);

-- ---------------------------------------------------------------------------
-- Jeu de données (exécuté en superutilisateur)
-- ---------------------------------------------------------------------------
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'alice@test.bf', '{"terms_version":"2026-12-13","role":"super_admin"}'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@test.bf',   '{}'),
  ('00000000-0000-0000-0000-0000000000ad', 'admin@test.bf', '{}'),
  ('00000000-0000-0000-0000-0000000000ca', 'caisse@test.bf', '{}'),
  ('00000000-0000-0000-0000-0000000000aa', 'manager@test.bf', '{}');

insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000ad'::uuid, id from public.roles where code = 'super_admin'
union all
select '00000000-0000-0000-0000-0000000000ca'::uuid, id from public.roles where code = 'caissier'
union all
select '00000000-0000-0000-0000-0000000000aa'::uuid, id from public.roles where code = 'manager';

-- 1-3 : référentiel et création automatique du profil
select is((select count(*)::int from public.permissions), 36, 'Le référentiel contient 36 permissions (dont Dépenses, P2-B, et Boutiques, V1-A et V3)');
select is(
  (select count(*)::int from public.role_permissions rp join public.roles r on r.id = rp.role_id where r.code = 'super_admin'),
  36, 'super_admin possède toutes les permissions');
select is(
  (select terms_version from public.profiles where id = '00000000-0000-0000-0000-00000000000a'),
  '2026-12-13', 'Le profil est créé à l''inscription avec la version des CGU acceptées');

-- ---------------------------------------------------------------------------
-- Alice, cliente (ses métadonnées prétendent « super_admin » : sans effet)
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select is((select count(*)::int from public.my_permissions()), 0,
  'Un rôle déclaré dans les métadonnées client n''accorde aucune permission');
select is((select count(*)::int from public.profiles), 1, 'Alice ne voit que son propre profil');
select is((select count(*)::int from public.profiles where id = '00000000-0000-0000-0000-00000000000b'), 0,
  'Alice ne voit pas le profil de Bob');

select lives_ok(
  $$update public.profiles set first_name = 'Alice', last_name = 'Ouédraogo', whatsapp_e164 = '+22670000001'
    where id = '00000000-0000-0000-0000-00000000000a'$$,
  'Alice met à jour ses informations personnelles');
select isnt((select profile_completed_at from public.profiles where id = '00000000-0000-0000-0000-00000000000a'), null,
  'Le profil est marqué complété quand nom, prénom et WhatsApp sont renseignés');
select throws_ok(
  $$update public.profiles set status = 'suspended' where id = '00000000-0000-0000-0000-00000000000a'$$,
  '42501', null, 'Alice ne peut pas modifier son statut');
select throws_ok(
  $$update public.profiles set terms_version = 'x' where id = '00000000-0000-0000-0000-00000000000a'$$,
  '42501', null, 'Alice ne peut pas réécrire la version des CGU acceptées');
select throws_ok(
  $$update public.profiles set whatsapp_e164 = '70000001' where id = '00000000-0000-0000-0000-00000000000a'$$,
  '23514', null, 'Un numéro WhatsApp hors format international est refusé');

update public.profiles set first_name = 'Pirate' where id = '00000000-0000-0000-0000-00000000000b';
reset role;
select is((select first_name from public.profiles where id = '00000000-0000-0000-0000-00000000000b'), null,
  'Alice ne peut pas modifier le profil de Bob');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select lives_ok(
  $$insert into public.addresses (user_id, city, district, sector, landmark, is_default)
    values ('00000000-0000-0000-0000-00000000000a', 'Ouagadougou', 'Tampouy', '21', 'Près du marché', true)$$,
  'Alice ajoute une adresse (ville, quartier, secteur, repère)');
select throws_ok(
  $$insert into public.addresses (user_id, city) values ('00000000-0000-0000-0000-00000000000b', 'Bobo-Dioulasso')$$,
  '42501', null, 'Alice ne peut pas créer d''adresse pour Bob');
select throws_ok(
  $$insert into public.addresses (user_id, city, is_default) values ('00000000-0000-0000-0000-00000000000a', 'Koudougou', true)$$,
  '23505', null, 'Une seule adresse par défaut par client');

select is((select count(*)::int from public.roles), 0, 'Une cliente ne voit pas le référentiel des rôles');
select is((select count(*)::int from public.user_roles), 0, 'Alice n''a aucun rôle d''équipe');
select throws_ok(
  $$insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-00000000000a', id from public.roles$$,
  '42501', null, 'Insertion directe dans user_roles refusée');
select throws_ok(
  $$select public.set_user_roles('00000000-0000-0000-0000-00000000000a', array['super_admin'])$$,
  '42501', null, 'set_user_roles refusé sans users.manage');
select throws_ok(
  $$select * from public.admin_list_users()$$,
  '42501', null, 'admin_list_users refusé sans users.manage');
select throws_ok(
  $$select count(*) from private.audit_logs$$,
  '42501', null, 'Le journal d''audit est inaccessible aux clients');

-- Bob ne voit pas l'adresse d'Alice
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is((select count(*)::int from public.addresses), 0, 'Bob ne voit pas l''adresse d''Alice');
select is((select count(*)::int from public.profiles where id = '00000000-0000-0000-0000-00000000000a'), 0,
  'Bob ne voit pas le profil d''Alice');

-- ---------------------------------------------------------------------------
-- Visiteur non connecté
-- ---------------------------------------------------------------------------
reset role;
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select count(*) from public.profiles$$, '42501', null, 'Un visiteur ne lit aucun profil');
select throws_ok($$select count(*) from public.addresses$$, '42501', null, 'Un visiteur ne lit aucune adresse');
select is((select count(*)::int from public.app_settings where key = 'payment.online_enabled'), 1,
  'Un visiteur lit les paramètres publics');
select throws_ok($$select public.my_permissions()$$, '42501', null, 'Un visiteur ne peut pas appeler les RPC');

-- ---------------------------------------------------------------------------
-- Caissier (customers.read, sans users.manage)
-- ---------------------------------------------------------------------------
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000ca","role":"authenticated"}';
select ok('payments.record' = any (array(select public.my_permissions())), 'Le caissier possède payments.record');
select is((select count(*)::int from public.profiles where id = '00000000-0000-0000-0000-00000000000a'), 1,
  'Le caissier (customers.read) consulte le profil d''une cliente');
select throws_ok(
  $$select public.set_user_roles('00000000-0000-0000-0000-0000000000ca', array['super_admin'])$$,
  '42501', null, 'Le caissier ne peut pas s''attribuer de rôle');

-- ---------------------------------------------------------------------------
-- Manager (customers.manage, sans users.manage)
-- ---------------------------------------------------------------------------
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000aa","role":"authenticated"}';
select throws_ok(
  $$select public.set_profile_status('00000000-0000-0000-0000-0000000000ca', 'suspended')$$,
  '42501', null, 'Le manager ne peut pas suspendre un membre de l''équipe');

-- ---------------------------------------------------------------------------
-- Super administrateur
-- ---------------------------------------------------------------------------
reset role;
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-00000000000b', id from public.roles where code = 'livraison';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000ad","role":"authenticated"}';
select is(
  (select array_agg(c) from public.set_user_roles('00000000-0000-0000-0000-00000000000b', array['vendeur','caissier']) c),
  array['caissier','vendeur'], 'Le super administrateur attribue des rôles cumulés');
select throws_ok(
  $$select public.set_user_roles('00000000-0000-0000-0000-0000000000ad', array['manager'])$$,
  '22023', null, 'Le dernier super administrateur ne peut pas être retiré');
select throws_ok(
  $$select public.set_role_permissions('super_admin', array['orders.read'])$$,
  '22023', null, 'Les permissions de super_admin ne se modifient pas');
select ok(
  (select count(*) from public.admin_list_users(p_search => 'bob@test.bf') where email = 'bob@test.bf') = 1,
  'admin_list_users retrouve un compte par e-mail');
select lives_ok(
  $$select public.set_profile_status('00000000-0000-0000-0000-0000000000ca', 'suspended')$$,
  'Le super administrateur suspend un compte d''équipe');

-- Le compte suspendu perd toutes ses permissions
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000ca","role":"authenticated"}';
select is((select count(*)::int from public.my_permissions()), 0, 'Un compte suspendu n''a plus aucune permission');
select is((select count(*)::int from public.profiles where id = '00000000-0000-0000-0000-00000000000a'), 0,
  'Un compte suspendu ne lit plus les profils clients');

-- ---------------------------------------------------------------------------
-- Audit
-- ---------------------------------------------------------------------------
reset role;
select ok(
  (select count(*) from private.audit_logs
   where entity = 'public.user_roles' and action = 'insert'
     and actor_id = '00000000-0000-0000-0000-0000000000ad') = 2,
  'Chaque rôle attribué est journalisé avec son auteur');
select ok(
  exists (select 1 from private.audit_logs where entity = 'public.profiles' and action = 'update'
          and before ->> 'status' = 'active' and after ->> 'status' = 'suspended'),
  'La suspension est journalisée avec l''état avant/après');
select throws_ok($$delete from private.audit_logs$$, '42501', null, 'Le journal d''audit est en ajout seul');

select * from finish();
rollback;
