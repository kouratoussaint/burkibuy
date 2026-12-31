-- Demandes de Toussaint du 31/12/2026 (09:13, validées à 09:21) : textes de la fiche article, « market place »,
-- « Retour/réclamation », espèces annoncées seulement pour les boutiques qui les acceptent.

-- 1. Paiement, retour et protection sous la fiche article (toujours modifiables dans la console).
update public.app_settings set value = '[
  {"title": "Paiement rapide et sécurisé par mobile money", "subtitle": "Payez par Orange Money ou Moov Money en toute sécurité"},
  {"title": "Retour et échange sous {jours_retour} jours accepté", "subtitle": "Si l’article n’a pas été utilisé, ouvert, porté ou consommé"},
  {"title": "Votre achat est protégé", "subtitle": "Si votre article n’est pas conforme à la description, demandez un échange ou un remboursement"}]'::jsonb
where key = 'product.reassurance';

-- 2. CGU : deux termes changés, même version, aucune nouvelle acceptation.
with maj as (
  update public.legal_documents set published_at = now(), published_by = null,
    body = replace(replace(replace(body, 'la place de marché', 'la market place'), 'une place de marché', 'une market place'),
                   '« Retourner un article »', '« Retour/réclamation »')
  where id = 'cgu' and body ~ 'place de marché|« Retourner un article »'
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, minor, note)
select id, version, title, body, true, '« Market place » et « Retour/réclamation »' from maj;

-- 3. Fonctions : nom de la rubrique dans le journal, textes et paiement à la livraison pour le site.
do $$
declare
  f record;
  d text;
begin
  for f in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public', 'private') and p.prokind = 'f' and p.prosrc ~ $q$'Place de marché'$q$ loop
    execute replace(pg_get_functiondef(f.oid), $q$'Place de marché'$q$, $q$'Market place'$q$);
  end loop;
  d := pg_get_functiondef('public.site_menu()'::regprocedure);
  if position($q$'returns.conditions', $q$ in d) = 0 then raise exception 'site_menu : réglage introuvable'; end if;
  execute replace(d, $q$'returns.conditions', $q$, $q$'returns.conditions', 'product.reassurance', $q$);
  d := pg_get_functiondef('public.site_product(text, text)'::regprocedure);
  if position($q$jsonb_build_object('is_platform', z.is_platform)$q$ in d) = 0 then raise exception 'site_product : vendeur introuvable'; end if;
  execute replace(d, $q$jsonb_build_object('is_platform', z.is_platform)$q$, $q$jsonb_build_object('is_platform', z.is_platform, 'cod', z.cod_enabled)$q$);
end $$;
