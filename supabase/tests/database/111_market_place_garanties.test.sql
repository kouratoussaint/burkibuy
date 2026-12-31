-- « Market place », textes de la fiche article et espèces à la livraison (31/12/2026).
begin;
select plan(5);
select is((select value -> 0 ->> 'title' from public.app_settings where key = 'product.reassurance'), 'Paiement rapide et sécurisé par mobile money', 'texte du paiement');
select is(public.site_menu() -> 'settings' -> 'product.reassurance' -> 2 ->> 'title', 'Votre achat est protégé', 'textes lus par le site');
select ok((select body !~ 'place de marché' and body ~ 'market place' and body ~ '« Retour/réclamation »' from public.legal_documents where id = 'cgu'), 'CGU : nouveaux termes');
select is((select value #>> '{}' from public.app_settings where key = 'legal.terms_version'), '2026-12-30', 'aucune nouvelle acceptation');
select ok(pg_get_functiondef('public.site_product(text, text)'::regprocedure) ~ '''cod'', z.cod_enabled', 'le site sait si la boutique accepte les espèces');
select * from finish();
rollback;
