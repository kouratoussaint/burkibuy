-- Aperçus client et commande (D106).
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
update public.profiles set first_name = 'Awa', last_name = 'Zongo', whatsapp_e164 = '+22670000001'
 where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.orders (id, number, owner_id, status, fulfillment, contact_phone, items_total_fcfa, total_fcfa, idempotency_key)
values ('00000000-0000-0000-0000-00000000aa01', 'BB-TEST-1', '00000000-0000-0000-0000-0000000000c1', 'received', 'pickup',
        '+22670000001', 9000, 9000, gen_random_uuid());

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select throws_ok($$select public.admin_customer_peek('00000000-0000-0000-0000-0000000000c1')$$, '42501', null,
  'Client : aperçu refusé');
select throws_ok($$select public.admin_order_peek('00000000-0000-0000-0000-00000000aa01')$$, '42501', null,
  'Client : aperçu de commande refusé');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(public.admin_customer_peek('00000000-0000-0000-0000-0000000000c1') ->> 'name', 'Zongo Awa', 'Aperçu client par id');
select is(public.admin_customer_peek(null, '00000000-0000-0000-0000-00000000aa01') ->> 'id',
  '00000000-0000-0000-0000-0000000000c1', 'Aperçu client par sa commande');
select is(public.admin_customer_peek('00000000-0000-0000-0000-0000000000c1') ->> 'whatsapp', '+22670000001',
  'WhatsApp visible avec « Clients »');
select is(public.admin_order_peek('00000000-0000-0000-0000-00000000aa01') ->> 'number', 'BB-TEST-1', 'Aperçu commande');
select is((public.admin_order_peek('00000000-0000-0000-0000-00000000aa01') ->> 'total_fcfa')::int, 9000, 'Montant');
reset role;

select * from finish();
rollback;
