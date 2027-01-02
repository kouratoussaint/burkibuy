-- Articles selon les goûts (20270102060000) : gestes comptés, mélange 5 / 3 / 2, invité, effacement, refus, réglage.
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);
insert into auth.users (id, email, email_confirmed_at, created_at, is_anonymous) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now(), now(), false), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now(), now(), false),
  ('00000000-0000-0000-0000-0000000000c2', 'eric@test.bf', now(), now(), false), ('00000000-0000-0000-0000-0000000000c3', 'nouveau@test.bf', now(), now(), false),
  ('00000000-0000-0000-0000-0000000000c4', null, null, now(), true);
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.products set status = 'archived' where status = 'published';
insert into public.categories (id, name, slug, status, position, parent_id) values
  ('c0000000-0000-4000-8000-000000000001', 'Informatique essai', 'info-essai', 'published', 900, null), ('c0000000-0000-4000-8000-000000000002', 'Mode essai', 'mode-essai', 'published', 901, null),
  ('c0000000-0000-4000-8000-000000000011', 'Ordinateurs', 'ordi-essai', 'published', 1, 'c0000000-0000-4000-8000-000000000001'), ('c0000000-0000-4000-8000-000000000012', 'Souris', 'souris-essai', 'published', 2, 'c0000000-0000-4000-8000-000000000001'),
  ('c0000000-0000-4000-8000-000000000021', 'Robes', 'robes-essai', 'published', 1, 'c0000000-0000-4000-8000-000000000002');
create function pg_temp.be(p text, anon boolean default false) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated', 'is_anonymous', anon)::text, true) $$;
create function pg_temp.val(p text) returns text language plpgsql security definer as $$ declare r text; begin execute p into r; return r; end $$;
create function pg_temp.sql(p text) returns void language plpgsql security definer as $$ begin execute p; end $$;
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
-- « oossa… » : o ordinateur, s souris, r robe, dans l'ordre reçu.
create function pg_temp.kinds(ids uuid[]) returns text language sql security definer as
$$ select string_agg(lower(left(p.name, 1)), '' order by x.o) from unnest(ids) with ordinality x (id, o) join public.products p on p.id = x.id $$;
create function pg_temp.score(p text, c text) returns numeric language sql security definer as
$$ select round(coalesce((select score from private.tastes where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and ref like '%0000' || c), 0)::numeric, 2) $$;

