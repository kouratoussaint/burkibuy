-- Audit de l'application : panier regroupé, réponses aux avis signées, frais de livraison de la fiche (B63 à B65).
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);
-- Ces boutiques prennent le paiement à la livraison (réglage du 29/12/2026 : coupé par défaut pour les nouvelles).
update public.app_settings set value = 'true' where key = 'payments.cod_default';
alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'faso@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c4', 'autre@test.bf', now());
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
create function pg_temp.notes(p text, c text) returns integer language sql security definer as
$$ select count(*)::integer from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c $$;
create function pg_temp.bal(p text) returns text language sql security definer as
$$ select available || '/' || pending || '/' || debt from private.shop_balance(pg_temp.shop(p)) $$;
create function pg_temp.stock(p text) returns integer language sql security definer as $$ select on_hand from public.product_stock where product_id = pg_temp.prod(p) $$;
create function pg_temp.item(p uuid) returns uuid language sql security definer as $$ select id from public.order_items where order_id = p limit 1 $$;
create function pg_temp.shift(p uuid, h integer) returns void language sql security definer as
$$ update public.return_requests set due_at = due_at - make_interval(hours => h), contest_until = contest_until - make_interval(hours => h) where id = p $$;
create function pg_temp.watch() returns integer language sql security definer as $$ select private.watch_returns() $$;
create function pg_temp.set(k text, v text) returns void language sql security definer as
$$ insert into public.app_settings (key, value) values (k, v::jsonb) on conflict (key) do update set value = excluded.value $$;
create function pg_temp.sell(p_shop text, p_prod text, p_pay text) returns uuid language plpgsql as $$
declare
  v uuid;
begin
  perform pg_temp.as_user('c3');
  perform public.add_to_cart(pg_temp.prod(p_prod), pg_temp.lines(p_prod, 1));
  v := pg_temp.ord(public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001') #>> '{orders,0,number}');
  if p_pay = 'mobile' then
    perform pg_temp.as_user('a1');
    perform public.record_payment(v, (public.admin_order_group(v) ->> 'total_fcfa')::integer, 'orange_money', gen_random_uuid(), 'OM' || left(v::text, 8));
  end if;
  perform pg_temp.as_user(p_shop);
  perform public.my_shop_order_step(v, 'confirm');
  perform public.my_shop_order_step(v, 'ready');
  perform public.my_shop_order_step(v, 'depart');
  if p_pay = 'mobile' then perform public.my_shop_order_step(v, 'deliver'); else perform public.my_shop_order_step(v, 'deliver', null, 'cash'); end if;
  return v;
end $$;
create function pg_temp.ask(p uuid, p_wish text) returns uuid language plpgsql as $$
begin
  perform pg_temp.as_user('c3');
  return public.create_return_request(pg_temp.item(p), 'size', p_wish, 'Trop serrée', p || '/aaaa.jpg');
end $$;
create function pg_temp.holds(p uuid) returns boolean language sql security definer as $$ select private.return_holds(r) from public.return_requests r where id = p $$;
create function pg_temp.stage(p uuid) returns text language sql security definer as $$ select private.return_stage(r) from public.return_requests r where id = p $$;
insert into public.products (id, slug, name, price_fcfa, status) values ('90000000-0000-4000-8000-000000000001', 'gourde', 'Gourde', 4000, 'draft');
insert into public.product_variants (product_id, sku, position) values ('90000000-0000-4000-8000-000000000001', 'G1', 1);

set local role authenticated;
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true, 'Belleville', null, true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Robe', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[{"name": "Vert"}]', '["M", "L"]', '{}', 8, 2);
select pg_temp.as_user('c2');
select public.open_shop('Faso Électro', 'company', 'Ouagadougou', '+22670000002', true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Bouilloire', 'price_fcfa', 12500, 'shop_id', pg_temp.shop('c2'), 'publish', true), '[]', '[]', '{}', 5, 1);
reset role;
create function pg_temp.line(p text, v integer, q integer) returns jsonb language sql security definer as
$$ select jsonb_build_array(jsonb_build_object('variant_id', x.id, 'quantity', q)) from public.product_variants x where x.product_id = pg_temp.prod(p)
   order by x.position, x.id offset v limit 1 $$;
create function pg_temp.cart() returns text language sql security definer as
$$ select coalesce(string_agg(i.title || ' ' || l.quantity, ', ' order by i.created_at), 'vide') from public.cart_items i
   join public.cart_item_lines l on l.cart_item_id = i.id where i.owner_id = '00000000-0000-0000-0000-0000000000c3' $$;

-- 1. Panier : même article et même option = une ligne.
set local role authenticated;
select pg_temp.as_user('c3');
create temp table c on commit drop as select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.line('Robe', 0, 1)) as a;
select is(public.add_to_cart(pg_temp.prod('Robe'), pg_temp.line('Robe', 0, 2)), (select a from c), 'deuxième ajout : la même ligne');
select is(pg_temp.cart(), 'Robe 3', 'quantités additionnées');
select isnt(public.add_to_cart(pg_temp.prod('Robe'), pg_temp.line('Robe', 1, 1)), (select a from c), 'autre taille : ligne à part');
select isnt(public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.line('Bouilloire', 0, 1)), (select a from c), 'autre article : ligne à part');
select is(pg_temp.cart(), 'Robe 3, Robe 1, Bouilloire 1', 'trois lignes');
select pg_temp.as_user('c4');
select isnt(public.add_to_cart(pg_temp.prod('Robe'), pg_temp.line('Robe', 0, 1)), (select a from c), 'panier d''une autre personne : jamais touché');
select is(pg_temp.cart(), 'Robe 3, Robe 1, Bouilloire 1', 'panier du premier client inchangé');
select throws_ok($$select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.line('Robe', 0, 0))$$, '22023', null, 'quantité nulle refusée');
select pg_temp.as_user('c3');
reset role;
delete from public.cart_items;

