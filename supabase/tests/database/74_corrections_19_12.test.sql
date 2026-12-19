-- Corrections du 19/12/2026 : points du premier avis d'une commande ; toutes les captures dans la console.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';
-- Les avis de ce test sont « publiés depuis l'ouverture ».
update public.app_settings set value = to_jsonb(now() - interval '1 minute') where key = 'loyalty.review_opened_at';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
update public.profiles set first_name = 'Awa', last_name = 'Zongo', whatsapp_e164 = '+22670000001'
 where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000),
  ('20000000-0000-0000-0000-000000000002', 'casquette', 'Casquette', 'published', 3000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 'CQ-U', 'U');

-- Réglages : « premier avis » activé, 2 points par défaut.
select is((select value -> 'review_points' from public.app_settings where key = 'loyalty.config'), '2'::jsonb,
  'Fidélité : 2 points pour le premier avis, par défaut');
select is((select value -> 'review_on' from public.app_settings where key = 'loyalty.config'), 'true'::jsonb,
  'Fidélité : premier avis activé');

-- Awa commande deux articles, les reçoit.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select public.add_to_cart('20000000-0000-0000-0000-000000000002', '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]');
select public.place_order(gen_random_uuid(), 'pickup');
reset role;
update public.orders set status = 'collected';
create temp table it on commit drop as
  select i.id, i.product_id from public.order_items i order by i.position;
grant select on it to authenticated;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
create temp table r1 on commit drop as
  select public.submit_review((select id from it where product_id = '20000000-0000-0000-0000-000000000001'), 5) as id;
reset role;
select is((select coalesce(sum(points), 0)::int from public.loyalty_ledger
           where user_id = '00000000-0000-0000-0000-0000000000c1' and kind = 'review'), 2,
  'Premier avis sur la commande : 2 points');
select is((select count(*)::int from public.notifications
           where user_id = '00000000-0000-0000-0000-0000000000c1' and template_code = 'loyalty.review'), 1,
  'Client prévenu des points');

-- Deuxième avis sur la même commande (autre article) : rien de plus.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
create temp table r2 on commit drop as
  select public.submit_review((select id from it where product_id = '20000000-0000-0000-0000-000000000002'), 4) as id;
-- Modifier son avis ne rapporte rien non plus.
select public.submit_review((select id from it where product_id = '20000000-0000-0000-0000-000000000001'), 4, 'Bien');
reset role;
select is((select private.loyalty_balance('00000000-0000-0000-0000-0000000000c1')), 2,
  'Autre avis ou avis modifié sur la même commande : aucun point de plus');

-- Avis récompensé masqué : points repris ; remis en ligne : rendus.
update public.product_reviews set status = 'hidden', hidden_reason = 'Hors sujet' where id = (select id from r1);
select is((select private.loyalty_balance('00000000-0000-0000-0000-0000000000c1')), 0, 'Avis masqué : points repris');
update public.product_reviews set status = 'visible', hidden_reason = null where id = (select id from r1);
select is((select private.loyalty_balance('00000000-0000-0000-0000-0000000000c1')), 2, 'Avis remis en ligne : points rendus');

-- Avis récompensé retiré par le client : points repris.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.delete_my_review((select id from r1));
reset role;
select is((select private.loyalty_balance('00000000-0000-0000-0000-0000000000c1')), 0, 'Avis retiré : points repris');
select ok(exists (select 1 from public.loyalty_ledger where kind = 'review_removed' and label like 'Avis retiré%'),
  'Historique : « Avis retiré : points repris »');

-- Premier avis retiré : un nouvel avis sur la même commande ne rapporte rien.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.submit_review((select id from it where product_id = '20000000-0000-0000-0000-000000000001'), 5, 'Encore');
reset role;
select is((select private.loyalty_balance('00000000-0000-0000-0000-0000000000c1')), 0,
  'Nouvel avis sur une commande déjà récompensée : pas de points');

-- Programme en pause : pas de points.
update public.app_settings set value = value || '{"enabled": false}' where key = 'loyalty.config';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.submit_review((select id from it where product_id = '20000000-0000-0000-0000-000000000001'), 5);
reset role;
select is((select private.loyalty_balance('00000000-0000-0000-0000-0000000000c1')), 0, 'Programme en pause : pas de points');

-- Réglage à 0 : pas de points ; valeur négative refusée.
select throws_ok($$update public.app_settings set value = value || '{"review_points": -1}' where key = 'loyalty.config'$$,
  '22023', null, 'Points du premier avis : nombre entier positif');
select lives_ok($$update public.app_settings set value = value || '{"enabled": true, "review_points": 5}' where key = 'loyalty.config'$$,
  'Points du premier avis réglables');

-- Statistiques : origine « premiers avis ».
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
-- Points accordés en brut (2, puis 2 de nouveau à la remise en ligne) ; les reprises sont dans « retirés ».
select is((public.admin_loyalty_stats() -> 'current' ->> 'from_reviews')::int, 4, 'Statistiques : points des premiers avis');

-- Captures : toutes, avec la commande et le client.
reset role;
insert into public.payment_proofs (order_id, method, amount_fcfa, status, reject_reason, created_at)
select id, 'orange_money', 8000, 'rejected', 'Montant illisible', now() - interval '1 hour' from public.orders;
insert into public.payment_proofs (order_id, method, amount_fcfa, status)
select id, 'moov_money', 8000, 'pending' from public.orders;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select throws_ok($$select public.admin_payment_proofs()$$, '42501', null, 'Client : captures de l''équipe refusées');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((public.admin_payment_proofs() -> 'counts' ->> 'all')::int, 2, 'Toutes les captures');
select is(public.admin_payment_proofs('rejected') -> 'items' -> 0 ->> 'customer', 'Zongo Awa',
  'Capture refusée : client et motif');
reset role;

select * from finish();
rollback;
