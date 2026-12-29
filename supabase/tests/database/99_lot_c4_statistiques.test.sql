-- Lot C4 de l'audit (29/12/2026) : Statistiques › Place de marché, « Gain de BurkiBuy », encaissé par jour.
-- Mise en place reprise du test 98.
begin;
create extension if not exists pgtap with schema extensions;
select plan(34);
alter sequence public.order_number_seq restart with 1;
update public.app_settings set value = '{"orange_money": {"enabled": true, "number": "+22670000010", "holder": "BurkiBuy"}, "moov_money": {"enabled": false, "number": "+22660000010"}}'
where key = 'payments.mobile_money';
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'analyste@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'faso@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
-- Un rôle qui lit les statistiques sans l'argent.
insert into public.roles (id, code, name) values ('71000000-0000-4000-8000-000000000001', 'analyste_stats', 'Analyste');
insert into public.role_permissions (role_id, permission_code) values ('71000000-0000-4000-8000-000000000001', 'stats.read');
insert into public.user_roles (user_id, role_id) values ('00000000-0000-0000-0000-0000000000a2', '71000000-0000-4000-8000-000000000001');
update public.profiles set whatsapp_e164 = '+22670000003', first_name = 'Mariam', last_name = 'Zongo' where id = '00000000-0000-0000-0000-0000000000c3';
insert into public.addresses (id, user_id, label, city, district, landmark) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c3', 'Maison', 'Ouagadougou', 'Gounghin', 'Pharmacie');
create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.shop(p text) returns uuid language sql security definer as
$$ select id from public.shops where owner_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.plat() returns uuid language sql security definer as $$ select id from public.shops where is_platform $$;
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
create function pg_temp.lines(p text, q integer) returns jsonb language sql security definer as
$$ select jsonb_build_array(jsonb_build_object('variant_id', v.id, 'quantity', q)) from public.product_variants v join public.products p2 on p2.id = v.product_id
   where p2.name = p order by v.position, v.id limit 1 $$;
create function pg_temp.ord(p text) returns uuid language sql security definer as $$ select id from public.orders where number = p $$;
create function pg_temp.part(p text) returns uuid language sql security definer as
$$ select id from public.orders where shop_id = (select shop_id from public.products where name = p) order by created_at desc, number desc limit 1 $$;
create function pg_temp.ms(f text) returns jsonb language sql security definer as
$$ select public.admin_marketplace_stats(current_date - 6, current_date) #> string_to_array(f, ',') $$;

-- Trois boutiques : deux vendeurs et la boutique BurkiBuy.
set local role authenticated;
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true, 'Belleville', null, true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Robe', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[]', '[]', '{}', 8, 2);
select pg_temp.as_user('c2');
select public.open_shop('Faso Électro', 'company', 'Ouagadougou', '+22670000002', true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Bouilloire', 'price_fcfa', 12500, 'shop_id', pg_temp.shop('c2'), 'publish', true), '[]', '[]', '{}', 5, 1);
select pg_temp.as_user('a1');
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'T-shirt BB', 'price_fcfa', 5000, 'shop_id', pg_temp.plat(), 'publish', true), '[]', '[]', '{}', 20, 1);
select public.product_costs_save(pg_temp.prod('T-shirt BB'), 2000, '{}');

select pg_temp.as_user('c3');
select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.lines('Robe', 1));
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 1));
select public.add_to_cart(pg_temp.prod('T-shirt BB'), pg_temp.lines('T-shirt BB', 2));
select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001');
-- Une seconde commande chez Faso Électro, qui sera annulée par le vendeur.
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 1));
select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001');
reset role;

create temp table p on commit drop as
  select (select id from public.orders where shop_id = pg_temp.shop('c1')) as robe,
         (select id from public.orders where shop_id = pg_temp.shop('c2') order by number limit 1) as bouil,
         (select id from public.orders where shop_id = pg_temp.shop('c2') order by number desc limit 1) as bouil2,
         (select id from public.orders where shop_id = pg_temp.plat()) as tshirt;
grant select on p to authenticated;

