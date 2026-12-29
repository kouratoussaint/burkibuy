-- 29/12/2026 : « Terminée » au lieu de « Clôturée » ; une partie pas encore payée n'est jamais « en retard » (liste des
-- commandes de la console Web). Mise en place reprise du test 95.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);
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

-- 1. Réglage par boutique.
set local role authenticated;
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true, 'Belleville', null, true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Robe', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[{"name": "Vert"}]', '["M"]', '{}', 8, 2);
select pg_temp.as_user('c2');
select public.open_shop('Faso Électro', 'company', 'Ouagadougou', '+22670000002', true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Bouilloire', 'price_fcfa', 12500, 'shop_id', pg_temp.shop('c2'), 'publish', true), '[]', '[]', '{}', 5, 1);
select is((public.my_shop() ->> 'cod_enabled'), 'false', 'nouvelle boutique : pas de paiement à la livraison par défaut');
select throws_ok(format($$select public.admin_set_shop_cod('%s', true)$$, pg_temp.shop('c2')), '42501', NULL, 'le vendeur ne le change pas');
select pg_temp.as_user('a1');
select lives_ok(format($$select public.admin_set_shop_cod('%s', true)$$, pg_temp.shop('c2')), 'BurkiBuy l''active pour Faso Électro');
select is((public.admin_shops() ->> 'cod_count')::integer, 2, 'boutiques qui le prennent : BurkiBuy et Faso Électro');
select is((select (x ->> 'cod_enabled')::boolean from jsonb_array_elements(public.admin_shops() -> 'items') x where x ->> 'name' = 'Awa Mode'), false, 'console : réglage de la boutique');

-- 2. Commande chez deux boutiques : Awa Mode payée d'abord, Faso Électro à la livraison.
select pg_temp.as_user('c3');
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 1));
select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.lines('Robe', 1));
select is((select bool_and((x #>> '{shop,cod}')::boolean) filter (where x #>> '{shop,name}' = 'Awa Mode') from jsonb_array_elements(public.get_cart() -> 'items') x),
          false, 'panier : la boutique dit si elle prend le paiement à la livraison');
select lives_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001')$$, 'commande passée');
select is((pg_temp.o('BB-000001-1')).pay_first, false, 'Faso Électro : à la livraison');
select is((pg_temp.o('BB-000001-2')).pay_first, true, 'Awa Mode : payée d''abord');
reset role;
select is(private.order_status_label('closed'), 'Terminée', 'libellé du statut closed');
select is(private.order_is_late(pg_temp.o('BB-000001-2')), false, 'partie pas encore payée : pas en retard (jamais null)');
update public.orders set released_at = null, created_at = now() - interval '3 days' where number = 'BB-000001-2';
select is(private.order_is_late(pg_temp.o('BB-000001-2')), false, 'même ancienne, sans réception : pas en retard');
set local role authenticated;
select pg_temp.as_user('a1');
select is((select count(*)::integer from jsonb_array_elements(public.admin_list_orders() -> 'items') x where x -> 'late' = 'null'::jsonb or not (x ? 'late')), 0, 'console : « en retard » toujours oui ou non');
select pg_temp.as_user('c3');
select lives_ok(format($$select public.submit_payment_proof('%s', 'orange_money', 19000, pg_temp.file('payment-proofs', '%s/c.jpg'), false, null)$$,
                       pg_temp.ord('BB-000001-2'), pg_temp.ord('BB-000001-2')), 'capture d''une seule partie');
select pg_temp.as_user('a1');
select is((select count(*)::integer from jsonb_array_elements(to_jsonb(public.pending_payment_proofs())) x, jsonb_array_elements(x -> 'parts') pt where not (pt ? 'cod_enabled')), 0,
          'captures à vérifier : chaque partie dit si elle prend le paiement à la livraison');
select is((select count(*)::integer from jsonb_array_elements(public.admin_payment_proofs('pending') -> 'items') x, jsonb_array_elements(x -> 'parts') pt where not (pt ? 'cod_enabled')), 0,
          'toutes les captures : idem');
reset role;
select is((select count(*)::integer from public.order_events where comment ilike '%clôturée%'), 0, 'plus de message « clôturée »');
select * from finish();
rollback;
