-- FI : points gagnés à la commande terminée et payée, utilisés à la validation, rendus, retirés, ajustés, expirés.
begin;
create extension if not exists pgtap with schema extensions;
select plan(35);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';
update public.app_settings set value = '["patron@fasosoft.com"]' where key = 'admin_email.recipients';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'gerant@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf'), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into auth.users (id, is_anonymous) values ('00000000-0000-0000-0000-0000000000d1', true);
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
update public.profiles set whatsapp_e164 = '+22670000001', last_name = 'Ouédraogo', first_name = 'Awa'
where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set whatsapp_e164 = '+22670000009' where id = '00000000-0000-0000-0000-0000000000d1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt Burkina Fière', 'published', 4000),
  ('20000000-0000-0000-0000-000000000002', 'vibes', 'T-shirt Ouaga Vibes', 'published', 6000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'BF-M', 'M', 'Noir'),
  ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 'OV-L', 'L', 'Blanc');

-- Calcul des points (réglages par défaut : 1 point / 1 000 FCFA, 5 points par commande, pas de bonus).
select is(private.loyalty_points_for(27500, 5) ->> 'total', '32', '27 500 FCFA : 27 + 5 = 32 points');
select is(private.loyalty_points_for(27500, 5, private.loyalty_cfg() || '{"bonus_points":50}') ->> 'total', '82',
  'avec un bonus de 50 à la 5e commande : 82');

-- Réglages contrôlés.
select throws_ok($$update public.app_settings set value = value || '{"max_pct":150}' where key = 'loyalty.config'$$, '22023',
  'Fidélité : la réduction sur un article va de 1 à 100 %.', 'réduction > 100 % refusée');
select throws_ok($$update public.app_settings set value = value || '{"tiers":[{"points":500,"pct":50},{"points":100,"pct":10}]}'
                   where key = 'loyalty.config'$$, '22023',
  'Fidélité : les paliers vont du plus petit au plus grand nombre de points.', 'paliers en désordre refusés');

-- Commande 1 d'Awa : 2 × 4 000 + 1 × 6 000 = 14 000 FCFA, retrait.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
select public.add_to_cart('20000000-0000-0000-0000-000000000002', '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]');
select public.place_order(gen_random_uuid(), 'pickup');
select is((public.get_order((select id from public.orders where number = 'MM-000001')) ->> 'loyalty_pending')::int, 19,
  'en attente : 14 + 5 = 19 points');
reset role;

-- Retirée mais pas payée : rien ; payée ensuite : points crédités une fois.
update public.orders set status = 'collected' where number = 'MM-000001';
set constraints all immediate;
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 0, 'non payée : pas de points');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select public.record_payment((select id from public.orders where number = 'MM-000001'), 14000, 'cash', gen_random_uuid());
reset role;
set constraints all immediate;
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 19, 'payée : 19 points');
select is((select count(*)::int from public.notifications where user_id = '00000000-0000-0000-0000-0000000000c1'
           and template_code = 'loyalty.earned'), 1, 'client prévenu');
update public.orders set status = 'closed' where number = 'MM-000001';
set constraints all immediate;
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 19, 'pas crédité deux fois');
select ok((select expires_at between now() + interval '11 months' and now() + interval '13 months'
           from public.loyalty_ledger where kind = 'earned'), 'valables 12 mois');

-- Ajustement par l'équipe : permission, motif, journal.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.admin_loyalty_adjust('00000000-0000-0000-0000-0000000000c1', 50, 'Geste')$$, '42501',
  'Permission insuffisante.', 'vendeur : ajustement refusé');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.admin_loyalty_adjust('00000000-0000-0000-0000-0000000000c1', 50, ' ')$$, '22023',
  'Motif obligatoire (3 à 200 caractères).', 'motif obligatoire');
select is((public.admin_loyalty_adjust('00000000-0000-0000-0000-0000000000c1', 581, 'Geste commercial : retard de livraison')
           ->> 'balance')::int, 600, 'ajustement : 600 points');
reset role;
select is((select count(*)::int from private.audit_logs where entity = 'public.loyalty_ledger'), 1, 'ajustement au journal');
set constraints all immediate;
select is((select count(*)::int from private.admin_email_outbox where event = 'loyalty.adjusted'), 1, 'e-mail « Ajustement de points »');

