-- B30 : commission, délais, paiement mobile et nom légal de départ.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, private;
select plan(14);

select is((select commission_rate from private.marketplace), 5.00, 'commission générale : 5 %');
select is(private.delivery_lead_hours('ouagadougou'), 6, 'Ouagadougou : 6 h');
select is(private.delivery_lead_hours('Bobo-Dioulasso'), 24, 'autre ville : 24 h');
select ok((select value::text ~ 'Livré en 6 à 24 h' from public.app_settings where key = 'home.guarantees'), 'accueil : délai à jour');
select ok((select value::text ~ '6 heures à Ouagadougou et 24 heures' from public.app_settings where key = 'help.faq'), 'aide : délai à jour');
select is((select value -> 'orange_money' from public.app_settings where key = 'payments.mobile_money'),
  '{"enabled": true, "number": "+22665258201", "holder": "BurkiBuy", "ussd": "*144*2*1*{numero}*{montant}#"}'::jsonb, 'Orange Money');
select is((select value -> 'moov_money' from public.app_settings where key = 'payments.mobile_money'),
  '{"enabled": true, "number": "+22653826161", "holder": "BurkiBuy", "ussd": "*555*2*1*{numero}*{montant}#"}'::jsonb, 'Moov Money');
select is((select count(*)::integer from public.legal_documents where body ~ 'Nom légal : BURKIBUY'), 2, 'nom légal : CGU et confidentialité');
select ok((select body ~ '6 heures quand la boutique et vous êtes à Ouagadougou, 24 heures dans les autres cas' and body !~ '48 heures dans les autres'
           from public.legal_documents where id = 'cgu'), 'CGU : délais à jour');
select ok((select body ~ 'Aucune garantie en cas de paiement en dehors de BurkiBuy' and body ~ 'de beauté ouverts et denrées alimentaires'
           and body !~ 'à compléter' from public.legal_documents where id = 'cgu'), 'CGU (B86) : paiement hors BurkiBuy sans garantie, exclusions');
select is((select count(*)::integer from public.app_settings where is_public and value::text ~ 'KOURA|67402044|71222228'), 0,
  'plus aucun ancien numéro ni titulaire');
select is((select array_agg(version order by id) from public.legal_documents where id in ('cgu', 'confidentialite')),
  array['2026-12-29', '2026-12-25.2'], 'versions des textes');
select is((select value #>> '{}' from public.app_settings where key = 'legal.terms_version'), '2026-12-29', 'version à accepter');
select ok((select body ~ 'le transport de l''article rendu est à votre charge' and body !~ 'frais de retour et de nouvel envoi'
           from public.legal_documents where id = 'cgu'), 'CGU : transport de l''article rendu');
select * from finish();
rollback;
