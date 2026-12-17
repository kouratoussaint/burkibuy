-- Lot 8.4 : clients (liste, fiche, indicateurs, suspension effective).
begin;
create extension if not exists pgtap with schema extensions;
select plan(21);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
alter sequence public.payment_receipt_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000d1', 'ali@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c3', 'nina@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000d1', id from public.roles where code = 'livraison';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa', last_name = 'Zongo'
where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set whatsapp_e164 = '+22670000002', first_name = 'Issa', last_name = 'Kaboré'
where id = '00000000-0000-0000-0000-0000000000c2';
insert into public.addresses (user_id, label, city, district, is_default) values
  ('00000000-0000-0000-0000-0000000000c1', 'Maison', 'Ouagadougou', 'Gounghin', true);
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

-- Awa : deux commandes (une annulée) ; Issa : une commande.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
create temp table o1 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
create temp table o2 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
select public.cancel_order(id, 'Erreur') from o2;
select throws_ok($$select public.admin_list_customers()$$, '42501', null, 'Client : liste refusée');
select throws_ok($$select public.admin_get_customer('00000000-0000-0000-0000-0000000000c2')$$, '42501', null,
  'Client : fiche d''un autre refusée');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
create temp table o3 on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
reset role;
-- Dates distinctes (une transaction n'a qu'un seul now()).
update public.orders set created_at = now() - interval '2 days' where id = (select id from o1);
update public.orders set created_at = now() - interval '1 day' where id = (select id from o2);

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.transition_order(id, 'received', 'approved') from o1;
select public.record_payment(id, 4000, 'cash', gen_random_uuid()) from o1;

select is((public.admin_list_customers() ->> 'total')::int, 3, 'Trois clients ; l''équipe est exclue');
select is((select jsonb_agg(x ->> 'name') from jsonb_array_elements(public.admin_list_customers() -> 'items') x),
  '["Kaboré Issa", "Zongo Awa", null]'::jsonb, 'Tri par défaut : dernière commande, puis les comptes sans commande');
select is((select jsonb_agg(x ->> 'name') from jsonb_array_elements(public.admin_list_customers(null, 'amount') -> 'items') x),
  '["Zongo Awa", "Kaboré Issa", null]'::jsonb, 'Tri par montant commandé');
select is((select jsonb_agg(x ->> 'name') from jsonb_array_elements(public.admin_list_customers(null, 'name') -> 'items') x),
  '["Kaboré Issa", "Zongo Awa", null]'::jsonb, 'Tri par nom de famille');
select throws_ok($$select public.admin_list_customers(null, 'x')$$, '22023', 'Tri inconnu.', 'Tri inconnu refusé');
select is((public.admin_list_customers('zongo') -> 'items' -> 0 ->> 'email'), 'awa@test.bf', 'Recherche par nom');
select is((public.admin_list_customers('70 00 00 02') -> 'items' -> 0 ->> 'name'), 'Kaboré Issa',
  'Recherche par WhatsApp, espaces ignorés');
select is((public.admin_list_customers('MM-000003') -> 'items' -> 0 ->> 'name'), 'Kaboré Issa',
  'Recherche par numéro de commande');
select is((public.admin_list_customers('ali') ->> 'total')::int, 0, 'Un membre de l''équipe n''est pas listé');

select is((select (x ->> 'orders_count', x ->> 'cancelled_count', x ->> 'ordered_fcfa', x ->> 'paid_fcfa',
                   x ->> 'balance_fcfa')::text
           from jsonb_array_elements(public.admin_list_customers('awa') -> 'items') x),
  '(2,1,10000,4000,6000)', 'Indicateurs : commandes, annulées, commandé, encaissé, reste à payer');

create temp table f on commit drop as select public.admin_get_customer('00000000-0000-0000-0000-0000000000c1') as r;
select is((select (r ->> 'name', r ->> 'whatsapp', r ->> 'status', r ->> 'is_staff', r ->> 'can_manage')::text from f),
  '("Zongo Awa",+22670000001,active,false,true)', 'Fiche : identité, statut, droits');
select is((select jsonb_array_length(r -> 'addresses') from f), 1, 'Fiche : adresses');
select is((select (r -> 'orders' -> 0 ->> 'number', r -> 'orders' -> 0 ->> 'status', r -> 'orders' -> 1 ->> 'paid_fcfa',
                   r -> 'orders' -> 1 ->> 'articles')::text from f),
  '(MM-000002,cancelled,4000,2)', 'Fiche : historique, du plus récent au plus ancien, avec payé et articles');
select throws_ok($$select public.admin_get_customer(gen_random_uuid())$$, 'P0002', 'Client introuvable.', 'Inconnu');
select is((select public.admin_get_order(id) -> 'customer' ->> 'id' from o3), '00000000-0000-0000-0000-0000000000c2',
  'Fiche commande : lien vers le client');

-- Suspension : effective et journalisée.
select public.set_profile_status('00000000-0000-0000-0000-0000000000c2', 'suspended');
reset role;
select ok(exists (select 1 from private.audit_logs where entity = 'public.profiles'
                    and entity_id = '00000000-0000-0000-0000-0000000000c2'), 'Suspension journalisée');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001',
  '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup')$$, '42501',
  'Votre compte est suspendu. Contactez la boutique.', 'Compte suspendu : commande refusée');
reset role;

-- Un livreur (customers.read) consulte, mais ne gère pas.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select is((public.admin_get_customer('00000000-0000-0000-0000-0000000000c1') ->> 'can_manage'), 'false',
  'Livreur : lecture seule');
select throws_ok($$select public.set_profile_status('00000000-0000-0000-0000-0000000000c1', 'suspended')$$, '42501', null,
  'Livreur : suspension refusée');
reset role;

select * from finish();
rollback;
