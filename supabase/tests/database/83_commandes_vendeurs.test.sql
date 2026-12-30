-- Lot V2 : une commande par vendeur, étapes et encaissement du vendeur, relances, droits (B32 à B37).
begin;
create extension if not exists pgtap with schema extensions;
select plan(82);
-- Ces boutiques prennent le paiement à la livraison (réglage du 29/12/2026 : coupé par défaut pour les nouvelles).
update public.app_settings set value = 'true' where key = 'payments.cod_default';
alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'livreur@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'faso@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c4', 'autre@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a2', id from public.roles where code = 'livraison';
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
create function pg_temp.st(p text) returns text language sql security definer as $$ select status::text from public.orders where number = p $$;
create function pg_temp.notes(p text, c text) returns integer language sql security definer as
$$ select count(*)::integer from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c $$;

set local role authenticated;
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true, 'Belleville', null, true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Robe', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[{"name": "Vert"}]', '["M"]', '{}', 8, 2);
select pg_temp.as_user('c2');
select public.open_shop('Faso Électro', 'company', 'Ouagadougou', '+22670000002', true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Bouilloire', 'price_fcfa', 12500, 'shop_id', pg_temp.shop('c2'), 'publish', true), '[]', '[]', '{}', 5, 1);

-- 1. Un panier, deux vendeurs.
select pg_temp.as_user('c3');
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 1));
select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.lines('Robe', 1));
select is(public.get_cart() #>> '{items,1,shop,name}', 'Awa Mode', 'panier : boutique de chaque article');
select is(public.get_cart() #>> '{items,0,shop,pickup}', 'false', 'panier : retrait proposé ou non par la boutique');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup')$$, '22023', NULL, 'retrait refusé chez un vendeur qui ne le propose pas');
select throws_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001', p_expected_total_fcfa => 31500)$$, '22023', NULL,
  'total attendu : une livraison par vendeur');
create temp table r on commit drop as select public.place_order('90000000-0000-4000-8000-000000000001', 'delivery',
  '70000000-0000-4000-8000-000000000001', p_note => 'Après 17 h', p_expected_total_fcfa => 32500) as j;
select is((select j ->> 'number' from r), 'BB-000001', 'numéro commun');
select is((select (j ->> 'total_fcfa')::int from r), 32500, 'total commun');
select is((select j #>> '{orders,1,number}' from r), 'BB-000001-2', 'une commande par vendeur');
select is((select public.place_order('90000000-0000-4000-8000-000000000001', 'delivery', '70000000-0000-4000-8000-000000000001') ->> 'replayed'), 'true', 'rejeu : même commande');
select is((select public.place_order('90000000-0000-4000-8000-000000000001', 'delivery', '70000000-0000-4000-8000-000000000001') ->> 'parts'), '2', 'rejeu : les deux parts');
reset role;
select is((select array_agg(s.name || '/' || o.items_total_fcfa || '/' || o.delivery_fee_fcfa || '/' || o.handed_by || '/' || round(o.commission_rate, 2) order by o.part)
           from public.orders o join public.shops s on s.id = o.shop_id), array['Faso Électro/12500/1000/seller/5.00', 'Awa Mode/18000/1000/seller/5.00'],
  'montants, qui livre et taux figés');
select is(pg_temp.notes('c1', 'shop.order_received') + pg_temp.notes('c2', 'shop.order_received'), 2, 'chaque vendeur prévenu');
select is(pg_temp.notes('c3', 'order.received'), 1, 'client : une seule confirmation');
select is(pg_temp.notes('a1', 'team.order.received'), 0, 'équipe : pas prévenue des commandes des vendeurs');
set local role authenticated;

-- 2. Lecture : chacun ses commandes.
select is(jsonb_array_length(public.my_order_group(pg_temp.ord('BB-000001-2')) -> 'parts'), 2, 'client : toute la commande');
select is(public.my_order_group(pg_temp.ord('BB-000001-2')) ->> 'balance_fcfa', '30500', 'client : reste à payer commun');
select is((public.get_order(pg_temp.ord('BB-000001-1')) ->> 'lead_hours')::int, 6, '6 h : boutique et client à Ouagadougou');
select is((public.get_order(pg_temp.ord('BB-000001-2')) ->> 'lead_hours')::int, 24, '24 h : boutique dans une autre ville');
select is((select array_agg(e ->> 'shop_name' order by e ->> 'number') from jsonb_array_elements(public.my_orders()) e), array['Faso Électro', 'Awa Mode'], 'mes commandes : nom du vendeur');
select pg_temp.as_user('c4');
select throws_ok($$select public.my_order_group(pg_temp.ord('BB-000001-1'))$$, 'P0002', NULL, 'autre client : rien');
select throws_ok($$select public.my_shop_orders()$$, 'P0002', NULL, 'sans boutique : rien');
select throws_ok($$select public.admin_order_group(pg_temp.ord('BB-000001-1'))$$, '42501', NULL, 'hors équipe : refusé');
select pg_temp.as_user('c1');
select is((select count(*)::int from public.orders), 0, 'vendeur : table des commandes fermée');
select throws_ok($$select public.my_shop_order(pg_temp.ord('BB-000001-1'))$$, 'P0002', NULL, 'vendeur : pas la part d''un autre');
select throws_ok($$select public.my_shop_order_step(pg_temp.ord('BB-000001-1'), 'confirm')$$, 'P0002', NULL, 'vendeur : n''agit pas pour un autre');
select throws_ok($$select public.get_order(pg_temp.ord('BB-000001-2'))$$, 'P0002', NULL, 'vendeur : pas la fiche du client');
select is(public.my_shop_orders('to_confirm') #>> '{items,0,summary}', 'Robe, Vert M', 'liste : résumé');
select is(public.my_shop_orders() #>> '{counts,to_confirm}', '1', 'liste : compteur');
select is(public.my_shop_order(pg_temp.ord('BB-000001-2')) -> 'money',
  '{"items_fcfa": 18000, "delivery_fcfa": 0, "commission_rate": 5.00, "commission_fcfa": 900, "earnings_fcfa": 17100}'::jsonb, 'gain du vendeur');
select is(public.my_shop_order(pg_temp.ord('BB-000001-2')) ->> 'phone', '+22670000003', 'numéro du client visible après la commande');
select is(public.my_shop_order(pg_temp.ord('BB-000001-2')) ->> 'customer', 'Zongo Mariam', 'nom du client');

-- 3. Le vendeur mène sa part jusqu'à la remise.
select throws_ok($$select public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'ready')$$, '22023', NULL, 'pas prête avant d''être confirmée');
select throws_ok($$select public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'refuse')$$, '22023', 'Indiquez un motif.', 'refus : motif obligatoire');
select is(public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'confirm') ->> 'status', 'approved', 'confirmée');
reset role;
select is((select reserved from public.product_stock where product_id = pg_temp.prod('Robe')), 1, 'stock réservé');
set local role authenticated;
select throws_ok($$select public.close_my_shop(pg_temp.shop('c1'), 'FERMER')$$, '22023', NULL, 'pas de fermeture avec une commande en cours');
select is(public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'ready') ->> 'status', 'ready', 'prête');
reset role;
select is((select on_hand from public.product_stock where product_id = pg_temp.prod('Robe')), 7, 'stock sorti');
set local role authenticated;
select is(public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'depart') ->> 'status', 'out_for_delivery', 'en route');
select pg_temp.as_user('c3');
select is(public.get_order(pg_temp.ord('BB-000001-2')) #>> '{courier,phone}', '+22670000001', 'client : appeler le vendeur pendant la livraison');
select is(public.get_order(pg_temp.ord('BB-000001-1')) -> 'can_request_change', 'false'::jsonb, 'client : pas de demande de modification chez un vendeur');
select throws_ok($$select public.request_order_change(pg_temp.ord('BB-000001-1'), 'Autre taille')$$, '22023', NULL, 'demande de modification refusée');
select is(public.get_order(pg_temp.ord('BB-000001-1')) -> 'courier', 'null'::jsonb, 'client : pas de numéro avant le départ');
select pg_temp.as_user('c1');
select is(public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'absent', 'Client absent') ->> 'status', 'delivery_failed', 'client absent');
select is(public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'depart') ->> 'status', 'out_for_delivery', 'nouvelle livraison');
select throws_ok($$select public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'deliver')$$, '22023', 'Indiquez comment le client a payé.', 'remise : paiement à préciser');
select is(public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'deliver', null, 'cash') ->> 'status', 'closed', 'livrée et payée');
select is(public.my_shop_order(pg_temp.ord('BB-000001-2')) -> 'actions', '[]'::jsonb, 'plus rien à faire');
reset role;
select is((select collected_by || '/' || amount_fcfa from public.payments), 'seller/18000', 'espèces gardées par le vendeur');
select is(private.cash_held('00000000-0000-0000-0000-0000000000c1'), 0, 'hors de la caisse de BurkiBuy');
select is((select count(*)::int from public.orders o where number = 'BB-000001-1' and status = 'received'), 1, 'l''autre part ne bouge pas');
set local role authenticated;

