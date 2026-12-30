-- Ma boutique : livraison payée au livreur et hors de l'argent, soldes corrigés, statistiques du vendeur (20261230100000).
begin;
create extension if not exists pgtap with schema extensions;
select plan(44);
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

-- 1. Le client paie les articles ; la livraison va au livreur.
create temp table a on commit drop as select pg_temp.sell(1, 'none') as id;
select pg_temp.as_user('c3');
select is((public.get_order(id) ->> 'total_fcfa')::integer, 19000, 'total de la commande') from a;
select is((public.get_order(id) ->> 'due_fcfa')::integer, 18000, 'à payer à BurkiBuy : les articles') from a;
select is((public.get_order(id) ->> 'balance_fcfa')::integer, 18000, 'reste à payer : les articles') from a;
select is((public.my_order_group(id) ->> 'delivery_fcfa')::integer, 1000, 'livraison annoncée à part') from a;
select is((public.my_order_group(id) ->> 'balance_fcfa')::integer, 18000, 'reste commun sans la livraison') from a;
select throws_ok(format($$select public.submit_payment_proof('%s', 'orange_money', 19000, pg_temp.file('payment-proofs', '%s/z.jpg'))$$, id, id), '22023', NULL, 'pas de livraison payée à l''avance') from a;
select throws_ok($$select private.order_due(gen_random_uuid())$$, '42501', NULL, 'fonction privée') ;
select pg_temp.as_user('c1');
select is(public.my_shop_order(id) -> 'money' ->> 'delivery_fcfa', '0', 'argent du vendeur sans la livraison') from a;
select is(public.my_shop_order(id) -> 'money' ->> 'earnings_fcfa', '17100', 'il gagne 18 000 - 900') from a;
select is(public.my_shop_orders('all') #>> '{items,0,total_fcfa}', '18000', 'liste : montant des articles');
select is(public.my_shop_orders('all') #> '{items,0,actions}', '["confirm", "refuse"]'::jsonb, 'liste : étapes possibles');
select pg_temp.as_user('a1');
select lives_ok($$select public.admin_payouts('all')$$, 'retraits : tous');
select throws_ok($$select public.admin_payouts('autre')$$, '22023', NULL, 'retraits : filtre inconnu');
select pg_temp.as_user('c1');

-- 2. Ventes terminées.
create temp table m on commit drop as select pg_temp.sell(1, 'mobile') as id;
select is(pg_temp.bal('c1'), '0/17100/0', 'payée par mobile money : 17 100');
create temp table c on commit drop as select pg_temp.sell(2, 'cash') as id;
select is(pg_temp.bal('c1'), '0/15300/0', 'espèces : la commission de 1 800 est due');
select is(public.my_shop_money() -> 'month' ->> 'delivery_fcfa', '0', 'mois : aucune livraison dans l''argent');
select is(public.my_shop_money() -> 'courier', '{"fcfa": 2000, "count": 2}'::jsonb, 'livraisons du mois, à part');
select is(public.my_shop_month(current_date) -> 'courier', '{"fcfa": 2000, "count": 2}'::jsonb, 'autre mois : même calcul');

-- 3. Statistiques.
select is(pg_temp.st('sales_fcfa'), '72000', 'ventes : 4 × 18 000, sans livraison');
select is(pg_temp.st('earnings_fcfa'), '68400', 'gain après commission');
select is(pg_temp.st('orders') || '/' || pg_temp.st('done') || '/' || pg_temp.st('open') || '/' || pg_temp.st('cancelled'), '3/2/1/0', 'commandes');
select is(pg_temp.st('pieces') || '/' || pg_temp.st('basket_fcfa'), '4/24000', 'articles vendus et panier moyen');
select is(pg_temp.st('customers') || '/' || pg_temp.st('returning_customers'), '1/1', 'clients déjà venus');
select is(pg_temp.st('top,0,name') || '/' || pg_temp.st('top,0,pieces'), 'Robe/4', 'meilleur article');
select is(pg_temp.st('cities,0,city') || '/' || pg_temp.st('cities,0,orders'), 'Ouagadougou/3', 'villes');
select is(pg_temp.st('online') || '/' || pg_temp.st('out_of_stock') || '/' || pg_temp.st('unsold,0'), '2/1/Foulard', 'articles à surveiller');
select is(pg_temp.st('step') || '/' || (select sum((e ->> 'sales_fcfa')::integer) from jsonb_array_elements(pg_temp.st('series')::jsonb) e), 'week/72000', 'courbe : total égal aux ventes');
select is(jsonb_array_length(public.my_shop_stats(current_date - 6, current_date) -> 'series'), 7, '7 jours : 7 barres');
select is(jsonb_array_length(public.my_shop_stats(current_date - 29, current_date) -> 'series'), 4, '30 jours : 4 semaines');
select is(public.my_shop_stats(current_date - 29, current_date) #>> '{series,3,to}', current_date::text, 'la dernière va jusqu''à aujourd''hui');
select ok(jsonb_array_length(public.my_shop_stats(date_trunc('year', current_date)::date, date_trunc('year', current_date)::date + 364) -> 'series') = 12, 'année : 12 mois');
select is(public.my_shop_stats(current_date - 60, current_date - 31) ->> 'sales_fcfa', '0', 'période sans vente');
select is(pg_temp.st('prev_sales_fcfa'), '0', 'période d''avant');
select throws_ok($$select public.my_shop_stats(current_date, current_date - 1)$$, '22023', NULL, 'période inversée');
select throws_ok($$select public.my_shop_stats(null, current_date)$$, '22023', NULL, 'période vide');
select lives_ok($$select public.my_shop_order_step((select id from a), 'refuse', 'Plus en stock')$$, 'refus');
select is(pg_temp.st('sales_fcfa') || '/' || pg_temp.st('cancelled') || '/' || pg_temp.st('cancelled_by_shop'), '54000/1/1', 'annulée : hors des ventes, comptée à part');
select pg_temp.as_user('c3');
select throws_ok($$select public.my_shop_stats(current_date, current_date)$$, 'P0002', NULL, 'sans boutique : refusé');
reset role;
select ok(not has_function_privilege('anon', 'public.my_shop_stats(date, date)', 'execute'), 'visiteur : refusé');

-- 4. Anciennes commandes, écrites comme avant : la livraison sort par une ligne visible.
alter table public.shop_ledger disable trigger shop_ledger_append_only;
delete from public.shop_ledger;
insert into public.shop_ledger (shop_id, kind, amount_fcfa, order_id, sales_fcfa, delivery_fcfa, commission_fcfa, cash_fcfa, available_at)
select pg_temp.shop('c1'), 'order', 18100, id, 18000, 1000, 900, 0, now() from m
union all select pg_temp.shop('c1'), 'order', -1800, id, 36000, 1000, 1800, 37000, now() from c;
alter table public.shop_ledger enable trigger shop_ledger_append_only;
update public.payments set amount_fcfa = amount_fcfa + 1000 where order_id in (select id from m union select id from c);
update public.orders set delivery_apart = false where id in (select id from m union select id from c);
select is(private.order_due(id), 19000, 'déjà payée livraison comprise : rien à rembourser') from m;
select private.sync_order_ledger(id, 'correction') from (select id from m union all select id from c) x;
select is((select string_agg(kind || ':' || amount_fcfa, ' ' order by amount_fcfa) from public.shop_ledger where kind <> 'order'), 'correction:-1000 correction:0', 'payée à l''avance : 1 000 F en moins ; espèces : inchangé');
set local role authenticated;
select pg_temp.as_user('c1');
select is(jsonb_array_length(public.my_shop_money() -> 'movements'), 3, 'la correction à 0 F ne s''affiche pas');
select is((public.my_shop_money() -> 'month') - 'from'::text, '{"sales_fcfa": 54000, "delivery_fcfa": 0, "commission_fcfa": 2700, "earnings_fcfa": 51300}'::jsonb, 'mois corrigé');
reset role;
select is(pg_temp.bal('c1'), '15300/0/0', 'solde corrigé');

select * from finish();
rollback;
