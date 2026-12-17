-- Lot C4 : espèces détenues par chaque membre de l'équipe et remises à la boutique.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'gerant@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf'), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
update public.profiles set first_name = 'Issa', last_name = 'Kaboré' where id = '00000000-0000-0000-0000-0000000000b1';
update public.profiles set whatsapp_e164 = '+22670000001', last_name = 'Ouédraogo' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

-- Le vendeur encaisse 10 000 en espèces et 5 000 en Orange Money.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select public.admin_create_order('{"user_id":"00000000-0000-0000-0000-0000000000c1"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]}]',
  'pickup', p_confirm => true, p_payment => '{"amount":10000,"method":"cash"}');
select public.admin_create_order('{"user_id":"00000000-0000-0000-0000-0000000000c1"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]}]',
  'pickup', p_confirm => true, p_payment => '{"amount":5000,"method":"orange_money"}');

-- Le vendeur voit son propre solde, sans pouvoir enregistrer de remise.
select is((public.cash_overview() -> 'people' -> 0 ->> 'held_fcfa')::int, 10000, 'vendeur : 10 000 en main (espèces seulement)');
select is((public.cash_overview() ->> 'can_manage')::boolean, false, 'vendeur : pas de gestion');
select throws_ok($$select public.record_cash_handover('00000000-0000-0000-0000-0000000000b1', 1000)$$, '42501',
  'Permission insuffisante.', 'vendeur : remise refusée');

-- Le gérant enregistre une remise partielle.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.record_cash_handover('00000000-0000-0000-0000-0000000000b1', 12000)$$, '22023',
  U&'Montant supérieur aux espèces détenues (10\202F000 FCFA).', 'pas plus que le détenu');
select is((public.record_cash_handover('00000000-0000-0000-0000-0000000000b1', 8000, 'Fin de journée') ->> 'held_fcfa')::int,
  2000, 'reste 2 000');
create temp table v on commit drop as
  select e from jsonb_array_elements(public.cash_overview() -> 'people') e
  where e ->> 'user_id' = '00000000-0000-0000-0000-0000000000b1';
select is((select (e ->> 'day_cash_fcfa')::int || '/' || (e ->> 'day_mobile_fcfa')::int || '/' || (e ->> 'day_handed_fcfa')::int
           from v), '10000/5000/8000', 'clôture du jour : espèces, mobile, remis');
select is((select e ->> 'name' from v), 'Kaboré Issa', 'nom du vendeur');
select is((public.cash_overview() -> 'handovers' -> 0 ->> 'note'), 'Fin de journée', 'remise listée');

-- Annulation : motif obligatoire, le solde revient.
select throws_ok($$select public.void_cash_handover((select id from public.cash_handovers limit 1), '')$$, '22023',
  'Indiquez le motif de l''annulation.', 'motif obligatoire');
select lives_ok($$select public.void_cash_handover((select id from public.cash_handovers limit 1), 'Erreur de saisie')$$,
  'remise annulée');
reset role;
select is(private.cash_held('00000000-0000-0000-0000-0000000000b1'), 10000, 'solde rétabli');

select * from finish();
rollback;
