-- Lot F1 (maquettes FP) : réglages d'affichage publics, stock disponible lisible par la boutique,
-- quantité plafonnée au stock et au maximum par article dans le devis (panier et commande).
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 't-shirt', 'T-shirt', 'published', 5000),
  ('20000000-0000-0000-0000-000000000002', 'brouillon', 'Brouillon', 'draft', 5000);
insert into public.product_variants (id, product_id, sku, size, position) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M', 1),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TS-L', 'L', 2);
update public.product_stock set on_hand = 5, reserved = 2 where product_id = '20000000-0000-0000-0000-000000000001';

-- Réglages publics (lus par l'application, visiteurs compris).
set local role anon;
select is((select count(*)::int from public.app_settings where key in ('shop.discount_as_amount', 'shop.sales_badge_min',
  'shop.sales_badge_cards', 'shop.sales_badge_product', 'share.message', 'share.app_url', 'orders.limit_qty_to_stock',
  'orders.max_qty_per_item', 'product.low_stock_note')), 9, 'les 9 réglages d''affichage sont publics');
select is((select value from public.app_settings where key = 'shop.discount_as_amount'), 'true'::jsonb, 'remise en montant par défaut');
select is((select value from public.app_settings where key = 'shop.sales_badge_min'), '10'::jsonb, 'ventes affichées à partir de 10');
select is(public.product_available('20000000-0000-0000-0000-000000000001'), 3, 'stock disponible : en stock − réservé');
select is(public.product_available('20000000-0000-0000-0000-000000000002'), null, 'article non publié : rien n''est dit');
reset role;

-- Réglage en console : entier positif.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select public.admin_update_settings('{"shop.sales_badge_min": 5, "shop.discount_as_amount": false,
  "share.message": "Découvre {nom} : {prix} {lien}"}')$$, 'réglages enregistrés');
select is((select value from public.app_settings where key = 'shop.sales_badge_min'), '5'::jsonb, 'seuil des ventes modifié');
select throws_ok($$select public.admin_update_settings('{"shop.sales_badge_min": -1}')$$, '22023', null, 'seuil négatif refusé');
select throws_ok($$select public.admin_update_settings('{"orders.max_qty_per_item": "dix"}')$$, '22023', null, 'maximum non numérique refusé');

-- Devis : la quantité ne dépasse pas le stock disponible.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select lives_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2},{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]')$$,
  '3 pièces pour 3 disponibles');
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":4}]')$$, '22023', 'Plus que 3 en stock pour cet article.',
  'au-delà du stock disponible : refusé');
select throws_ok($$select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":4}]')$$, '22023', 'Plus que 3 en stock pour cet article.',
  'le panier passe par la même règle');
reset role;
update public.product_stock set reserved = 5 where product_id = '20000000-0000-0000-0000-000000000001';
set local role authenticated;
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]')$$, '22023', 'Article épuisé pour le moment.',
  'article épuisé');

-- Limite désactivée : commande au-delà du stock possible ; maximum par article réglé.
reset role;
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';
update public.app_settings set value = '2' where key = 'orders.max_qty_per_item';
set local role authenticated;
select lives_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]')$$, 'limite au stock désactivée');
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2},{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]')$$,
  '22023', '2 au plus par commande pour cet article.', 'maximum par article');

-- Le cœur du devis n'est pas appelable directement.
select throws_ok($$select private.compute_quote_core('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]', null, null, null, '{}', false)$$, '42501', null,
  'le cœur du devis reste privé');
reset role;

select * from finish();
rollback;
