-- Lot V3 : grand livre, versements, règlements et blocage par la dette (B7 à B9, B18, B19, B41 à B44).
begin;
create extension if not exists pgtap with schema extensions;
select plan(106);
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
    perform public.record_payment(v, (public.admin_order_group(v) ->> 'total_fcfa')::integer, 'orange_money', gen_random_uuid(), 'OM' || left(v::text, 8));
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

-- 1. Une vente payée à BurkiBuy.
select throws_ok($$select public.my_shop_money()$$ , 'P0002', NULL, 'sans boutique : rien') from (select pg_temp.as_user('c4')) x;
create temp table s on commit drop as select pg_temp.sell('c1', 'Robe', 1, 'mobile') as a;
select is(pg_temp.bal('c1'), '0/18100/0', 'vente payée par mobile money : 18 000 + 1 000 - 900, en attente');
select is((public.my_shop_money() -> 'month') - 'from'::text, '{"sales_fcfa": 18000, "delivery_fcfa": 1000, "commission_fcfa": 900, "earnings_fcfa": 18100}'::jsonb, 'chiffres du mois');
select is(public.my_shop_money() ->> 'return_days', '7', 'délai de retour');
select ok((public.my_shop_money() #>> '{movements,0,available_at}')::timestamptz > now() + interval '6 days', 'disponible 7 jours après la remise');
select throws_ok($$select public.request_shop_payout(5000, 'orange_money', '+22670000001', 'Awa')$$, '22023', 'Ajoutez d''abord votre pièce d''identité.', 'pièce d''identité d''abord');
select is(public.my_shop_money() ->> 'identity_needed', 'true', 'pièce demandée');
select throws_ok(format($$select public.save_shop_identity('%s/x.jpg', '%s/y.jpg')$$, pg_temp.shop('c1'), pg_temp.shop('c1')), '22023', NULL, 'pièce non envoyée');
select lives_ok(format($$select public.save_shop_identity(pg_temp.file('shop-documents', '%s/r.jpg'), pg_temp.file('shop-documents', '%s/v.jpg'))$$, pg_temp.shop('c1'), pg_temp.shop('c1')), 'recto et verso enregistrés');
select is(public.my_shop_money() ->> 'identity_needed', 'false', 'pièce déjà envoyée');
select throws_ok($$select public.request_shop_payout(5000, 'orange_money', '+22670000001', 'Awa')$$, '22023', NULL, 'argent encore en attente');
select pg_temp.wait_returns();
select is(pg_temp.bal('c1'), '18100/0/0', 'délai passé : disponible');

-- 2. Retour en cours, puis remboursé.
reset role;
insert into public.return_requests (id, order_id, order_item_id, reason, wish, created_by)
select '80000000-0000-4000-8000-000000000001', a, (select id from public.order_items where order_id = a), 'defective', 'refund', '00000000-0000-0000-0000-0000000000c3' from s;
set local role authenticated;
select is(pg_temp.bal('c1'), '0/18100/0', 'un retour en cours bloque l''argent de cette vente');
select is(public.my_shop_money() #>> '{movements,0,held_by_return}', 'true', 'mouvement : retour en cours');
select pg_temp.as_user('a1');
select lives_ok($$select public.decide_return_request('80000000-0000-4000-8000-000000000001', 'rejected', 'Article porté')$$, 'retour refusé');
select is(pg_temp.bal('c1'), '18100/0/0', 'retour refusé : l''argent revient');
select lives_ok($$select public.decide_return_request('80000000-0000-4000-8000-000000000001', 'accepted')$$, 'retour accepté');
select is(pg_temp.bal('c1'), '1000/0/0', 'retour remboursé : vente et commission annulées, livraison gardée');
select lives_ok($$select public.decide_return_request('80000000-0000-4000-8000-000000000001', 'closed')$$, 'retour clos');
select is(pg_temp.bal('c1'), '1000/0/0', 'le retour clos reste compté');

-- 3. Versement.
select is((select count(*)::int from (select pg_temp.sell('c1', 'Robe', 2, 'mobile')) x), 1, 'deuxième vente');
select pg_temp.wait_returns();
select is(pg_temp.bal('c1'), '36200/0/0', '1 000 + 35 200');
select pg_temp.as_user('c1');
select throws_ok($$select public.request_shop_payout(4999, 'orange_money', '+22670000001', 'Awa')$$, '22023', NULL, 'sous le minimum');
select throws_ok($$select public.request_shop_payout(36201, 'orange_money', '+22670000001', 'Awa')$$, '22023', NULL, 'au-dessus du disponible');
select throws_ok($$select public.request_shop_payout(5000, 'cash', '+22670000001', 'Awa')$$, '22023', NULL, 'mobile money seulement');
select throws_ok($$select public.request_shop_payout(5000, 'orange_money', '70000001', 'Awa')$$, '22023', NULL, 'numéro complet');
select is(public.request_shop_payout(30000, 'orange_money', '+22670000001', ' Awa  Sana ') ->> 'holder', 'Awa Sana', 'demande envoyée');
select is(pg_temp.bal('c1'), '6200/0/0', 'montant réservé');
select throws_ok($$select public.request_shop_payout(5000, 'orange_money', '+22670000001', 'Awa')$$, '22023', 'Une demande est déjà en cours.', 'une demande à la fois');
select is(public.my_shop_money() #>> '{accounts,0,holder}', 'Awa Sana', 'compte gardé pour la suite');
select is(public.my_shop_money() #>> '{payout,can_cancel}', 'true', 'annulable');
select lives_ok($$select public.cancel_shop_payout((public.my_shop_money() #>> '{payout,id}')::uuid)$$, 'annulée');
select is(pg_temp.bal('c1'), '36200/0/0', 'l''argent revient');
create temp table p on commit drop as select (public.request_shop_payout(30000, 'moov_money', '+22653000001', 'Awa Sana') ->> 'id')::uuid as id;
select throws_ok($$select public.admin_payouts()$$, '42501', NULL, 'vendeur : pas la console');
select throws_ok($$select public.admin_pay_payout((select id from p), 'X1')$$, '42501', NULL, 'vendeur : ne se verse pas');
select throws_ok($$select 1 from public.shop_payouts$$, '42501', NULL, 'versements : table fermée');
select throws_ok($$select 1 from public.shop_ledger$$, '42501', NULL, 'grand livre : table fermée');
select throws_ok(format($$select public.close_my_shop('%s', 'FERMER')$$, pg_temp.shop('c1')), '22023', NULL, 'pas de fermeture avec de l''argent à recevoir');
select pg_temp.as_user('c2');
select throws_ok($$select public.cancel_shop_payout((select id from p))$$, '22023', NULL, 'un autre vendeur ne l''annule pas');
select pg_temp.as_user('a2');
select throws_ok($$select public.admin_payouts()$$, '42501', NULL, 'livreur : refusé');
select pg_temp.as_user('a1');
select is(public.admin_payouts() ->> 'due_fcfa', '30000', 'console : total à verser');
select is(public.console_header() ->> 'payouts_pending', '1', 'console : compteur');
select is(public.admin_payout((select id from p)) ->> 'left_fcfa', '6200', 'ce qui lui reste');
select is(jsonb_array_length(public.admin_payout((select id from p)) -> 'lines'), 3, 'd''où vient l''argent : deux ventes et un retour');
select is(public.admin_payout((select id from p)) ->> 'carried_fcfa', '0', 'le détail tombe juste');
select is(jsonb_array_length(public.admin_payout((select id from p)) -> 'identity'), 2, 'pièce recto et verso');
select pg_temp.as_user('c1');
select throws_ok($$select public.cancel_shop_payout((select id from p))$$, '22023', NULL, 'envoi commencé : plus annulable');
select pg_temp.as_user('a1');
select throws_ok($$select public.admin_pay_payout((select id from p), ' ')$$, '22023', NULL, 'référence obligatoire');
select throws_ok($$select public.admin_refuse_payout((select id from p), '')$$, '22023', NULL, 'motif obligatoire');
select lives_ok($$select public.admin_pay_payout((select id from p), 'MM-001')$$, 'versé');
select throws_ok($$select public.admin_pay_payout((select id from p), 'MM-002')$$, '22023', NULL, 'pas deux fois');
select throws_ok($$select public.admin_refuse_payout((select id from p), 'Erreur')$$, '22023', NULL, 'versé : plus refusable');
select is(pg_temp.bal('c1'), '6200/0/0', 'solde après versement');
select pg_temp.as_user('c1');
select is(public.my_shop_payouts() #>> '{0,reference}', 'MM-001', 'historique du vendeur');
select ok(public.request_shop_payout(6200, 'moov_money', '+22653000001', 'Awa Sana') is not null, 'troisième demande');
select pg_temp.as_user('a1');
select throws_ok($$select public.admin_pay_payout((public.admin_payouts() #>> '{items,0,id}')::uuid, 'mm-001')$$, '22023', NULL, 'référence déjà utilisée');
select lives_ok($$select public.admin_refuse_payout((public.admin_payouts() #>> '{items,0,id}')::uuid, 'Nom différent')$$, 'refusé');
select is(pg_temp.bal('c1'), '6200/0/0', 'refusé : l''argent revient');
reset role;
select is(pg_temp.notes('c1', 'shop.payout_paid') || '/' || pg_temp.notes('c1', 'shop.payout_refused') || '/' || pg_temp.notes('a1', 'team.payout.requested'), '1/1/3', 'vendeur et équipe prévenus');
select throws_ok($$delete from public.shop_ledger$$, '42501', NULL, 'grand livre : rien ne s''efface');
select throws_ok($$update public.shop_ledger set amount_fcfa = 0$$, '42501', NULL, 'grand livre : rien ne se modifie');
set local role authenticated;

-- 4. Espèces : la commission devient une dette, la boutique se bloque puis rouvre seule.
select pg_temp.as_user('a1');
select lives_ok($$select public.admin_update_settings('{"payouts.debt_limit": 2000}')$$, 'limite réglable');
create temp table e on commit drop as select pg_temp.sell('c2', 'Bouilloire', 1, 'cash') as a;
select is(pg_temp.bal('c2'), '0/0/625', 'espèces gardées : il doit la commission');
select is(pg_temp.shop_st('c2'), 'open', 'sous la limite : ouverte');
select is(public.my_shop_money() -> 'debt_reason', '{"cash_fcfa": 13500, "commission_fcfa": 625, "other_fcfa": 0}'::jsonb, 'pourquoi il doit');
select is((select count(*)::int from (select pg_temp.sell('c2', 'Bouilloire', 2, 'cash')) x), 1, 'autre vente en espèces');
select is(pg_temp.bal('c2') || pg_temp.shop_st('c2'), '0/0/1875open', '80 % passés : prévenu seulement');
select pg_temp.as_user('c3');
select public.add_to_cart(pg_temp.prod('Bouilloire'), pg_temp.lines('Bouilloire', 1));
create temp table k on commit drop as select pg_temp.ord(public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001') #>> '{orders,0,number}') as id;
select is((select count(*)::int from (select pg_temp.sell('c2', 'Bouilloire', 1, 'cash')) x), 1, 'encore une');
select is(pg_temp.bal('c2') || pg_temp.shop_st('c2'), '0/0/2500suspended', 'limite atteinte : bloquée');
select is(public.my_shop() ->> 'debt_blocked', 'true', 'le vendeur sait pourquoi');
select is((select count(*)::int from public.products where shop_id = pg_temp.shop('c2') and status = 'published'), 0, 'articles cachés');
select is(public.my_shop_order_step((select id from k), 'confirm') ->> 'status', 'approved', 'les commandes en cours continuent');
select pg_temp.as_user('a1');
select throws_ok($$select public.admin_set_shop_suspended(pg_temp.shop('c2'), false)$$, '22023', NULL, 'pas de réouverture tant que la dette dépasse la limite');
select is(public.admin_payouts() #>> '{debtors,0,blocked}', 'true', 'console : bloquée');
select pg_temp.as_user('c2');
select throws_ok(format($$select public.submit_shop_settlement(2501, 'orange_money', pg_temp.file('shop-payments', '%s/a.jpg'))$$, pg_temp.shop('c2')), '22023', NULL, 'pas plus que la dette');
select throws_ok(format($$select public.submit_shop_settlement(2500, 'orange_money', '%s/absente.jpg')$$, pg_temp.shop('c2')), '22023', NULL, 'capture obligatoire');
select lives_ok(format($$select public.submit_shop_settlement(2500, 'orange_money', pg_temp.file('shop-payments', '%s/b.jpg'))$$, pg_temp.shop('c2')), 'capture envoyée');
select is(public.my_shop_money() #>> '{settlement,status}', 'pending', 'en vérification');
select is(pg_temp.shop_st('c2'), 'suspended', 'pas de réouverture avant la vérification');
select throws_ok($$select public.admin_decide_settlement(gen_random_uuid(), true)$$, '42501', NULL, 'vendeur : ne vérifie pas');
select pg_temp.as_user('a1');
select throws_ok($$select public.admin_decide_settlement((public.admin_payouts() #>> '{settlements,0,id}')::uuid, false)$$, '22023', NULL, 'refus : motif obligatoire');
select lives_ok($$select public.admin_decide_settlement((public.admin_payouts() #>> '{settlements,0,id}')::uuid, true)$$, 'règlement vérifié');
select is(pg_temp.bal('c2') || pg_temp.shop_st('c2'), '0/0/0open', 'rouverte toute seule');
select is((select count(*)::int from public.products where shop_id = pg_temp.shop('c2') and status = 'published'), 1, 'articles de retour');
select lives_ok($$select public.admin_update_settings('{"payouts.debt_limit": 10000}')$$, 'limite remise à 10 000 F');
reset role;
select is(pg_temp.notes('c2', 'shop.debt_warning') || '/' || pg_temp.notes('c2', 'shop.debt_blocked') || '/' || pg_temp.notes('c2', 'shop.reopened') || '/' || pg_temp.notes('c2', 'shop.settlement_accepted')
          || '/' || pg_temp.notes('a1', 'team.settlement.received'), '1/1/1/1/1', 'chacun prévenu une fois');
set local role authenticated;

-- 5. Retour d'une vente en espèces ; encaissement annulé.
reset role;
insert into public.return_requests (id, order_id, order_item_id, reason, wish, created_by)
select '80000000-0000-4000-8000-000000000002', a, (select id from public.order_items where order_id = a), 'defective', 'refund', '00000000-0000-0000-0000-0000000000c3' from e;
set local role authenticated;
select pg_temp.as_user('a1');
select lives_ok($$select public.decide_return_request('80000000-0000-4000-8000-000000000002', 'accepted')$$, 'retour d''une vente en espèces');
select is(pg_temp.bal('c2'), '625/0/0', 'le vendeur rend les espèces lui-même : sa commission lui revient');
select pg_temp.as_user('c2');
select lives_ok($$select public.return_step('80000000-0000-4000-8000-000000000002', 'received')$$, 'article revenu chez le vendeur');
select pg_temp.as_user('a1');
reset role;
select matches((select body from public.notifications where template_code = 'shop.return_cash' and user_id = '00000000-0000-0000-0000-0000000000c2'),
  'BB-.* : rendez 12.500.FCFA au client', 'vendeur : somme à rendre, sans la livraison');
select is(pg_temp.notes('c1', 'shop.return_cash'), 0, 'payé par mobile money : rien à rendre par le vendeur');
set local role authenticated;
reset role;
create temp table v on commit drop as select p.id from public.payments p join public.orders o on o.id = p.order_id
  where o.shop_id = pg_temp.shop('c1') and o.items_total_fcfa = 36000;
grant select on v to authenticated;
set local role authenticated;
select lives_ok($$select public.void_payment((select id from v), 'Paiement introuvable')$$, 'encaissement annulé');
select is(pg_temp.bal('c1'), '0/0/29000', 'déjà versé : 1 000 - 30 000');
select is(pg_temp.shop_st('c1'), 'suspended', 'au-dessus de la limite : bloquée');
select lives_ok($$select public.admin_update_settings('{"payouts.debt_block": false}')$$, 'blocage automatique coupé');
select is(pg_temp.shop_st('c1'), 'open', 'rouverte');

-- 6. Chiffres, retards, reste plus petit que le minimum.
select is(public.admin_shop_figures(current_date, current_date) ->> 'debt_fcfa', '29000', 'chiffres : dû par les vendeurs');
select is((select e ->> 'sales_fcfa' || '/' || (e ->> 'commission_fcfa') || '/' || (e ->> 'available_fcfa') from jsonb_array_elements(public.admin_shop_figures(current_date, current_date) -> 'items') e
           where e ->> 'name' = 'Faso Électro'), '37500/1875/625', 'chiffres d''une boutique');
select throws_ok($$select public.admin_shop_figures(current_date, current_date - 1)$$, '22023', NULL, 'période à l''envers');
select pg_temp.as_user('a2');
select throws_ok($$select public.admin_shop_figures(current_date, current_date)$$, '42501', NULL, 'livreur : pas les chiffres');
select pg_temp.as_user('c2');
select is(public.my_shop_money() ->> 'min_amount_fcfa', '5000', 'minimum tant qu''il vend');
select lives_ok(format($$select public.save_shop_identity(pg_temp.file('shop-documents', '%s/r.jpg'), pg_temp.file('shop-documents', '%s/v.jpg'))$$, pg_temp.shop('c2'), pg_temp.shop('c2')), 'pièce du second vendeur');
reset role;
update public.products set status = 'archived' where shop_id = pg_temp.shop('c2');
set local role authenticated;
select is(public.my_shop_money() ->> 'min_amount_fcfa', '625', 'plus d''article en ligne : il peut tout retirer');
select ok(public.request_shop_payout(625, 'moov_money', '+22653000002', 'Faso') is not null, 'reste retiré');
reset role;
update public.shop_payouts set due_at = now() - interval '1 minute' where status = 'requested';
select is(private.watch_payouts(), 1, 'versement en retard : équipe prévenue');
select is(private.watch_payouts(), 0, 'une seule fois');

select * from finish();
rollback;
