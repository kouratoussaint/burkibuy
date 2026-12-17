-- Lot C2 : modifier une commande avant sa préparation (articles, frais, remise), stock et client suivis.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'vendeur@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
update public.profiles set whatsapp_e164 = '+22670000001', last_name = 'Ouédraogo' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000),
  ('20000000-0000-0000-0000-000000000002', 'casquette', 'Casquette', 'published', 3000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M', 'Noir'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 'CA-U', null, 'Rouge');
insert into public.product_stock (product_id, on_hand, reserved) values
  ('20000000-0000-0000-0000-000000000001', 20, 0), ('20000000-0000-0000-0000-000000000002', 20, 0)
on conflict (product_id) do update set on_hand = 20, reserved = 0;

create temp table r (v jsonb) on commit drop;
grant all on r to authenticated;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
insert into r select public.admin_create_order('{"user_id":"00000000-0000-0000-0000-0000000000c1"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]}]',
  'delivery', '{"city":"Ouagadougou"}', 1000, p_confirm => true);
reset role;
create temp view o as select * from public.orders where id = (select (v ->> 'id')::uuid from r);
grant select on o to authenticated;
select is((select reserved from public.product_stock where product_id = '20000000-0000-0000-0000-000000000001'), 2,
  'confirmée : 2 réservés');

-- Articles : 1 T-shirt + 1 casquette, remise 500, frais 1500.
set local role authenticated;
select lives_ok($$select public.admin_update_order((select id from o),
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]},
    {"product_id":"20000000-0000-0000-0000-000000000002","lines":[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]}]',
  1500, 500, 'Le client change d''avis')$$, 'commande modifiée');
reset role;
select is((select items_total_fcfa || '/' || delivery_fee_fcfa || '/' || discount_fcfa || '/' || total_fcfa from o),
  '8000/1500/500/9000', 'totaux recalculés');
select is((select reserved from public.product_stock where product_id = '20000000-0000-0000-0000-000000000001'), 1,
  'réservation du T-shirt ramenée à 1');
select is((select reserved from public.product_stock where product_id = '20000000-0000-0000-0000-000000000002'), 1,
  'casquette réservée');
select is((select count(*)::int from public.order_items where order_id = (select id from o)), 2, 'deux articles');
select is((select comment from public.order_events where order_id = (select id from o) order by id desc limit 1),
  'Commande modifiée (articles, frais de livraison, remise) : Le client change d''avis', 'journal de la commande');
select is((select after ->> 'total_fcfa' from private.audit_logs where action = 'order.modified'), '9000', 'audit');
select is((select count(*)::int from public.notifications n join public.notification_templates t on t.code = n.template_code
           where n.user_id = '00000000-0000-0000-0000-0000000000c1' and t.code = 'order.updated'), 1, 'client prévenu');

-- Erreurs.
set local role authenticated;
select throws_ok($$select public.admin_update_order((select id from o), null, null, 9000)$$, '22023',
  'La remise dépasse le montant des articles (8000 FCFA).', 'remise trop forte');
select throws_ok($$select public.admin_update_order((select id from o), null, 1500, 500)$$, '22023',
  'Aucun changement à enregistrer.', 'rien changé');
select throws_ok($$select public.admin_update_order((select id from o), '[]')$$, '22023',
  'Gardez au moins un article (pour tout retirer, annulez la commande).', 'liste vide');
select is((public.admin_get_order((select id from o)) ->> 'can_edit')::boolean, true, 'fiche : modifiable');
reset role;
update public.orders set status = 'production_preparation' where id = (select id from o);
set local role authenticated;
select throws_ok($$select public.admin_update_order((select id from o), null, null, 0)$$, '22023',
  'Commande déjà en préparation : elle ne peut plus être modifiée.', 'trop tard');

select * from finish();
rollback;
