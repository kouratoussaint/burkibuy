-- Variantes de taille en une fois ; codes de paiement mobile.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 't-shirt-bobo', 'T-shirt Bobo', 'draft', 5000);
insert into public.product_variants (product_id, sku, size) values ('20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.create_size_variants('20000000-0000-0000-0000-000000000001', array['S'])$$, '42501', NULL, 'Client refusé');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(public.create_size_variants('20000000-0000-0000-0000-000000000001', array['S','M','L','XL','XXL','XXXL','XXXXL']), 6,
  'S à XXXXL : 6 créées, M déjà présente');
select is((select string_agg(size, ',' order by position) from public.product_variants), 'M,S,L,XL,XXL,XXXL,XXXXL', 'Ordre des tailles');
select is((select sku from public.product_variants where size = 'XXXXL'), 'TSHIRTBOBO-XXXXL', 'Référence générée');
reset role;
select is((select value -> 'orange_money' ->> 'ussd' from public.app_settings where key = 'payments.mobile_money'),
  '*144*2*1*{numero}*{montant}#', 'Code Orange Money');
select * from finish();
rollback;
