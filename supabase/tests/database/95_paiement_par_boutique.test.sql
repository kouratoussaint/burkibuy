-- Lot du 29/12/2026 : paiement à la livraison par boutique, parties payées d'abord, captures par partie,
-- « J'ai bien reçu », argent disponible et sans délai (tests), mot « retrait ».
begin;
create extension if not exists pgtap with schema extensions;
select plan(47);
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
select is((pg_temp.o('BB-000001-2')).released_at, null, 'pas encore envoyée à la boutique');
select is(public.get_order(pg_temp.ord('BB-000001-2')) ->> 'awaiting_payment', 'true', 'client : en attente du paiement');
select is(pg_temp.notes('c1', 'shop.order_received'), 0, 'Awa Mode pas prévenue avant le paiement');
select is(pg_temp.notes('c2', 'shop.order_received'), 1, 'Faso Électro prévenue tout de suite');
select pg_temp.as_user('c1');
select is((public.my_shop_orders() -> 'items')::text, '[]', 'Awa Mode ne voit pas encore la commande');
select throws_ok(format($$select public.my_shop_order('%s')$$, pg_temp.ord('BB-000001-2')), 'P0002', NULL, 'ni son détail');
select pg_temp.as_user('c2');
select is(jsonb_array_length(public.my_shop_orders() -> 'items'), 1, 'Faso Électro voit sa partie');
select is((public.my_shop_order(pg_temp.ord('BB-000001-1')) ->> 'due_fcfa')::integer, 12500, 'seulement son montant, sans la livraison');

-- 3. Choix du client : payer maintenant aussi chez une boutique qui prend la livraison.
select pg_temp.as_user('c3');
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 1));
select lives_ok(format($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001', p_pay_now => '["%s"]')$$, pg_temp.shop('c2')),
                'payer maintenant chez Faso Électro');
select is((pg_temp.o('BB-000002')).pay_first, true, 'partie payée d''abord par choix');
select pg_temp.set('payments.mobile_money', '{"orange_money": {"enabled": false}, "moov_money": {"enabled": false}}');
select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.lines('Robe', 1));
select throws_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001')$$, '22023',
                 '« Awa Mode » demande le paiement à la commande, indisponible pour le moment.', 'sans paiement mobile : pas de commande chez Awa Mode');
select pg_temp.set('payments.mobile_money', '{"orange_money": {"enabled": true, "number": "+22670000010", "holder": "BurkiBuy"}}');

-- 4. Capture commune : l'équipe choisit les parties.
select lives_ok(format($$select public.submit_payment_proof('%s', 'orange_money', 18000, pg_temp.file('payment-proofs', '%s/c.jpg'), true, array['%s']::uuid[])$$,
                       pg_temp.ord('BB-000001-1'), pg_temp.ord('BB-000001-1'), pg_temp.ord('BB-000001-2')), 'capture commune pour la partie d''Awa Mode');
select pg_temp.as_user('c2');
select is(public.my_shop_order(pg_temp.ord('BB-000001-1')) ->> 'proof_pending', 'false', 'Faso Électro : cette capture n''est pas pour lui');
select pg_temp.as_user('a1');
create temp table pf on commit drop as select (x ->> 'id')::uuid as id, x from jsonb_array_elements(public.pending_payment_proofs()) x;
select is((select jsonb_array_length(x -> 'parts') from pf), 2, 'console : les deux parties proposées');
select is((select string_agg(p ->> 'number' || ':' || (p ->> 'intended'), ',' order by p ->> 'number') from pf, jsonb_array_elements(x -> 'parts') p),
          'BB-000001-1:false,BB-000001-2:true', 'pré-cochée : la partie voulue par le client');
select throws_ok(format($$select public.review_payment_proof('%s', true, 18000, null, array['%s', '%s']::uuid[])$$, (select id from pf), pg_temp.ord('BB-000001-1'), pg_temp.ord('BB-000001-2')),
                 '22023', NULL, 'parties cochées différentes du montant lu');
