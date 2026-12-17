-- Correctifs du 17/12 : un envoi pris n'est pas repris par un autre réveil ; commandes pas encore encaissées.
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'livreur@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'livraison';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa', last_name = 'Zongo'
  where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt Burkina', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TB-M', 'M', 'Noir');

-- 1. Files d'envoi : une ligne prise est réservée.
delete from private.admin_email_outbox;
delete from public.notification_outbox;
delete from private.client_email_outbox;
insert into private.admin_email_outbox (event, subject, body) values ('test', 'Sujet', 'Corps');
select is(jsonb_array_length(public.admin_email_claim(10) -> 'items'), 1, 'e-mail équipe : pris une fois');
select is(jsonb_array_length(public.admin_email_claim(10) -> 'items'), 0, 'e-mail équipe : pas repris par un second réveil');
select public.admin_email_done(jsonb_build_array(jsonb_build_object('id', (select id from private.admin_email_outbox), 'status', 'failed', 'error', 'x')));
select is(jsonb_array_length(public.admin_email_claim(10) -> 'items'), 1, 'e-mail équipe : repris après un échec signalé');
update private.admin_email_outbox set claimed_at = now() - interval '11 minutes';
select is(jsonb_array_length(public.admin_email_claim(10) -> 'items'), 1, 'e-mail équipe : repris après 10 minutes sans nouvelle');

insert into public.notifications (id, user_id, template_code, category, title, body, push_body)
values ('40000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'order.cancelled', 'orders', 'T', 'B', 'MM-1 : motif');
insert into public.notification_outbox (notification_id, channel) values ('40000000-0000-0000-0000-000000000001', 'push');
select is(jsonb_array_length(public.push_claim(10)), 1, 'push : prise une fois');
select is(jsonb_array_length(public.push_claim(10)), 0, 'push : pas reprise (motif envoyé une seule fois)');

insert into private.client_email_outbox (user_id, event, category, vars)
values ('00000000-0000-0000-0000-0000000000c1', 'order.cancelled', 'orders', '{"numero":"MM-1"}');
select public.client_email_claim('orders', 10);
select is((select count(*)::int from private.client_email_outbox where status = 'skipped' or claimed_at is not null), 1,
  'e-mail client : traité une fois');
select is(jsonb_array_length(public.client_email_claim('orders', 10) -> 'items'), 0, 'e-mail client : pas repris');

-- 2. Commandes pas encore encaissées.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
select public.place_order(gen_random_uuid(), 'pickup');
reset role;
update public.orders set status = 'collected';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.record_payment((select id from public.orders), 4000, 'cash', gen_random_uuid());
select is(public.admin_unpaid_orders() - 'items', '{"count": 1, "total_fcfa": 6000, "handed_over_count": 1, "handed_over_fcfa": 6000}'::jsonb,
  'reste 6 000 F sur une commande déjà remise');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.admin_unpaid_orders()$$, '42501', 'Permission insuffisante.', 'client : refusé');

select * from finish();
rollback;
