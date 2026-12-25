-- Réponses du 25/12/2026 à 11:15 (décision B30) : commission, délais, numéros de paiement, nom légal.
-- Tout reste réglable dans la console ; une valeur déjà changée dans la console est gardée.

-- Commission générale : 5 % (Paramètres › Place de marché).
with m as (update private.marketplace set commission_rate = 5 where commission_rate is null returning commission_rate)
insert into private.audit_logs (action, entity, entity_id, after)
select 'commission', 'public.shops', '00000000-0000-4000-8000-000000000001', jsonb_build_object('general_rate', commission_rate) from m;

-- Livraison : 6 h à Ouagadougou, 24 h dans les autres villes (Paramètres › Livraison).
update public.app_settings set value = '{"Ouagadougou": 6}'
where key = 'delivery.lead_hours' and value = '{"Bobo-Dioulasso": 24}';
update public.app_settings set value = '24' where key = 'delivery.default_lead_hours' and value = '48';
update public.app_settings set value = replace(value::text, 'Livré en 24 à 48 h', 'Livré en 6 à 24 h')::jsonb
where key = 'home.guarantees' and strpos(value::text, 'Livré en 24 à 48 h') > 0;
update public.app_settings set value = replace(value::text,
  '24 heures à Bobo-Dioulasso et 48 heures dans les autres villes', '6 heures à Ouagadougou et 24 heures dans les autres villes')::jsonb
where key = 'help.faq' and strpos(value::text, '24 heures à Bobo-Dioulasso et 48 heures dans les autres villes') > 0;

-- Paiement mobile : 65 25 82 01 (Orange Money) et 53 82 61 61 (Moov Money), au nom de BurkiBuy (Paramètres › Paiement).
update public.app_settings set value = jsonb_set(value, '{orange_money}',
  (value -> 'orange_money') || '{"number": "+22665258201", "holder": "BurkiBuy"}')
where key = 'payments.mobile_money' and value #>> '{orange_money,number}' = '+22667402044';
update public.app_settings set value = jsonb_set(value, '{moov_money}',
  (value -> 'moov_money') || '{"number": "+22653826161", "holder": "BurkiBuy"}')
where key = 'payments.mobile_money' and value #>> '{moov_money,number}' = '+22671222228';

-- Textes juridiques : nom légal et délais. RCCM et IFU à ajouter quand ils seront fournis (O9).
with maj as (
  update public.legal_documents set version = '2026-12-25.3', published_at = now(), body = replace(replace(body,
    $t$sont éditées et exploitées par BurkiBuy. Elles ont été développées par FasoSoft.

- Adresse :$t$,
    $t$sont éditées et exploitées par BURKIBUY. Elles ont été développées par FasoSoft.

- Nom légal : BURKIBUY
- Adresse :$t$),
    $t$24 heures à Bobo-Dioulasso, 48 heures dans les autres villes$t$,
    $t$6 heures à Ouagadougou, 24 heures dans les autres villes$t$)
  where id = 'cgu' and version = '2026-12-25.2'
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Nom légal et délais de livraison' from maj;
update public.app_settings set value = '"2026-12-25.3"'
where key = 'legal.terms_version' and exists (select 1 from public.legal_documents where id = 'cgu' and version = '2026-12-25.3');

with maj as (
  update public.legal_documents set version = '2026-12-25.2', published_at = now(), body = replace(body,
    $t$BurkiBuy, qui édite et exploite l'application :

- Adresse :$t$,
    $t$BURKIBUY, qui édite et exploite l'application :

- Nom légal : BURKIBUY
- Adresse :$t$)
  where id = 'confidentialite' and version = '2026-12-25'
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Nom légal' from maj;