-- 4. Capture commune, refus d'une part payée.
select pg_temp.as_user('c3');
select throws_ok(format($$select public.submit_payment_proof(%L, 'orange_money', 20000, %L, true)$$, pg_temp.ord('BB-000001-1'), pg_temp.ord('BB-000001-1') || '/a.jpg'),
  '22023', NULL, 'capture commune : pas plus que le reste');
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 2));
select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.lines('Robe', 1));
select is(public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001',
  p_modes => jsonb_build_object(pg_temp.shop('c1'), 'pickup')) ->> 'total_fcfa', '44000', 'retrait chez un vendeur, livraison chez l''autre');
select is(public.get_order(pg_temp.ord('BB-000002-2')) ->> 'pickup_place', 'Chez Awa Mode, Belleville, Bobo-Dioulasso', 'lieu de retrait du vendeur');
select lives_ok(format($$select public.submit_payment_proof(%L, 'orange_money', 43000, %L, true)$$, pg_temp.ord('BB-000002-1'), pg_temp.ord('BB-000002-1') || '/a.jpg'), 'capture pour toute la commande');
select throws_ok(format($$select public.submit_payment_proof(%L, 'orange_money', 1000, %L)$$, pg_temp.ord('BB-000002-2'), pg_temp.ord('BB-000002-2') || '/a.jpg'),
  '22023', NULL, 'pas de seconde capture pendant la vérification');
