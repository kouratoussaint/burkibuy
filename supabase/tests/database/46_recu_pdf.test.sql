-- Reçu PDF : contenu donné au client propriétaire et à l'équipe, refusé aux autres.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000007a1', 'caisse7@test.bf'),
  ('00000000-0000-0000-0000-0000000007c1', 'cliente7@test.bf'),
  ('00000000-0000-0000-0000-0000000007d1', 'autre7@test.bf');
insert into public.user_roles (user_id, role_id)
  select '00000000-0000-0000-0000-0000000007a1', id from public.roles where code = 'caissier';
update public.profiles set first_name = 'Awa', last_name = 'Zongo' where id = '00000000-0000-0000-0000-0000000007c1';
insert into public.app_settings (key, value) values ('support.whatsapp_e164', '"+22670000000"')
  on conflict (key) do update set value = excluded.value;
insert into public.orders (id, number, owner_id, fulfillment, contact_phone, items_total_fcfa, total_fcfa, rule_set_id, idempotency_key)
values ('70000000-0000-0000-0000-0000000000a1', 'REC-T-0001', '00000000-0000-0000-0000-0000000007c1', 'pickup', '+22670123456',
        9000, 9000, (select id from public.pricing_rule_sets order by version_no limit 1), gen_random_uuid());
insert into public.payments (id, order_id, receipt_number, amount_fcfa, method, idempotency_key, received_at)
values ('71000000-0000-0000-0000-0000000000a1', '70000000-0000-0000-0000-0000000000a1', 'REC-900001', 6000, 'cash', gen_random_uuid(), now() - interval '1 hour'),
       ('71000000-0000-0000-0000-0000000000a2', '70000000-0000-0000-0000-0000000000a1', 'REC-900002', 3000, 'orange_money', gen_random_uuid(), now());

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000007c1","role":"authenticated"}';
select is(public.get_receipt('71000000-0000-0000-0000-0000000000a1') ->> 'receipt_number', 'REC-900001', 'client : son reçu');
select is((public.get_receipt('71000000-0000-0000-0000-0000000000a1') ->> 'paid_at_receipt_fcfa')::int, 6000,
  'payé à la date du reçu');
select is((public.get_receipt('71000000-0000-0000-0000-0000000000a2') ->> 'paid_fcfa')::int, 9000, 'payé aujourd''hui');
select is(public.get_receipt('71000000-0000-0000-0000-0000000000a1') -> 'shop' ->> 'whatsapp', '+22670000000',
  'en-tête : WhatsApp de la boutique');
select is(public.get_receipt('71000000-0000-0000-0000-0000000000a1') -> 'order' ->> 'customer', 'Zongo Awa', 'nom du client');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000007d1","role":"authenticated"}';
select throws_ok($$select public.get_receipt('71000000-0000-0000-0000-0000000000a1')$$, 'P0002', 'Reçu introuvable.',
  'autre client : refusé');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000007a1","role":"authenticated"}';
select is(public.get_receipt('71000000-0000-0000-0000-0000000000a2') ->> 'method', 'orange_money', 'caisse : tout reçu');
reset role;

select * from finish();
rollback;
