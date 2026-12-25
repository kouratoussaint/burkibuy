-- B26 : coordonnées de BurkiBuy, plus aucune coordonnée de FasoSoft dans les données publiques.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, private;
select plan(9);

select is((select value ->> 'city' from public.app_settings where key = 'shop.identity'), 'Ouagadougou', 'ville');
select is((select value ->> 'phone' from public.app_settings where key = 'shop.identity'), '+226 65 25 82 01', 'téléphone');
select is((select value ->> 'email' from public.app_settings where key = 'shop.identity'), 'contact@burkibuy.com', 'e-mail');
select is((select value #>> '{}' from public.app_settings where key = 'support.whatsapp_e164'), '+22665258201', 'WhatsApp');
select is((select string_agg(distinct m[1], ',') from public.legal_documents, regexp_matches(body, '([^.\n]*FasoSoft[^.\n]*)', 'gi') m),
  ' Elles ont été développées par FasoSoft', 'textes juridiques : FasoSoft seulement comme développeur');
select is((select count(*)::integer from public.legal_documents
           where body ~ 'BFBBD2018A1313|00110118X|1462|67 40 20 44|fasosoft\.com'), 0, 'aucune coordonnée de FasoSoft');
select is((select value #>> '{}' from public.app_settings where key = 'legal.terms_version'), '2026-12-25.2', 'nouvelle version à accepter');
select is(private.shop_identity() ->> 'whatsapp', null, 'reçu : même numéro non répété');
update public.app_settings set value = '"+22670000009"' where key = 'support.whatsapp_e164';
select is(private.shop_identity() ->> 'whatsapp', '+22670000009', 'reçu : autre numéro WhatsApp affiché');
select * from finish();
rollback;
