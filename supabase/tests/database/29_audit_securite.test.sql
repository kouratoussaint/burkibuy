-- Lot 9.1 : audit de sécurité automatisé de la base (invariants vérifiés à chaque pull request).
--
-- Toute nouvelle exposition (fonction appelable sans compte, table lisible sans compte, bucket public,
-- fonction SECURITY DEFINER sans contrôle de permission) fait échouer ce test : elle doit être revue,
-- puis ajoutée explicitement à la liste correspondante ci-dessous.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

-- 1. RLS partout.
select is((select count(*)::int from pg_tables where schemaname = 'public' and not rowsecurity), 0,
  'RLS activé sur toutes les tables du schéma public');
select is((select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind in ('v', 'm')
             and not coalesce('security_invoker=true' = any (c.reloptions), false)), 0,
  'Aucune vue publique qui contournerait la RLS');

-- 2. Fonctions SECURITY DEFINER : chemin de recherche figé.
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public', 'private') and p.prosecdef
             and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')), 0,
  'Toute fonction SECURITY DEFINER fixe son search_path');

-- 3. Ce qu'un visiteur sans compte (anon) peut appeler ou lire.
select is((select array_agg(p.proname::text order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')),
  array['category_template', 'daily_offer', 'delivery_fee_for', 'design_view', 'email_unsubscribe', 'log_search', 'peek', 'product_available', 'product_low_stock', 'product_questions_list', 'product_rating_summaries', 'product_reviews_list', 'product_sales_counts', 'season_now', 'shop_best_sellers', 'shop_by_slug', 'site_home', 'site_menu', 'site_product', 'site_products', 'site_search', 'site_shop', 'site_shops', 'trending_searches', 'visit_shop_link'],
  'Visiteur : seules les fonctions publiques de la boutique (notes, avis, ventes, frais de livraison d''une ville, meilleures ventes, pages du site des clients) et le lien de désabonnement (jeton aléatoire, D96)');
select is((select array_agg(p.proname::text order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.prorettype <> 'trigger'::regtype
             and has_function_privilege('anon', p.oid, 'execute')),
  array['avatar_is_public', 'creation_withdrawn', 'product_is_public', 'review_photo_is_public', 'template_is_public', 'valid_model_credit', 'valid_model_layout'],
  'Visiteur : fonctions internes limitées à celles des règles de lecture du catalogue et des photos d''avis en ligne (R2)');
select is((select array_agg(distinct schemaname || '.' || tablename order by schemaname || '.' || tablename)
           from pg_policies where cmd in ('SELECT', 'ALL') and roles && array['anon', 'public']::name[]
             -- pg_cron (relance des vendeurs, V2) : ses règles d'origine ne montrent à chacun que ses propres tâches.
             and not (schemaname = 'cron' and qual ilike '%username = current_user%')),
  array['public.app_settings', 'public.brands', 'public.categories', 'public.category_attributes', 'public.home_banners', 'public.legal_documents', 'public.personalization_zones', 'public.product_3d_models',
        'public.product_media', 'public.product_variants', 'public.products', 'public.shops', 'public.size_guides', 'public.techniques',
        'public.template_collections', 'public.template_versions', 'public.templates', 'public.zone_techniques',
        'storage.objects'],
  'Visiteur : lecture limitée au catalogue, aux boutiques ouvertes (V1-A), aux réglages publics, aux textes juridiques publiés et aux fichiers publics');
select is((select count(*)::int from pg_policies
           where schemaname in ('public', 'storage') and cmd in ('INSERT', 'UPDATE', 'DELETE', 'ALL')
             and roles && array['anon', 'public']::name[]), 0,
  'Visiteur : aucune écriture');
select is((select array_agg(id::text order by id) from storage.buckets where public), array['catalog-public', 'models-3d'],
  'Seuls les buckets du catalogue et des modèles 3D sont publics');

-- 4. Fonctions SECURITY DEFINER appelables par un compte : contrôle de permission ou de propriétaire.
select is((select array_agg(p.proname::text order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prosecdef and p.prorettype <> 'trigger'::regtype
             and has_function_privilege('authenticated', p.oid, 'execute')
             and p.prosrc !~ '(has_permission|auth\.uid\(\)|is_staff|private\.(my_locked_shop|need_my_shop|require_(shop|permission)|can_edit_product|can_manage_stock)\()'),
  array['category_template', 'daily_offer', 'delivery_fee_for', 'delivery_quote', 'design_view', 'email_unsubscribe', 'log_search', 'marketplace_info', 'product_available', 'product_low_stock', 'product_rating_summaries', 'product_reviews_list', 'product_sales_counts', 'season_now', 'shop_best_sellers', 'shop_by_slug', 'site_home', 'site_menu', 'site_product', 'site_products', 'site_search', 'site_shops', 'trending_searches'],
  'Fonctions sans contrôle : seulement des lectures publiques (frais de livraison, notes, avis, meilleures ventes, options de la place de marché, pages du site des clients) et le désabonnement par jeton');
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname ~ '^(admin_|set_|record_|void_|transition_|seed_)'
             and has_function_privilege('anon', p.oid, 'execute')), 0,
  'Aucune fonction d''administration appelable sans compte');

-- 5. Journalisation des opérations sensibles.
select is((select count(distinct tgrelid)::int from pg_trigger t join pg_proc p on p.oid = t.tgfoid
           where p.proname = 'audit_row'
             and tgrelid in ('public.payments'::regclass, 'public.orders'::regclass, 'public.user_roles'::regclass,
                             'public.role_permissions'::regclass, 'public.app_settings'::regclass,
                             'public.profiles'::regclass, 'public.product_stock'::regclass)), 7,
  'Journal d''audit sur paiements, commandes, rôles, permissions, paramètres, statut des comptes et seuils de stock');
select is((select count(*)::int from information_schema.role_table_grants
           where table_schema = 'private' and table_name = 'audit_logs' and grantee in ('anon', 'authenticated')), 0,
  'Journal d''audit inaccessible aux comptes');

-- 6. Vérifications concrètes avec des données.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.addresses (user_id, city) values ('00000000-0000-0000-0000-0000000000c1', 'Ouagadougou');
insert into public.app_settings (key, value, is_public) values ('test.secret', '"x"', false)
  on conflict (key) do update set is_public = false;
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is((select array_agg(t order by t) from unnest(array['addresses', 'notifications', 'order_items', 'orders',
             'payments', 'product_reviews', 'profiles', 'user_roles']) t where has_table_privilege('anon', 'public.' || t, 'select')),
  null, 'Visiteur : comptes, adresses, commandes, paiements, avis et notifications fermés (aucun droit de lecture)');
select is((select count(*)::int from public.app_settings where not is_public), 0,
  'Visiteur : aucun réglage privé lisible');
reset role;

select * from finish();
rollback;
