-- Lot 10.3 : bannières de l'accueil, recherches tendances.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
-- S1 (M3) : seuls les mots qui trouvent un article en ligne comptent.
insert into public.products (slug, name, description, status) values
  ('t-shirt-coton', 'T-shirt coton', 'Col rond', 'published'),
  ('casquette-brodee', 'Casquette brodée', null, 'published'),
  ('robe-brouillon', 'Robe wax', null, 'draft');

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

-- Trois appareils différents (adresse hachée), dont un qui cherche deux fois le même mot.
set local request.headers = '{"x-forwarded-for":"41.1.1.1, 10.0.0.1"}';
select public.log_search('  T-shirt  ');
select public.log_search('t-shirt');
set local request.headers = '{"x-forwarded-for":"41.1.1.2"}';
select public.log_search('t-shirt');
select public.log_search('casquette');
select public.log_search('70123456');
select public.log_search('awa@test.bf');
select public.log_search('insulte');
select public.log_search('robe');
set local request.headers = '{"cf-connecting-ip":"41.1.1.3"}';
select public.log_search('T-SHIRT');
reset role;
select is((select count(*)::int from private.search_terms), 2, 'Numéros, adresses e-mail et mots sans article (ou en brouillon) ignorés');
select is((select hits from private.search_terms where term = 't-shirt'), 3, 'Un appareil compte une fois par jour');
set local role anon;
select is((select array_agg(t) from public.trending_searches() t), '{t-shirt}'::text[], 'Tendance : terme recherché par 3 appareils');
reset role;
select ok(not exists (select 1 from private.search_seen where who like '%41.1.1%'), 'L''adresse IP n''est jamais enregistrée');
-- « Masquer ce mot » (console, catalog.manage).
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.admin_set_search_term_hidden('T-shirt', true);
select is((select count(*)::int from public.trending_searches()), 0, 'Mot masqué : retiré des tendances');
select is((select jsonb_array_length(public.admin_search_trends() -> 'hidden')), 1, 'La console liste les mots masqués');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.admin_set_search_term_hidden('casquette', true)$$, '42501', NULL, 'Masquer un mot : réservé à l''équipe');
reset role;
set local role anon;
select throws_ok($$select * from private.search_terms$$, '42501', NULL, 'Compteurs illisibles par un visiteur');
reset role;
select is((select count(*)::int from private.audit_logs where entity = 'public.home_banners'), 3, 'Bannières journalisées');

select * from finish();
rollback;
