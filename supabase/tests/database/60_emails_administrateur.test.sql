-- E-mails à l'administrateur : réglages, actions en file, choix des actions, test.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf'), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
update public.profiles set whatsapp_e164 = '+22670000001', last_name = 'Ouédraogo', first_name = 'Awa'
where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M', 'Noir');

-- Sans adresse : rien en file.
select private.admin_email_send('order.new', '{}');
select is((select count(*)::int from private.admin_email_outbox), 0, 'sans adresse : rien');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.admin_email_settings()$$, '42501', 'Permission insuffisante.', 'vendeur : refusé');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.admin_email_save('{"recipients":["pas-une-adresse"]}')$$, '22023',
  'Adresse e-mail invalide : pas-une-adresse.', 'adresse invalide');
select lives_ok($$select public.admin_email_save('{"recipients":["Patron@FasoSoft.com"," "],"sender":"notifications@fasosoft.com","events":{"order.status":false}}')$$,
  'réglages enregistrés');
select is(public.admin_email_settings() -> 'recipients', '["patron@fasosoft.com"]'::jsonb, 'adresse nettoyée');
select is((select (e ->> 'enabled')::boolean from jsonb_array_elements(public.admin_email_settings() -> 'events') e
           where e ->> 'code' = 'order.status'), false, 'action décochée');

-- Commande saisie par l'équipe, confirmée et payée : un e-mail de création et un de paiement (pas d'étape).
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select public.admin_create_order('{"user_id":"00000000-0000-0000-0000-0000000000c1"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]}]',
  'pickup', p_channel => 'phone', p_confirm => true, p_payment => '{"amount":10000,"method":"cash"}');
reset role;
set constraints all immediate;
select is((select string_agg(event, ',' order by id) from private.admin_email_outbox), 'order.staff,payment.received',
  'création et paiement en file');
select ok((select body from private.admin_email_outbox where event = 'order.staff') like '%Ouédraogo Awa%+22670000001%',
  'client dans l''e-mail');
select is((select articles from private.admin_email_outbox where event = 'order.staff'),
  '[{"article":"T-shirt","variante":"Noir · M","quantite":2,"prix":"10 000 FCFA"}]'::jsonb, 'articles dans l''e-mail');
select is((select subject from private.admin_email_outbox where event = 'payment.received'),
  'MON MOOD. · Paiement 10 000 FCFA · MM-000001', 'objet du paiement');

-- Annulation (action cochée par défaut), plus tard.
update public.orders set created_at = now() - interval '1 hour' where number = 'MM-000001';
update public.orders set status = 'cancelled' where number = 'MM-000001';
set constraints all immediate;
select is((select count(*)::int from private.admin_email_outbox where event = 'order.cancelled'), 1, 'annulation en file');

-- E-mail de test et file pour l'expéditeur.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.admin_email_test();
reset role;
select is((select count(*)::int from private.admin_email_outbox where event = 'test'), 1, 'e-mail de test');
select is((public.admin_email_claim(10) ->> 'sender'), 'notifications@fasosoft.com', 'file : expéditeur et e-mails');

select * from finish();
rollback;
