-- Retours : réponse du vendeur, contestation, décision de BurkiBuy, article rendu, remboursement (B11, B45, B57).
begin;
create extension if not exists pgtap with schema extensions;
select plan(68);
-- Ces boutiques prennent le paiement à la livraison (réglage du 29/12/2026 : coupé par défaut pour les nouvelles).
update public.app_settings set value = 'true' where key = 'payments.cod_default';
alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'faso@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c4', 'autre@test.bf', now());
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
create function pg_temp.notes(p text, c text) returns integer language sql security definer as
$$ select count(*)::integer from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c $$;
create function pg_temp.bal(p text) returns text language sql security definer as
$$ select available || '/' || pending || '/' || debt from private.shop_balance(pg_temp.shop(p)) $$;
create function pg_temp.stock(p text) returns integer language sql security definer as $$ select on_hand from public.product_stock where product_id = pg_temp.prod(p) $$;
create function pg_temp.item(p uuid) returns uuid language sql security definer as $$ select id from public.order_items where order_id = p limit 1 $$;
create function pg_temp.shift(p uuid, h integer) returns void language sql security definer as
$$ update public.return_requests set due_at = due_at - make_interval(hours => h), contest_until = contest_until - make_interval(hours => h) where id = p $$;
create function pg_temp.watch() returns integer language sql security definer as $$ select private.watch_returns() $$;
create function pg_temp.set(k text, v text) returns void language sql security definer as
$$ insert into public.app_settings (key, value) values (k, v::jsonb) on conflict (key) do update set value = excluded.value $$;
create function pg_temp.sell(p_shop text, p_prod text, p_pay text) returns uuid language plpgsql as $$
declare
  v uuid;
begin
  perform pg_temp.as_user('c3');
  perform public.add_to_cart(pg_temp.prod(p_prod), pg_temp.lines(p_prod, 1));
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
create function pg_temp.ask(p uuid, p_wish text) returns uuid language plpgsql as $$
begin
  perform pg_temp.as_user('c3');
  return public.create_return_request(pg_temp.item(p), 'size', p_wish, 'Trop serrée', p || '/aaaa.jpg');
end $$;
create function pg_temp.holds(p uuid) returns boolean language sql security definer as $$ select private.return_holds(r) from public.return_requests r where id = p $$;
create function pg_temp.stage(p uuid) returns text language sql security definer as $$ select private.return_stage(r) from public.return_requests r where id = p $$;
insert into public.products (id, slug, name, price_fcfa, status) values ('90000000-0000-4000-8000-000000000001', 'gourde', 'Gourde', 4000, 'draft');
insert into public.product_variants (product_id, sku, position) values ('90000000-0000-4000-8000-000000000001', 'G1', 1);

set local role authenticated;
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true, 'Belleville', null, true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Robe', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c1'), 'publish', true), '[{"name": "Vert"}]', '["M"]', '{}', 8, 2);
select pg_temp.as_user('c2');
select public.open_shop('Faso Électro', 'company', 'Ouagadougou', '+22670000002', true);
select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Bouilloire', 'price_fcfa', 12500, 'shop_id', pg_temp.shop('c2'), 'publish', true), '[]', '[]', '{}', 5, 1);
create temp table t on commit drop as select pg_temp.sell('c1', 'Robe', 'mobile') as o1, pg_temp.sell('c1', 'Robe', 'mobile') as o2, pg_temp.sell('c2', 'Bouilloire', 'cash') as o3, null::uuid as r1, null::uuid as r2, null::uuid as r3;