-- Parties libérées, remises et payées ; la seconde commande de Faso Électro est annulée par son vendeur.
update public.orders set released_at = coalesce(released_at, now() - interval '3 hours') where id in (select unnest(array[robe, bouil, bouil2, tshirt]) from p);
insert into public.order_events (order_id, from_status, to_status, actor_id, created_at)
select o, 'received', 'approved', null, now() - interval '2 hours' from p, unnest(array[robe, bouil, tshirt]) o;
update public.orders set status = 'cancelled' where id = (select bouil2 from p);
insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
select bouil2, 'received', 'cancelled', '00000000-0000-0000-0000-0000000000c2', 'Plus en stock' from p;
update public.orders set status = 'delivered' where id in (select unnest(array[robe, bouil, tshirt]) from p);
insert into public.order_events (order_id, from_status, to_status, comment, client_visible)
select o, 'out_for_delivery', 'delivered', 'Remise', true from p, unnest(array[robe, bouil, tshirt]) o;
update public.orders set received_confirmed_at = now() where id = (select robe from p);
insert into public.payments (order_id, receipt_number, amount_fcfa, method, received_at, idempotency_key, collected_by)
select o.id, 'C4-' || o.number, o.total_fcfa, 'cash', now(), gen_random_uuid(),
       case when o.id = (select bouil from p) then 'seller' else 'platform' end
from public.orders o where o.id in (select unnest(array[robe, bouil, tshirt]) from p);
-- Le grand livre des vendeurs (ventes et commission), un retour chez Faso Électro.
delete from public.shop_ledger where shop_id in (pg_temp.shop('c1'), pg_temp.shop('c2'));
insert into public.shop_ledger (shop_id, kind, amount_fcfa, order_id, sales_fcfa, delivery_fcfa, commission_fcfa, cash_fcfa) values
  (pg_temp.shop('c1'), 'order', 17100, (select robe from p), 18000, 0, 900, 0),
  (pg_temp.shop('c2'), 'order', 11875, (select bouil from p), 12500, 0, 625, 0),
  (pg_temp.shop('c2'), 'return', -1900, (select bouil from p), -2000, 0, -100, 0);
-- Retard, signalement, capture validée en 30 min, retrait payé à temps.
update public.orders set alerted_at = now() where id = (select bouil from p);
insert into public.shop_reports (shop_id, reason, status) values (pg_temp.shop('c2'), 'counterfeit', 'open');
insert into public.payment_proofs (order_id, method, amount_fcfa, image_path, status, submitted_by, created_at, reviewed_at)
select tshirt, 'orange_money', 1000, '00000000-0000-0000-0000-0000000000c3/capture.jpg', 'validated', '00000000-0000-0000-0000-0000000000c3',
       now() - interval '30 minutes', now() from p;

-- 1. Permissions.
set local role authenticated;
select pg_temp.as_user('c1');
select throws_ok($$select public.admin_marketplace_stats(current_date - 6, current_date)$$, '42501', NULL, 'un vendeur ne lit pas la place de marché');
select pg_temp.as_user('a1');
select throws_ok($$select public.admin_marketplace_stats(current_date, current_date - 1)$$, '22023', NULL, 'période à l''envers refusée');
select is(pg_temp.ms('can_finance'), 'true'::jsonb, 'super administrateur : argent visible');

-- 2. Ventes de toutes les boutiques.
select is(pg_temp.ms('sales,seller_sales_fcfa')::integer, 28500, 'ventes des vendeurs : 18 000 + 12 500 − 2 000 (retour)');
select is(pg_temp.ms('sales,platform_sales_fcfa')::integer, 10000, 'ventes de la boutique BurkiBuy : 2 × 5 000, sans livraison');
select is(pg_temp.ms('sales,total_fcfa')::integer, 38500, 'ventes de toutes les boutiques');
select is(pg_temp.ms('sales,orders')::integer, 3, 'trois parties vendues');
select is(pg_temp.ms('sales,commission_fcfa')::integer, 1425, 'commission : 900 + 625 − 100');
select is(pg_temp.ms('sales,rate_pct')::numeric, 5.0, 'taux moyen : commission ÷ ventes des vendeurs');
select is(pg_temp.ms('sales,platform_share_pct')::integer, 26, 'part de la boutique BurkiBuy');

