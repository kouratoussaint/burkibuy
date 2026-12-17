-- Lot C3 : promotions groupées (prix promotionnel écrit sur les articles) et codes promo appliqués à la commande.
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'gerant@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'), ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
update public.profiles set whatsapp_e164 = '+22670000001', last_name = 'Ouédraogo' where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set whatsapp_e164 = '+22670000002', last_name = 'Sawadogo' where id = '00000000-0000-0000-0000-0000000000c2';
insert into public.categories (id, slug, name, status) values ('10000000-0000-0000-0000-000000000001', 'hauts', 'Hauts', 'published');
insert into public.products (id, slug, name, status, price_fcfa, category_id) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000, '10000000-0000-0000-0000-000000000001'),
  ('20000000-0000-0000-0000-000000000002', 'polo', 'Polo', 'published', 8000, '10000000-0000-0000-0000-000000000001'),
  ('20000000-0000-0000-0000-000000000003', 'casquette', 'Casquette', 'published', 3000, null);
insert into public.product_variants (id, product_id, sku, size, price_fcfa) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M', null),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TS-XL', 'XL', 6000),
  ('30000000-0000-0000-0000-000000000003', '20000000-0000-0000-0000-000000000003', 'CA', null, null);

-- Promotion groupée : -20 % sur la catégorie « Hauts ».
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((public.admin_create_promotion('Fin d''année', 'percent', 20, p_category_id => '10000000-0000-0000-0000-000000000001')
           ->> 'products')::int, 2, 'deux articles en promotion');
reset role;
select is((select promo_price_fcfa from public.products where slug = 'tshirt'), 4000, 'T-shirt : 4 000');
select is((select promo_price_fcfa from public.products where slug = 'polo'), 6400, 'Polo : 6 400');
select is((select promo_price_fcfa from public.product_variants where sku = 'TS-XL'), 4800, 'prix par taille : XL à 4 800');
select is((select promo_price_fcfa from public.products where slug = 'casquette'), null, 'hors catégorie : inchangé');
set local role authenticated;
select is((public.admin_list_promotions() -> 0 ->> 'state'), 'active', 'promotion en cours');
select lives_ok($$select public.admin_end_promotion((select id from public.promotions limit 1))$$, 'promotion terminée');
reset role;
select is((select count(*)::int from public.products where promo_price_fcfa is not null), 0, 'prix normaux rétablis');
select is((select promo_price_fcfa from public.product_variants where sku = 'TS-XL'), null, 'prix par taille rétabli');

-- Codes promo.
set local role authenticated;
select lives_ok($$select public.admin_save_promo_code('{"code":"tabaski25","kind":"percent","value":25,"min_order_fcfa":5000,"max_uses":2}')$$,
  'code créé (mis en majuscules)');
select lives_ok($$select public.admin_save_promo_code('{"code":"MOINS1000","kind":"amount","value":1000}')$$, 'code montant');
select throws_ok($$select public.admin_save_promo_code('{"code":"TABASKI25","kind":"amount","value":500}')$$, '22023',
  'Le code TABASKI25 existe déjà.', 'code en double');

-- Client : vérification au panier, puis commande avec code.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000003', '[{"variant_id":"30000000-0000-0000-0000-000000000003","quantity":1}]');
select is(public.check_promo_code('tabaski25') ->> 'error', U&'Ce code est valable dès 5\202F000 FCFA d''articles.', 'minimum non atteint');
select public.add_to_cart('20000000-0000-0000-0000-000000000003', '[{"variant_id":"30000000-0000-0000-0000-000000000003","quantity":1}]');
select is((public.check_promo_code('TABASKI25') ->> 'discount_fcfa')::int, 1500, 'remise prévue : 25 % de 6 000');
select is((public.place_order(gen_random_uuid(), 'pickup', p_expected_total_fcfa => 4500, p_promo_code => 'tabaski25')
           ->> 'total_fcfa')::int, 4500, 'commande à 4 500 avec le code');
select is((public.get_order((select id from public.orders limit 1)) ->> 'promo_code'), 'TABASKI25', 'code sur la commande');
select public.add_to_cart('20000000-0000-0000-0000-000000000003', '[{"variant_id":"30000000-0000-0000-0000-000000000003","quantity":2}]');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup', p_promo_code => 'TABASKI25')$$, '22023',
  'Vous avez déjà utilisé ce code promo.', 'une fois par client');
select is(public.check_promo_code('INCONNU') ->> 'error', 'Ce code promo n''existe pas.', 'code inconnu');

-- Essais limités : 10 par heure.
select public.check_promo_code('X' || g) from generate_series(1, 7) g;
select throws_ok($$select public.check_promo_code('ENCORE')$$, '22023', 'Trop d''essais de code promo. Réessayez dans une heure.',
  'essais limités');

-- Compteur d'utilisations côté équipe.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select (e ->> 'uses')::int from jsonb_array_elements(public.admin_list_promo_codes()) e where e ->> 'code' = 'TABASKI25'),
  1, 'une utilisation comptée');

select * from finish();
rollback;
