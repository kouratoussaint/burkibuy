-- Lot P2-B : prix d'achat et coût gardé à la vente (C8), fournisseurs et réceptions au coût moyen pondéré (C10),
-- dépenses et bénéfice (C9).
begin;
create extension if not exists pgtap with schema extensions;
select plan(34);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa', last_name = 'Zongo'
  where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt-burkina', 'T-shirt Burkina', 'published', 5000),
  ('20000000-0000-0000-0000-000000000002', 'tshirt-kuuni', 'T-shirt Wend Kuuni', 'published', 4000);
insert into public.product_variants (id, product_id, sku, size, color_name, price_fcfa) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TB-M', 'M', 'Noir', null),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TB-XL', 'XL', 'Noir', 5500),
  ('30000000-0000-0000-0000-000000000003', '20000000-0000-0000-0000-000000000002', 'WK-M', 'M', 'Blanc', null);
update public.product_stock set on_hand = 42 where product_id = '20000000-0000-0000-0000-000000000001';

-- 1. Une vente sans prix d'achat : coût inconnu, gardé à part.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
select public.place_order(gen_random_uuid(), 'pickup');
select is((select count(*)::int from public.order_item_costs), 0, 'client : coûts illisibles');
select throws_ok($$select public.product_costs_get('20000000-0000-0000-0000-000000000001')$$, '42501',
  'Permission insuffisante.', 'client : prix d''achat refusé');
reset role;
select is((select unit_cost_fcfa from public.order_item_costs), null::integer, 'vente avant tout prix d''achat : coût inconnu');

-- 2. Prix d'achat : vendeur refusé, administrateur ; la vente passée prend le premier prix saisi.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.product_costs_save('20000000-0000-0000-0000-000000000001', 2400)$$, '42501',
  'Permission insuffisante.', 'vendeur : prix d''achat refusé');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((public.product_costs_save('20000000-0000-0000-0000-000000000001', 2400, '{"XL": "2800"}') ->> 'cost_fcfa')::int, 2400,
  'prix d''achat enregistré');
select is((public.product_costs_get('20000000-0000-0000-0000-000000000001') -> 'sizes' -> 1 ->> 'cost_fcfa')::int, 2800,
  'prix par taille XL');
select is((public.product_costs_get('20000000-0000-0000-0000-000000000001') -> 'sizes' -> 1 ->> 'price_fcfa')::int, 5500,
  'prix de vente de la taille');
select is((select unit_cost_fcfa from public.order_item_costs), 2400, 'vente antérieure : premier prix d''achat appliqué');
select throws_ok($$select public.product_costs_save('20000000-0000-0000-0000-000000000001', 2400, '{"XL": "abc"}')$$, '22023',
  'Prix d''achat de la taille XL invalide.', 'prix par taille contrôlé');

-- 3. Fournisseurs et réception au coût moyen pondéré.
select throws_ok($$select public.supplier_save(null, '  ')$$, '22023', 'Nom du fournisseur : 1 à 80 caractères.', 'nom obligatoire');
create temp table sup on commit drop as
  select public.supplier_save(null, 'Atelier Wend Panga', '+226 70 11 22 33', 'Ouagadougou', 'Livre sous 5 jours') as id;
grant select on sup to authenticated;
select throws_ok($$select public.supplier_save(null, 'atelier wend panga')$$, '22023', 'Un fournisseur porte déjà ce nom.',
  'nom unique');
select is((public.stock_receive('20000000-0000-0000-0000-000000000001', 20, null, (select id from sup), 2700, 'FAC-2026-118')).on_hand,
  62, 'réception : stock 42 + 20');
select is((select cost_fcfa from public.product_costs where product_id = '20000000-0000-0000-0000-000000000001'), 2497,
  '(42 × 2 400 + 20 × 2 700) ÷ 62 = 2 497 F');
select is((public.purchases_list((select id from sup)) ->> 'total_fcfa')::int, 54000, 'historique : total acheté');
select is((public.suppliers_list() -> 'items' -> 0 ->> 'receipts')::int, 1, 'liste : nombre de réceptions');
select is(public.product_costs_get('20000000-0000-0000-0000-000000000001') -> 'receipts' -> 0 ->> 'supplier', 'Atelier Wend Panga',
  'fiche article : dernières réceptions');
