-- Avis : photo, anonymat ; aperçus selon le côté (20261230110000).
begin;
create extension if not exists pgtap with schema extensions;
select plan(28);
alter sequence public.order_number_seq restart with 1;
update public.app_settings set value = '{"orange_money": {"enabled": true, "number": "+22670000010", "holder": "BurkiBuy"}, "moov_money": {"enabled": false, "number": "+22660000010"}}'
where key = 'payments.mobile_money';
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'faso@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.profiles set whatsapp_e164 = '+22670000003', first_name = 'Mariam', last_name = 'Zongo' where id = '00000000-0000-0000-0000-0000000000c3';
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c3', 'Maison', 'Ouagadougou', 'Gounghin', 'Pharmacie');
create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.shop(p text) returns uuid language sql security definer as
$$ select id from public.shops where owner_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
create function pg_temp.lines(p text, q integer) returns jsonb language sql security definer as
$$ select jsonb_build_array(jsonb_build_object('variant_id', v.id, 'quantity', q)) from public.product_variants v join public.products p2 on p2.id = v.product_id
   where p2.name = p order by v.position, v.id limit 1 $$;
create function pg_temp.ord(p text) returns uuid language sql security definer as $$ select id from public.orders where number = p $$;
create function pg_temp.o(p text) returns public.orders language sql security definer as $$ select * from public.orders where number = p $$;
create function pg_temp.notes(p text, c text) returns integer language sql security definer as
$$ select count(*)::integer from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c $$;
create function pg_temp.bal(p text) returns text language sql security definer as
$$ select available || '/' || pending || '/' || debt from private.shop_balance(pg_temp.shop(p)) $$;
create function pg_temp.paid(p text) returns integer language sql security definer as $$ select private.order_paid(pg_temp.ord(p)) $$;
create function pg_temp.rdays(p text) returns integer language sql security definer as $$ select private.order_return_days(pg_temp.ord(p)) $$;
create function pg_temp.set(k text, v text) returns void language sql security definer as $$ update public.app_settings set value = v::jsonb where key = k $$;
create function pg_temp.file(b text, p text) returns text language sql security definer as
$$ insert into storage.objects (bucket_id, name) values (b, p) returning name $$;

create function pg_temp.sell(p_q integer, p_pay text) returns uuid language plpgsql as $$
declare v uuid;
begin
  perform pg_temp.as_user('c3');
  perform public.add_to_cart(pg_temp.prod('Robe'), pg_temp.lines('Robe', p_q));
  v := pg_temp.ord(public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001') #>> '{orders,0,number}');
  if p_pay = 'mobile' then
    perform pg_temp.as_user('a1');
    perform public.record_payment(v, (public.get_order(v) ->> 'balance_fcfa')::integer, 'orange_money', gen_random_uuid(), 'OM' || left(v::text, 8));
  end if;
  if p_pay = 'none' then return v; end if;
  perform pg_temp.as_user('c1');
  perform public.my_shop_order_step(v, 'confirm');
  perform public.my_shop_order_step(v, 'ready');
  perform public.my_shop_order_step(v, 'depart');
  perform public.my_shop_order_step(v, 'deliver', null, case when p_pay = 'cash' then 'cash' end);
  return v;
end $$;
create function pg_temp.st(k text) returns text language sql as $$ select public.my_shop_stats(current_date - 29, current_date) #>> string_to_array(k, ',') $$;

set local role authenticated;
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true, 'Belleville', null, true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Robe', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[]', '[]', '{}', 9, 1);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Foulard', 'price_fcfa', 3000, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[]', '[]', '{}', 0, 1);

select pg_temp.as_user('a1');
select public.admin_set_shop_cod(pg_temp.shop('c1'), true);

create temp table a on commit drop as select pg_temp.sell(1, 'cash') as id;
reset role;
update public.profiles set first_name = 'Ali', last_name = 'Zongo', avatar_path = id::text || '/moi.jpg' where id = (select owner_id from public.orders where id = (select id from a));
insert into storage.objects (bucket_id, name) select 'avatars', avatar_path from public.profiles where avatar_path is not null;
create temp table i on commit drop as select x.id, x.product_id from public.order_items x where x.order_id = (select id from a);
grant select on i, a to authenticated, anon;
set local role authenticated;

