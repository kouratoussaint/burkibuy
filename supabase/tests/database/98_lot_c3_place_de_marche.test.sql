-- Lot C3 de l'audit (29/12/2026) : fiche d'une boutique, relevé mensuel, rappels « J'ai bien reçu », catégorie
-- obligatoire pour publier. Mise en place reprise du test 97.
begin;
create extension if not exists pgtap with schema extensions;
select plan(49);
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
set local role authenticated;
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

-- Commande chez les deux boutiques (comme au test 97).
select pg_temp.as_user('c3');
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 1));
select public.add_to_cart(pg_temp.prod('Robe'), pg_temp.lines('Robe', 1));
select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001');
reset role;
create function pg_temp.n(p text, c text) returns integer language sql security definer as
$$ select count(*)::integer from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c $$;

-- 1. Réglages et modèles.
select is((select count(*)::integer from private.setting_specs where key in ('orders.receipt_reminder', 'orders.receipt_remind_hours', 'orders.receipt_remind_again_hours')),
          3, 'réglages des rappels « J''ai bien reçu »');
select is((select count(*)::integer from public.notification_templates where code in ('order.receipt_reminder', 'shop.statement_ready')), 2,
          'modèles : rappel au client, relevé prêt');
select is((select value::text from public.app_settings where key = 'orders.receipt_remind_again_hours'), '48', 'second rappel à 48 h par défaut');