select is((select bool_and((e ->> 'proof_pending')::boolean) from jsonb_array_elements(public.my_orders()) e where e ->> 'group_number' = 'BB-000002'), true, 'capture en attente sur toutes les parts');
select pg_temp.as_user('a1');
select is(public.pending_payment_proofs() #>> '{0,number}', 'BB-000002', 'équipe : numéro commun de la capture');
select lives_ok($$select public.review_payment_proof((public.pending_payment_proofs() #>> '{0,id}')::uuid, true)$$, 'capture acceptée');
select is(public.admin_order_group(pg_temp.ord('BB-000002-1')) #>> '{parts,1,paid_fcfa}', '18000', 'le paiement couvre chaque part');
select pg_temp.as_user('c1');
select is(public.my_shop_order_step(pg_temp.ord('BB-000002-2'), 'refuse', 'Plus en stock') ->> 'cancel_reason', 'Refusée par le vendeur : Plus en stock', 'refus avec motif');
select is(public.my_shop_order(pg_temp.ord('BB-000002-2')) ->> 'phone', null, 'commande annulée : numéro du client caché');
reset role;
select is(pg_temp.notes('a1', 'team.order.refund'), 1, 'équipe : remboursement à faire');
select is(pg_temp.notes('c3', 'order.cancelled'), 1, 'client prévenu');
select is(pg_temp.st('BB-000002-1'), 'received', 'l''autre part continue');
set local role authenticated;

-- 5. Retards : rappel, alerte, relance à la main.
reset role;
update public.orders set created_at = now() - interval '3 hours', released_at = now() - interval '3 hours' where number = 'BB-000001-1';
select is(private.watch_seller_orders(), 1, 'rappel après 2 h');
select is(private.watch_seller_orders(), 0, 'un seul rappel');
update public.orders set created_at = now() - interval '7 hours', released_at = now() - interval '7 hours' where number = 'BB-000001-1';
select is(private.watch_seller_orders(), 1, 'alerte après 6 h');
select is(pg_temp.notes('c2', 'shop.order_reminder') || '/' || pg_temp.notes('a1', 'team.order.late'), '1/1', 'vendeur puis équipe prévenus');
select is(pg_temp.st('BB-000001-1'), 'received', 'pas d''annulation automatique');
set local role authenticated;
select pg_temp.as_user('a1');
select is(public.admin_list_orders(p_late => true) #>> '{items,0,shop_name}', 'Faso Électro', 'liste des retards');
select is(public.admin_list_orders(p_shop_id => pg_temp.shop('c1')) -> 'late', '0'::jsonb, 'retards d''une seule boutique');
select is(public.console_overview() ->> 'late_sellers', '1', 'accueil : vendeurs en retard');
select is(public.console_overview() ->> 'to_confirm', '0', 'accueil : seules les commandes de BurkiBuy sont à confirmer par l''équipe');
select throws_ok($$select public.admin_remind_seller(pg_temp.ord('BB-000001-1'))$$, '22023', NULL, 'relance trop rapprochée');
select is(public.transition_order(pg_temp.ord('BB-000001-1'), 'received', 'approved')::text, 'approved', 'BurkiBuy confirme à la place du vendeur');

-- 6. Qui livre.
select lives_ok($$select public.admin_update_settings('{"delivery.city_carriers": {"Ouagadougou": "platform"}}')$$, 'ville confiée à BurkiBuy');
reset role;
select is(private.order_handed_by(pg_temp.shop('c1'), 'ouagadougou') || '/' || private.order_handed_by(pg_temp.shop('c1'), 'Banfora') || '/' || private.order_handed_by(pg_temp.shop('c1'), null),
  'platform/seller/seller', 'règle par ville ; un retrait reste chez le vendeur');
set local role authenticated;
select lives_ok($$select public.admin_set_shop_carrier(pg_temp.shop('c1'), 'seller')$$, 'exception pour une boutique');
select throws_ok($$select public.set_order_delivery(pg_temp.ord('BB-000001-1'), '00000000-0000-0000-0000-0000000000a2', current_date)$$, '22023', NULL, 'pas de livreur sur une livraison du vendeur');
reset role;
select is(private.order_handed_by(pg_temp.shop('c1'), 'Ouagadougou'), 'seller', 'la règle de la boutique passe d''abord');
update public.orders set handed_by = 'platform' where number = 'BB-000001-1';
set local role authenticated;
select pg_temp.as_user('c2');
select public.my_shop_order_step(pg_temp.ord('BB-000001-1'), 'ready');
select is(public.my_shop_order(pg_temp.ord('BB-000001-1')) -> 'actions', '[]'::jsonb, 'BurkiBuy livre : le vendeur s''arrête à « prête »');
select is(public.my_shop_order(pg_temp.ord('BB-000001-1')) #>> '{money,delivery_fcfa}', '0', 'BurkiBuy livre : les frais ne vont pas au vendeur');
select * from finish();
rollback;
