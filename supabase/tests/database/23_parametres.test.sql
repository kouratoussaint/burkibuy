-- Lot 8.1 : paramètres de la boutique (contrôles, frais de livraison par ville, numéro de commande).
begin;
create extension if not exists pgtap with schema extensions;
select plan(15);
-- Frais de départ (1 000 F, V2) retirés : l'essai règle les siens.
update public.app_settings set value = 'null' where key = 'delivery.default_fee';
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a9', 'super@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a9', id from public.roles where code = 'super_admin';
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Maison', 'Ouagadougou', 'Gounghin', 'Marché');
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.admin_get_settings()$$, '42501', null, 'Lecture réservée à settings.manage');
select throws_ok($$select public.admin_update_settings('{"orders.pickup_place":"x"}')$$, '42501', null,
  'Modification réservée à settings.manage');
select throws_ok($$select public.delivery_quote('Ouagadougou')$$, '22023', null, 'Sans grille ni paramètre : pas de livraison');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a9","role":"authenticated"}';
select ok(public.admin_get_settings() ? 'support.whatsapp_e164', 'Paramètres lus');
select throws_ok($$select public.admin_update_settings('{"support.whatsapp_e164":"70000000"}')$$, '22023',
  'Numéro WhatsApp au format international, ex. +22670000000.', 'Numéro WhatsApp contrôlé');
select throws_ok($$select public.admin_update_settings('{"secret":"x"}')$$, '22023', 'Paramètre inconnu : secret.',
  'Paramètre inconnu refusé');
select throws_ok($$select public.admin_update_settings('{"orders.delivery_enabled":false,"orders.pickup_enabled":false}')$$,
  '22023', 'Gardez au moins un mode de remise : livraison ou retrait.', 'Au moins un mode de remise');
select is((select value from public.app_settings where key = 'orders.delivery_enabled'), 'true'::jsonb,
  'Refus : rien n''est enregistré');
select throws_ok($$select public.admin_update_settings('{"delivery.city_fees":{"Ouagadougou":-5}}')$$, '22023', null,
  'Frais négatifs refusés');
select lives_ok($$select public.admin_update_settings('{"delivery.city_fees":{"Ouagadougou":1000},
  "orders.pickup_place":"  Boutique BurkiBuy, Gounghin  ","orders.number_prefix":"CMD-","orders.number_digits":4,
  "orders.client_cancel_statuses":["received","approved"]}')$$, 'Paramètres enregistrés');
select is((select value #>> '{}' from public.app_settings where key = 'orders.pickup_place'), 'Boutique BurkiBuy, Gounghin',
  'Espaces retirés');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is(public.delivery_quote('ouagadougou'), 1000, 'Frais de la ville, sans grille tarifaire');
select throws_ok($$select public.delivery_quote('Koudougou')$$, '22023', null, 'Ville non listée sans frais par défaut');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a9","role":"authenticated"}';
select public.admin_update_settings('{"delivery.default_fee":1500}');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is(public.delivery_quote('Koudougou'), 1500, 'Frais par défaut pour les autres villes');
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select is((select (r ->> 'number') || ' ' || (r ->> 'total_fcfa')
           from (select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001') as r) x),
  'CMD-0001 6000', 'Commande livrée : numéro au nouveau format, frais de la ville');
reset role;

select * from finish();
rollback;