-- 2. Catégorie obligatoire pour publier.
set local role authenticated;
select pg_temp.as_user('c1');
select throws_ok($$select public.create_product_full(jsonb_build_object('name', 'Pagne', 'price_fcfa', 5000, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[]', '[]', '{}', 3, 1)$$,
                 '22023', 'Choisissez une catégorie pour publier cet article.', 'publier sans catégorie : refusé');
select lives_ok($$select public.create_product_full(jsonb_build_object('name', 'Pagne', 'price_fcfa', 5000, 'shop_id', pg_temp.shop('c1')), '[]', '[]', '{}', 3, 1)$$,
                'brouillon sans catégorie : accepté');
select throws_ok(format($$select public.save_shop_product('%s', '{"status": "published"}')$$, pg_temp.prod('Pagne')), '22023', NULL,
                 'mettre en ligne un brouillon sans catégorie : refusé');
select is(public.admin_bulk_products(array[pg_temp.prod('Pagne')], 'publish'), '{"done": 0, "skipped": ["Pagne"]}'::jsonb,
          'publication en lot : article sans catégorie laissé de côté');
reset role;
update public.products set category_id = null where name = 'Robe';
set local role authenticated;
select pg_temp.as_user('c1');
select lives_ok(format($$select public.save_shop_product('%s', '{"name": "Robe longue"}')$$, pg_temp.prod('Robe')),
                'article déjà en ligne sans catégorie : il le reste');
select is((select status::text from public.products where id = pg_temp.prod('Robe longue')), 'published', 'toujours en ligne');

-- 3. Fiche d'une boutique.
select throws_ok(format($$select public.admin_shop_sheet('%s')$$, pg_temp.shop('c1')), '42501', NULL, 'un vendeur ne lit pas la fiche de la console');
select pg_temp.as_user('a1');
select lives_ok(format($$select public.admin_set_commission(4, '%s')$$, pg_temp.shop('c1')), 'commission propre de 4 %');
select is(public.admin_shop_sheet(pg_temp.shop('c1')) #>> '{owner,email}', 'awa@test.bf', 'propriétaire sans nom : son adresse');
select is((public.admin_shop_sheet(pg_temp.shop('c1')) #>> '{owner,incomplete}')::boolean, true, 'propriétaire sans nom : signalé');
select throws_ok(format($$select public.admin_shop_sheet('%s', 'semaine')$$, pg_temp.shop('c1')), '22023', NULL, 'période inconnue refusée');
select ok((public.admin_shop_sheet(pg_temp.shop('c1'), 'year') -> 'figures') ?& array['sales_fcfa', 'orders', 'commission_fcfa', 'rating', 'reviews', 'cancelled', 'orders_total', 'returns'],
          'chiffres de la période');
select is((public.admin_shop_sheet(pg_temp.shop('c1'), 'month') #>> '{figures,orders_total}')::integer, 1, 'une commande ce mois-ci');
select is(jsonb_array_length(public.admin_shop_sheet(pg_temp.shop('c1')) -> 'stockouts'), 0, 'aucune rupture');
reset role;
update public.product_stock set on_hand = reserved where product_id = pg_temp.prod('Robe longue');
set local role authenticated;
select pg_temp.as_user('a1');
select is(public.admin_shop_sheet(pg_temp.shop('c1')) #>> '{stockouts,0,name}', 'Robe longue', 'rupture : article en ligne à 0');
select is((select array_agg(x ->> 'kind' order by x ->> 'kind') from jsonb_array_elements(public.admin_shop_sheet(pg_temp.shop('c1')) -> 'history') x),
          array['commission', 'opened'], 'historique : ouverture et commission');
select is((select x #>> '{data,commission_rate}' from jsonb_array_elements(public.admin_shop_sheet(pg_temp.shop('c1')) -> 'history') x where x ->> 'kind' = 'commission'),
          '4', 'historique : taux de la commission');

-- 4. Relevé mensuel.
reset role;
insert into public.shop_ledger (shop_id, kind, amount_fcfa, sales_fcfa, delivery_fcfa, commission_fcfa, cash_fcfa, created_at) values
  (pg_temp.shop('c1'), 'order', 16000, 20000, 1000, 1000, 4000, '2026-11-10 10:00+00'),
  (pg_temp.shop('c1'), 'payout', -10000, 0, 0, 0, 0, '2026-11-20 10:00+00'),
  (pg_temp.shop('c1'), 'order', 9000, 10000, 0, 1000, 0, '2026-12-05 10:00+00');
set local role authenticated;
select pg_temp.as_user('c1');
select is((public.shop_statement(null, '2026-11-15') #>> '{totals,sales_fcfa}')::integer, 20000, 'relevé de novembre : ventes du mois');
select is((public.shop_statement(null, '2026-11-01') #>> '{totals,payouts_fcfa}')::integer, 10000, 'relevé : retraits');
select is((public.shop_statement(null, '2026-11-01') ->> 'available_fcfa')::integer, 6000, 'relevé : solde de fin de mois');
select is((public.shop_statement(null, '2026-11-01') #>> '{totals,cash_fcfa}')::integer, 4000, 'relevé : espèces reçues par le vendeur');
select throws_ok($$select public.shop_statement(null, (current_date + interval '2 months')::date)$$, '22023', NULL, 'mois à venir refusé');
select ok((select bool_or((m ->> 'month') = '2026-11-01' and (m ->> 'complete')::boolean) from jsonb_array_elements(public.my_shop_statements()) m),
          'mes relevés : novembre prêt');
select pg_temp.as_user('c2');
select throws_ok(format($$select public.shop_statement('%s', '2026-11-01')$$, pg_temp.shop('c1')), '42501', NULL, 'un autre vendeur ne lit pas ce relevé');
select pg_temp.as_user('a1');
select is((public.shop_statement(pg_temp.shop('c1'), '2026-11-01') #>> '{totals,commission_fcfa}')::integer, 1000, 'l''équipe lit le relevé');
select pg_temp.as_user('c3');
select throws_ok($$select public.my_shop_statements()$$, 'P0002', NULL, 'un client sans boutique : rien');

-- Relevé prêt : une notification par boutique et par mois, les trois premiers jours.
reset role;
select is(private.send_statement_notices('2026-12-02'), 1, 'le 2 décembre : relevé de novembre annoncé à Awa Mode');
select is(pg_temp.n('c1', 'shop.statement_ready'), 1, 'le vendeur est prévenu');
select is(private.send_statement_notices('2026-12-03'), 0, 'une seule fois');
select is(private.send_statement_notices('2027-01-05'), 0, 'après le 3 du mois : rien');

-- 5. Rappels « J'ai bien reçu ».
create function pg_temp.hand(p text, h integer) returns void language sql as $$
  update public.orders set status = 'delivered' where number = p;
  insert into public.order_events (order_id, from_status, to_status, comment, client_visible, created_at)
  values (pg_temp.ord(p), 'out_for_delivery', 'delivered', 'Remise', true, now() - make_interval(hours => h));
$$;
select pg_temp.hand('BB-000001-1', 25);
select is(private.send_receipt_reminders(), 1, 'remise il y a 25 h : premier rappel');
select is(pg_temp.n('c3', 'order.receipt_reminder'), 1, 'le client reçoit le rappel');
select is(private.send_receipt_reminders(), 0, 'pas de deuxième rappel avant 48 h');
update public.order_events set created_at = now() - interval '49 hours' where order_id = pg_temp.ord('BB-000001-1') and comment = 'Remise';
select is(private.send_receipt_reminders(), 1, 'remise il y a 49 h : second rappel');
select is(private.send_receipt_reminders(), 0, 'deux rappels au plus');
select is((select receipt_reminders::integer from public.orders where number = 'BB-000001-1'), 2, 'rappels comptés sur la commande');
-- Une remise ancienne (mise en service) ne déclenche rien.
select pg_temp.hand('BB-000001-2', 200);
select is(private.send_receipt_reminders(), 0, 'remise ancienne : pas de rappel');
-- Confirmée : plus de rappel.
update public.order_events set created_at = now() - interval '25 hours' where order_id = pg_temp.ord('BB-000001-2') and comment = 'Remise';
update public.orders set received_confirmed_at = now() where number = 'BB-000001-2';
select is(private.send_receipt_reminders(), 0, 'réception confirmée : pas de rappel');
-- Coupé dans les réglages : rien.
update public.orders set received_confirmed_at = null where number = 'BB-000001-2';
update public.app_settings set value = 'false' where key = 'orders.receipt_reminder';
select is(private.send_receipt_reminders(), 0, 'rappels coupés : rien');
update public.app_settings set value = 'true' where key = 'orders.receipt_reminder';
update public.app_settings set value = '0' where key = 'orders.receipt_remind_again_hours';
select is(private.send_receipt_reminders(), 1, 'rappels rétablis : premier rappel de l''autre partie');
update public.order_events set created_at = now() - interval '49 hours' where order_id = pg_temp.ord('BB-000001-2') and comment = 'Remise';
select is(private.send_receipt_reminders(), 0, 'second rappel à 0 : un seul rappel');
-- B92 : la confirmation remplace les rappels, qui ne reviennent plus avec leurs boutons.
select pg_temp.as_user('c3');
select lives_ok(format($$select public.confirm_order_received('%s')$$, pg_temp.ord('BB-000001-1')), 'le client confirme la réception');
reset role;
select is((select count(*)::integer from public.notifications where template_code = 'order.receipt_reminder'
           and data ->> 'order_id' = pg_temp.ord('BB-000001-1')::text), 0, 'plus de rappel pour cette commande');
select is((select count(*)::integer from public.notifications where template_code = 'order.receipt_confirmed' and title = 'Réception confirmée'
           and body like '%BB-000001-1%' and read_at is not null), 2, 'les deux rappels disent « Réception confirmée » et sont lus');
select is((select count(*)::integer from public.notifications where template_code = 'order.receipt_reminder'
           and data ->> 'order_id' = pg_temp.ord('BB-000001-2')::text), 1, 'le rappel de l''autre partie reste à confirmer');
select is(private.settle_receipt_reminders(pg_temp.ord('BB-000001-2')), 0, 'rien à régler sans confirmation');
select * from finish();
rollback;
