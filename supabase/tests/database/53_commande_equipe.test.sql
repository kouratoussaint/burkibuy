-- Lot C1 : commande saisie par l'équipe pour un client (compte existant ou nouveau client sans compte).
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'vendeur@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'), ('00000000-0000-0000-0000-0000000000d1', 'caisse@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'vendeur';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000d1', id from public.roles where code = 'caissier';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa', last_name = 'Ouédraogo'
where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M', 'Noir');

create temp table r (k text, v jsonb) on commit drop;
grant all on r to authenticated;

-- Sans orders.manage : refusé.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select throws_ok($$select public.admin_create_order('{"phone":"70000001"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]}]',
  'pickup')$$, '42501', 'Permission insuffisante.', 'caissier : pas de saisie de commande');

-- Client existant retrouvé par son numéro (8 chiffres) ; retrait ; confirmée et payée tout de suite.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
insert into r select 'a', public.admin_create_order('{"phone":"70 00 00 01"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]}]',
  'pickup', p_channel => 'shop', p_confirm => true, p_payment => '{"amount":10000,"method":"cash"}');
select is((select v ->> 'customer_id' from r where k = 'a'), '00000000-0000-0000-0000-0000000000c1', 'client retrouvé par son WhatsApp');
select is((select (v ->> 'total_fcfa')::int from r where k = 'a'), 10000, 'prix calculé par le serveur');
reset role;
select is((select status::text from public.orders where id = (select (v ->> 'id')::uuid from r where k = 'a')), 'approved',
  'commande confirmée');
select is((select channel || '/' || (created_by = '00000000-0000-0000-0000-0000000000a1')::text from public.orders
           where id = (select (v ->> 'id')::uuid from r where k = 'a')), 'shop/true', 'canal et auteur enregistrés');
select is((select coalesce(sum(amount_fcfa), 0)::int from public.payments where order_id = (select (v ->> 'id')::uuid from r where k = 'a')),
  10000, 'paiement enregistré');
select is((select color_name || ' ' || size || ' x' || quantity from public.order_item_lines limit 1), 'Noir M x2', 'ligne : couleur, taille, quantité');
select is((select comment from public.order_events where order_id = (select (v ->> 'id')::uuid from r where k = 'a') and from_status is null),
  'Commande saisie par la boutique (en boutique)', 'journal de la commande');

-- Nouveau client : fiche sans compte créée ; livraison avec frais indiqués.
set local role authenticated;
insert into r select 'b', public.admin_create_order('{"phone":"76123456","last_name":"Sawadogo","first_name":"Issa"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]}]',
  'delivery', '{"city":"Ouagadougou","district":"Gounghin"}', 1500, 'Livrer après 17 h');
reset role;
select is((select concat_ws(' ', last_name, first_name) || ' ' || whatsapp_e164 from public.profiles
           where id = (select (v ->> 'customer_id')::uuid from r where k = 'b')), 'Sawadogo Issa +22676123456', 'fiche client créée');
select ok((select is_anonymous from auth.users where id = (select (v ->> 'customer_id')::uuid from r where k = 'b')),
  'fiche sans compte (comme un invité)');
select is((select total_fcfa || '/' || delivery_fee_fcfa || '/' || status from public.orders
           where id = (select (v ->> 'id')::uuid from r where k = 'b')), '6500/1500/received', 'livraison : frais indiqués, à confirmer');

-- Le même numéro réutilise la fiche.
set local role authenticated;
insert into r select 'c', public.admin_create_order('{"phone":"+22676123456"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]}]',
  'pickup');
select is((select v ->> 'customer_id' from r where k = 'c'), (select v ->> 'customer_id' from r where k = 'b'), 'fiche réutilisée');

-- Erreurs claires.
select throws_ok($$select public.admin_create_order('{"phone":"12"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]}]',
  'pickup')$$, '22023', 'Numéro WhatsApp du client : 8 chiffres, ou format international (+226…).', 'numéro invalide');
select throws_ok($$select public.admin_create_order('{"phone":"65000000"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]}]',
  'pickup')$$, '22023', 'Nom du client obligatoire pour un nouveau client.', 'nouveau client sans nom');
select throws_ok($$select public.admin_create_order('{"phone":"70000001"}', '[]', 'pickup')$$, '22023',
  'Ajoutez au moins un article.', 'commande vide');

-- Recherche par numéro.
select is((select public.admin_find_customer('70000001') ->> 'last_name'), 'Ouédraogo', 'client retrouvé pour préremplir');
select is(public.admin_find_customer('65999999'), null, 'numéro inconnu : rien');

-- Fiche commande : canal et auteur.
select is((select public.admin_get_order((select (v ->> 'id')::uuid from r where k = 'a')) ->> 'channel'), 'shop', 'canal sur la fiche');

select * from finish();
rollback;
