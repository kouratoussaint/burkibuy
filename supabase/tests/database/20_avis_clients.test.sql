-- Lot 7.3 : avis clients (après réception, un par ligne, modération, lecture publique).
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);
-- Stock non testé ici : la limite de quantité au stock (lot F1) est vérifiée dans 51_fiche_v6.
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'manager@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'manager';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa', last_name = 'Zongo'
  where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set whatsapp_e164 = '+22670000002' where id = '00000000-0000-0000-0000-0000000000c2';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt-burkina', 'T-shirt Burkina', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TB-M', 'M', 'Noir');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
create temp table o on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
create temp table li on commit drop as select i.id from public.order_items i join o on o.id = i.order_id;
select is((select (public.get_order(id) -> 'items' -> 0 ->> 'can_review')::boolean from o), false,
  'Commande pas encore reçue : pas d''avis possible');
select throws_ok($$select public.submit_review(id, 5) from li$$, '22023', null, 'Avis refusé avant réception');
reset role;

update public.orders set status = 'collected';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select (public.get_order(id) -> 'items' -> 0 ->> 'can_review')::boolean from o), true, 'Article retiré : avis possible');
select throws_ok($$select public.submit_review(id, 6) from li$$, '22023', null, 'Note hors de 1 à 5 refusée');
select lives_ok($$select public.submit_review(id, 4, 'Tissu agréable, couleurs fidèles.') from li$$, 'Avis donné');
select lives_ok($$select public.submit_review(id, 5, '  Excellent !  ') from li$$, 'Avis modifié (un seul par ligne)');
select is((select (rating, comment)::text from public.product_reviews), '(5,"Excellent !")', 'Un seul avis, mis à jour');
select is((select public.get_order(id) -> 'items' -> 0 -> 'review' ->> 'rating' from o), '5', 'Avis visible dans le suivi');
select throws_ok($$insert into public.product_reviews (product_id, order_item_id, user_id, rating)
  select '20000000-0000-0000-0000-000000000001', id, '00000000-0000-0000-0000-0000000000c1', 1 from li$$, '42501', null,
  'Écriture directe interdite');
reset role;

-- Lecture publique ------------------------------------------------------------------------------
set local role anon;
select is((select (average, reviews)::text from public.product_rating_summaries()), '(5.0,1)', 'Moyenne et nombre d''avis publics');
select is((public.product_reviews_list('20000000-0000-0000-0000-000000000001') -> 'items' -> 0 ->> 'author'), 'Awa Z.',
  'Auteur : prénom et initiale seulement');
select is((public.product_reviews_list('20000000-0000-0000-0000-000000000001') -> 'items' -> 0 ->> 'variant'), 'M · Noir',
  'Variante achetée indiquée');
select is((public.product_reviews_list('20000000-0000-0000-0000-000000000001') -> 'distribution'), '{"5": 1}'::jsonb,
  'Répartition des notes');
reset role;

-- Autre client : ni écriture ni lecture des avis des autres -------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select throws_ok($$select public.submit_review(id, 1) from li$$, 'P0002', null, 'Un autre client ne peut pas noter cette ligne');
select throws_ok($$select public.admin_list_reviews()$$, '42501', null, 'Modération réservée à catalog.manage');
reset role;

-- Modération ---------------------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select public.admin_list_reviews() -> 0 ->> 'order_number'), 'BB-000001', 'Liste de modération avec la commande');
select throws_ok($$select public.set_review_visibility(id, false) from public.product_reviews$$, '22023', null,
  'Masquage : motif obligatoire');
select lives_ok($$select public.set_review_visibility(id, false, 'Propos hors sujet') from public.product_reviews$$, 'Avis masqué');
reset role;
set local role anon;
select is((public.product_reviews_list('20000000-0000-0000-0000-000000000001') ->> 'count')::int, 0, 'Avis masqué : invisible du public');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select public.get_order(id) -> 'items' -> 0 -> 'review' ->> 'hidden_reason' from o), 'Propos hors sujet',
  'Le client voit le motif du masquage');
reset role;

select * from finish();
rollback;
