-- Lot S1 : corrections de l'audit de sécurité du 19/12/2026 (D114).
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf'),
  ('00000000-0000-0000-0000-0000000000a2', 'gerant@test.bf'),
  ('00000000-0000-0000-0000-0000000000a3', 'caisse@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a2', id from public.roles where code = 'manager';
-- Membre de l'équipe : une invitation acceptée (B20).
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a3', id from public.roles where code = 'livraison';
-- Le gérant reçoit la gestion des rôles et de l'équipe pour l'essai.
insert into public.role_permissions (role_id, permission_code)
  select id, p from public.roles, unnest(array['roles.manage', 'users.manage']) p where code = 'manager';

-- M2 : secret de réveil.
select ok(not public.wake_check('faux') and not public.wake_check(null) and not public.wake_check(''), 'Réveil : mauvais secret refusé');
select ok(public.wake_check((select value from private.security_secrets where name = 'wake')), 'Réveil : bon secret accepté');
select ok(not has_function_privilege('anon', 'public.wake_check(text)', 'execute')
          and not has_function_privilege('authenticated', 'public.wake_check(text)', 'execute'), 'Réveil : vérification par la clé serveur seulement');
select ok(not has_table_privilege('authenticated', 'private.security_secrets', 'select'), 'Secrets internes illisibles');

-- F2 : rôles et permissions.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}';
select throws_ok($$select public.set_role_permissions('caissier', array['payments.record', 'settings.manage'])$$, '42501', NULL,
  'Gérant : ne donne pas une permission qu''il n''a pas');
select lives_ok($$select public.set_role_permissions('caissier', array['payments.record', 'orders.read', 'customers.read'])$$,
  'Gérant : donne ses propres permissions');
select lives_ok($$select public.set_user_roles('00000000-0000-0000-0000-0000000000a3', array['caissier'])$$,
  'Gérant : donne un rôle dont il a toutes les permissions');
reset role;
insert into public.role_permissions (role_id, permission_code) select id, 'settings.manage' from public.roles where code = 'vendeur';
set local role authenticated;
select throws_ok($$select public.set_user_roles('00000000-0000-0000-0000-0000000000a3', array['caissier', 'vendeur'])$$, '42501', NULL,
  'Gérant : ne donne pas un rôle plus large que ses droits');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select public.set_role_permissions('caissier', array['payments.record', 'settings.manage'])$$,
  'Super administrateur : tous les droits');
select lives_ok($$select public.set_user_roles('00000000-0000-0000-0000-0000000000a3', array['caissier', 'vendeur'])$$,
  'Super administrateur : donne n''importe quel rôle');
reset role;

-- F4 : plus de TRUNCATE, REFERENCES ni TRIGGER pour les rôles de l'API.
select is((select count(*)::int from information_schema.role_table_grants
           where table_schema = 'public' and grantee in ('anon', 'authenticated')
             and privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER')), 0, 'Droits de vidage et de déclencheurs retirés');

-- F6 : les stockages publics ne se listent plus.
insert into storage.objects (bucket_id, name) values ('catalog-public', 'produits/brouillon.webp');
set local role anon;
select is((select count(*)::int from storage.objects where bucket_id in ('catalog-public', 'models-3d')), 0,
  'Visiteur : impossible de lister les photos du catalogue');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}';
select is((select count(*)::int from storage.objects where bucket_id = 'catalog-public'), 1, 'Équipe : liste des photos');
reset role;

-- F1 : quota et purge des imports jamais enregistrés.
insert into storage.objects (bucket_id, name, owner, created_at)
  select 'user-uploads', '00000000-0000-0000-0000-0000000000c1/' || gen_random_uuid() || '/original.jpg', null, now() - interval '2 hours'
  from generate_series(1, 100);
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$insert into storage.objects (bucket_id, name) values
  ('user-uploads', '00000000-0000-0000-0000-0000000000c1/50000000-0000-4000-8000-000000000001/original.jpg')$$, '42501', NULL,
  'Imports : 100 au plus en 24 h');
reset role;
update storage.objects set created_at = now() - interval '2 days' where bucket_id = 'user-uploads';
select is((public.uploads_daily() ->> 'orphans')::int, 100, 'Imports jamais enregistrés depuis 24 h : à effacer');
select is((public.uploads_daily() ->> 'orphans')::int, 0, 'Pas de doublon dans la file d''effacement');

-- F8 : codes promo.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup', p_promo_code => 'DEVINE')$$, '22023',
  'Validez d''abord le code promo dans le récapitulatif de la commande.', 'Commande : code non vérifié refusé');
reset role;
set local request.headers = '{"x-forwarded-for":"41.2.2.2"}';
insert into private.promo_checks (user_id, code, ip_key)
  select '00000000-0000-0000-0000-0000000000c1', 'X' || g, private.client_ip_key() from generate_series(1, 30) g;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select throws_ok($$select public.check_promo_code('ESSAI')$$, '22023', 'Trop d''essais de code promo. Réessayez dans une heure.',
  'Code promo : 30 essais par heure par connexion, même avec un autre compte');
set local request.headers = '{"x-forwarded-for":"41.2.2.3"}';
select ok(public.check_promo_code('ESSAI') ? 'error', 'Autre connexion : essai possible');
reset role;
select ok(not exists (select 1 from private.promo_checks where ip_key like '%41.2.2%'), 'L''adresse IP n''est jamais enregistrée');

select * from finish();
rollback;
