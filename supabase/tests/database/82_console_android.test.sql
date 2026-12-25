-- Place de marché dans la console Android : recherche par identifiant, signalements traités, durée de lecture.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'), ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select lives_ok($$select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true)$$, 'boutique ouverte');
select throws_ok($$select public.admin_shops()$$, '42501', null, 'vendeur : liste des boutiques fermée');
reset role;
insert into public.shop_reports (shop_id, reporter_id, reason, status, created_at, handled_at)
select id, null, x.reason, x.status, x.at, case when x.status <> 'open' then x.at end
from public.shops, (values ('fraud', 'open', now() - interval '3 days'), ('other', 'open', now() - interval '2 days'),
                           ('offensive', 'dismissed', now() - interval '1 day')) x(reason, status, at)
where name = 'Awa Mode';
create function pg_temp.shop() returns text language sql stable security definer as $$ select id::text from public.shops where name = 'Awa Mode' $$;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(public.admin_shops(pg_temp.shop()) #>> '{items,0,name}', 'Awa Mode', 'boutique retrouvée par son identifiant');
select is(jsonb_array_length(public.admin_shops(pg_temp.shop()) -> 'items'), 1, 'une seule boutique');
select is((select array_agg(e ->> 'reason') from jsonb_array_elements(public.admin_shop_reports()) e), array['fraud', 'other'],
  'à traiter : les plus anciens d''abord');
select is((select array_agg(e ->> 'reason') from jsonb_array_elements(public.admin_shop_reports(false)) e), array['offensive', 'other', 'fraud'],
  'tous : les plus récents d''abord');
select is(public.admin_badge_requests(), '[]'::jsonb, 'aucune demande de badge');
select * from finish();
rollback;
