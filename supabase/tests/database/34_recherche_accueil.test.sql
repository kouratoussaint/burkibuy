-- Lot 10.3 : bannières de l'accueil, recherches tendances.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$insert into public.home_banners (title, subtitle, link_kind, position) values
  ('Soldes de fin d''année', 'Jusqu''à −30 %', 'promo', 0),
  ('Bientôt', null, 'newest', 1)$$, 'L''équipe crée des bannières');
update public.home_banners set starts_at = now() + interval '2 days' where title = 'Bientôt';
select throws_ok($$insert into public.home_banners (title, link_kind) values ('Lien vide', 'product')$$, '23514', NULL,
  'Lien vers un article : article obligatoire');
select is((select count(*)::int from public.home_banners), 2, 'L''équipe voit aussi les bannières à venir');
reset role;

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select array_agg(title)::text from public.home_banners), '{"Soldes de fin d''année"}', 'Visiteur : bannières en cours seulement');
select throws_ok($$insert into public.home_banners (title) values ('Pirate')$$, '42501', NULL, 'Visiteur : aucune écriture');

select public.log_search('  T-shirt  ');
select public.log_search('t-shirt');
select public.log_search('T-SHIRT');
select public.log_search('casquette');
select public.log_search('70123456');
select public.log_search('awa@test.bf');
reset role;
select is((select count(*)::int from private.search_terms), 2, 'Numéros et adresses e-mail ignorés');
set local role anon;
select is((select array_agg(t) from public.trending_searches() t), '{t-shirt}'::text[], 'Tendance : terme recherché 3 fois');
select throws_ok($$select * from private.search_terms$$, '42501', NULL, 'Compteurs illisibles par un visiteur');
reset role;
select is((select count(*)::int from private.audit_logs where entity = 'public.home_banners'), 3, 'Bannières journalisées');

select * from finish();
rollback;
