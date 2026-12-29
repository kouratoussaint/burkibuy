-- Lot V1-B : droits des vendeurs sur leurs articles, leur stock et leurs photos.
begin;
create extension if not exists pgtap with schema extensions;
select plan(45);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'gerant@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a2', id from public.roles where code = 'manager';
create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.shop(p text) returns uuid language sql security definer as
$$ select id from public.shops where owner_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
insert into public.products (slug, name, price_fcfa, status) values ('sac-burkibuy', 'Sac BurkiBuy', 5000, 'published');
set local role authenticated;
select pg_temp.as_user('c1');
select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true);
select pg_temp.as_user('c2');
select public.open_shop('Issa Tech', 'individual', 'Banfora', '+22670000002', true);

-- 1. Créer et publier, sans vérification.
select pg_temp.as_user('c3');
select throws_ok($$select public.create_product_full('{"name": "X"}')$$, '42501', NULL, 'Client sans boutique : pas d''article');
select throws_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'X', 'shop_id', pg_temp.shop('c1')))$$, '42501', NULL, 'Pas dans la boutique d''un autre');
select pg_temp.as_user('c1');
select throws_ok($$select public.create_product_full('{"name": "X"}')$$, '42501', NULL, 'Vendeur : pas dans la boutique de BurkiBuy');
select throws_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Sans prix', 'shop_id', pg_temp.shop('c1'), 'publish', true))$$, '22023', NULL,
  'Publier demande un prix');
select lives_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Robe brodée', 'price_fcfa', 18000, 'shop_id', pg_temp.shop('c1'), 'publish', true),
  '[{"name": "Bleu"}]', '["M", "L"]', '{}', 8, 2)$$, 'Article créé et publié d''un coup');
