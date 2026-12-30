-- Lot 5 (20261230230000) : livraison offerte, minimum, heures de service, commission par catégorie, maintenance, alertes, sexe.
begin;
create extension if not exists pgtap with schema extensions;
select plan(57);
alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'faso@test.bf', now()), ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.profiles set whatsapp_e164 = '+22670000003', first_name = 'Mariam', last_name = 'Zongo' where id = '00000000-0000-0000-0000-0000000000c3';
insert into public.addresses (id, user_id, label, city, district) values ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c3', 'Maison', 'Ouagadougou', 'Gounghin');
update public.app_settings set value = 'true' where key = 'payments.cod_default';
create function pg_temp.be(p text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true) $$;
create function pg_temp.shop(p text) returns uuid language sql security definer as $$ select id from public.shops where owner_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
create function pg_temp.add(p text, q integer) returns void language sql as
$$ select public.add_to_cart(pg_temp.prod(p), (select jsonb_build_array(jsonb_build_object('variant_id', v.id, 'quantity', q)) from public.product_variants v where v.product_id = pg_temp.prod(p) order by v.position limit 1)) $$;
create function pg_temp.o(p text) returns public.orders language sql security definer as $$ select * from public.orders where number = p $$;
create function pg_temp.notes(p text, c text) returns integer language sql security definer as
$$ select count(*)::integer from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c $$;
create function pg_temp.sql(p text) returns void language plpgsql security definer as $$ begin execute p; end $$;
create function pg_temp.val(p text) returns text language plpgsql security definer as $$ declare r text; begin execute p into r; return r; end $$;