-- Le vendeur reçoit sans coût ; le coût lui est caché.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.stock_receive('20000000-0000-0000-0000-000000000001', 5, null, null, 2000)$$, '42501',
  'Le coût d''achat demande la permission « Statistiques financières ».', 'vendeur : coût refusé');
select is((public.stock_receive('20000000-0000-0000-0000-000000000001', 5)).on_hand, 67, 'vendeur : réception sans coût');
select is(public.purchases_list((select id from sup)) -> 'items' -> 0 -> 'unit_cost_fcfa', 'null'::jsonb, 'vendeur : coût masqué');
reset role;
select is((select cost_fcfa from public.product_costs where product_id = '20000000-0000-0000-0000-000000000001'), 2497,
  'réception sans coût : prix d''achat inchangé');

-- 4. Dépenses : permission, contrôle, annulation avec motif.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.expenses_list()$$, '42501', 'Permission insuffisante.', 'vendeur : dépenses refusées');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(jsonb_array_length(public.expense_categories_list()), 7, '7 catégories de départ');
select throws_ok($$select public.expense_save(null, current_date, 0, (select id from public.expense_categories where name = 'Loyer'), 'cash')$$,
  '22023', 'Indiquez un montant entre 1 et 100 000 000 F.', 'montant contrôlé');
select public.expense_save(null, current_date, 35000, (select id from public.expense_categories where name = 'Loyer'), 'cash', 'Loyer');
create temp table dup on commit drop as select public.expense_save(null, current_date, 5000,
  (select id from public.expense_categories where name = 'Publicité'), 'orange_money', 'Affiches (double)') as id;
grant select on dup to authenticated;
select throws_ok($$select public.expense_cancel((select id from dup), ' ')$$, '22023',
  'Indiquez le motif de l''annulation (200 caractères au plus).', 'motif obligatoire');
select public.expense_cancel((select id from dup), 'Saisie en double');
select is((public.expenses_list() ->> 'total_fcfa')::int, 35000, 'dépense annulée : hors total');
select is((public.expenses_list() ->> 'cancelled')::int, 1, 'dépense annulée : toujours listée');
-- Catégorie utilisée : désactivée au lieu d'être supprimée.
select is(jsonb_array_length(public.expense_categories_save((select jsonb_agg(jsonb_build_object('id', id, 'name', name))
  from public.expense_categories where name <> 'Loyer'))), 7, 'catégorie utilisée gardée');
select is((select active from public.expense_categories where name = 'Loyer'), false, '… mais désactivée');

-- 5. Bénéfice : commande retirée et payée ; une deuxième commande à coût inconnu (Wend Kuuni).
reset role;
update public.orders set status = 'collected' where number = 'BB-000001';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000002', '[{"variant_id":"30000000-0000-0000-0000-000000000003","quantity":1}]');
select public.place_order(gen_random_uuid(), 'pickup');
reset role;
update public.orders set status = 'collected' where number = 'BB-000002';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.record_payment((select id from public.orders where number = 'BB-000001'), 10000, 'cash', gen_random_uuid());
select public.record_payment((select id from public.orders where number = 'BB-000002'), 4000, 'cash', gen_random_uuid());
create temp table pr on commit drop as select public.admin_profit(current_date - 6, current_date) -> 'current' as j;
grant select on pr to authenticated;
select is(((select j from pr) ->> 'sales_fcfa')::int, 14000, 'ventes terminées : 10 000 + 4 000');
select is(((select j from pr) ->> 'cost_fcfa')::int, 4800, 'coût des articles : 2 × 2 400 (coût gardé à la vente)');
select is(((select j from pr) ->> 'gross_margin_fcfa')::int, 5200, 'marge brute : 10 000 − 4 800');
select is(((select j from pr) ->> 'unknown_sales_fcfa')::int, 4000, 'ventes à coût inconnu à part');
select is(((select j from pr) ->> 'profit_fcfa')::int, -29800, 'bénéfice : 14 000 − 4 000 − 4 800 − 35 000');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.admin_profit(current_date - 6, current_date)$$, '42501', 'Permission insuffisante.',
  'vendeur : bénéfice refusé');

select * from finish();
rollback;
