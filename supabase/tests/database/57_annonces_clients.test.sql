-- Lot C5 : annonces aux clients (catégorie Promotions), publics et limite par semaine.
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

insert into auth.users (id, email, is_anonymous) values ('00000000-0000-0000-0000-0000000000a1', 'gerant@test.bf', false),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', false), ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf', false),
  ('00000000-0000-0000-0000-0000000000c3', null, true);
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.favorites (user_id, product_id) values ('00000000-0000-0000-0000-0000000000c2', '20000000-0000-0000-0000-000000000001');
insert into public.notification_preferences (user_id, promotions) values ('00000000-0000-0000-0000-0000000000c1', false)
on conflict (user_id) do update set promotions = false;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((public.announcement_preview('all') ->> 'recipients')::int, 2, 'tous : 2 clients (invités et équipe exclus)');
select is((public.announcement_preview('favorites', '20000000-0000-0000-0000-000000000001') ->> 'recipients')::int, 1,
  'favori : 1 client');
select is((public.announcement_preview('loyal') ->> 'recipients')::int, 0, 'fidèles : aucun');
select is((public.send_announcement('Nouvelle collection', 'Les nouveaux T-shirts sont arrivés !', 'all') ->> 'recipients')::int,
  2, 'annonce envoyée à 2');
reset role;
select is((select count(*)::int from public.notifications where template_code = 'promo.announcement'), 1,
  'un seul reçu : l''autre a coupé les promotions');
select is((select title || ' / ' || body from public.notifications where template_code = 'promo.announcement'),
  'Nouvelle collection / Les nouveaux T-shirts sont arrivés !', 'titre et message');
set local role authenticated;
select lives_ok($$select public.send_announcement('Promo', 'Le T-shirt est en promotion.', 'favorites',
  '20000000-0000-0000-0000-000000000001')$$, 'deuxième annonce');
select throws_ok($$select public.send_announcement('Encore', 'Une troisième annonce.', 'all')$$, '22023',
  'Limite atteinte : 2 annonce(s) sur 7 jours (réglable dans Paramètres).', 'limite par semaine');
select ok(jsonb_path_exists(public.list_announcements(), '$[*] ? (@.product == "T-shirt")'), 'historique');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.send_announcement('Test', 'Message de test', 'all')$$, '42501',
  'Permission insuffisante.', 'client : refusé');

select * from finish();
rollback;
