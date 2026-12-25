-- Lot 3.1 : catalogue (visibilité publique, droits d'écriture, cohérence des données).
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'cliente@test.bf'),
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000d1', 'designer@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1'::uuid, id from public.roles where code = 'manager';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000d1'::uuid, id from public.roles where code = 'designer';

-- ---------------------------------------------------------------------------
-- Le manager (catalog.manage) construit le catalogue
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';

select lives_ok($$
  insert into public.categories (id, slug, name, status) values
    ('10000000-0000-0000-0000-0000000000c1', 't-shirts', 'T-shirts', 'published'),
    ('10000000-0000-0000-0000-0000000000c2', 'mugs', 'Mugs', 'draft');
  insert into public.products (id, category_id, slug, name, description, status) values
    ('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000c1', 't-shirt-coton-bio', 'T-shirt coton bio', 'Coton doux pour impression textile', 'published'),
    ('20000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-0000000000c1', 't-shirt-brouillon', 'T-shirt en préparation', null, 'draft'),
    ('20000000-0000-0000-0000-000000000003', '10000000-0000-0000-0000-0000000000c2', 'mug-blanc', 'Mug blanc', null, 'published');
  insert into public.product_variants (id, product_id, sku, size, color_name, color_hex) values
    ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-BIO-M-BLANC', 'M', 'Blanc', '#FFFFFF'),
    ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'TS-BIO-L-NOIR', 'L', 'Noir', '#111827');
  insert into public.product_media (product_id, variant_id, kind, path) values
    ('20000000-0000-0000-0000-000000000001', null, 'photo', 'products/20000000-0000-0000-0000-000000000001/principale.webp'),
    ('20000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 'face_front', 'products/20000000-0000-0000-0000-000000000001/blanc-avant.webp');
$$, 'catalog.manage crée catégories, produits, variantes et médias');

select isnt((select published_at from public.products where slug = 't-shirt-coton-bio'), null,
  'La date de publication est renseignée automatiquement');

select throws_ok($$
  insert into public.product_variants (product_id, sku, size, color_name) values
    ('20000000-0000-0000-0000-000000000001', 'TS-BIO-M-BLANC-2', 'M', 'Blanc')
$$, '23505', null, 'Pas deux variantes actives avec la même taille et la même couleur');

select throws_ok($$
  insert into public.product_variants (product_id, sku, color_hex) values
    ('20000000-0000-0000-0000-000000000001', 'TS-BIO-XL', 'rouge')
$$, '23514', null, 'Couleur au format #RRGGBB exigée');

select throws_ok($$
  insert into public.product_media (product_id, variant_id, path) values
    ('20000000-0000-0000-0000-000000000003', '30000000-0000-0000-0000-000000000001',
     'products/20000000-0000-0000-0000-000000000003/x.webp')
$$, '23503', null, 'Un média ne peut pas rattacher la variante d''un autre produit');

select throws_ok($$
  insert into public.product_media (product_id, path) values
    ('20000000-0000-0000-0000-000000000003', 'products/20000000-0000-0000-0000-000000000001/x.webp')
$$, '23514', null, 'Le fichier d''un média est rangé dans le dossier de son produit');

select is((select count(*)::int from public.products), 3, 'catalog.manage voit aussi les brouillons');

select lives_ok($$
  insert into storage.objects (bucket_id, name)
  values ('catalog-public', 'products/20000000-0000-0000-0000-000000000001/principale.webp')
$$, 'catalog.manage dépose une photo produit');

select is_empty($$delete from public.products where slug = 't-shirt-coton-bio' returning id$$,
  'Un produit publié ne se supprime pas (il s''archive)');

reset role;

-- ---------------------------------------------------------------------------
-- Visiteur non connecté
-- ---------------------------------------------------------------------------
set local role anon;
select is((select array_agg(slug) from public.categories where slug in ('t-shirts', 'mugs')), array['t-shirts'], 'Visiteur : seules les catégories publiées');
select is((select array_agg(slug order by slug) from public.products), array['t-shirt-coton-bio'],
  'Visiteur : ni brouillon, ni produit d''une catégorie non publiée');
select is((select count(*)::int from public.product_variants), 2, 'Visiteur : variantes du produit publié');
select is((select count(*)::int from public.product_media), 2, 'Visiteur : médias du produit publié');
select is(
  (select count(*)::int from public.products where search @@ plainto_tsquery('french', 'cotons')), 1,
  'Recherche plein texte en français (pluriel compris)');
select throws_ok($$insert into public.categories (slug, name) values ('pirate', 'Pirate')$$, '42501', null,
  'Visiteur : aucune écriture');
reset role;

-- ---------------------------------------------------------------------------
-- Cliente
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is_empty($$update public.products set name = 'Piraté' where slug = 't-shirt-coton-bio' returning id$$,
  'Cliente : ne peut pas modifier un produit');
select lives_ok($$insert into public.favorites (product_id) values ('20000000-0000-0000-0000-000000000001')$$,
  'Cliente : ajoute un produit publié à ses favoris');
select throws_ok($$insert into public.favorites (product_id) values ('20000000-0000-0000-0000-000000000002')$$,
  '42501', null, 'Cliente : pas de favori sur un brouillon');
select throws_ok($$
  insert into public.favorites (user_id, product_id)
  values ('00000000-0000-0000-0000-0000000000d1', '20000000-0000-0000-0000-000000000001')
$$, '42501', null, 'Cliente : pas de favori au nom d''une autre personne');
select throws_ok($$
  insert into storage.objects (bucket_id, name) values ('catalog-public', 'products/pirate.webp')
$$, '42501', null, 'Cliente : aucun dépôt de fichier catalogue');
reset role;

-- ---------------------------------------------------------------------------
-- Designer (sans catalog.manage) : lecture publique seulement
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}';
select is((select count(*)::int from public.products), 1, 'Designer : ne voit pas les brouillons');
select is((select count(*)::int from public.favorites), 0, 'Designer : ne voit pas les favoris des autres');
reset role;

-- ---------------------------------------------------------------------------
-- Journal d'audit
-- ---------------------------------------------------------------------------
select ok(
  (select count(*) from private.audit_logs where entity = 'public.products' and action = 'insert') >= 3,
  'Les créations de produits sont journalisées');
select is((select public from storage.buckets where id = 'catalog-public'), true,
  'Le bucket catalog-public est en lecture publique');

select * from finish();
rollback;