set local role authenticated;
select pg_temp.be('c1');
select public.open_shop('Awa Essai', 'individual', 'Ouagadougou', '+22670000001', true);
select public.create_product_full(jsonb_build_object('category_id', 'c0000000-0000-4000-8000-0000000000' || c, 'name', n || ' ' || k, 'price_fcfa', 10000, 'shop_id', public.my_shop() #>> '{id}', 'publish', true), '[]', '[]', '{}', 20, 1)
from (values ('Ordinateur', '11'), ('Souris', '12'), ('Robe', '21')) x (n, c), generate_series(1, 10) k;
select is(pg_temp.val('select count(*) from private.site_items()'), '30', 'Trente articles en vente');

-- Nouveau client, puis gestes
select pg_temp.be('c2');
select is(cardinality(public.my_feed()), 30, 'Tous les articles sont dans la liste');
select is(public.my_tastes(), '{"on": true, "open": true, "names": []}', 'Rien au départ');
select public.log_interest(p_product => pg_temp.prod('Ordinateur 1'));
select is(pg_temp.score('c2', '11'), 1.00, 'Article ouvert : 1 point');
select public.log_interest(p_category => 'c0000000-0000-4000-8000-000000000011');
select is(pg_temp.score('c2', '11'), 3.00, 'Catégorie ouverte : 2 points');
select is((select count(*)::integer from regexp_matches(left(pg_temp.kinds(public.my_feed()), 10), 'o', 'g')), 5, 'Sur 10 : 5 ordinateurs');
select is((select count(*)::integer from regexp_matches(left(pg_temp.kinds(public.my_feed()), 10), 's', 'g')), 3, '3 de la même grande catégorie');
select is((select count(*)::integer from regexp_matches(left(pg_temp.kinds(public.my_feed()), 10), 'r', 'g')), 2, '2 d''ailleurs');
select is((select count(*)::integer from regexp_matches(substr(pg_temp.kinds(public.my_feed()), 11, 10), 'o', 'g')), 5, 'Même mélange sur les dix suivants');
select is((select count(distinct x)::integer from unnest(public.my_feed()) x), 30, 'Aucun doublon');
select is((select string_agg(lower(left(x ->> 'name', 1)), '' order by o) from jsonb_array_elements(public.site_search('{"size": 20}') -> 'items') with ordinality t (x, o)), left(pg_temp.kinds(public.my_feed()), 20), 'Le site suit le même ordre');
select is(jsonb_array_length(public.site_feed('Ouagadougou', null, 12)), 12, 'Recommandés du site');
select is((public.site_search('{"sort": "price_asc"}') #>> '{total}'), '30', 'Un tri choisi reste un tri');

-- Recherche, favori, panier
select public.log_search('robes');
select is(pg_temp.score('c2', '21'), 3.00, 'Recherche : 3 points à la catégorie trouvée');
insert into public.favorites (product_id) values (pg_temp.prod('Robe 1'));
select is(pg_temp.score('c2', '21'), 7.00, 'Favori : 4 points');
select public.add_to_cart(pg_temp.prod('Robe 2'), (select jsonb_build_array(jsonb_build_object('variant_id', v.id, 'quantity', 1)) from public.product_variants v where v.product_id = pg_temp.prod('Robe 2')));
select is(pg_temp.score('c2', '21'), 12.00, 'Panier : 5 points');
select is(left(pg_temp.kinds(public.my_feed()), 1), 'r', 'Les robes passent devant');
select is(public.my_tastes() -> 'names', '["Robes", "Ordinateurs"]', 'La personne voit ses goûts');
select pg_temp.sql($$update private.tastes set at = now() - interval '21 days' where ref like '%000021'$$);
select is(left(pg_temp.kinds(public.my_feed()), 1), 'o', 'Trois semaines sans geste : les robes passent derrière');

-- Visiteur et invité : rien n'est gardé, les articles vus sur l'appareil suffisent
select pg_temp.be('c4', true);
select public.log_interest(p_product => pg_temp.prod('Ordinateur 1'));
select is(pg_temp.val('select count(*) from private.tastes where user_id = ''00000000-0000-0000-0000-0000000000c4'''), '0', 'Invité : rien n''est gardé');
select is((select count(*)::integer from regexp_matches(left(pg_temp.kinds(public.my_feed(array[pg_temp.prod('Ordinateur 1'), pg_temp.prod('Ordinateur 2'), pg_temp.prod('Ordinateur 3')])), 10), 'o', 'g')), 5, 'Invité : ses trois articles vus guident l''ordre');
select throws_ok('select public.set_my_tastes(false)', '42501', null, 'Un invité n''a rien à couper');

-- Effacer, couper
select pg_temp.be('c2');
select public.clear_my_tastes();
select is(pg_temp.val('select count(*) from private.tastes where user_id = ''00000000-0000-0000-0000-0000000000c2'''), '0', 'Goûts effacés');
select public.set_my_tastes(false);
select public.log_interest(p_product => pg_temp.prod('Ordinateur 1'));
select is(pg_temp.val('select count(*) from private.tastes where user_id = ''00000000-0000-0000-0000-0000000000c2'''), '0', 'Coupé : plus rien n''est gardé');
select is(public.my_tastes() ->> 'on', 'false', 'Le choix est retenu');
select throws_ok('select * from private.tastes', '42501', null, 'Les goûts ne se lisent pas directement');

-- Réglage
select throws_ok($$select public.admin_update_settings('{"reco.taste": {"on": false}}')$$, '42501', null, 'Réservé à la permission Paramètres');
select pg_temp.be('a1');
select throws_ok($$select public.admin_update_settings('{"reco.taste": {"on": true, "same": 5, "near": 3, "other": 3}}')$$, '22023', null, 'Le total doit faire dix');
select public.admin_update_settings('{"reco.taste": {"on": false, "same": 5, "near": 3, "other": 2}}');
select is(public.my_feed(), '{}'::uuid[], 'Fonction coupée : ordre habituel');
select is(public.site_feed(), '[]', 'Fonction coupée : recommandés habituels');
select * from finish();
rollback;