-- 1. Demande : le vendeur est prévenu, pas l'équipe ; il a 48 h.
update t set r1 = pg_temp.ask(o1, 'refund');
select is(pg_temp.notes('c1', 'shop.return_new') || '/' || pg_temp.notes('a1', 'team.return_request'), '1/0', 'vendeur prévenu, équipe tranquille');
select is(pg_temp.stage((select r1 from t)), 'shop', 'le vendeur répond');
select is(public.my_returns() #>> '{0,stage}', 'shop', 'client : en attente du vendeur');
select is(public.my_returns() #>> '{0,phone}', null, 'client : pas de numéro inutile');
select is(jsonb_array_length(public.my_returns((select o2 from t))), 0, 'client : retours d''une autre commande à part');
select pg_temp.as_user('c4');
select is(jsonb_array_length(public.my_returns()), 0, 'un autre client ne voit rien');
select throws_ok($$select public.my_shop_returns()$$, 'P0002', null, 'sans boutique : rien');
select pg_temp.as_user('c2');
select is(public.my_shop_returns() -> 'counts' ->> 'to_answer', '0', 'un autre vendeur ne voit rien');
select throws_ok(format($$select public.answer_return('%s', true, 'Ok')$$, (select r1 from t)), 'P0002', null, 'un autre vendeur ne répond pas');
select throws_ok(format($$select public.my_shop_return('%s')$$, (select r1 from t)), 'P0002', null, 'ni ne lit');
select pg_temp.as_user('c1');
select is(public.my_shop_returns() -> 'counts', '{"to_answer": 1, "open": 0, "done": 0}'::jsonb, 'une demande à répondre');
select ok((public.my_shop_returns() #>> '{items,0,due_at}')::timestamptz between now() + interval '47 hours' and now() + interval '49 hours', '48 h pour répondre');
select is(public.my_shop_returns() #>> '{items,0,refund_fcfa}', '18000', 'somme en jeu');
select is(public.my_shop_returns() #>> '{items,0,refund_by}', 'team', 'payé par mobile money : BurkiBuy rembourse');
select is(public.my_shop_returns() #>> '{items,0,phone}', null, 'numéro du client caché avant l''accord');
select is(public.my_shop_returns() #>> '{items,0,thread,0,body}', 'Trop serrée', 'message du client');
select ok(private.return_photo_for_shop((select o1 from t)::text), 'le vendeur voit la photo');
select is((select count(*)::int from public.return_requests), 0, 'pas de lecture directe de la table');
select throws_ok($$select * from public.return_messages$$, '42501', null, 'messages : jamais lus directement');
select throws_ok(format($$select public.answer_return('%s', true, ' ')$$, (select r1 from t)), '22023', null, 'accepter : dire comment rendre l''article');
select throws_ok(format($$select public.answer_return('%s', false, null)$$, (select r1 from t)), '22023', null, 'refuser : motif obligatoire');

-- 2. Refus, contestation, décision.
select is(pg_temp.bal('c1'), '0/36200/0', 'deux ventes en attente');
select is(public.answer_return((select r1 from t), false, 'Robe portée') ->> 'stage', 'refused', 'refusé par le vendeur');
select throws_ok(format($$select public.answer_return('%s', true, 'Ok')$$, (select r1 from t)), '22023', null, 'une seule réponse');
select is(pg_temp.notes('c3', 'return.decided'), 1, 'client prévenu');
select ok(pg_temp.holds((select r1 from t)), 'argent bloqué pendant le délai de contestation');
select pg_temp.as_user('c4');
select throws_ok(format($$select public.contest_return('%s', 'Non')$$, (select r1 from t)), 'P0002', null, 'seul le client conteste');
select pg_temp.as_user('c3');
select throws_ok(format($$select public.contest_return('%s', '')$$, (select r1 from t)), '22023', null, 'contester : expliquer');
select throws_ok(format($$select public.contest_return('%s', 'Non', 'ffffffff-ffff-4fff-8fff-ffffffffffff/a.jpg')$$, (select r1 from t)), '22023', null, 'photo d''une autre commande refusée');
select is(public.contest_return((select r1 from t), 'La tache était là', (select o1 from t) || '/bbbb.jpg') ->> 'stage', 'team', 'BurkiBuy tranche');
select is(pg_temp.notes('a1', 'team.return_decide') || '/' || pg_temp.notes('c1', 'shop.return_escalated'), '1/1', 'équipe et vendeur prévenus');
select throws_ok($$select public.admin_returns()$$, '42501', null, 'client : file de l''équipe refusée');
select throws_ok(format($$select public.decide_return_request('%s', 'accepted')$$, (select r1 from t)), '42501', null, 'client : ne décide pas');
select pg_temp.as_user('a1');
select is(public.admin_returns() -> 'counts', '{"to_decide": 1, "at_shops": 0, "to_finish": 0, "done": 0}'::jsonb, 'file : à trancher');
select is(jsonb_array_length(public.admin_returns() #> '{items,0,thread}'), 3, 'les trois messages');
select is(public.console_header() ->> 'returns_open', '1', 'compteur du menu');
select throws_ok(format($$select public.decide_return_request('%s', 'rejected')$$, (select r1 from t)), '22023', null, 'refuser : motif');
select lives_ok(format($$select public.decide_return_request('%s', 'accepted', 'L''étiquette est encore là')$$, (select r1 from t)), 'accepté par BurkiBuy');
select is(pg_temp.stage((select r1 from t)), 'to_receive', 'l''article revient');
select is(pg_temp.bal('c1'), '0/19100/0', 'la vente est retirée au vendeur, la livraison reste');
select is(pg_temp.notes('c1', 'shop.return_decided') || '/' || pg_temp.notes('c3', 'return.decided'), '1/2', 'les deux prévenus');

-- 3. Article rendu, remboursement par BurkiBuy.
select pg_temp.as_user('c1');
select is(public.my_shop_return((select r1 from t)) ->> 'phone', '+22670000003', 'numéro du client après l''accord');
select throws_ok(format($$select public.return_step('%s', 'refunded')$$, (select r1 from t)), '22023', null, 'pas de remboursement avant l''article');
select is(pg_temp.stock('Robe'), 6, 'stock avant le retour');
select is(public.return_step((select r1 from t), 'received', null, true) ->> 'stage', 'to_refund', 'article reçu');
select is(pg_temp.stock('Robe'), 7, 'remis en stock');
select throws_ok(format($$select public.return_step('%s', 'refunded')$$, (select r1 from t)), '22023', null, 'le vendeur ne déclare pas le remboursement de BurkiBuy');
select is(pg_temp.notes('a1', 'team.return_refund') || '/' || pg_temp.notes('c1', 'shop.return_cash'), '1/0', 'équipe : à rembourser');
select pg_temp.as_user('a1');
select is(public.admin_returns('to_finish') #>> '{items,0,stage}', 'to_refund', 'file : à terminer');
select is(public.return_step((select r1 from t), 'refunded', 'OM123') ->> 'stage', 'closed', 'remboursé');
select is(pg_temp.notes('c3', 'return.done'), 1, 'client prévenu');
select throws_ok(format($$select public.decide_return_request('%s', 'rejected', 'x')$$, (select r1 from t)), '22023', null, 'terminé : plus de décision');

-- 4. Vente en espèces : le vendeur rend l'argent ; problème signalé.
update t set r3 = pg_temp.ask(o3, 'refund');
select pg_temp.as_user('c2');
select is(public.answer_return((select r3 from t), true, 'Apportez-la à Gounghin') ->> 'refund_by', 'shop', 'payé en espèces au vendeur : il rembourse');
select throws_ok(format($$select public.return_step('%s', 'problem')$$, (select r3 from t)), '22023', null, 'problème : à décrire');
select is(public.return_step((select r3 from t), 'problem', 'Bouilloire cassée') ->> 'stage', 'team', 'problème : BurkiBuy tranche');
select pg_temp.as_user('a1');
select lives_ok(format($$select public.decide_return_request('%s', 'accepted', 'Casse d''origine')$$, (select r3 from t)), 'accepté malgré tout');
select pg_temp.as_user('c2');
select is(public.return_step((select r3 from t), 'received') ->> 'stage', 'to_refund', 'reçu');
select is(pg_temp.notes('c2', 'shop.return_cash'), 1, 'somme à rendre annoncée quand l''article est là');
select is(public.return_step((select r3 from t), 'refunded') ->> 'stage', 'closed', 'argent rendu par le vendeur');

-- 5. Sans réponse : rappel, puis BurkiBuy ; délai de contestation passé.
update t set r2 = pg_temp.ask(o2, 'exchange');
select is(pg_temp.watch(), 0, 'rien à rappeler tout de suite');
select pg_temp.shift((select r2 from t), 40);
select is(pg_temp.watch() || '/' || pg_temp.watch() || '/' || pg_temp.notes('c1', 'shop.return_reminder'), '1/0/1', 'un seul rappel');
select pg_temp.shift((select r2 from t), 10);
select is(pg_temp.watch() || '/' || pg_temp.stage((select r2 from t)), '1/team', '48 h passées : BurkiBuy décide');
select pg_temp.as_user('a1');
select public.decide_return_request((select r2 from t), 'rejected', 'Hors conditions');
select is(pg_temp.stage((select r2 from t)), 'rejected', 'refus de BurkiBuy : définitif');
select pg_temp.as_user('c3');
select throws_ok(format($$select public.contest_return('%s', 'Non')$$, (select r2 from t)), '22023', null, 'plus de contestation');
select pg_temp.as_user('a1');
select lives_ok($$select public.admin_update_settings('{"returns.contest_days": 5, "returns.client_pays": false}')$$, 'réglable');
select is(public.admin_returns('all') #>> '{items,0,client_pays}', 'false', 'transport : réglage pris en compte');

-- 6. Accueil de l'application.
select pg_temp.as_user('c3');
select is(jsonb_array_length(public.app_home() -> 'again') || '/' || coalesce(public.app_home() ->> 'order', 'aucune'), '2/aucune', 'déjà achetés : deux articles, rien en cours');
select pg_temp.as_user('c4');
select is(public.app_home(), '{"order": null, "again": []}'::jsonb, 'un autre client : rien');

select * from finish();
rollback;
