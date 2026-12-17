-- FI-2 : points du client sur une commande saisie (C1) ou modifiée (C2) par l'équipe ; statistiques de la fidélité.
begin;
create extension if not exists pgtap with schema extensions;
select plan(21);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf'), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
update public.profiles set whatsapp_e164 = '+22670000001', last_name = 'Ouédraogo', first_name = 'Awa'
where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt Burkina Fière', 'published', 4000),
  ('20000000-0000-0000-0000-000000000002', 'vibes', 'T-shirt Ouaga Vibes', 'published', 6000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'BF-M', 'M', 'Noir'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 'OV-L', 'L', 'Blanc');
insert into public.loyalty_ledger (user_id, kind, points, label) values ('00000000-0000-0000-0000-0000000000c1', 'adjusted', 600, 'Départ');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select is((public.admin_find_customer('70000001') ->> 'loyalty_balance')::int, 600, 'client retrouvé : solde de points');

-- Commande saisie : 2 × 4 000 + 6 000 = 14 000 ; 320 points sur le T-shirt Ouaga Vibes ; payée 10 000.
select throws_ok($$select public.admin_create_order('{"user_id":"00000000-0000-0000-0000-0000000000c1"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]},
    {"product_id":"20000000-0000-0000-0000-000000000002","lines":[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]}]',
  'pickup', p_channel => 'phone', p_payment => '{"amount":14000,"method":"cash"}',
  p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":320}')$$, '22023',
  'Le montant déjà payé dépasse le total après les points (10800 FCFA).', 'payé au-delà du total refusé');
select is((public.admin_create_order('{"user_id":"00000000-0000-0000-0000-0000000000c1"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]},
    {"product_id":"20000000-0000-0000-0000-000000000002","lines":[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]}]',
  'pickup', p_channel => 'phone', p_confirm => true, p_payment => '{"amount":5000,"method":"cash"}',
  p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":320}') ->> 'total_fcfa')::int, 10800,
  'commande saisie : 14 000 − 3 200 = 10 800');
reset role;
create temp table o as select id from public.orders where loyalty_points_used = 320;
grant select on o to authenticated;
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 280, 'solde : 600 − 320');
select is((select created_by from public.loyalty_ledger where kind = 'used'), '00000000-0000-0000-0000-0000000000b1'::uuid,
  'mouvement noté au nom du vendeur');
select is((select loyalty_reward ->> 'points' from public.orders where id = (select id from o)), '320', 'récompense gardée sur la commande');
set local role authenticated;
select is(public.admin_get_order((select id from o)) -> 'loyalty_units' ->> '30000000-0000-0000-0000-000000000002', '6000',
  'fiche commande : prix d''une unité pour le bloc points');
reset role;

-- Modification : moins de points, puis sans points, puis de nouveau.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select is((public.admin_update_order((select id from o), p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":200}')
           ->> 'total_fcfa')::int, 12000, 'modification : 200 points → 12 000');
reset role;
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 400, '120 points rendus');
select ok((select comment from public.order_events where order_id = (select id from o) order by id desc limit 1) like 'Commande modifiée (points)%',
  'étape du suivi « Commande modifiée (points) »');
set local role authenticated;
select throws_ok($$select public.admin_update_order((select id from o), p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":200}')$$,
  '22023', 'Aucun changement à enregistrer.', 'même récompense : rien à enregistrer');
select is((public.admin_update_order((select id from o), p_loyalty => '{"remove":true}') ->> 'total_fcfa')::int, 14000, 'points retirés');
reset role;
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 600, 'tous les points rendus');
set local role authenticated;
select throws_ok($$select public.admin_update_order((select id from o), p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":700}')$$,
  '22023', 'Au plus 600 points sur « T-shirt Ouaga Vibes ».', 'plafond de l''article');
select lives_ok($$select public.admin_update_order((select id from o), p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":500}')$$,
  '500 points');

-- Modification des articles : remise de la boutique gardée à part ; article réduit retiré → points rendus.
select is((public.admin_update_order((select id from o), p_discount => 1000, p_reason => 'Geste') ->> 'total_fcfa')::int, 8000,
  'remise de la boutique + points : 14 000 − 1 000 − 5 000');
select is((select discount_fcfa || '/' || loyalty_discount_fcfa from public.orders where id = (select id from o)), '6000/5000',
  'remise totale = boutique + points');
select is((public.admin_update_order((select id from o),
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]}]')
  ->> 'total_fcfa')::int, 7000, 'article réduit retiré : 8 000 − 1 000, points rendus');
reset role;
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 600, 'solde rétabli');

-- Statistiques.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((public.admin_loyalty_stats() -> 'current' ->> 'orders')::int, 1, 'statistiques : commandes de la période');
select is((public.admin_loyalty_stats() ->> 'held')::int, 600, 'statistiques : solde en circulation');

select * from finish();
rollback;