set local role authenticated;
select pg_temp.sql($$insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a2', 'gerant@test.bf', now()), ('00000000-0000-0000-0000-0000000000a3', 'caisse@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000a4', 'livreur@test.bf', now()), ('00000000-0000-0000-0000-0000000000a5', 'prepa@test.bf', now())$$);
select pg_temp.sql($$insert into public.user_roles (user_id, role_id) select ('00000000-0000-0000-0000-0000000000' || u)::uuid, r.id from (values ('a2', 'manager'), ('a3', 'caissier'), ('a4', 'livraison'), ('a5', 'vendeur')) x (u, c) join public.roles r on r.code = x.c$$);
select pg_temp.sql($$insert into public.categories (id, name, slug, status, position) values ('c0000000-0000-4000-8000-000000000001', 'Mode essai', 'mode-essai', 'published', 900), ('c0000000-0000-4000-8000-000000000002', 'Tech essai', 'tech-essai', 'published', 901)$$);
select pg_temp.sql($$insert into public.categories (id, parent_id, name, slug, status, position) values ('c0000000-0000-4000-8000-000000000003', 'c0000000-0000-4000-8000-000000000002', 'Son essai', 'son-essai', 'published', 1)$$);
select pg_temp.be('c1');
select public.open_shop('Awa Mode', 'individual', 'Ouagadougou', '+22670000001', true);
select public.create_product_full(jsonb_build_object('category_id', c, 'name', n, 'price_fcfa', p, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[]', '[]', '{}', 20, 1)
from (values ('Robe', 20000, 'c0000000-0000-4000-8000-000000000001'), ('Radio', 10000, 'c0000000-0000-4000-8000-000000000003'), ('Foulard', 1500, 'c0000000-0000-4000-8000-000000000001')) x (n, p, c);
select pg_temp.be('c2');
select public.open_shop('Faso Électro', 'company', 'Ouagadougou', '+22670000002', true);
select public.create_product_full(jsonb_build_object('category_id', 'c0000000-0000-4000-8000-000000000003', 'name', 'Bouilloire', 'price_fcfa', 12500, 'shop_id', pg_temp.shop('c2'), 'publish', true), '[]', '[]', '{}', 5, 1);

-- Réglages contrôlés
select pg_temp.be('a1');
select throws_ok($$select public.admin_update_settings('{"delivery.free_payer": "client"}')$$, '22023', 'Choisissez qui paie le livreur : BurkiBuy ou la boutique.', 'Payeur connu');
select throws_ok($$select public.admin_update_settings('{"delivery.service_hours": {"1": ["19:00", "08:00"]}}')$$, '22023', 'Heures de service : l''heure de fin doit suivre l''heure de début.', 'Heures contrôlées');
select throws_ok($$select public.admin_update_settings('{"delivery.holidays": [{"date": "2027-02-31"}]}')$$, '22023', NULL, 'Date réelle');
select throws_ok($$select public.admin_update_settings('{"app.notice": {"on": true, "text": " "}}')$$, '22023', 'Écrivez le texte du bandeau.', 'Bandeau vide refusé');
select throws_ok($$select public.admin_update_settings('{"team.alerts": {"proof": ["client"]}}')$$, '22023', 'Alerte ou rôle inconnu.', 'Rôle inconnu refusé');
select is((select value from public.app_settings where key = 'delivery.free_enabled'), 'false', 'Livraison offerte éteinte au départ');
select is(pg_temp.val('select private.in_maintenance()'), 'false', 'Boutique ouverte au départ');

-- Heures de service (samedi 09/01/2027)
select is(pg_temp.val($$select private.service_deadline('2027-01-09 16:00+00', 6) at time zone 'UTC'$$), '2027-01-09 22:00:00', 'Sans heures : comme avant');
select public.admin_update_settings('{"delivery.service_hours": {"1": ["08:00", "19:00"], "2": ["08:00", "19:00"], "3": ["08:00", "19:00"], "4": ["08:00", "19:00"], "5": ["08:00", "19:00"], "6": ["08:00", "17:00"]}}');
select is(pg_temp.val($$select private.service_deadline('2027-01-09 16:00+00', 6) at time zone 'UTC'$$), '2027-01-11 13:00:00', 'Samedi 16 h + 6 h : lundi à 13 h');
select public.admin_update_settings('{"delivery.holidays": [{"date": "2027-01-11", "name": "Férié"}]}');
select is(pg_temp.val($$select private.service_deadline('2027-01-09 16:00+00', 6) at time zone 'UTC'$$), '2027-01-12 13:00:00', 'Jour férié sauté');
select public.admin_update_settings('{"delivery.service_hours": {}, "delivery.holidays": []}');

-- Commission : boutique, puis catégorie, puis taux général
select throws_ok($$select public.admin_set_category_commissions('{"c0000000-0000-4000-8000-000000000002": 101}')$$, '22023', NULL, 'Taux de 0 à 100');
select lives_ok($$select public.admin_set_category_commissions('{"c0000000-0000-4000-8000-000000000002": 10}')$$, 'Taux de la catégorie Tech');
select is((select c ->> 'products' from jsonb_array_elements(public.admin_category_commissions() -> 'categories') c where c ->> 'name' = 'Tech essai'), '2', 'Articles des sous-catégories comptés');
select is(pg_temp.val(format($$select private.item_commission_rate('%s', '%s')$$, pg_temp.shop('c1'), pg_temp.prod('Radio'))), '10.00', 'Sous-catégorie : taux de sa catégorie');
select is(pg_temp.val(format($$select private.item_commission_rate('%s', '%s')$$, pg_temp.shop('c1'), pg_temp.prod('Robe'))), '5.00', 'Sinon, taux général');
select public.admin_set_commission(3, pg_temp.shop('c2'));
select is(pg_temp.val(format($$select private.item_commission_rate('%s', '%s')$$, pg_temp.shop('c2'), pg_temp.prod('Bouilloire'))), '3.00', 'Taux de la boutique d''abord');
select pg_temp.be('a2');
select throws_ok($$select public.admin_set_category_commissions('{}')$$, '42501', NULL, 'Pas pour un gérant');
select pg_temp.be('c1');
select is(public.my_shop() #>> '{category_rates,0,rate}', '10.00', 'Le vendeur voit les taux propres');
select pg_temp.be('c2');
select is(public.my_shop() -> 'category_rates', '[]', 'Pas si sa boutique a son taux');

-- Minimum par boutique
select pg_temp.be('a1');
select public.admin_update_settings('{"orders.min_shop_amount": 2000, "delivery.free_enabled": true, "delivery.free_min": 25000, "delivery.free_cities": ["Ouagadougou"]}');
select pg_temp.be('c3');
select pg_temp.add('Foulard', 1);
select is(public.get_cart() #>> '{rules,min_shop}', '2000', 'Le panier connaît le minimum');
select is(public.get_cart() #>> '{rules,free_min}', '25000', 'et le montant de la livraison offerte');
select throws_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001')$$, '22023', '« Awa Mode » : la commande minimum est de 2000 FCFA, il manque 500 FCFA.', 'Minimum vérifié par le serveur');
select pg_temp.sql('delete from public.cart_items');

-- Livraison offerte : boutique par boutique, livreur toujours payé
select pg_temp.add('Robe', 1); select pg_temp.add('Radio', 1); select pg_temp.add('Bouilloire', 1);
select is(public.place_order('90000000-0000-4000-8000-000000000001', 'delivery', '70000000-0000-4000-8000-000000000001', null, 30000 + 12500 + 1000) ->> 'total_fcfa', '43500', 'Offerte chez Awa (30 000 F), payée chez Faso (12 500 F)');
select is((pg_temp.o('BB-000001-1')).delivery_fee_fcfa || '/' || (pg_temp.o('BB-000001-1')).delivery_offered_fcfa || '/' || (pg_temp.o('BB-000001-1')).delivery_offered_by, '0/1000/platform', 'Le livreur garde ses frais, payés par BurkiBuy');
select is((pg_temp.o('BB-000001-2')).delivery_fee_fcfa || '/' || (pg_temp.o('BB-000001-2')).delivery_offered_fcfa, '1000/0', 'Autre boutique : frais normaux');
select is(round((pg_temp.o('BB-000001-1')).commission_rate, 4), 6.6667, 'Taux moyen : 5 % sur la robe, 10 % sur la radio');
select is(pg_temp.val($$select private.seller_money(o) ->> 'commission_fcfa' from public.orders o where number = 'BB-000001-1'$$), '2000', 'Commission exacte : 1 000 + 1 000');
select is(pg_temp.val($$select private.seller_money(o) ->> 'earnings_fcfa' from public.orders o where number = 'BB-000001-1'$$), '28000', 'La boutique ne paie pas la livraison');
select is(pg_temp.val($$select count(*) from private.audit_logs where entity = 'public.orders' and action = 'UPDATE' and entity_id = (select id::text from public.orders where number = 'BB-000001-1')$$), '0', 'Aucune modification parasite au journal');

-- Payée par la boutique, et seuil après réduction
select pg_temp.be('a1');
select public.admin_update_settings('{"delivery.free_payer": "shop"}');
select pg_temp.sql($$insert into public.promo_codes (code, kind, value, active) values ('MOINS6', 'amount', 6000, true)$$);
select pg_temp.be('c3');
select pg_temp.add('Robe', 1); select pg_temp.add('Radio', 1);
select public.check_promo_code('MOINS6');
select is(public.place_order('90000000-0000-4000-8000-000000000002', 'delivery', '70000000-0000-4000-8000-000000000001', null, 25000, 'MOINS6') ->> 'total_fcfa', '25000', 'Après réduction (24 000 F) : la livraison est payée');
select pg_temp.add('Robe', 2);
select public.place_order('90000000-0000-4000-8000-000000000003', 'delivery', '70000000-0000-4000-8000-000000000001', null, 40000);
select is((pg_temp.o('BB-000003')).delivery_offered_by, 'shop', 'Offerte par la boutique');
select is(pg_temp.val($$select private.seller_money(o) ->> 'earnings_fcfa' from public.orders o where number = 'BB-000003'$$), '37000', 'Gain : 40 000 − 2 000 de commission − 1 000 de livraison');
select pg_temp.sql($$update public.orders set handed_by = 'platform' where number = 'BB-000003'$$);
select pg_temp.sql($$insert into public.payments (order_id, idempotency_key, receipt_number, amount_fcfa, method, received_by, collected_by) select id, gen_random_uuid(), 'R-' || number, 40000, 'orange_money', '00000000-0000-0000-0000-0000000000a1', 'platform' from public.orders where number = 'BB-000003'$$);
select pg_temp.sql($$update public.orders set status = 'closed' where number = 'BB-000003'$$);
select is(pg_temp.val($$select amount_fcfa || '/' || delivery_fcfa from public.shop_ledger where order_id = (select id from public.orders where number = 'BB-000003')$$), '37000/-1000', 'Retenue au solde quand BurkiBuy livre');
select pg_temp.sql($$insert into public.payments (order_id, idempotency_key, receipt_number, amount_fcfa, method, received_by, collected_by) select id, gen_random_uuid(), 'R-' || number, 30000, 'orange_money', '00000000-0000-0000-0000-0000000000a1', 'platform' from public.orders where number = 'BB-000001-1'$$);
select pg_temp.sql($$update public.orders set handed_by = 'seller', status = 'closed' where number = 'BB-000001-1'$$);
select is(pg_temp.val($$select amount_fcfa || '/' || delivery_fcfa from public.shop_ledger where order_id = (select id from public.orders where number = 'BB-000001-1')$$), '29000/1000', 'BurkiBuy rend les frais au vendeur qui livre');
select pg_temp.be('c1');
select is(public.my_shop_money() #>> '{month,earnings_fcfa}', '65000', 'Les frais du livreur ne sont pas un gain');

-- Maintenance
select pg_temp.be('a1');
select is(public.admin_open_carts(), 0, 'Paniers en cours');
select public.admin_update_settings('{"app.maintenance": {"on": true, "message": "Travaux"}}');
select pg_temp.be('c3');
select pg_temp.add('Robe', 1);
select throws_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001')$$, '22023', 'BurkiBuy est en maintenance : votre panier est gardé, commandez dès la réouverture.', 'Client bloqué');
select is(jsonb_array_length(public.get_cart() -> 'items'), 1, 'Panier gardé');
select throws_ok('select public.admin_open_carts()', '42501', NULL, 'Réservé à l''équipe');
select pg_temp.be('a1');
select is(pg_temp.val('select private.in_maintenance()'), 'false', 'L''équipe continue');
select public.admin_update_settings('{"app.maintenance": {"on": false, "message": "Travaux"}}');

-- Alertes par rôle
select pg_temp.sql('delete from public.notifications');
select pg_temp.sql($$select private.alert_team('payout', 'team.payout.requested', '{"boutique": "Awa", "montant": "5 000 F"}', '{}')$$);
select is(pg_temp.notes('a3', 'team.payout.requested') || '/' || pg_temp.notes('a2', 'team.payout.requested'), '1/0', 'Caissier prévenu, pas le gérant');
select is(pg_temp.val($$select string_agg(right(x::text, 2), ',' order by x::text) from private.alert_users('order_new') x$$), 'a1,a2,a5', 'Rôles hors tableau : leurs droits');
select pg_temp.be('a2');
select is(public.set_my_team_settings('{"order_new": false, "opening": "orders"}') ->> 'opening', 'orders', 'Page d''ouverture gardée');
select is(pg_temp.val($$select string_agg(right(x::text, 2), ',' order by x::text) from private.alert_users('order_new') x$$), 'a1,a5', 'Alerte coupée par la personne');
select is((select count(*)::integer from jsonb_array_elements(public.my_team_settings() -> 'alerts') a where a ->> 'key' = 'payout'), 0, 'Seules les alertes de son rôle');
select pg_temp.be('c3');
select throws_ok('select public.my_team_settings()', '42501', NULL, 'Pas pour un client');
select is(pg_temp.val($$select private.send_team_digest(date_trunc('day', now()) + interval '18 hours')$$), '0', 'Pas avant l''heure');
select is(pg_temp.val($$select private.send_team_digest(date_trunc('day', now()) + interval '19 hours 5 minutes')$$), '3', 'Résumé à 19 h : administrateur, gérant, caissier');
select is(pg_temp.val($$select private.send_team_digest(date_trunc('day', now()) + interval '20 hours')$$), '0', 'Une seule fois par jour');

-- Client : préférences, notifications et sexe
select is(public.set_my_shopping_preferences('moov_money', 'Ouagadougou') ->> 'payment', 'moov_money', 'Paiement préféré');
select throws_ok($$select public.set_my_shopping_preferences('visa')$$, '22023', NULL, 'Moyen inconnu');
select is(public.set_my_notification_preferences('{"favorites": false}') -> 'favorites', 'false', 'Favoris coupés');
select pg_temp.sql($$select private.notify('00000000-0000-0000-0000-0000000000c3', 'alert.price_drop', '{"article": "Robe"}', '{}')$$);
select is(pg_temp.notes('c3', 'alert.price_drop'), 0, 'Rien n''arrive');
select lives_ok($$update public.profiles set gender = 'female' where id = '00000000-0000-0000-0000-0000000000c3'$$, 'Le client indique son sexe');
select pg_temp.be('c1');
select is((select count(*)::integer from public.profiles where id = '00000000-0000-0000-0000-0000000000c3'), 0, 'Le vendeur ne le voit pas');
select pg_temp.be('a1');
select is(public.admin_get_customer('00000000-0000-0000-0000-0000000000c3') ->> 'gender', 'female', 'L''équipe le voit');
select is(public.admin_stats() #>> '{genders,groups,female}', '{"buyers": null, "hidden": true}', 'Moins de 5 personnes : pas de détail');
select * from finish();
rollback;
