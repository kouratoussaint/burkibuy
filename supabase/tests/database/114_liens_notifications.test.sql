-- Liens des notifications (20270102050000).
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);
select is(private.notice_data('return.done', '{"route": "/commandes/1", "return_id": "r1"}') ->> 'route', '/profil/retours/r1', 'Retour : le retour lui-même');
select is(private.notice_data('shop.low_stock', '{"route": "/ma-boutique/articles", "product_id": "p1"}') ->> 'route', '/ma-boutique/article/p1', 'Stock bas : l''article');
select is(private.notice_data('shop.order_received', '{"route": "/ma-boutique/commandes/1"}') ->> 'route', '/ma-boutique/commandes/1', 'Un lien précis est gardé');
select is(private.notice_data('shop.badge_approved', '{"shop_id": "s"}') ->> 'route', '/ma-boutique/badge', 'Vérification');
select is(private.notice_data('shop.suspended', null) ->> 'route', '/ma-boutique', 'Suspension');
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now());
select is((select data ->> 'route' from public.notifications where template_code = 'team.customer.created' and user_id = '00000000-0000-0000-0000-0000000000a1' order by created_at desc limit 1),
  '/admin/clients/00000000-0000-0000-0000-0000000000c1', 'Nouveau client : sa fiche');
insert into public.categories (id, name, slug, status, position) values ('c0000000-0000-4000-8000-000000000001', 'Mode essai', 'mode-essai', 'published', 900);
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000c1", "role": "authenticated"}', true);
set local role authenticated;
select public.open_shop('Awa Mode', 'individual', 'Ouagadougou', '+22670000001', true);
select public.create_product_full(jsonb_build_object('category_id', 'c0000000-0000-4000-8000-000000000001', 'name', n, 'price_fcfa', p, 'shop_id', public.my_shop() #>> '{id}', 'publish', true), '[]', '[]', '{}', 20, 1)
from (values ('Robe', 20000), ('Sac', 10000), ('Pagne', 5000)) x (n, p);
select public.create_shop_promotion('percent', 20, array[pg_temp.prod('Robe'), pg_temp.prod('Sac')], null, now() + interval '3 days');
reset role;
select is((select private.daily_message('deal', private.faso_day()) ->> 'route'), '/offre-du-jour?article=' || pg_temp.prod('Robe'), 'Offre du jour : l''article annoncé est dans le lien');
select is(public.daily_offer(pg_temp.prod('Sac')) ->> 'product_id', pg_temp.prod('Sac')::text, 'La page montre l''article annoncé');
select is(public.daily_offer(pg_temp.prod('Pagne')) ->> 'product_id', pg_temp.prod('Robe')::text, 'Plus en promotion : la meilleure promo');
select is(public.daily_offer() ->> 'product_id', pg_temp.prod('Robe')::text, 'Sans article : la meilleure promo');
select ok(position('''&''' in pg_get_functiondef('private.send_daily()'::regprocedure)) > 0, 'Le suivi s''ajoute sans casser le lien');
select * from finish();
rollback;
