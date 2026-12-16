-- Console v3 : liste illustrée des commandes et en-tête du menu « Plus ».
begin;
select plan(7);

select has_function('public', 'console_header', array[]::text[], 'console_header existe');

-- Anonyme : refusé.
set local role anon;
select throws_ok($$select public.console_header()$$, '42501', null, 'anon : en-tête refusé');
reset role;

-- Client sans rôle : refusé.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000c301', 'v3client@test.bf');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000c301","role":"authenticated"}', true);
select throws_ok($$select public.console_header()$$, '42501', null, 'client sans rôle : en-tête refusé');
reset role;

-- Administrateur : nom de rôle actif et nouvelles colonnes de la liste.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000c302', 'v3admin@test.bf');
insert into public.user_roles (user_id, role_id)
  select '00000000-0000-0000-0000-00000000c302', id from public.roles where code = 'super_admin';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000c302","role":"authenticated"}', true);
select is(public.console_header() -> 'roles', '["Administrateur"]'::jsonb, 'administrateur : nom du rôle');
select ok(
  coalesce((select bool_and(i ? 'thumbs' and i ? 'paid_fcfa' and i ? 'pay_method' and i ? 'city' and i ? 'proof_pending')
            from jsonb_array_elements(public.admin_list_orders(null, null, 5, 0) -> 'items') i), true),
  'liste : vignettes, payé, mode de paiement, ville');
select ok(public.customer_kpis() ?& array['total', 'new_7d', 'loyal'], 'clients : chiffres clés');
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000c301","role":"authenticated"}', true);
select throws_ok($$select public.customer_kpis()$$, '42501', null, 'client : chiffres clés refusés');
reset role;

select * from finish();
rollback;
