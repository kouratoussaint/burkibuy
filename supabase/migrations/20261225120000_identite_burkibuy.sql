-- Identité de BurkiBuy (demande du 25/12/2026 à 09:59, décision B26) : les coordonnées de FasoSoft ne paraissent plus,
-- sauf la mention « développé par FasoSoft ».
--   Ouagadougou, +226 65 25 82 01, contact@burkibuy.com. Tout reste réglable dans Paramètres › Identité ; une valeur
--   déjà changée dans la console est gardée.

update public.app_settings set value = value || jsonb_strip_nulls(jsonb_build_object(
    'city',  case when nullif(btrim(value ->> 'city'), '')  is null then 'Ouagadougou' end,
    'phone', case when nullif(btrim(value ->> 'phone'), '') is null then '+226 65 25 82 01' end,
    'email', case when nullif(btrim(value ->> 'email'), '') is null then 'contact@burkibuy.com' end))
where key = 'shop.identity';
update public.app_settings set value = '"+22665258201"'
where key = 'support.whatsapp_e164' and value = '"+22667402044"';

-- En-tête des reçus : e-mail ajouté ; le WhatsApp n'est pas répété quand c'est le même numéro que le téléphone.
create or replace function private.shop_identity()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with i as (select coalesce((select value from public.app_settings where key = 'shop.identity'), '{}'::jsonb) as v,
                    (select nullif(value #>> '{}', '') from public.app_settings where key = 'support.whatsapp_e164') as wa)
  select jsonb_strip_nulls(jsonb_build_object(
    'name', coalesce(nullif(btrim(v ->> 'name'), ''), 'BurkiBuy'),
    'address', nullif(btrim(v ->> 'address'), ''),
    'city', nullif(btrim(v ->> 'city'), ''),
    'phone', nullif(btrim(v ->> 'phone'), ''),
    'email', nullif(btrim(v ->> 'email'), ''),
    'rccm', nullif(btrim(v ->> 'rccm'), ''),
    'ifu', nullif(btrim(v ->> 'ifu'), ''),
    'footer', nullif(btrim(v ->> 'receipt_footer'), ''),
    'whatsapp', case when coalesce((v ->> 'show_whatsapp')::boolean, true)
                      and right(regexp_replace(coalesce(wa, ''), '\D', '', 'g'), 8)
                          is distinct from right(regexp_replace(coalesce(v ->> 'phone', ''), '\D', '', 'g'), 8)
                     then wa end))
  from i;
$$;

-- Textes juridiques : nouvelle version datée du 25/12/2026, les corrections faites dans la console sont gardées.
with maj as (
  update public.legal_documents set version = '2026-12-25', published_at = now(), body = replace(replace(replace(replace(replace(replace(body,
    $t$- RCCM : BFBBD2018A1313 · IFU : 00110118X
- Siège : Belle-ville, Bobo-Dioulasso, Burkina Faso
- Adresse postale : 01 BP 1462 Bobo-Dioulasso 01
- E-mail : contact@fasosoft.com
- Téléphone et WhatsApp : +226 67 40 20 44
- Site web : www.fasosoft.com
$t$,
    $t$- Adresse : Ouagadougou, Burkina Faso
- E-mail : contact@burkibuy.com
- Téléphone et WhatsApp : +226 65 25 82 01
- Site web : burkibuy.com
$t$),
    $t$L'application et la boutique BurkiBuy sont éditées et exploitées par FasoSoft.$t$,
    $t$L'application et la boutique BurkiBuy sont éditées et exploitées par BurkiBuy. Elles ont été développées par FasoSoft.$t$),
    $t$Dans ces conditions, « nous », « la boutique » ou « BurkiBuy » désignent FasoSoft ;$t$,
    $t$Dans ces conditions, « nous » ou « la boutique » désignent BurkiBuy ;$t$),
    $t$FasoSoft, qui édite et exploite BurkiBuy :$t$,
    $t$BurkiBuy, qui édite et exploite l'application :$t$),
    $t$contact@fasosoft.com$t$,
    $t$contact@burkibuy.com$t$),
    $t$+226 67 40 20 44$t$,
    $t$+226 65 25 82 01$t$)
  where body ~* 'fasosoft'
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Coordonnées de BurkiBuy à la place de celles de FasoSoft' from maj;
update public.app_settings set value = '"2026-12-25"'
where key = 'legal.terms_version'
  and exists (select 1 from public.legal_documents where requires_acceptance and version = '2026-12-25');
