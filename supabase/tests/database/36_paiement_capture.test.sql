-- Lot 10.5 : paiement mobile par capture.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000b1', 'caisse@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'), ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'caissier';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

set local role anon;
select is((select value -> 'orange_money' ->> 'number' from public.app_settings where key = 'payments.mobile_money'),
  '+22667402044', 'Numéro Orange Money public');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
create temp table o on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
grant select on o to authenticated;
create temp table t on commit drop as select (select total_fcfa from public.orders) as total;
grant select on t to authenticated;
select throws_ok(format($$select public.submit_payment_proof(%L, 'orange_money', 999999, %L)$$, (select id from o), (select id from o) || '/a.jpg'),
  '22023', NULL, 'Montant supérieur au total refusé');
select throws_ok(format($$select public.submit_payment_proof(%L, 'orange_money', 1000, 'autre/a.jpg')$$, (select id from o)),
  '22023', NULL, 'Capture hors du dossier de la commande refusée');
create temp table p on commit drop as
  select public.submit_payment_proof((select id from o), 'orange_money', 3000, (select id from o) || '/capture.jpg') as id;
grant select on p to authenticated;
select is((select status from public.payment_proofs), 'pending', 'Capture envoyée, en attente');
select throws_ok($$select public.review_payment_proof((select id from p), true)$$, '42501', NULL, 'Le client ne valide pas');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select is((select count(*)::int from public.payment_proofs), 0, 'Autre client : captures invisibles');
reset role;

select is((select count(*)::int from public.notifications where user_id = '00000000-0000-0000-0000-0000000000b1'
           and template_code = 'team.payment_proof'), 1, 'Caisse prévenue');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select is(jsonb_array_length(public.pending_payment_proofs()), 1, 'Capture listée pour la caisse');
select throws_ok($$select public.review_payment_proof((select id from p), false, null, ' ')$$, '22023', NULL, 'Refus sans motif refusé');
select ok((public.review_payment_proof((select id from p), true, 2500) ->> 'receipt_number') like 'REC-%', 'Validée : reçu émis');
select is((select amount_fcfa from public.payments), 2500, 'Encaissement au montant constaté');
select throws_ok($$select public.review_payment_proof((select id from p), true)$$, '22023', NULL, 'Pas de double validation');
reset role;

update public.payment_proofs set reviewed_at = now() - interval '13 months';
select ok(exists (select 1 from jsonb_array_elements(public.pending_file_erasures()) e where e ->> 'bucket' = 'payment-proofs'),
  'Capture de plus de 12 mois mise à effacer');

select * from finish();
rollback;
