-- Textes juridiques du 16/12/2026 : identité de FasoSoft complétée (RCCM, IFU, siège, adresse), politique de
-- retour arrêtée, délais de livraison, paiement à l'avance par capture, notifications push, durées de
-- conservation. Nouvelle version : chaque utilisateur l'accepte à sa prochaine ouverture de l'application.
update public.app_settings set value = '"2026-12-16"'::jsonb where key = 'legal.terms_version';
