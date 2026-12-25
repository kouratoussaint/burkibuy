-- Lot 7.1 : prix et promotions des articles de la boutique (D20), commande sans grille.
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);
-- Frais de départ (1 000 F, V2) retirés : l'essai règle les siens.
update public.app_settings set value = 'null' where key = 'delivery.default_fee';
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Maison', 'Ouagadougou', 'Gounghin', 'Marché');

-- T-shirt Burkina : 5 000 ; XXL 5 500 ; promotion à 4 000 en cours (sauf XXL : 5 000 propre).
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt-burkina', 'T-shirt Burkina', 'published', 5000),
  ('20000000-0000-0000-0000-000000000002', 'polo', 'Polo', 'published', null);
insert into public.product_variants (id, product_id, sku, size, price_fcfa, promo_price_fcfa) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TB-M', 'M', null, null),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TB-XXL', 'XXL', 5500, 5000),
  ('30000000-0000-0000-0000-000000000009', '20000000-0000-0000-0000-000000000002', 'PO-M', 'M', null, null);

select is((select (regular, current_price, on_promo)::text from private.variant_price('30000000-0000-0000-0000-000000000001', now())),
  '(5000,5000,f)', 'Prix de l''article, sans promotion');
select is((select (regular, current_price, on_promo)::text from private.variant_price('30000000-0000-0000-0000-000000000002', now())),
  '(5500,5000,t)', 'Prix et promotion propres à la variante');
select throws_ok($$update public.products set promo_price_fcfa = 6000 where slug = 'tshirt-burkina'$$, '23514', null,
  'Promotion au-dessus du prix refusée');
select throws_ok($$update public.products set promo_starts_at = now(), promo_ends_at = now() - interval '1 day'
  where slug = 'tshirt-burkina'$$, '23514', null, 'Fin de promotion avant le début refusée');

update public.products set promo_price_fcfa = 4000, promo_starts_at = now() - interval '1 day',
  promo_ends_at = now() + interval '7 days' where slug = 'tshirt-burkina';
select is((select (regular, current_price, on_promo)::text from private.variant_price('30000000-0000-0000-0000-000000000001', now())),
  '(5000,4000,t)', 'Promotion de l''article en cours');
select is((select (current_price, on_promo)::text from private.variant_price('30000000-0000-0000-0000-000000000001', now() + interval '8 days')),
  '(5000,f)', 'Promotion terminée : prix normal');
select is((select (current_price, on_promo)::text from private.variant_price('30000000-0000-0000-0000-000000000002', now())),
  '(5000,t)', 'La promotion propre à la variante prime');
select is((select (current_price, on_promo)::text from private.variant_price('30000000-0000-0000-0000-000000000001', now() - interval '2 days')),
  '(5000,f)', 'Avant le début : prix normal');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select count(*)::int from public.pricing_rule_sets where status = 'active'), 0, 'Aucune grille publiée');
select is(public.compute_quote('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2},{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]')
  - 'variants' - 'product_id' - 'priced_at' - 'zones' - 'setup',
  '{"rule_set":null,"quantity":3,"unit_fcfa":4333,"total_fcfa":13000,"setup_fcfa":0,"articles_fcfa":13000,
    "discount_fcfa":0,"discount_percent":0,"promo_savings_fcfa":2500,"minimum_adjustment_fcfa":0}'::jsonb,
  'Devis sans grille : 2 × 4 000 + 5 000, économie de la promotion indiquée');
select throws_ok($$select public.compute_quote('20000000-0000-0000-0000-000000000002',
  '[{"variant_id":"30000000-0000-0000-0000-000000000009","quantity":1}]')$$, '22023',
  'Cet article n''a pas encore de prix : il n''est pas en vente.', 'Article sans prix : pas en vente');
select throws_ok($$select public.add_to_cart('20000000-0000-0000-0000-000000000002',
  '[{"variant_id":"30000000-0000-0000-0000-000000000009","quantity":1}]')$$, '22023', null,
  'Article sans prix : pas dans le panier');
select lives_ok($$select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]')$$, 'Article ajouté au panier sans création ni modèle');
select is((select (title, creation_version_id is null and template_version_id is null)::text from public.cart_items),
  '("T-shirt Burkina",t)', 'Ligne du panier : l''article lui-même');
select is((public.get_cart() ->> 'total_fcfa')::int, 8000, 'Panier chiffré au prix promotionnel');
select is((public.get_cart() ->> 'is_sample')::boolean, false, 'Pas de tarifs fictifs pour un article de la boutique');
select throws_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001')$$,
  '22023', null, 'Livraison impossible tant que ses frais ne sont pas configurés');
select throws_ok($$select public.delivery_quote('Ouagadougou')$$, '22023', null,
  'Frais de livraison non configurés : livraison indisponible');
reset role;
select is((select count(*)::int from public.cart_items), 1, 'Panier conservé après le refus');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
create temp table o on commit drop as select public.place_order(gen_random_uuid(), 'pickup', p_expected_total_fcfa => 8000) as r;
select is((select (total_fcfa, rule_set_id is null, is_sample_pricing)::text from public.orders),
  '(8000,t,f)', 'Commande au retrait sans grille : prix réels, sans « tarifs fictifs »');
select is((select (i.title, i.creation_version_id is null, q.rule_set_id is null)::text
  from public.order_items i join public.price_quotes q on q.id = i.quote_id), '("T-shirt Burkina",t,t)',
  'Ligne de commande et devis figé sans grille');
reset role;

update public.products set price_fcfa = 6000, promo_price_fcfa = null where slug = 'tshirt-burkina';
select is((select (price_detail -> 'variants' -> 0 ->> 'unit_base_fcfa')::int from public.order_items), 4000,
  'Un changement de prix ne modifie pas une commande passée');

select * from finish();
rollback;
