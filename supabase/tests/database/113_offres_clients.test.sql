-- Lot 11 (20270102030000) : bon de bienvenue, parrainage, points de visite, panier oublié, ventes de saison.
begin;
create extension if not exists pgtap with schema extensions;
select plan(48);
insert into auth.users (id, email, email_confirmed_at, created_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now(), now()), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now(), now()),
  ('00000000-0000-0000-0000-0000000000c2', 'parrain@test.bf', now(), now()), ('00000000-0000-0000-0000-0000000000c3', 'filleul@test.bf', now(), now()),
  ('00000000-0000-0000-0000-0000000000c4', 'double@test.bf', now(), now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.profiles set whatsapp_e164 = '+22670000002', first_name = 'Éric' where id = '00000000-0000-0000-0000-0000000000c2';
update public.profiles set whatsapp_e164 = '+22670000003', first_name = 'Mariam' where id = '00000000-0000-0000-0000-0000000000c3';
update public.profiles set whatsapp_e164 = '+22670000003', first_name = 'Mariam' where id = '00000000-0000-0000-0000-0000000000c4';
insert into public.categories (id, name, slug, status, position) values ('c0000000-0000-4000-8000-000000000001', 'Mode essai', 'mode-essai', 'published', 900);
update public.app_settings set value = 'true' where key = 'payments.cod_default';
create function pg_temp.be(p text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true) $$;
create function pg_temp.sql(p text) returns void language plpgsql security definer as $$ begin execute p; end $$;
create function pg_temp.val(p text) returns text language plpgsql security definer as $$ declare r text; begin execute p into r; return r; end $$;
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
create function pg_temp.notes(p text, c text) returns integer language sql security definer as
$$ select count(*)::integer from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c $$;
create function pg_temp.cart(p text) returns void language sql as
$$ select public.add_to_cart(pg_temp.prod(p), (select jsonb_build_array(jsonb_build_object('variant_id', v.id, 'quantity', 1)) from public.product_variants v where v.product_id = pg_temp.prod(p))) $$;
create function pg_temp.set(k text, v text) returns void language sql security definer as $$ update public.app_settings set value = value || v::jsonb where key = k $$;

set local role authenticated;
select pg_temp.be('c1');
select public.open_shop('Awa Mode', 'individual', 'Ouagadougou', '+22670000001', true);
select public.create_product_full(jsonb_build_object('category_id', 'c0000000-0000-4000-8000-000000000001', 'name', n, 'price_fcfa', p, 'shop_id', public.my_shop() #>> '{id}', 'publish', true), '[]', '[]', '{}', 20, 1)
from (values ('Robe', 20000), ('Sac', 10000)) x (n, p);

-- Livré coupé
select pg_temp.be('c3');
select is(public.my_offers(), '{"vouchers": [], "referral": null, "visits": null}', 'Tout ce qui coûte est coupé au départ');
select is(pg_temp.val('select value ->> ''on'' from public.app_settings where key = ''offers.cart'''), 'true', 'Le panier oublié ne coûte rien : ouvert');
select is(public.daily_visit(), 0, 'Aucun point de visite');

-- Réglages
select pg_temp.be('a1');
select throws_ok($$select public.admin_update_settings('{"offers.welcome": {"on": true, "amount": 1000, "min": 1500, "days": 7}}')$$, '22023', null, 'Achat minimum : deux fois le bon');
select throws_ok($$select public.admin_update_settings('{"offers.visits": {"on": true, "points": 0, "monthly": 30}}')$$, '22023', null, 'Points hors limites refusés');
select lives_ok($$select public.admin_update_settings('{"offers.welcome": {"on": true, "amount": 1000, "min": 10000, "days": 7}}')$$, 'Bon de bienvenue ouvert');

-- Bienvenue
select pg_temp.be('c1');
select is(jsonb_array_length(public.my_offers() -> 'vouchers'), 0, 'Un vendeur n''a pas de bon de bienvenue');
select pg_temp.be('c3');
select is(public.my_offers() #>> '{vouchers,0,amount}', '1000', 'Nouveau client : bon de bienvenue');
select is(jsonb_array_length(public.my_offers() -> 'vouchers'), 1, 'Un seul');
select is(pg_temp.notes('c3', 'promo.voucher'), 1, 'Il est prévenu');
select is(pg_temp.val('select count(*) from private.audit_logs where entity = ''public.promo_codes'''), '0', 'Le journal reste lisible');
select pg_temp.be('c4');
select is(jsonb_array_length(public.my_offers() -> 'vouchers'), 0, 'Même numéro : pas de second bon');
select pg_temp.cart('Robe');
select is(public.check_promo_code(pg_temp.val('select code from public.promo_codes where origin = ''welcome''')) ->> 'error', 'Ce bon appartient à une autre personne.', 'Un bon ne se prête pas');
select pg_temp.be('a1');
select is(public.admin_list_promo_codes(), '[]', 'Les bons n''encombrent pas les codes promo');

-- Parrainage
select public.admin_update_settings('{"offers.referral": {"on": true, "referrer": 1500, "referred": 500, "min": 10000, "days": 30, "monthly": 1}}');
select pg_temp.be('c2');
select matches(public.my_offers() #>> '{referral,code}', '^ERIC\d{4}$', 'Code lisible, sans accent');
select is(public.my_offers() #>> '{referral,code}', pg_temp.val('select code from private.referral_codes'), 'Toujours le même');
select throws_ok($$select public.use_referral_code(pg_temp.val('select code from private.referral_codes'))$$, '22023', 'C''est votre propre code : donnez-le à un proche.', 'Pas soi-même');
select pg_temp.be('c3');
select is(public.use_referral_code('INCONNU'), false, 'Code inconnu');
select is(public.use_referral_code(lower(pg_temp.val('select code from private.referral_codes'))), true, 'Code accepté');
select throws_ok($$select public.use_referral_code('ERIC1234')$$, '22023', null, 'Une seule fois');
select is(public.my_offers() #>> '{referral,entered}', 'true', 'Parrainage noté');

-- Commande avec le bon
select pg_temp.cart('Robe');
select is(public.check_promo_code(public.my_offers() #>> '{vouchers,0,code}') ->> 'discount_fcfa', '1000', 'Bon accepté au panier');
insert into public.addresses (id, user_id, city, district) values ('70000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c3', 'Ouagadougou', 'Gounghin');
select lives_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001', null, null, public.my_offers() #>> '{vouchers,0,code}')$$, 'Commande passée avec le bon');
select is(pg_temp.val('select discount_fcfa from public.promo_code_uses'), '1000', 'Réduction enregistrée');
select is(jsonb_array_length(public.my_offers() -> 'vouchers'), 0, 'Bon utilisé : il disparaît');
select is(pg_temp.val('select private.reward_referrals()'), '0', 'Pas de récompense avant la livraison');
select pg_temp.sql($$update public.orders set status = 'delivered' where owner_id = '00000000-0000-0000-0000-0000000000c3'$$);
select pg_temp.sql($$insert into public.order_events (order_id, to_status) select id, 'delivered' from public.orders where owner_id = '00000000-0000-0000-0000-0000000000c3' and not exists (select 1 from public.order_events where to_status = 'delivered')$$);
select is(pg_temp.val('select private.reward_referrals()'), '0', 'Ni pendant le délai de retour');
select pg_temp.sql($$create or replace function private.reward_referrals_test() returns integer language plpgsql security definer set search_path to '' as 'begin execute replace(replace(pg_get_functiondef(''private.reward_referrals()''::regprocedure), ''private.reward_referrals()'', ''private.reward_referrals_now()''), ''make_interval(days =>'', ''make_interval(days => -100 +''); return private.reward_referrals_now(); end'$$);
select is(pg_temp.val('select private.reward_referrals_test()'), '1', 'Délai passé : récompense');
select is(pg_temp.notes('c2', 'promo.voucher') + pg_temp.notes('c3', 'promo.voucher'), 4, 'Parrain et filleul prévenus');
select pg_temp.be('c2');
select is((select sum((v ->> 'amount')::integer)::text from jsonb_array_elements(public.my_offers() -> 'vouchers') v), '2500', 'Bon du parrain, avec son bon de bienvenue');
select is(pg_temp.val('select private.reward_referrals_now()'), '0', 'Une seule récompense par filleul');

-- Points de visite
select pg_temp.be('a1');
select public.admin_update_settings('{"offers.visits": {"on": true, "points": 3, "monthly": 4}}');
select pg_temp.be('c2');
select pg_temp.sql($$update public.app_settings set value = value || '{"enabled": false}' where key = 'loyalty.config'$$);
select is(public.daily_visit(), 0, 'Fidélité fermée : aucun point');
select pg_temp.sql($$update public.app_settings set value = value || '{"enabled": true}' where key = 'loyalty.config'$$);
select is(public.daily_visit(), 3, 'Première visite du jour');
select is(public.daily_visit(), 0, 'Une fois par jour');
select pg_temp.sql($$update public.loyalty_ledger set created_at = case when extract(day from now()) > 1 then now() - interval '1 day' else now() end where kind = 'visit'$$);
select ok(public.daily_visit() in (0, 1), 'Plafond du mois respecté');

-- Panier oublié
select pg_temp.be('c2');
select pg_temp.cart('Sac');
select pg_temp.sql($$create or replace function private.remind_carts_test() returns integer language plpgsql security definer set search_path to '' as 'begin execute replace(replace(pg_get_functiondef(''private.remind_carts()''::regprocedure), ''private.remind_carts()'', ''private.remind_carts_now()''), ''v_hour not between 8 and 20'', ''false''); return private.remind_carts_now(); end'$$);
select pg_temp.sql($$delete from public.cart_items where owner_id <> '00000000-0000-0000-0000-0000000000c2'$$);
select is(pg_temp.val('select private.remind_carts_test()'), '0', 'Panier récent : rien');
select pg_temp.sql($$alter table public.cart_items disable trigger cart_items_updated_at$$);
select pg_temp.sql($$update public.cart_items set updated_at = now() - interval '25 hours'$$);
select is(pg_temp.val('select private.remind_carts_now()'), '1', 'Après 24 heures : un rappel');
select is(pg_temp.val('select private.remind_carts_now()'), '0', 'Un seul');
select is(pg_temp.val('select body from public.notifications where template_code = ''promo.cart'''), 'Sac est toujours disponible.', 'Message clair');

-- Ventes de saison
select is(pg_temp.val('select count(*) filter (where active) || ''/'' || count(*) from public.season_sales'), '0/4', 'Quatre ventes prêtes, toutes coupées');
select throws_ok($$select public.admin_list_seasons()$$, '42501', null, 'Réservé à l''équipe');
select pg_temp.be('a1');
select throws_ok($$select public.admin_save_season(jsonb_build_object('name', 'Essai', 'starts_at', now(), 'ends_at', now() - interval '1 day'))$$, '22023', null, 'Dates à l''envers refusées');
select public.admin_save_season(jsonb_build_object('name', 'Vente essai', 'message', 'Tout de suite', 'starts_at', now() - interval '1 hour', 'ends_at', now() + interval '5 days', 'active', true));
select is(public.admin_invite_season((pg_temp.val('select id from public.season_sales where name = ''Vente essai'''))::uuid), 1, 'Le vendeur est invité');
select is(public.season_now(), null, 'Sans article, rien à l''accueil');
select pg_temp.be('c1');
select is(public.seasons_to_join() #>> '{0,name}', 'Vente essai', 'Le vendeur la voit');
select public.join_season((public.create_shop_promotion('percent', 20, array[pg_temp.prod('Sac')], null, now() + interval '3 days') ->> 'id')::uuid, (public.seasons_to_join() #>> '{0,id}')::uuid);
select is(public.season_now(true) #>> '{items,0,name}', 'Sac', 'Son article est dans la vente');
select pg_temp.be('c2');
select throws_ok($$select public.join_season(pg_temp.val('select id from public.promotions')::uuid, pg_temp.val('select id from public.season_sales where name = ''Vente essai''')::uuid)$$, 'P0002', null, 'Pas la promotion d''un autre');
select pg_temp.be('a1');
select is(public.admin_offers_results(30) #>> '{vouchers,welcome,used}', '1', 'Résultats pour l''équipe');

select * from finish();
rollback;
