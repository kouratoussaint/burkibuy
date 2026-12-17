-- Lot C7 : journal des opérations (audit.read), filtres et champs changés.
begin;
create extension if not exists pgtap with schema extensions;
select plan(8);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'gerant@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
update public.profiles set last_name = 'Zongo', first_name = 'Awa' where id = '00000000-0000-0000-0000-0000000000a1';

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'draft', 5000);
update public.products set price_fcfa = 5500, name = 'T-shirt coton' where id = '20000000-0000-0000-0000-000000000001';

create temp table j on commit drop as select public.admin_audit_log('public.products') as v;
select is((select jsonb_array_length(v -> 'items') from j), 2, 'deux opérations sur les articles');
select is((select v -> 'items' -> 0 ->> 'action' from j), 'update', 'la plus récente d''abord');
select is((select v -> 'items' -> 0 -> 'changes' -> 'price_fcfa' from j), '[5000, 5500]'::jsonb, 'prix : avant, après');
select ok(not ((select v -> 'items' -> 0 -> 'changes' from j) ? 'updated_at'), 'updated_at ignoré');
select is((select v -> 'items' -> 0 ->> 'actor' from j), 'Zongo Awa', 'auteur');
select is((select v -> 'items' -> 0 ->> 'entity_label' from j), 'Articles', 'domaine en français');
select is((select jsonb_array_length(public.admin_audit_log('public.products', p_limit => 1) -> 'items')), 1,
  'pagination');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.admin_audit_log()$$, '42501', 'Permission insuffisante.', 'vendeur : refusé');

select * from finish();
rollback;
