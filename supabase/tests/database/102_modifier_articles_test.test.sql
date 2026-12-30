-- Modifier un article d'une boutique depuis la console (20261230170000).
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.shops (id, owner_id, name, seller_type, city) values
  ('50000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Awa Mode', 'individual', 'Ouagadougou'),
  ('50000000-0000-4000-8000-000000000002', '00000000-0000-0000-0000-0000000000a1', 'Boutique du chef', 'individual', 'Ouagadougou');
insert into public.products (id, slug, name, shop_id, is_test) values
  ('60000000-0000-4000-8000-000000000001', 'vrai', 'Vrai', '50000000-0000-4000-8000-000000000001', false),
  ('60000000-0000-4000-8000-000000000002', 'essai', 'Essai', '50000000-0000-4000-8000-000000000001', true),
  ('60000000-0000-4000-8000-000000000003', 'le-mien', 'Le mien', '50000000-0000-4000-8000-000000000002', false);
create function pg_temp.as_user(p text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true) $$;
create function pg_temp.edit(n integer) returns integer language plpgsql as $$
declare v integer; begin
  update public.products set description = 'x' where id = ('60000000-0000-4000-8000-00000000000' || n)::uuid;
  get diagnostics v = row_count; return v; end $$;
set local role authenticated;
select pg_temp.as_user('a1');
select is(pg_temp.edit(1), 0, 'Équipe : le vrai article d''une boutique reste fermé (réglage coupé)');
select is(pg_temp.edit(2), 1, 'Équipe : un article de test se modifie');
select is(pg_temp.edit(3), 1, 'Équipe : l''article de sa propre boutique se modifie depuis la console');
select throws_ok($$select public.set_product_features('60000000-0000-4000-8000-000000000001', '[]')$$, '42501', null, 'Choix et caractéristiques : même règle, refus');
select lives_ok($$select public.set_product_features('60000000-0000-4000-8000-000000000002', '[]')$$, 'Article de test : accepté');
select throws_ok($$update public.products set is_test = false where id = '60000000-0000-4000-8000-000000000002'$$, '42501', null, 'La marque « test » ne se retire pas pour garder la main');
select is((public.peek('product', '60000000-0000-4000-8000-000000000001', 'team') ->> 'can_open')::boolean, false, 'Aperçu : pas de bouton pour un article non modifiable');
select is((public.peek('product', '60000000-0000-4000-8000-000000000002', 'team') ->> 'can_open')::boolean, true, 'Aperçu : bouton pour un article de test');
select pg_temp.as_user('c2');
select is(pg_temp.edit(2), 0, 'Client : jamais');
select throws_ok($$select public.save_shop_product('60000000-0000-4000-8000-000000000002', '{"name":"y"}')$$, '42501', null, 'Client : fonction refusée aussi');
select pg_temp.as_user('c1');
select lives_ok($$select public.save_shop_product('60000000-0000-4000-8000-000000000002', '{"name":"Essai 2"}')$$, 'Le vendeur modifie toujours son article');
select * from finish();
rollback;
