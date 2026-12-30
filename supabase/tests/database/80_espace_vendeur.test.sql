-- Lot V1-C : conditions des vendeurs, options de la place de marché, taux visible par le vendeur, lecture par l'application.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c4', 'client@test.bf', now());
create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;

select is((select city from public.shops where is_platform), 'Ouagadougou', 'BurkiBuy est à Ouagadougou');

-- Textes.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select title from public.legal_documents where id = 'vendeurs'), 'Conditions des vendeurs', 'conditions des vendeurs publiques');
select ok(not (select requires_acceptance from public.legal_documents where id = 'vendeurs'), 'les clients n''ont pas à les accepter');
select ok((select body !~ 'seul vendeur' and body ~ 'place de marché' from public.legal_documents where id = 'cgu'), 'CGU : plusieurs vendeurs');
select is((select value #>> '{}' from public.app_settings where key = 'legal.terms_version'), '2026-12-30', 'nouvelle version des CGU à accepter');
select throws_ok($$select public.marketplace_info()$$, '42501', null, 'options : connexion demandée');
reset role;

-- Options et commission.
set local role authenticated;
select pg_temp.as_user('c4');
select is(public.marketplace_info(), '{"open_enabled": true, "badge_enabled": true, "pickup_enabled": true, "reports_enabled": true, "payout_min_fcfa": 5000, "payout_delay_hours": 24, "max_photos": 10, "brand_proposals": true, "review_replies": true, "commission_rate": 5.00, "category_rates": []}'::jsonb,
  'options lues, commission pas encore réglée');
select is(public.my_shop(), null, 'pas de boutique');
select pg_temp.as_user('c1');
select lives_ok($$select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true, 'Belleville', 'Robes', true)$$, 'boutique ouverte');
select ok(public.my_shop() ->> 'commission_rate' = '5.00', 'taux général de départ');
reset role;
update private.marketplace set commission_rate = 8;
set local role authenticated;
select is(public.my_shop() ->> 'commission_rate', '8.00', 'taux général visible par le vendeur');
reset role;
update public.shop_private set commission_rate = 5.5 where shop_id = (select id from public.shops where name = 'Awa Mode');
set local role authenticated;
select is(public.my_shop() ->> 'commission_rate', '5.50', 'taux propre visible par le vendeur');

-- Un article publié se lit avec sa boutique (requête du catalogue de l'application).
select lives_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'shop_id', public.my_shop() ->> 'id', 'name', 'Robe brodée', 'price_fcfa', 18000))$$,
  'article créé en brouillon');
select lives_ok($$select public.save_shop_product((select id from public.products where name = 'Robe brodée'), '{"status": "published"}')$$, 'article publié');
reset role;
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select s.name || '/' || s.city from public.products p join public.shops s on s.id = p.shop_id where p.name = 'Robe brodée'),
  'Awa Mode/Bobo-Dioulasso', 'visiteur : article et boutique lus ensemble');
select throws_ok($$select commission_rate from public.shop_private$$, '42501', null, 'visiteur : commission non lisible');
select * from finish();
rollback;