-- 3. Argent.
select is(pg_temp.ms('money,cashed_sellers_fcfa')::integer, (select total_fcfa from public.orders where id = (select bouil from p)),
          'encaissé par les vendeurs');
select is(pg_temp.ms('money,cashed_platform_fcfa')::integer,
          (select sum(total_fcfa)::integer from public.orders where id in ((select robe from p), (select tshirt from p))), 'encaissé par BurkiBuy');
select ok(pg_temp.ms('money') ?& array['for_sellers_fcfa', 'debt_fcfa', 'debtors'], 'pour les vendeurs et dû');

-- 4. Boutiques.
select is(pg_temp.ms('shops,active')::integer, 3, 'trois boutiques ont vendu (BurkiBuy comprise)');
select is(pg_temp.ms('shops,new')::integer, 2, 'deux boutiques ouvertes cette semaine');
select is(pg_temp.ms('shops,top,0,name') #>> '{}', 'Awa Mode', 'meilleure boutique : Awa Mode');
select is(pg_temp.ms('shops,top,0,sales_fcfa')::integer, 18000, 'ses ventes');
select is(jsonb_array_length(pg_temp.ms('shops,top')), 2, 'la boutique BurkiBuy n''est pas dans le classement des vendeurs');
select is(pg_temp.ms('shops,watch,0,name') #>> '{}', 'Faso Électro', 'à surveiller : Faso Électro');
select is(pg_temp.ms('shops,watch,0') - 'id', '{"name": "Faso Électro", "released": 2, "cancelled": 1, "late": 1, "reports": 1}'::jsonb,
          'raisons : une annulation, un retard, un signalement');
select is(jsonb_array_length(pg_temp.ms('shops,watch')), 1, 'Awa Mode n''est pas à surveiller');

-- 5. Qualité du service.
select is(pg_temp.ms('quality,confirm_minutes')::integer, 60, 'confirmation en 1 h en moyenne');
select is(pg_temp.ms('quality,cancelled_by_sellers')::integer, 1, 'une annulation par un vendeur');
select is(pg_temp.ms('quality,receipts_confirmed')::integer, 1, 'une réception confirmée');
select is(pg_temp.ms('quality,proofs_within_hour')::integer, 1, 'capture validée en moins d''1 h');

-- 6. Paiement.
select is(pg_temp.ms('payment,pay_first')::integer + pg_temp.ms('payment,on_delivery')::integer,
          (select count(*)::integer from public.orders), 'toutes les parties de la semaine sont réparties');

-- 7. Sans le droit « finance » : pas d'argent ni de commission.
select pg_temp.as_user('a2');
select is(pg_temp.ms('can_finance'), 'false'::jsonb, 'analyste : argent masqué');
select is(pg_temp.ms('money'), 'null'::jsonb, 'analyste : pas de bloc Argent');
select ok(not (pg_temp.ms('sales') ? 'commission_fcfa'), 'analyste : pas de commission');
select ok(not (pg_temp.ms('shops,top,0') ? 'sales_fcfa'), 'analyste : classement sans montants');

-- 8. Gain de BurkiBuy : commission + marge de la boutique BurkiBuy − dépenses, sans les frais de livraison.
select pg_temp.as_user('a1');
select is((public.admin_profit(current_date - 6, current_date) #>> '{current,commission_fcfa}')::integer, 1425, 'gain : commission des vendeurs');
select is((public.admin_profit(current_date - 6, current_date) #>> '{current,known_sales_fcfa}')::integer, 10000,
          'gain : ventes de la boutique BurkiBuy seulement');
select is((public.admin_profit(current_date - 6, current_date) #>> '{current,profit_fcfa}')::integer, 1425 + 10000 - 4000,
          'gain : 1 425 + 10 000 − 2 × 2 000');

-- 9. Tableau de bord : l'encaissé du jour compte aussi les espèces des vendeurs.
select is((select (d ->> 'cashed_fcfa')::integer from jsonb_array_elements(public.admin_dashboard(current_date, current_date) -> 'days') d),
          (select sum(total_fcfa)::integer from public.orders where id in ((select robe from p), (select bouil from p), (select tshirt from p))),
          'graphique par jour : BurkiBuy et vendeurs');
select * from finish();
rollback;
