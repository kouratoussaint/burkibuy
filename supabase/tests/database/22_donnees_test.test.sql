-- Données de test : création des T-shirts de démonstration et effacement choisi depuis l'admin.
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a9', 'super@test.bf'),
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a9', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
update public.profiles set whatsapp_e164 = '+22670000001' where id = '00000000-0000-0000-0000-0000000000c1';

-- Un vrai article, qui ne doit jamais être effacé.
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'vrai-t-shirt', 'Vrai T-shirt', 'published', 5000);

-- Création réservée au rôle serveur.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a9","role":"authenticated"}';
select throws_ok($$select public.seed_test_tshirts()$$, '42501', null, 'Création refusée depuis une application');
reset role;
set local role service_role;
create temp table seed on commit drop as select public.seed_test_tshirts() as r;
reset role;
select is((select (r ->> 'created')::int from seed), 20, 'Vingt T-shirts de test créés');
select is((select jsonb_array_length(r -> 'uploads') from seed), 154, 'Photos à déposer : 3 par article + 2 par couleur');
select is((select min(n) from (select count(*) n from public.product_media m join public.products p on p.id = m.product_id
           where p.is_test group by p.id) x)::int, 7, 'Au moins 6 photos par article');
select is((select count(*)::int from public.categories where is_test and status = 'published'), 4, 'Quatre catégories de test publiées');
select ok((select bool_and(p.status = 'published' and p.price_fcfa > 0 and p.description is not null and p.category_id is not null)
           from public.products p where p.is_test), 'Articles publiés, avec prix, description et catégorie');
select is((select count(*)::int from public.products where is_test and promo_price_fcfa is not null), 8, 'Huit articles en promotion');
select ok((select count(*) from public.product_variants v join public.products p on p.id = v.product_id where p.is_test) >= 100,
  'Variantes taille × couleur');
select is((select count(*)::int from public.product_stock s join public.products p on p.id = s.product_id
           where p.is_test and s.on_hand between 12 and 34), 20, 'Stock de démonstration : 12 à 34 pièces par article');
set local role service_role;
select is((select (public.seed_test_tshirts() ->> 'created')::int), 0, 'Relance : rien n''est recréé');
reset role;

-- Une commande d'un client sur un article de test.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart(p.id, jsonb_build_array(jsonb_build_object('variant_id', v.id, 'quantity', 1)))
from public.products p join public.product_variants v on v.product_id = p.id
where p.slug = 'test-t-shirt-1' and v.sku = 'TST-01-NOIR-M';
select public.place_order(gen_random_uuid(), 'pickup');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.admin_test_data_summary()$$, '42501', null, 'Résumé réservé à settings.manage');
select throws_ok($$select public.admin_purge_test_data(p_products => true)$$, '42501', null, 'Effacement réservé à settings.manage');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a9","role":"authenticated"}';
select is(public.admin_test_data_summary() - 'photos',
  '{"products": 20, "categories": 4, "orders": 1, "reviews": 0}'::jsonb, 'Résumé des données de test');
select throws_ok($$select public.admin_purge_test_data()$$, '22023', 'Choisissez au moins une donnée à effacer.',
  'Rien de coché : refus');
select throws_ok($$select public.admin_purge_test_data(p_products => true)$$, '22023',
  'Des commandes contiennent ces articles : cochez aussi « Commandes ».', 'Articles commandés : commandes à cocher aussi');
select is((select public.admin_purge_test_data(p_categories => true) - 'media_paths'),
  '{"orders": 0, "reviews": 0, "products": 0, "kept_products": 0, "categories": 0, "kept_categories": 4}'::jsonb,
  'Catégories gardées tant qu''elles contiennent des articles');
create temp table purge on commit drop as
select public.admin_purge_test_data(p_orders => true, p_reviews => true, p_products => true, p_categories => true) as r;
reset role;
select is((select r - 'media_paths' from purge),
  '{"orders": 1, "reviews": 0, "products": 20, "kept_products": 0, "categories": 4, "kept_categories": 0}'::jsonb, 'Tout est effacé');
select is((select jsonb_array_length(r -> 'media_paths') from purge), 154, 'Chemins des photos renvoyés pour les supprimer');
select is((select count(*)::int from public.products), 1, 'Le vrai article est intact');

select * from finish();
rollback;
