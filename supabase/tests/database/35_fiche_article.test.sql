-- Lot 10.4 : guide des tailles, stock faible, alertes de retour en stock et de baisse de prix.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size, availability) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M', 'unavailable'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TS-L', 'L', 'available');
insert into public.product_stock (product_id, on_hand, reserved) values ('20000000-0000-0000-0000-000000000001', 4, 1)
on conflict (product_id) do update set on_hand = 4, reserved = 1;

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select title from public.size_guides where scope = 'default'), 'Guide des tailles', 'Guide général lisible par tous');
select is((select remaining from public.product_low_stock('20000000-0000-0000-0000-000000000001')), 3, 'Stock faible : 3 restants');
reset role;
update public.product_stock set on_hand = 40 where product_id = '20000000-0000-0000-0000-000000000001';
set local role anon;
select is((select count(*)::int from public.product_low_stock('20000000-0000-0000-0000-000000000001')), 0, 'Stock confortable : rien d''affiché');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select lives_ok($$insert into public.product_alerts (product_id, variant_id, kind) values
  ('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 'stock')$$, 'Me prévenir du retour (taille M)');
select lives_ok($$insert into public.product_alerts (product_id, kind) values ('20000000-0000-0000-0000-000000000001', 'price')$$,
  'Alerte de baisse de prix');
select is((select price_ref from public.product_alerts where kind = 'price'), 5000, 'Prix de référence enregistré');
select throws_ok($$insert into public.size_guides (scope, title, columns, rows) values ('product', 'x', '["a"]', '[]')$$,
  '42501', NULL, 'Client : pas d''écriture des guides');
reset role;

update public.app_settings set value = '{"push": false, "whatsapp": false, "sms": false, "email": false}' where key = 'notifications.channels';
update public.product_variants set availability = 'available' where id = '30000000-0000-0000-0000-000000000001';
select is((select count(*)::int from public.notifications where user_id = '00000000-0000-0000-0000-0000000000c1'
           and template_code = 'alert.back_in_stock'), 1, 'Retour en stock notifié');
select is((select count(*)::int from public.product_alerts where kind = 'stock'), 0, 'Alerte de stock consommée');

update public.products set promo_price_fcfa = 4000 where id = '20000000-0000-0000-0000-000000000001';
select is((select body from public.notifications where template_code = 'alert.price_drop'),
  '« T-shirt » passe à 4000 FCFA (au lieu de 5000 FCFA).', 'Baisse de prix notifiée avec l''ancien prix');
update public.products set name = 'T-shirt coton' where id = '20000000-0000-0000-0000-000000000001';
update public.products set promo_price_fcfa = 4000, promo_ends_at = now() + interval '3 days' where id = '20000000-0000-0000-0000-000000000001';
select is((select count(*)::int from public.notifications where template_code = 'alert.price_drop'), 1, 'Pas de nouvelle alerte sans nouvelle baisse');

select * from finish();
rollback;