-- Utiliser des points (valeur fixe : 1 point = 10 FCFA, jusqu'à 100 % d'une unité, minimum 50).
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]');
select public.add_to_cart('20000000-0000-0000-0000-000000000002', '[{"variant_id":"30000000-0000-0000-0000-000000000002","quantity":1}]');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup', p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":40}')$$,
  '22023', 'Utilisez au moins 50 points.', 'minimum 50 points');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup', p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000001","points":450}')$$,
  '22023', 'Au plus 400 points sur « T-shirt Burkina Fière ».', 'au plus le prix d''une unité');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup', p_promo_code => 'X',
                   p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":100}')$$,
  '22023', 'Les points ne se cumulent pas avec un code promo : choisissez l''un ou l''autre.', 'pas de cumul avec un code promo');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup', p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":700}')$$,
  '22023', 'Au plus 600 points sur « T-shirt Ouaga Vibes ».', 'plafond de l''article avant le solde');
select is((public.place_order(gen_random_uuid(), 'pickup', p_expected_total_fcfa => 10800,
           p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000002","points":320}') ->> 'total_fcfa')::int, 10800,
  '320 points : 14 000 − 3 200 = 10 800');
select is((public.my_loyalty() ->> 'balance')::int, 280, 'solde : 600 − 320 = 280');
select is((select loyalty_points_used || '/' || loyalty_discount_fcfa || '/' || discount_fcfa
           from public.orders where loyalty_points_used > 0), '320/3200/3200', 'commande : points et remise');
select is((public.get_order((select id from public.orders where loyalty_points_used > 0)) ->> 'loyalty_pending')::int, 15,
  'en attente sur 10 800 : 10 + 5 = 15');
reset role;
set constraints all immediate;
select is((select count(*)::int from private.admin_email_outbox where event = 'loyalty.used'), 1, 'e-mail « Récompense utilisée »');

-- Annulation : points rendus une fois.
update public.orders set status = 'cancelled' where loyalty_points_used > 0;
set constraints all immediate;
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 600, 'annulée : points rendus');

-- Session invitée : pas d'utilisation.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select throws_ok($$select public.place_order(gen_random_uuid(), 'pickup', p_loyalty => '{"variant_id":"30000000-0000-0000-0000-000000000001","points":50}')$$,
  '22023', 'Créez votre compte pour utiliser vos points.', 'invité : créer un compte');
reset role;

-- Retour accepté avec remboursement d'un article : retrait au prorata (6 000 / 14 000 de 19 = 9).
insert into public.return_requests (id, order_id, order_item_id, reason, wish, created_by)
select '60000000-0000-0000-0000-000000000001', o.id, i.id, 'size', 'refund', o.owner_id
from public.orders o join public.order_items i on i.order_id = o.id and i.product_id = '20000000-0000-0000-0000-000000000002'
where o.number = 'MM-000001';
update public.return_requests set status = 'accepted' where id = '60000000-0000-0000-0000-000000000001';
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 591, 'retour : −9 points');

-- Expiration : les points dépensés sont pris sur les plus anciens ; seul le reste d'un crédit expire.
update public.loyalty_ledger set expires_at = now() - interval '1 day' where kind = 'earned';
select is(private.loyalty_expire('00000000-0000-0000-0000-0000000000c1'), 0, 'crédit le plus ancien déjà dépensé : rien n''expire');
update public.loyalty_ledger set expires_at = now() - interval '1 day' where kind = 'refunded';
select is(private.loyalty_expire('00000000-0000-0000-0000-0000000000c1'), 320, 'points rendus arrivés à échéance : 320 expirés');
select is(private.loyalty_balance('00000000-0000-0000-0000-0000000000c1'), 271, 'solde après expiration : 591 − 320');
select is(private.loyalty_expire('00000000-0000-0000-0000-0000000000c1'), 0, 'pas deux fois');

-- Préavis et tâche quotidienne.
update public.loyalty_ledger set expires_at = now() + interval '10 days' where kind = 'adjusted';
select is((public.loyalty_daily() ->> 'notices')::int, 1, 'préavis envoyé');
select is((public.loyalty_daily() ->> 'notices')::int, 0, 'préavis une seule fois');

-- Lecture équipe : fiche client et points en circulation.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((public.admin_loyalty_customer('00000000-0000-0000-0000-0000000000c1') -> 'next_expiry' ->> 'points')::int, 271,
  'fiche client : prochaine expiration');
select is((public.admin_loyalty_overview() ->> 'expiring_soon')::int, 271, 'en circulation : expirent bientôt');

select * from finish();
rollback;