-- 2. Avis : chacun signe sa réponse.
set local role authenticated;
create temp table t on commit drop as select pg_temp.sell('c1', 'Robe', 'mobile') as o1, pg_temp.sell('c2', 'Bouilloire', 'cash') as o2, null::uuid as r1, null::uuid as r2;
select pg_temp.as_user('c3');
select lives_ok($$select public.submit_review(pg_temp.item((select o1 from t)), 5, 'Très belle robe')$$, 'avis sur la robe');
select lives_ok($$select public.submit_review(pg_temp.item((select o2 from t)), 2, 'Fuit un peu')$$, 'avis sur la bouilloire');
reset role;
update t set r1 = (select id from public.product_reviews where product_id = pg_temp.prod('Robe')), r2 = (select id from public.product_reviews where product_id = pg_temp.prod('Bouilloire'));
set local role authenticated;
select throws_ok($$select public.seller_review_reply((select r1 from t), 'Moi')$$, 'P0002', 'Avis introuvable.', 'client : pas de réponse');
select pg_temp.as_user('c1');
select throws_ok($$select public.seller_review_reply((select r2 from t), 'Moi')$$, 'P0002', 'Avis introuvable.', 'avis d''une autre boutique : refus');
select throws_ok($$select public.seller_review_reply((select r1 from t), repeat('a', 501))$$, '22023', 'Réponse : 500 caractères au plus.', 'réponse trop longue');
select is(public.seller_review_reply((select r1 from t), ' Merci Mariam ! ') ->> 'reply', 'Merci Mariam !', 'le vendeur répond');
select is(public.product_reviews_list(pg_temp.prod('Robe')) #>> '{items,0,reply_by}', 'Awa Mode', 'réponse signée de la boutique');
select is(public.site_shop(pg_temp.shop('c1')) #>> '{avis,0,reply_by}', 'Awa Mode', 'page de la boutique : même signature');
select public.seller_review_reply((select r1 from t), null);
select is(public.product_reviews_list(pg_temp.prod('Robe')) #>> '{items,0,reply_by}', null, 'réponse supprimée');
select public.seller_review_reply((select r1 from t), 'Merci beaucoup');
select is(pg_temp.notes('c3', 'review.replied'), 1, 'client prévenu une seule fois');
select pg_temp.as_user('a1');
select lives_ok($$select public.admin_review_reply((select r2 from t), 'Nous voyons avec le vendeur.')$$, 'l''équipe répond');
select is(public.product_reviews_list(pg_temp.prod('Bouilloire')) #>> '{items,0,reply_by}', 'BurkiBuy', 'réponse signée BurkiBuy');
select pg_temp.as_user('c2');
select throws_ok($$select public.seller_review_reply((select r2 from t), 'Moi')$$, '22023', 'BurkiBuy a déjà répondu à cet avis.', 'réponse de BurkiBuy gardée');
select ok(public.marketplace_info() @> '{"review_replies": true}', 'option lue par l''application');
select pg_temp.as_user('a1');
select lives_ok($$select public.admin_update_settings('{"marketplace.review_replies": false}')$$, 'option réglable');
select pg_temp.as_user('c1');
select throws_ok($$select public.seller_review_reply((select r1 from t), 'Encore')$$, '42501', 'Les réponses aux avis sont coupées pour le moment.', 'option coupée');
reset role;
update public.product_reviews set status = 'hidden', hidden_reason = 'Essai' where id = (select r1 from t);
select pg_temp.set('marketplace.review_replies', 'true');
set local role authenticated;
select throws_ok($$select public.seller_review_reply((select r1 from t), 'Encore')$$, 'P0002', 'Avis introuvable.', 'avis masqué : pas de réponse');
reset role;

-- 3. Frais de livraison, sans compte.
select pg_temp.set('delivery.city_fees', '{"Ouagadougou": 1500}');
select pg_temp.set('delivery.default_fee', '2000');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is(public.delivery_fee_for('ouagadougou '), 1500, 'tarif de la ville');
select is(public.delivery_fee_for('Banfora'), 2000, 'tarif des autres villes');
select is(public.delivery_fee_for(), 2000, 'sans ville : tarif général');
select throws_ok($$select public.seller_review_reply(gen_random_uuid(), 'x')$$, '42501', null, 'réponse : connexion demandée');
reset role;
select ok(not has_function_privilege('anon', 'private.reply_author(public.product_reviews)', 'execute'), 'fonction interne fermée');

select * from finish();
rollback;
