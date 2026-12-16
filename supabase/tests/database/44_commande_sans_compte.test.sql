-- Commander sans compte : invité (session anonyme), fonctions réservées, retrouver une commande, reprise.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-0000000005e1', null, true),               -- invité qui commande
  ('00000000-0000-0000-0000-0000000005e2', null, true),               -- autre téléphone, invité
  ('00000000-0000-0000-0000-0000000005e3', null, true),               -- invité sans commande
  ('00000000-0000-0000-0000-0000000005c1', 'compte5@test.bf', false), -- compte
  ('00000000-0000-0000-0000-0000000005a1', 'admin5@test.bf', false);
insert into public.user_roles (user_id, role_id)
  select '00000000-0000-0000-0000-0000000005a1', id from public.roles where code = 'super_admin';
insert into public.products (id, slug, name, status) values
  ('50000000-0000-0000-0000-000000000001', 'tee-5', 'Tee 5', 'published');
insert into public.orders (id, number, owner_id, fulfillment, contact_phone, items_total_fcfa, total_fcfa, rule_set_id, idempotency_key)
select x.id, x.number, x.owner, 'pickup', x.phone, 5000, 5000, (select id from public.pricing_rule_sets order by version_no limit 1), gen_random_uuid()
from (values
  ('50000000-0000-0000-0000-0000000000a1'::uuid, 'GST-000001', '00000000-0000-0000-0000-0000000005e1'::uuid, '+22670123456'),
  ('50000000-0000-0000-0000-0000000000a2'::uuid, 'GST-000002', '00000000-0000-0000-0000-0000000005c1'::uuid, '+22670999999')
) as x(id, number, owner, phone);

-- Invité : fonctions réservées aux comptes.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000005e1","role":"authenticated","is_anonymous":true}';
select ok(private.is_guest(), 'invité reconnu');
select throws_ok($$insert into public.favorites (user_id, product_id) values ('00000000-0000-0000-0000-0000000005e1', '50000000-0000-0000-0000-000000000001')$$,
  '42501', 'Créez un compte pour garder vos favoris.', 'favoris réservés aux comptes');
select throws_ok($$insert into public.product_alerts (user_id, product_id, kind) values ('00000000-0000-0000-0000-0000000005e1', '50000000-0000-0000-0000-000000000001', 'back_in_stock')$$,
  '42501', null, 'alertes réservées aux comptes');
select is(jsonb_array_length(public.my_orders()), 1, 'invité : ses commandes');
create temp table h on commit drop as select public.guest_handoff() as token;
grant select on h to authenticated;
select ok(length((select token from h)) >= 32, 'jeton de reprise créé');

-- Autre téléphone (invité) : retrouver la commande avec numéro + WhatsApp.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000005e2","role":"authenticated","is_anonymous":true}';
select is(public.find_guest_order('GST-000001', '70 00 00 00') ->> 'error', 'not_found', 'mauvais WhatsApp : refus');
select is(public.find_guest_order('gst-000001', '+226 70 12 34 56') ->> 'order_id', '50000000-0000-0000-0000-0000000000a1',
  'numéro + WhatsApp (format libre) : commande retrouvée');
select is(jsonb_array_length(public.my_orders()), 1, 'la commande a rejoint ce téléphone');
select is(public.find_guest_order('GST-000002', '70999999') ->> 'error', 'account',
  'commande d''un compte : non transférée');
select public.find_guest_order('X', '1');
select public.find_guest_order('Y', '2');
select throws_ok($$select public.find_guest_order('GST-000001', '70123456')$$, '22023',
  'Trop d''essais. Réessayez dans une heure ou écrivez-nous sur WhatsApp.', 'au-delà de 5 essais par heure : refus');

-- Compte : reprise après connexion avec le jeton de l'invité (premier téléphone, désormais sans commande).
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000005c1","role":"authenticated"}';
select ok(not private.is_guest(), 'compte : pas invité');
select is(public.claim_guest((select token from h)), 0, 'reprise : plus aucune commande chez cet invité');
select is(public.claim_guest((select token from h)), 0, 'jeton à usage unique');
select throws_ok($$select public.guest_handoff()$$, '42501', null, 'jeton réservé aux invités');

-- Console : invités sans commande non listés, invités ayant commandé listés.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000005a1","role":"authenticated"}';
select is((select count(*)::int from public.admin_list_users(p_search => null, p_limit => 100)
           where user_id = '00000000-0000-0000-0000-0000000005e3'), 0, 'console : invité sans commande masqué');
select ok(exists (select 1 from jsonb_array_elements(public.admin_list_customers(null, 'recent', 100, 0) -> 'items') i
                  where i ->> 'id' = '00000000-0000-0000-0000-0000000005e2' and (i ->> 'is_guest')::boolean),
  'console : invité ayant commandé listé comme invité');

select * from finish();
rollback;
