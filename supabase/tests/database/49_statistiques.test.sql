-- Statistiques v6 (D71) : chiffres clés, comparaison, clients, droits.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
alter sequence public.payment_receipt_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000e1', 'prod@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000e1', id from public.roles where code = 'production';
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set whatsapp_e164 = '+22670000002' where id = '00000000-0000-0000-0000-0000000000c2';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000),
  ('20000000-0000-0000-0000-000000000002', 'casquette', 'Casquette', 'published', 3000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 'CA-U', 'U');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.stock_receive('30000000-0000-0000-0000-000000000001', 10);
select public.stock_receive('30000000-0000-0000-0000-000000000002', 10);
select public.stock_set_threshold('30000000-0000-0000-0000-000000000002', 10);
reset role;

-- Awa : 3 T-shirts (confirmée, payée 4 000) puis 1 casquette (annulée) ; Issa : 1 casquette.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":3}]');
create temp table o1 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select public.add_to_cart('20000000-0000-0000-0000-000000000002',
  '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]');
create temp table o2 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select public.cancel_order(id, 'Erreur') from o2;
select throws_ok($$select public.admin_dashboard()$$, '42501', null, 'Client : refusé');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000002',
  '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]');
create temp table o3 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
reset role;

-- La commande d'Issa date d'hier ; une commande ancienne d'Awa plus bas.
update public.orders set created_at = now() - interval '1 day' where id = (select id from o3);

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'received', 'approved') from o1;
select public.record_payment(id, 4000, 'cash', gen_random_uuid()) from o1;
reset role;
-- Une commande ancienne d'Awa (75 jours) : Awa devient cliente fidèle ; Issa sera « à relancer » plus bas.
insert into public.orders (id, number, owner_id, fulfillment, contact_phone, items_total_fcfa, total_fcfa, rule_set_id, idempotency_key, status, created_at)
values ('70000000-0000-0000-0000-00000000aa01', 'OLD-0001', '00000000-0000-0000-0000-0000000000c1', 'pickup', '+22670000001', 3000, 3000,
        (select id from public.pricing_rule_sets order by version_no limit 1), gen_random_uuid(), 'closed', now() - interval '75 days');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
create temp table s on commit drop as select public.admin_stats() as r;
select is((select (r -> 'current' ->> 'orders')::int from s), 3, 'commandes de la période (annulée comprise)');
select is((select (r -> 'current' ->> 'cancelled')::int from s), 1, 'annulations');
select is((select (r -> 'current' ->> 'ordered_fcfa')::int from s),
  (select sum(total_fcfa)::int from public.orders where id in ((select id from o1), (select id from o3))), 'commandé hors annulées');
select is((select (r -> 'current' ->> 'cashed_fcfa')::int from s), 4000, 'encaissé');
select is((select (r -> 'current' ->> 'items_sold')::int from s), 4, 'articles vendus');
select is((select (r -> 'current' ->> 'active_customers')::int from s), 2, 'clients actifs');
select is((select (r -> 'current' ->> 'new_customers')::int from s), 1, 'nouveau client : Issa (Awa avait déjà commandé)');
select is((select (r -> 'current' ->> 'returning_customers')::int from s), 1, 'client fidèle : Awa');
select is((select (r -> 'by_method' ->> 'cash')::int from s), 4000, 'encaissé par moyen');
select is((select r -> 'top_products' -> 0 ->> 'name' from s), 'T-shirt', 'meilleure vente');
select is((select jsonb_array_length(r -> 'series') from s), 7, 'une valeur par jour sur 7 jours');
select is((select r -> 'previous' ->> 'orders' from s), '0', 'période précédente');
select is((select (r -> 'stock_alerts' ->> 'count')::int from s), 1, 'alertes de stock (casquette sous son seuil)');
-- Le nombre de semaines touchées par 61 jours (9 ou 10) dépend du jour de la semaine : il est calculé.
select is((select jsonb_array_length(public.admin_stats(current_date - 60, current_date, 'week') -> 'series')),
  (select count(distinct date_trunc('week', d))::int
     from generate_series(current_date - 60, current_date, interval '1 day') d),
  'regroupement par semaine');
reset role;

-- Sans stats.finance : pas de montants (les clients restent visibles avec customers.read).
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}';
select ok((select (public.admin_stats() -> 'by_method') = 'null'::jsonb
  and (public.admin_stats() -> 'top_customers' -> 0 -> 'amount_fcfa') = 'null'::jsonb
  and (public.admin_stats() -> 'series' -> 0 -> 'cashed_fcfa') = 'null'::jsonb), 'production : pas de montants');
reset role;

select * from finish();
rollback;
