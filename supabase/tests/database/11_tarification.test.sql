-- Lot 6.1 : grilles tarifaires versionnées.
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'caissier@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'cliente@test.bf');
insert into public.user_roles (user_id, role_id)
select u, r.id from (values
  ('00000000-0000-0000-0000-0000000000a1'::uuid, 'manager'),
  ('00000000-0000-0000-0000-0000000000b1'::uuid, 'caissier')
) as x(u, code) join public.roles r on r.code = x.code;

select is((select count(*)::int from public.pricing_rule_sets where is_sample and status = 'draft'), 1,
  'Grille d''essai livrée en brouillon, marquée fictive');

-- Client : rien ---------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select count(*)::int from public.pricing_rule_sets), 0, 'Un client ne lit pas les grilles');
select throws_ok($$select public.create_pricing_draft()$$, '42501', null, 'Un client ne crée pas de grille');
reset role;

-- Caissier : lecture seule -------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select ok((select count(*) from public.pricing_rules) > 0, 'pricing.read : lecture des règles');
select is_empty($$update public.pricing_rule_sets set name = 'x' returning id$$, 'pricing.read : pas de modification');
reset role;

-- Manager : brouillon, règles, publication ---------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$insert into public.pricing_rules (rule_set_id, kind, rate_fcfa_per_cm2)
  select id, 'surface', 2 from public.pricing_rule_sets where version_no = 1$$, '23514', null,
  'Règle incomplète refusée (surface sans mesure)');
select throws_ok($$insert into public.pricing_rules (rule_set_id, kind, amount_fcfa, technique_code)
  select id, 'minimum_charge', 100, 'dtf' from public.pricing_rule_sets where version_no = 1$$, '23514', null,
  'Champ non permis pour ce type de règle refusé');
select lives_ok($$insert into public.pricing_rules (rule_set_id, kind, rate_fcfa_per_cm2, measure, technique_code)
  select id, 'surface', 2, 'design', 'dtf' from public.pricing_rule_sets where version_no = 1$$,
  'Règle de surface DTF sur la boîte englobante (M2 en réglage)');
select throws_ok($$update public.pricing_rule_sets set status = 'active' where version_no = 1$$, '42501', null,
  'Le statut ne change que par publication (colonne non modifiable)');
select lives_ok($$select public.publish_pricing_rule_set(id) from public.pricing_rule_sets where version_no = 1$$,
  'Publication de la grille d''essai');
select is((select status::text from public.pricing_rule_sets where version_no = 1), 'active', 'Grille active');
select throws_ok($$update public.pricing_rules set amount_fcfa = 1 where kind = 'base_price'$$, '22023', null,
  'Grille publiée : règles figées');
select throws_ok($$update public.pricing_rule_sets set name = 'Autre' where version_no = 1$$, '22023', null,
  'Grille publiée : informations figées');

select lives_ok($$select public.create_pricing_draft(null, 'Tarifs 2027')$$, 'Nouvelle version copiée de la grille active');
select is((select count(*)::int from public.pricing_rules r join public.pricing_rule_sets s on s.id = r.rule_set_id
  where s.version_no = 2), (select count(*)::int from public.pricing_rules r join public.pricing_rule_sets s
  on s.id = r.rule_set_id where s.version_no = 1), 'Règles copiées (la copie reste marquée fictive)');
select lives_ok($$update public.pricing_rules set amount_fcfa = 3500
  where kind = 'base_price' and rule_set_id = (select id from public.pricing_rule_sets where version_no = 2)$$,
  'Brouillon modifiable');
select lives_ok($$select public.publish_pricing_rule_set(id) from public.pricing_rule_sets where version_no = 2$$,
  'Publication de la version 2');
select results_eq($$select version_no, status::text from public.pricing_rule_sets order by version_no$$,
  $$values (1, 'retired'), (2, 'active')$$, 'Une seule grille active, la précédente retirée');
reset role;

select * from finish();
rollback;