reset role;
select ok(private.product_is_public(pg_temp.prod('Robe brodée')), 'En vente tout de suite');
select ok((select shop_id = pg_temp.shop('c1') and slug ~ '^robe-brodee-[0-9a-f]{8}$' from public.products where name = 'Robe brodée'), 'Boutique et adresse de l''article');
set local role authenticated;
select pg_temp.as_user('c1');
select is(public.my_shop_products() #>> '{items,0,available}', '8', 'Mes articles, avec le stock');
select is(public.my_shop_products('published') #>> '{counts,published}', '1', 'Compteurs');

-- 2. Modifier.
select lives_ok($$select public.save_shop_product(pg_temp.prod('Robe brodée'), '{"price_fcfa": 17000, "description": "Coton"}')$$, 'Prix et texte modifiés');
select throws_ok($$select public.save_shop_product(pg_temp.prod('Robe brodée'), '{"shop_id": "00000000-0000-4000-8000-000000000001"}')$$, '22023', NULL, 'Champ interdit refusé');
select throws_ok($$select public.save_shop_product(pg_temp.prod('Sac BurkiBuy'), '{"price_fcfa": 1}')$$, '42501', NULL, 'Pas l''article de BurkiBuy');
update public.products set price_fcfa = 1 where name = 'Robe brodée';
select is((select price_fcfa from public.products where name = 'Robe brodée'), 17000, 'Aucune écriture directe dans la table');
select lives_ok($$select public.set_product_options(pg_temp.prod('Robe brodée'), '[{"name": "Bleu"}, {"name": "Rouge"}]', '["M"]')$$, 'Couleurs et tailles');
select throws_ok($$select public.delete_shop_product(pg_temp.prod('Robe brodée'))$$, '22023', NULL, 'Article déjà en vente : pas de suppression');
select throws_ok($$select public.admin_bulk_products(array[pg_temp.prod('Sac BurkiBuy')], 'archive')$$, '42501', NULL, 'Actions groupées : ses articles seulement');
select is(public.admin_bulk_products(array[pg_temp.prod('Robe brodée')], 'duplicate') ->> 'done', '1', 'Dupliquer son article');
select ok((select shop_id = pg_temp.shop('c1') from public.products where name = 'Copie de Robe brodée'), 'La copie reste dans sa boutique');
select lives_ok($$select public.delete_shop_product(pg_temp.prod('Copie de Robe brodée'))$$, 'Brouillon supprimé');

-- 3. Stock.
select is((public.stock_receive(pg_temp.prod('Robe brodée'), 4)).on_hand, 12, 'Réception');
select is((public.stock_count(pg_temp.prod('Robe brodée'), 10)).on_hand, 10, 'Inventaire');
select throws_ok($$select public.stock_receive(pg_temp.prod('Robe brodée'), 1, null, gen_random_uuid())$$, '42501', NULL, 'Fournisseurs de BurkiBuy réservés');
select throws_ok($$select public.stock_count(pg_temp.prod('Sac BurkiBuy'), 0)$$, '42501', NULL, 'Pas le stock de BurkiBuy');
select is((select count(*)::int from public.stock_history(pg_temp.prod('Robe brodée'))), 3, 'Historique');
select is((select count(*)::int from public.stock_overview(p_shop_id => pg_temp.shop('c1'))), 1, 'Stock de sa boutique');
select throws_ok($$select * from public.stock_overview()$$, '42501', NULL, 'Pas celui de BurkiBuy');
select pg_temp.as_user('c2');
select throws_ok($$select public.stock_count(pg_temp.prod('Robe brodée'), 0)$$, '42501', NULL, 'Un autre vendeur ne touche pas au stock');
select throws_ok($$select * from public.stock_history(pg_temp.prod('Robe brodée'))$$, '42501', NULL, 'Ni ne lit l''historique');
select is((select count(*)::int from public.product_stock), 0, 'Ni ne lit les quantités');

-- 4. Photos.
select throws_ok($$insert into storage.objects (bucket_id, name) values ('catalog-public', 'products/' || pg_temp.prod('Robe brodée') || '/a.jpg')$$, '42501', NULL,
  'Pas de photo sur l''article d''un autre');
select throws_ok($$insert into public.product_media (product_id, path) select id, 'products/' || id || '/a.jpg' from public.products where name = 'Robe brodée'$$, '42501', NULL,
  'Ni de ligne photo');
reset role;
update public.app_settings set value = '1' where key = 'marketplace.max_photos';
set local role authenticated;
select pg_temp.as_user('c1');
select lives_ok($$insert into storage.objects (bucket_id, name) values ('catalog-public', 'products/' || pg_temp.prod('Robe brodée') || '/a.jpg')$$, 'Photo déposée');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('catalog-public', 'products/' || pg_temp.prod('Robe brodée') || '/a.glb')$$, '42501', NULL, 'Pas de modèle 3D');
select lives_ok($$insert into public.product_media (product_id, path) select id, 'products/' || id || '/a.jpg' from public.products where name = 'Robe brodée'$$, 'Photo ajoutée');
select throws_ok($$insert into public.product_media (product_id, path) select id, 'products/' || id || '/b.jpg' from public.products where name = 'Robe brodée'$$, '22023', NULL,
  'Nombre de photos réglable');

-- 5. L'équipe BurkiBuy et les articles des vendeurs.
select pg_temp.as_user('a2');
update public.products set price_fcfa = 1 where name = 'Robe brodée';
select is((select price_fcfa from public.products where name = 'Robe brodée'), 17000, 'L''équipe ne modifie pas l''article d''un vendeur');
select is((select count(*)::int from public.stock_overview()), 1, 'Stock de l''équipe : BurkiBuy seulement');
select throws_ok($$select public.admin_create_promotion('Soldes', 'percent', 10, array[pg_temp.prod('Robe brodée')])$$, '22023', NULL,
  'Une promotion de BurkiBuy ne touche pas les prix d''un vendeur');
select pg_temp.as_user('a1');
select public.admin_update_settings('{"marketplace.staff_edits_products": true}');
select pg_temp.as_user('a2');
update public.products set price_fcfa = 16000 where name = 'Robe brodée';
select is((select price_fcfa from public.products where name = 'Robe brodée'), 16000, 'Réglage activé : l''équipe peut modifier');

-- 6. Mots refusés, limite d'articles, article retiré.
select pg_temp.as_user('a1');
select public.admin_update_settings('{"marketplace.blocked_words": ["Cigarette électronique"], "marketplace.max_products": 2}');
select pg_temp.as_user('c1');
select throws_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'CIGARETTE ELECTRONIQUE neuve', 'price_fcfa', 9000, 'shop_id', pg_temp.shop('c1'), 'publish', true))$$,
  '22023', NULL, 'Mot refusé : pas de mise en vente');
select lives_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Jupe', 'price_fcfa', 9000, 'shop_id', pg_temp.shop('c1')))$$, 'Deuxième article');
select throws_ok($$select public.create_product_full(jsonb_build_object('category_id', (select id from public.categories order by position, id limit 1), 'name', 'Haut', 'price_fcfa', 9000, 'shop_id', pg_temp.shop('c1')))$$, '22023', NULL, 'Nombre d''articles réglable');
select pg_temp.as_user('a1');
select public.admin_set_product_withdrawn(pg_temp.prod('Robe brodée'), 'Contrefaçon');
select pg_temp.as_user('c1');
select throws_ok($$select public.save_shop_product(pg_temp.prod('Robe brodée'), '{"status": "published"}')$$, '22023', NULL, 'Article retiré : pas de remise en vente');
select is(public.admin_bulk_products(array[pg_temp.prod('Robe brodée')], 'duplicate') ->> 'done', '0', 'Ni de copie');
select is(public.my_shop_products('withdrawn') #>> '{items,0,withdrawn_reason}', 'Contrefaçon', 'Motif montré au vendeur');
select * from finish();
rollback;