-- 1. Avis avec photo, puis anonyme.
select pg_temp.as_user('c3');
select public.submit_review((select id from i), 5, 'Très bien');
create function pg_temp.av(k text) returns text language sql as $$ select public.product_reviews_list((select product_id from i)) #>> string_to_array('items,0,' || k, ',') $$;
select is(pg_temp.av('author') || '/' || pg_temp.av('initials'), 'Ali Z./AZ', 'nom court et initiales');
select ok(pg_temp.av('avatar') like '%/moi.jpg', 'photo du client');
set local role anon;
select is((select count(*)::integer from storage.objects where bucket_id = 'avatars'), 1, 'visiteur : photo lisible');
set local role authenticated;
select pg_temp.as_user('c3');
select public.submit_review((select id from i), 4, 'Très bien', true);
select is(pg_temp.av('author') || '/' || pg_temp.av('initials'), 'A*i Z***o/AZ', 'anonyme : première et dernière lettres');
select is(pg_temp.av('avatar'), null, 'anonyme : pas de photo');
select is(public.get_order((select id from a)) #>> '{items,0,review,anonymous}', 'true', 'le client retrouve son choix');
select is(public.site_shop(pg_temp.shop('c1')) #>> '{avis,0,author}', 'A*i Z***o', 'page de la boutique');
select public.submit_review((select id from i), 3, 'Bien');
select is(pg_temp.av('author') || '/' || pg_temp.av('rating'), 'A*i Z***o/3', 'ancienne application : choix gardé');
set local role anon;
select is((select count(*)::integer from storage.objects where bucket_id = 'avatars'), 0, 'visiteur : photo privée');
reset role;
select is(private.mask_name('  Li  A Bêmaléra '), 'L* A B******a', 'noms courts et accents');
set local role authenticated;
select pg_temp.as_user('a1');
select is(public.admin_list_reviews() #>> '{0,anonymous}', 'true', 'équipe : avis signalé anonyme');

-- 2. Aperçus.
select is(public.peek('order', (select id from a), 'team') ->> 'can_open', 'true', 'équipe : commande');
select ok(public.peek('customer', (select id from a), 'team') ->> 'name' like '%Ali%', 'équipe : client par la commande');
select is(public.peek('product', (select product_id from i), 'team') ->> 'stock', '8', 'équipe : article et stock');
select is(public.peek('shop', (select id from a), 'team') ->> 'name', 'Awa Mode', 'équipe : boutique par la commande');
select pg_temp.as_user('c1');
select is(public.peek('order', (select id from a), 'shop') ->> 'total_fcfa', '18000', 'vendeur : montant sans livraison');
select is(public.peek('order', (select id from a), 'shop') ? 'customer_id', false, 'vendeur : pas d''identifiant du client');
select is(public.peek('customer', (select id from a), 'shop') #>> '{stats,orders_count}', '1', 'vendeur : ce client chez lui');
select is(public.peek('customer', (select id from a), 'shop') ? 'whatsapp', false, 'vendeur : pas de téléphone');
select is(public.peek('customer', (select id from a), 'client'), null, 'côté client : aucun client');
select throws_ok($$select public.peek('order', (select id from a), 'team')$$, '42501', null, 'vendeur : pas le côté équipe');
select pg_temp.as_user('c3');
select is(public.peek('order', (select id from a)) ->> 'total_fcfa', '19000', 'client : sa commande');
select is(public.peek('product', (select product_id from i)) ? 'stock', false, 'client : pas de stock');
select is(public.peek('shop', pg_temp.shop('c1')) ->> 'name', 'Awa Mode', 'client : boutique');
select is(public.peek('order', (select id from a), 'shop'), null, 'client : pas le côté vendeur');
select throws_ok($$select public.peek('autre', gen_random_uuid())$$, '22023', null, 'genre inconnu');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is(public.peek('product', (select product_id from i)) ->> 'name', 'Robe', 'visiteur : article public');
select is(public.peek('order', (select id from a)), null, 'visiteur : aucune commande');
reset role;
select * from finish();
rollback;
