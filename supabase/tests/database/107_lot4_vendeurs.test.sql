-- Lot 4 (20261230220000) : vendeurs (pause, horaires, codes, promotions, argent, bannières, avis, clients, partage).
begin;
create extension if not exists pgtap with schema extensions;
select plan(73);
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
select pg_temp.be('c1');
select public.open_shop('Awa Mode & Pagne', 'individual', 'Ouagadougou', '+22670000001', true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', n, 'price_fcfa', p, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[]', '[]', '{}', 20, 1)
from (values ('Robe', 20000), ('Sac', 10000), ('Foulard', 3000)) x (n, p);
select pg_temp.be('c2');
select public.open_shop('Awa Mode Pagne', 'company', 'Bobo-Dioulasso', '+22670000002', true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Bouilloire', 'price_fcfa', 12500, 'shop_id', pg_temp.shop('c2'), 'publish', true), '[]', '[]', '{}', 5, 1);

-- Lien court
select is(public.my_shop() ->> 'slug', 'awa-mode-pagne-2', 'Deux noms proches : deux liens');
select is(pg_temp.val($$select private.shop_slug('Boutique', gen_random_uuid())$$), 'boutique-2', 'Une adresse du site n''est jamais donnée');
select is(public.shop_by_slug('AWA-mode-pagne'), pg_temp.shop('c1'), 'Le lien ouvre la boutique');
select public.visit_shop_link('awa-mode-pagne', '11111111-1111-4111-8111-111111111111');
select public.visit_shop_link('awa-mode-pagne', '11111111-1111-4111-8111-111111111111');
select pg_temp.be('c1');
select is(public.my_shop_share() ->> 'week', '1', 'Une visite par personne et par jour');

-- Horaires et délais
select throws_ok($$select public.update_shop_options('{"opening": {"1": ["19:00", "08:00"]}}')$$, '22023', 'L''heure de fermeture doit suivre l''heure d''ouverture.', 'Heures contrôlées');
select throws_ok($$select public.update_shop_options('{"commission_rate": 0}')$$, '22023', 'Modification inconnue.', 'Rien d''autre ne se change ici');
select lives_ok($$select public.update_shop_options('{"opening": {"1": ["08:00", "18:00"], "2": ["08:00", "18:00"], "3": ["08:00", "18:00"], "4": ["08:00", "18:00"], "5": ["08:00", "18:00"], "6": ["08:00", "12:00"], "7": null}}')$$, 'Horaires enregistrés');
-- Lundi 04/01/2027
select is(pg_temp.val(format($$select private.shop_deadline('%s', '2027-01-04 09:00+00', 6) at time zone 'UTC'$$, pg_temp.shop('c1'))), '2027-01-04 15:00:00', 'Le même jour');
select is(pg_temp.val(format($$select private.shop_deadline('%s', '2027-01-04 16:00+00', 6) at time zone 'UTC'$$, pg_temp.shop('c1'))), '2027-01-05 12:00:00', 'Le délai s''arrête à la fermeture et repart à l''ouverture');
select is(pg_temp.val(format($$select private.shop_deadline('%s', '2027-01-09 20:00+00', 6) at time zone 'UTC'$$, pg_temp.shop('c1'))), '2027-01-11 14:00:00', 'Commande du samedi soir : compte à partir de lundi');
select pg_temp.sql(format($$update public.shops set closed_days = '[{"date": "2027-01-11"}]' where id = '%s'$$, pg_temp.shop('c1')));
select is(pg_temp.val(format($$select private.shop_deadline('%s', '2027-01-09 20:00+00', 6) at time zone 'UTC'$$, pg_temp.shop('c1'))), '2027-01-12 14:00:00', 'Jour fermé sauté');
select is(pg_temp.val(format($$select private.shop_deadline('%s', '2027-01-04 20:00+00', 6) at time zone 'UTC'$$, pg_temp.shop('c2'))), '2027-01-05 02:00:00', 'Sans horaires : comme avant');
select public.update_shop_options('{"opening": null, "closed_days": []}');

-- Préparation, stock bas, remerciement
select public.update_shop_options('{"prep_days": 2}');
select is(pg_temp.val(format($$select private.delivery_lead_hours('Ouagadougou', '%s') - private.delivery_lead_hours('Ouagadougou')$$, pg_temp.shop('c1'))), '48', 'La préparation s''ajoute au délai affiché');
select public.update_shop_options('{"prep_days": 0, "low_stock_threshold": 3}');
select is(pg_temp.val(format($$select string_agg(distinct k.reorder_threshold::text, ',') from public.product_stock k join public.products p on p.id = k.product_id where p.shop_id = '%s'$$, pg_temp.shop('c1'))), '3', 'Seuil appliqué à tous les articles');
select pg_temp.sql(format($$update public.product_stock set on_hand = 3 where product_id = '%s'$$, pg_temp.prod('Foulard')));
select is(pg_temp.notes('c1', 'shop.low_stock'), 1, 'Stock bas : le vendeur est prévenu');
select pg_temp.sql(format($$update public.product_stock set on_hand = 2 where product_id = '%s'$$, pg_temp.prod('Foulard')));
select is(pg_temp.notes('c1', 'shop.low_stock'), 1, 'Une seule fois par passage sous le seuil');
select throws_ok($$select public.update_shop_options('{"thanks_message": "Appelez le 70 00 00 01"}')$$, '22023', 'Message : sans numéro de téléphone ni lien.', 'Pas de numéro dans le remerciement');
select throws_ok($$select public.update_shop_options('{"thanks_enabled": true}')$$, '22023', 'Écrivez votre message de remerciement.', 'Pas de message vide');
select lives_ok($$select public.update_shop_options('{"thanks_message": "Merci pour votre achat.", "thanks_enabled": true}')$$, 'Remerciement activé');
select throws_ok($$select public.update_shop_options('{"muted": ["payout"]}')$$, '22023', 'Notification inconnue.', 'L''argent est toujours notifié');

-- Promotion sur plusieurs articles
select throws_ok(format($$select public.create_shop_promotion('percent', 20, array['%s']::uuid[], null, now() + interval '3 days')$$, pg_temp.prod('Bouilloire')), '22023', NULL, 'Pas les articles d''une autre boutique');
select throws_ok(format($$select public.create_shop_promotion('percent', 20, array['%s']::uuid[])$$, pg_temp.prod('Robe')), '22023', 'Indiquez la fin de la promotion.', 'Une fin est demandée');
select is(public.create_shop_promotion('percent', 20, array[pg_temp.prod('Robe'), pg_temp.prod('Bouilloire')], null, now() + interval '3 days') ->> 'products', '1', 'Promotion sur la robe');
select is(pg_temp.val($$select promo_price_fcfa from public.products where name = 'Robe'$$), '16000', 'Prix promo');
select is(public.my_shop_promotions() #>> '{0,state}', 'active', 'En cours');

-- Codes
select throws_ok($$select public.save_shop_code('{"code": "AB", "kind": "percent", "value": 10}')$$, '22023', NULL, 'Code trop court');
select throws_ok($$select public.save_shop_code('{"code": "MOINS5000", "kind": "amount", "value": 5000, "min_order_fcfa": 4000}')$$, '22023', 'L''achat minimum doit dépasser la réduction.', 'Jamais un article gratuit');
select lives_ok($$select public.save_shop_code('{"code": "awa10", "kind": "percent", "value": 10, "min_order_fcfa": 5000}')$$, 'Code de 10 %');
select public.save_shop_code('{"code": "AWA30", "kind": "percent", "value": 30}');
select pg_temp.be('c2');
select throws_ok($$select public.save_shop_code('{"code": "AWA10", "kind": "percent", "value": 50}')$$, '22023', 'Le code AWA10 est déjà pris : essayez-en un autre.', 'Un code appartient à une seule boutique');
select is(jsonb_array_length(public.my_shop_codes()), 0, 'Chaque boutique voit ses codes');
select pg_temp.be('a1');
select is(jsonb_array_length(public.admin_list_promo_codes()), 0, 'Pas mélangés aux codes de BurkiBuy');

select pg_temp.be('c3');
select pg_temp.add('Bouilloire', 1);
select is(public.check_promo_code('AWA10') ->> 'error', 'Ce code vaut seulement pour les articles de « Awa Mode & Pagne ».', 'Rien de cette boutique dans le panier');
select pg_temp.add('Robe', 1);
select is(public.check_promo_code('AWA10') ->> 'error', 'Vos articles de « Awa Mode & Pagne » sont déjà en promotion : elle est plus forte que ce code.', 'Pas de cumul : la promotion est plus forte');
select is((public.check_promo_code('AWA30') ->> 'discount_fcfa')::integer, 2000, 'Le code est plus fort : le client paie 14 000 F, pas 11 200 F');
select pg_temp.add('Sac', 1);
select is((public.check_promo_code('AWA10') ->> 'discount_fcfa')::integer, 1000, '10 % sur le sac seulement');
select is(public.check_promo_code('AWA10') ->> 'shop', 'Awa Mode & Pagne', 'La boutique est nommée');
select lives_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001', p_promo_code => 'AWA10')$$, 'Commande avec le code');
select is((pg_temp.o('BB-000001-1')).discount_fcfa, 0, 'L''autre boutique ne paie rien');
select is((pg_temp.o('BB-000001-1')).promo_code, null, 'et ne voit pas le code');
select is((pg_temp.o('BB-000001-2')).seller_discount_fcfa, 1000, 'La remise est à la charge de la boutique du code');
select public.claim_shop_visits('11111111-1111-4111-8111-111111111111');
select pg_temp.be('c1');
select is(public.my_shop_share() ->> 'orders', '0', 'Commande liée au lien seulement après la visite');
select is((public.my_shop_order((pg_temp.o('BB-000001-2')).id) -> 'money') - 'delivery_fcfa' - 'commission_rate',
  '{"items_fcfa": 25000, "code_fcfa": 1000, "commission_fcfa": 1250, "earnings_fcfa": 23750}'::jsonb, 'Commission de 5 % sur le prix réduit');
select is((select x ->> 'uses' from jsonb_array_elements(public.my_shop_codes()) x where x ->> 'code' = 'AWA10'), '1', 'Utilisation comptée');

-- Clôture : le grand livre suit
select pg_temp.sql(format($$insert into public.payments (order_id, amount_fcfa, method, collected_by, receipt_number, idempotency_key) select id, 25000, 'orange_money', 'platform', 'T-1', gen_random_uuid() from public.orders where number = 'BB-000001-2'$$));
select pg_temp.sql($$insert into public.order_events (order_id, from_status, to_status) select id, 'out_for_delivery', 'delivered' from public.orders where number = 'BB-000001-2'$$);
select is(pg_temp.notes('c3', 'order.thanks'), 1, 'Remerciement envoyé à la livraison');
select is(pg_temp.val($$select body from public.notifications where template_code = 'order.thanks'$$), 'Merci pour votre achat.', 'avec le message de la boutique');
select pg_temp.sql($$update public.orders set status = 'closed' where number = 'BB-000001-2'$$);
select pg_temp.sql($$select private.sync_order_ledger(id) from public.orders where number = 'BB-000001-2'$$);
select is(pg_temp.val(format($$select sales_fcfa || '/' || commission_fcfa || '/' || amount_fcfa from public.shop_ledger where shop_id = '%s'$$, pg_temp.shop('c1'))), '25000/1250/23750', 'Ventes, commission et gain');
select is(public.my_shop_money() #>> '{movements,0,title}', 'Robe, Sac', 'Le mouvement porte le nom des articles');
select is(public.my_shop_movement((public.my_shop_money() #>> '{movements,0,id}')::bigint) - 'created_at' #>> '{code}', 'AWA10', 'Détail d''un mouvement');
select pg_temp.be('c2');
select throws_ok(format($$select public.my_shop_movement(%s)$$, pg_temp.val($$select min(id) from public.shop_ledger$$)), 'P0002', 'Mouvement introuvable.', 'Pas ceux d''une autre boutique');

-- Clients : jamais de numéro
select pg_temp.be('c1');
select is(public.my_shop_customers() #>> '{items,0,name}', 'Mariam Z.', 'Prénom et initiale');
select ok(public.my_shop_customers()::text !~ '\+226|Gounghin', 'Ni numéro ni adresse');
select is(jsonb_array_length(public.my_shop_customers('bobo') -> 'items'), 0, 'Recherche par ville');

-- Pause
select throws_ok($$select public.set_shop_pause(now() + interval '1 year')$$, '22023', 'Choisissez une date de retour dans les 60 jours.', 'Pas une pause sans fin');
select lives_ok($$select public.set_shop_pause(now() + interval '5 days', 'Nous sommes en congé.')$$, 'En pause');
select isnt(public.my_shop() ->> 'paused_until', null, 'La boutique sait qu''elle est en pause');
select pg_temp.be('c3');
select is(public.site_shop(pg_temp.shop('c1')) ->> 'pause_message', 'Nous sommes en congé.', 'Le client voit le message');
select is((public.site_shop(pg_temp.shop('c1')) ->> 'products')::integer, 3, 'Les articles restent visibles');
select matches((select public.get_cart()::text), '"items": \[\]', 'Panier vide après la commande');
select throws_like(format($$select public.compute_quote('%s', (select jsonb_build_array(jsonb_build_object('variant_id', id, 'quantity', 1)) from public.product_variants where product_id = '%s' limit 1))$$, pg_temp.prod('Sac'), pg_temp.prod('Sac')), '%est en pause%', 'Pas de prix, donc pas de commande');
select lives_ok(format($$select public.alert_shop_reopening('%s')$$, pg_temp.shop('c1')), 'Me prévenir');
select throws_ok(format($$select public.alert_shop_reopening('%s')$$, pg_temp.shop('c2')), '22023', 'Cette boutique est ouverte.', 'Seulement pendant une pause');
select pg_temp.sql(format($$update public.shops set paused_until = now() - interval '1 minute' where id = '%s'$$, pg_temp.shop('c1')));
select pg_temp.sql($$select private.watch_shop_pauses()$$);
select is(pg_temp.notes('c3', 'client.shop_reopened'), 1, 'Prévenu à la réouverture');

-- Bannières
select pg_temp.be('c1');
select throws_ok($$select public.save_shop_banner('{"template": "delivery", "title": "Livraison"}')$$, '22023', 'Modèle de bannière inconnu.', 'Modèle réservé à BurkiBuy');
select throws_ok(format($$select public.save_shop_banner('{"template": "star", "product_ids": ["%s"]}')$$, pg_temp.prod('Bouilloire')), '22023', NULL, 'Pas l''article d''une autre boutique');
select throws_ok($$select public.save_shop_banner('{"template": "notice", "title": "Tel 70000001"}')$$, '22023', 'Titre : sans numéro de téléphone ni lien.', 'Pas de numéro sur la bannière');
select is(public.save_shop_banner(jsonb_build_object('template', 'star', 'color', 'green', 'product_ids', jsonb_build_array(pg_temp.prod('Robe')))) #>> '{banner_view,products,0,price}', '16000', 'Le prix de l''article est suivi');
select pg_temp.be('a1');
select lives_ok(format($$select public.admin_remove_shop_banner('%s', 'Image trompeuse')$$, pg_temp.shop('c1')), 'L''équipe peut retirer un modèle');
select lives_ok($$insert into public.home_banners (title, design) values ('Joyeuses fêtes', '{"template": "holiday", "title": "Joyeuses fêtes", "color": "red", "occasion": "year_end"}')$$, 'Modèle de l''accueil');
select is(public.site_home() #>> '{banners,0,design,occasion}', 'year_end', 'Lu par le site');

-- Notifications au choix et droits
select pg_temp.be('c1');
select public.update_shop_options('{"muted": ["low_stock", "order"]}');
select pg_temp.sql(format($$update public.product_stock set on_hand = 10 where product_id = '%s'$$, pg_temp.prod('Foulard')));
select pg_temp.sql(format($$update public.product_stock set on_hand = 1 where product_id = '%s'$$, pg_temp.prod('Foulard')));
select is(pg_temp.notes('c1', 'shop.low_stock'), 1, 'Coupée : rien de plus');
select is(public.save_shop_payout_account('moov_money', '+22660000001', 'Awa Traoré') #>> '{accounts,0,is_default}', 'true', 'Compte par défaut');
set local role anon;
select throws_ok($$select public.my_shop_options()$$, '42501', NULL, 'Fermé aux visiteurs');
select is(public.shop_by_slug('awa-mode-pagne') is not null, true, 'Le lien reste public');
select * from finish();
rollback;