select throws_ok(format($$select public.review_payment_proof('%s', true, 18000, null, '{}'::uuid[])$$, (select id from pf)), '22023', 'Cochez au moins une partie.', 'au moins une partie');
select lives_ok(format($$select public.review_payment_proof('%s', true, 18000, null, array['%s']::uuid[])$$, (select id from pf), pg_temp.ord('BB-000001-2')),
                'validée pour la partie d''Awa Mode seulement');
select is(pg_temp.paid('BB-000001-1'), 0, 'Faso Électro non touchée');
select isnt((pg_temp.o('BB-000001-2')).released_at, null, 'paiement vérifié : envoyée à Awa Mode');
select is(pg_temp.notes('c1', 'shop.order_received'), 1, 'Awa Mode prévenue');
select pg_temp.as_user('c1');
select is(jsonb_array_length(public.my_shop_orders() -> 'items'), 1, 'Awa Mode voit maintenant sa partie');

-- 5. Remise en espèces, « J'ai bien reçu » et argent disponible.
select pg_temp.as_user('c2');
select public.my_shop_order_step(pg_temp.ord('BB-000001-1'), 'confirm');
select public.my_shop_order_step(pg_temp.ord('BB-000001-1'), 'ready');
select public.my_shop_order_step(pg_temp.ord('BB-000001-1'), 'depart');
select pg_temp.as_user('c3');
select throws_ok(format($$select public.confirm_order_received('%s')$$, pg_temp.ord('BB-000001-1')), '22023', NULL, 'pas avant la remise');
select pg_temp.as_user('c2');
select public.my_shop_order_step(pg_temp.ord('BB-000001-1'), 'deliver', null, 'cash');
select pg_temp.as_user('c3');
select is((public.get_order(pg_temp.ord('BB-000001-1')) ->> 'cash_to_confirm_fcfa')::integer, 12500, 'espèces à confirmer');
select is(public.get_order(pg_temp.ord('BB-000001-1')) ->> 'can_confirm_receipt', 'true', 'bouton proposé');
select lives_ok(format($$select public.confirm_order_received('%s')$$, pg_temp.ord('BB-000001-1')), 'J''ai bien reçu et payé 13 500 F');
select is((public.get_order(pg_temp.ord('BB-000001-1')) ->> 'cash_to_confirm_fcfa')::integer, 0, 'espèces confirmées');
select is(pg_temp.notes('c2', 'shop.order_confirmed'), 1, 'vendeur prévenu');
select pg_temp.as_user('c2');
select is(public.my_shop_order(pg_temp.ord('BB-000001-1')) ->> 'cash_confirmed', 'true', 'vendeur : espèces confirmées par le client');

-- Partie d'Awa Mode, payée par mobile money : disponible dès la confirmation.
select pg_temp.as_user('c1');
select public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'confirm');
select public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'ready');
select public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'depart');
select public.my_shop_order_step(pg_temp.ord('BB-000001-2'), 'deliver');
select is(pg_temp.bal('c1'), '0/17100/0', 'livrée et payée : en attente du client');
select is(public.my_shop_money() #>> '{movements,0,awaiting_client}', 'true', 'mouvement : en attente du client');
select pg_temp.as_user('c3');
select public.confirm_order_received(pg_temp.ord('BB-000001-2'));
select is(pg_temp.bal('c1'), '17100/0/0', 'le client confirme : disponible tout de suite');
select pg_temp.set('payouts.release_on_confirm', 'false');
select is(pg_temp.bal('c1'), '0/17100/0', 'réglage coupé : délai de retour');

-- 6. Sans délai (tests).
select pg_temp.set('returns.no_delay', 'true');
select is(pg_temp.bal('c1'), '17100/0/0', 'sans délai : disponible tout de suite');
select is(pg_temp.rdays('BB-000001-2'), 0, 'sans délai : aucun retour');
select pg_temp.as_user('c1');
select is(public.my_shop_money() ->> 'return_days', '0', 'Mon argent : aucun délai');
select pg_temp.set('returns.no_delay', 'false');

-- 7. Retrait.
reset role;
select is((select title_tpl from public.notification_templates where code = 'team.payout.requested'), 'Retrait à envoyer', 'mot « retrait » dans les avis');
select is((select count(*)::integer from public.notification_templates where title_tpl || body_tpl ~* 'versement'), 0, 'plus de « versement »');

select * from finish();
rollback;
