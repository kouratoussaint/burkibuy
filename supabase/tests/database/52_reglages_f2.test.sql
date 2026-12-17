-- Lot F2 : réglages modifiables (retours, captures, seuils clients, identité des reçus) lus par le serveur.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

-- Réglages publics (lus par l'application, visiteurs compris).
set local role anon;
select is((select value from public.app_settings where key = 'returns.window_days'), '7'::jsonb, 'retour : 7 jours par défaut');
select is((select jsonb_array_length(value) from public.app_settings where key = 'home.guarantees'), 3, 'trois garanties sur l''accueil');
select is((select value -> 0 from public.app_settings where key = 'catalog.sizes'), '"S"'::jsonb, 'tailles proposées publiques');
reset role;

-- Commande reçue il y a 5 jours.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select public.place_order(gen_random_uuid(), 'pickup');
reset role;
create temp table it on commit drop as select id from public.order_items;
grant select on it to authenticated;
update public.orders set status = 'collected';
insert into public.order_events (order_id, from_status, to_status, client_visible, created_at)
select id, 'ready_for_pickup', 'collected', true, now() - interval '5 days' from public.orders;

-- Délai de retour réglé à 3 jours : refusé ; retours fermés : refusé ; 10 jours : accepté.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select public.admin_update_settings('{"returns.window_days": 3, "returns.enabled": false}')$$, 'délai de retour et fermeture réglés');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.create_return_request((select id from it), 'size', 'exchange')$$, '22023',
  'La boutique ne prend pas de retour en ce moment. Contactez-la sur WhatsApp.', 'retours fermés');
reset role;
update public.app_settings set value = 'true' where key = 'returns.enabled';
set local role authenticated;
select throws_ok($$select public.create_return_request((select id from it), 'size', 'exchange')$$, '22023',
  'Le délai de 3 jours après la réception est dépassé. Contactez la boutique.', 'au-delà du délai réglé');
reset role;
update public.app_settings set value = '10' where key = 'returns.window_days';
set local role authenticated;
select lives_ok($$select public.create_return_request((select id from it), 'size', 'exchange')$$, 'dans le délai réglé');

-- Captures désactivées : refusées.
reset role;
update public.app_settings set value = 'false' where key = 'payments.proofs_enabled';
set local role authenticated;
select throws_ok($$select public.submit_payment_proof((select id from public.orders limit 1), 'orange_money', 5000,
  (select id::text from public.orders limit 1) || '/capture.jpg')$$, '22023', 'L''envoi de captures n''est pas proposé par la boutique.',
  'captures désactivées');

-- Seuil « Fidèle » : une seule commande suffit quand il est réglé à 1.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select public.admin_get_customer('00000000-0000-0000-0000-0000000000c1') -> 'insights' ->> 'loyal'), 'false', 'fidèle à partir de 2 par défaut');
select lives_ok($$select public.admin_update_settings('{"customers.loyal_min_orders": 1}')$$, 'seuil fidèle réglé');
select is((select public.admin_get_customer('00000000-0000-0000-0000-0000000000c1') -> 'insights' ->> 'loyal'), 'true', 'fidèle dès 1 commande');

-- En-tête du reçu : identité réglée, champs vides absents.
select lives_ok($$select public.admin_update_settings('{"shop.identity": {"name": "MON MOOD.", "city": "Ouagadougou", "rccm": "BF-OUA-2026-B-1",
  "ifu": "", "receipt_footer": "Merci pour votre achat !", "show_whatsapp": false}}')$$, 'identité réglée');
reset role;
select is((select private.shop_identity()), '{"name": "MON MOOD.", "city": "Ouagadougou", "rccm": "BF-OUA-2026-B-1", "footer": "Merci pour votre achat !"}'::jsonb,
  'en-tête : champs remplis seulement, sans WhatsApp');
select is(private.setting_int('inconnu', 42), 42, 'réglage absent : valeur par défaut');

select * from finish();
rollback;
