-- Lot P2-D (D104) : textes juridiques modifiables, versions, correction mineure, nouvelle acceptation.
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf', '{"role":"super_admin"}'),
  ('00000000-0000-0000-0000-0000000000a2', 'gerante@test.bf', '{}'),
  ('00000000-0000-0000-0000-0000000000a3', 'cliente@test.bf', '{"terms_version":"2026-12-17"}');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a2', id from public.roles where code = 'manager';

-- Données de départ.
select is((select count(*)::int from public.legal_documents), 4, 'Quatre textes publiés');
select is((select version from public.legal_documents where id = 'confidentialite'), '2027-01-02.2',
  'Politique de confidentialité : version du 31/12/2026 (sexe facultatif, B103)');
select is((select array_agg(version order by published_at) from public.legal_versions where document_id = 'confidentialite'),
  array['2026-12-16', '2026-12-17', '2026-12-17', '2026-12-25', '2026-12-25.2', '2026-12-30', '2026-12-31', '2026-12-31.1', '2027-01-02', '2027-01-02.1', '2027-01-02.2'],
  'Historique : 16/12, 17/12, sa correction mineure du 19/12 (photos dans les avis, R2), puis 25/12 (B26, B30) , 30/12 (B95) et 31/12 (B103)');
select is((select value #>> '{}' from public.app_settings where key = 'legal.terms_version'), '2026-12-30',
  'Version à accepter : 2026-12-30');
select ok((select body like '%Responsable du traitement%' and body not like '# %' from public.legal_documents
           where id = 'confidentialite'), 'Texte repris de docs/legal, sans le titre');

-- Visiteur : texte publié lisible, historique et brouillons fermés.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select count(*)::int from public.legal_documents), 4, 'Visiteur : textes publiés lisibles');
select throws_ok($$select public.admin_legal_list()$$, '42501', null, 'Visiteur : console fermée');
reset role;

-- Gérante (sans « Paramètres ») : refusée.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}';
select throws_ok($$select public.admin_legal_save_draft('cgu', 'Conditions', 'x')$$, '42501',
  'Permission « Paramètres » requise.', 'Gérante : brouillon refusé');
select is((select count(*)::int from public.legal_versions), 0, 'Gérante : historique invisible');

-- Administrateur.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(jsonb_array_length(public.admin_legal_list()), 4, 'Admin : liste des quatre textes');
select throws_ok($$select public.admin_legal_publish('cgu')$$, '22023', 'Aucun changement à publier.',
  'Rien à publier sans brouillon');
select throws_ok($$select public.admin_legal_save_draft('cgu', 'C', 'x')$$, '22023', 'Titre : 3 à 120 caractères.',
  'Titre trop court refusé');
select isnt(public.admin_legal_save_draft('cgu', 'Conditions générales', 'Nouveau texte **gras**.'), null,
  'Brouillon enregistré');
select is((public.admin_legal_get('cgu') -> 'draft' ->> 'body'), 'Nouveau texte **gras**.', 'Brouillon relu');
select is((select body from public.legal_documents where id = 'cgu') <> 'Nouveau texte **gras**.', true,
  'Le brouillon ne change pas le texte publié');

-- Correction mineure : même version, pas de nouvelle acceptation.
select is(public.admin_legal_publish('cgu', true, 'Faute de frappe') ->> 'version', '2026-12-30',
  'Correction mineure : version inchangée');
select is((select value #>> '{}' from public.app_settings where key = 'legal.terms_version'), '2026-12-30',
  'Correction mineure : aucune nouvelle acceptation');
select ok(not exists (select 1 from public.legal_drafts where document_id = 'cgu'), 'Brouillon effacé après publication');

-- Nouvelle version : datée, unique, nouvelle acceptation.
select public.admin_legal_save_draft('cgu', 'Conditions générales', 'Deuxième texte.');
select is(public.admin_legal_publish('cgu', false) ->> 'version',
  (select case when d = '2026-12-25' then d || '.4' when d = '2027-01-02' then d || '.3' when d in ('2026-12-16', '2026-12-17', '2026-12-26', '2026-12-29', '2026-12-30', '2026-12-31') then d || '.2' else d end
   from to_char(now() at time zone 'Africa/Ouagadougou', 'YYYY-MM-DD') d),
  'Nouvelle version datée du jour, suffixe .2 si la date est déjà prise');
select is((select value #>> '{}' from public.app_settings where key = 'legal.terms_version'),
  (select version from public.legal_documents where id = 'cgu'), 'Nouvelle version : à accepter de nouveau');
select is(jsonb_array_length(public.admin_legal_get('cgu') -> 'versions'), 11,
  'Historique : départ, correction mineure R2 (photos dans les avis), B26, place de marché, B30, B59, B86, B94, market place, correction, version');

-- Suppression de compte : nouvelle version sans nouvelle acceptation.
select public.admin_legal_save_draft('suppression-compte', 'Supprimer votre compte', 'Texte.');
select is(public.admin_legal_publish('suppression-compte') ->> 'acceptance', 'false',
  'Suppression de compte : pas de nouvelle acceptation');
reset role;

select is((select count(*)::int from private.audit_logs where entity = 'public.legal_documents'), 3,
  'Chaque publication va au journal');
select is((select after ->> 'publication' from private.audit_logs where entity = 'public.legal_documents'
           order by created_at, id limit 1), 'Correction mineure', 'Journal : type de publication');

select * from finish();
rollback;
