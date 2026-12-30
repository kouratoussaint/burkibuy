-- B93 : l'effacement des données de test retire l'argent des commandes de test, jamais une vraie vente. Mise en place du test 84.
begin;
create extension if not exists pgtap with schema extensions;
select plan(27);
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

reset role;
create function pg_temp.bal(p text) returns text language sql security definer as
$$ select available || '/' || pending || '/' || debt from private.shop_balance(pg_temp.shop(p)) $$;
create function pg_temp.shop_st(p text) returns text language sql security definer as $$ select status from public.shops where id = pg_temp.shop(p) $$;
create function pg_temp.file(b text, p text) returns text language sql security definer as
$$ insert into storage.objects (bucket_id, name) values (b, p) returning name $$;
-- Une vente complète : commande du client, étapes du vendeur, remise.
create function pg_temp.sell(p_shop text, p_prod text, p_q integer, p_pay text) returns uuid language plpgsql as $$
declare
  v uuid;
begin
  perform pg_temp.as_user('c3');
  perform public.add_to_cart(pg_temp.prod(p_prod), pg_temp.lines(p_prod, p_q));
  v := pg_temp.ord(public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001') #>> '{orders,0,number}');
  if p_pay = 'mobile' then
    perform pg_temp.as_user('a1');
    perform public.record_payment(v, (public.get_order(v) ->> 'balance_fcfa')::integer, 'orange_money', gen_random_uuid(), 'OM' || left(v::text, 8));
  end if;
  perform pg_temp.as_user(p_shop);
  perform public.my_shop_order_step(v, 'confirm');
  perform public.my_shop_order_step(v, 'ready');
  perform public.my_shop_order_step(v, 'depart');
  if p_pay = 'mobile' then perform public.my_shop_order_step(v, 'deliver'); else perform public.my_shop_order_step(v, 'deliver', null, 'cash'); end if;
  return v;
end $$;
-- Le délai de retour passe (le grand livre ne se modifie pas : déclencheur coupé le temps du test).
create function pg_temp.wait_returns() returns void language plpgsql security definer as $$
begin
  alter table public.shop_ledger disable trigger shop_ledger_append_only;
  update public.shop_ledger set available_at = now() where available_at > now();
  alter table public.shop_ledger enable trigger shop_ledger_append_only;
end $$;
set local role authenticated;

reset role;
create function pg_temp.pts() returns integer language sql security definer as
$$ select coalesce(sum(points), 0)::integer from public.loyalty_ledger where user_id = '00000000-0000-0000-0000-0000000000c3' $$;
create function pg_temp.mark(p text, t boolean) returns void language sql security definer as $$ update public.products set is_test = t where name = p $$;
create temp table s (k text primary key, id uuid) on commit drop;
grant all on s to authenticated;
set local role authenticated;

-- 1. Vente de test payée à BurkiBuy, et vente de test en espèces (commission due).
insert into s values ('robe', pg_temp.sell('c1', 'Robe', 1, 'mobile')), ('bouil', pg_temp.sell('c2', 'Bouilloire', 1, 'cash'));
select is(pg_temp.bal('c1'), '0/17100/0', 'vente de test : 17 100 F en attente');
select is(pg_temp.bal('c2'), '0/0/625', 'vente de test en espèces : 625 F dus');
set constraints all immediate;
set constraints all deferred;
select ok(pg_temp.pts() > 0, 'points de fidélité gagnés');
select pg_temp.mark('Robe', true), pg_temp.mark('Bouilloire', true);
select pg_temp.as_user('a1');
select is((public.admin_test_data_summary() ->> 'orders')::integer, 2, 'deux commandes de test');
reset role;
select throws_ok($$delete from public.shop_ledger$$, '42501', NULL, 'hors effacement, le grand livre ne se modifie pas');
select set_config('burkibuy.test_purge', 'on', true);
select pg_temp.mark('Robe', false);
select throws_ok($$delete from public.shop_ledger$$, '42501', NULL, 'même pendant un effacement, une vraie vente est protégée');
select set_config('burkibuy.test_purge', 'off', true);
select pg_temp.mark('Robe', true);
set local role authenticated;
select is(public.admin_purge_test_data(p_orders => true) - 'media_paths',
  '{"orders": 2, "reviews": 0, "products": 0, "kept_products": 0, "categories": 0, "kept_categories": 0}'::jsonb, 'commandes de test effacées avec leur argent');
select is(pg_temp.bal('c1'), '0/0/0', 'l''argent de la vente de test est retiré');
select is(pg_temp.bal('c2'), '0/0/0', 'la commission due sur la vente de test aussi');
select is(pg_temp.pts(), 0, 'points de fidélité repris');
reset role;
select is((select count(*)::integer from private.audit_logs where action = 'test_purge'), 2, 'effacement noté au journal, par boutique');
select is((select count(*)::integer from public.shop_ledger), 0, 'plus aucune ligne au grand livre');
set local role authenticated;

-- 2. Argent déjà demandé par la boutique : refus, rien ne bouge.
insert into s values ('retrait', pg_temp.sell('c1', 'Robe', 1, 'mobile'));
select pg_temp.wait_returns();
select pg_temp.as_user('c1');
select public.save_shop_identity(pg_temp.file('shop-documents', pg_temp.shop('c1') || '/r.jpg'), pg_temp.file('shop-documents', pg_temp.shop('c1') || '/v.jpg'));
select lives_ok($$select public.request_shop_payout(10000, 'orange_money', '+22670000001', 'Awa')$$, 'retrait demandé');
select pg_temp.as_user('a1');
select throws_like($$select public.admin_purge_test_data(p_orders => true, p_products => true)$$, 'Awa Mode a déjà demandé ou reçu%', 'effacement refusé');
select is(pg_temp.bal('c1'), '7100/0/0', 'solde inchangé');
select is(pg_temp.st((select number from public.orders where id = (select id from s where k = 'retrait'))), 'closed', 'commande gardée');
select pg_temp.as_user('c1');
reset role;
create temp table po on commit drop as select id from public.shop_payouts where status = 'requested';
grant select on po to authenticated;
set local role authenticated;
select lives_ok($$select public.cancel_shop_payout((select id from po))$$, 'le vendeur annule sa demande');
select pg_temp.as_user('a1');
select is((public.admin_purge_test_data(p_orders => true) ->> 'orders')::integer, 1, 'demande annulée : effacement accepté');
select is(pg_temp.bal('c1'), '0/0/0', 'solde à zéro');

-- 3. Achat qui mêle un article de test et un vrai article d'une autre boutique : gardé en entier.
select pg_temp.mark('Bouilloire', false);
select pg_temp.as_user('c3');
select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.lines('Robe', 1));
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 1));
select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001');
reset role;
create temp table n on commit drop as select count(*)::integer as c from public.orders;
grant select on n to authenticated;
select is((select c from n), 2, 'deux parties, une par boutique');
set local role authenticated;
select pg_temp.as_user('a1');
select is((public.admin_test_data_summary() ->> 'orders')::integer, 0, 'un achat avec un vrai article n''est pas une commande de test');
select is(public.admin_purge_test_data(p_orders => true, p_products => true) - 'media_paths',
  '{"orders": 0, "reviews": 0, "products": 0, "kept_products": 1, "categories": 0, "kept_categories": 0}'::jsonb, 'l''article de test vendu avec un vrai est gardé');
reset role;
select is((select count(*)::integer from public.orders), 2, 'la vraie vente est intacte');
select is((select status::text from public.products where name = 'Robe'), 'archived', 'l''article de test n''est plus en vente');
select is((select status::text from public.products where name = 'Bouilloire'), 'published', 'le vrai article reste en vente');

-- 4. Boutique bloquée par la dette de ventes de test : rouverte.
select pg_temp.mark('Bouilloire', true);
update public.app_settings set value = '500' where key = 'payouts.debt_limit';
delete from public.orders;
set local role authenticated;
insert into s values ('dette', pg_temp.sell('c2', 'Bouilloire', 1, 'cash'));
select is(pg_temp.shop_st('c2'), 'suspended', 'dette de test : boutique bloquée');
select pg_temp.as_user('a1');
select public.admin_purge_test_data(p_orders => true);
select is(pg_temp.shop_st('c2'), 'open', 'ventes de test effacées : boutique rouverte');
select * from finish();
rollback;
