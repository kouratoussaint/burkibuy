-- Lot P2-A : notes de l'équipe sur un client (C14), réponse de la boutique sous un avis (C11).
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf'),
  ('00000000-0000-0000-0000-0000000000b2', 'vendeuse@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b2', id from public.roles where code = 'vendeur';
update public.profiles set whatsapp_e164 = '+22670000001', first_name = 'Awa', last_name = 'Zongo'
  where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set first_name = 'Salif', last_name = 'B.' where id = '00000000-0000-0000-0000-0000000000b1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt-burkina', 'T-shirt Burkina', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TB-M', 'M', 'Noir');

-- 1. Notes sur un client.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.admin_customer_note_save('00000000-0000-0000-0000-0000000000c1', '   ')$$, '22023',
  'Note : 1 à 500 caractères.', 'note vide refusée');
select is(jsonb_array_length(public.admin_customer_note_save('00000000-0000-0000-0000-0000000000c1',
  'Préfère être livrée après 17 h.')), 1, 'note ajoutée');
select is((public.admin_customer_notes('00000000-0000-0000-0000-0000000000c1') -> 'items' -> 0 ->> 'author'), 'B. Salif',
  'auteur noté');
create temp table n as select id from public.customer_notes;
grant select on n to authenticated;
-- Une autre vendeuse ne peut ni modifier ni supprimer la note.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b2","role":"authenticated"}';
select is((public.admin_customer_notes('00000000-0000-0000-0000-0000000000c1') -> 'items' -> 0 ->> 'can_edit')::boolean, false,
  'autre membre : lecture seule');
select throws_ok($$select public.admin_customer_note_save('00000000-0000-0000-0000-0000000000c1', 'x', (select id from n))$$,
  '42501', 'Seuls l''auteur de la note ou un administrateur peuvent la modifier.', 'modification réservée');
select throws_ok($$select public.admin_customer_note_delete((select id from n))$$, '42501',
  'Seuls l''auteur de la note ou un administrateur peuvent la supprimer.', 'suppression réservée');
-- L'administrateur peut modifier.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((public.admin_customer_note_save('00000000-0000-0000-0000-0000000000c1', 'Préfère être livrée après 17 h. Appeler avant.',
  (select id from n)) -> 0 ->> 'body'), 'Préfère être livrée après 17 h. Appeler avant.', 'administrateur : modification');
select is((public.admin_get_customer('00000000-0000-0000-0000-0000000000c1') ->> 'notes_count')::int, 1, 'fiche client : nombre de notes');
-- Le client ne voit jamais les notes.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((select count(*)::int from public.customer_notes), 0, 'client : aucune note lisible');
select throws_ok($$select public.admin_customer_notes('00000000-0000-0000-0000-0000000000c1')$$, '42501',
  'Permission insuffisante.', 'client : pas d''accès aux notes');

-- 2. Commande du client : rappel de la note dans la fiche commande ; avis après retrait.
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
create temp table o on commit drop as select (public.place_order(gen_random_uuid(), 'pickup') ->> 'id')::uuid as id;
reset role;
grant select on o to authenticated;
update public.orders set status = 'collected';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select is((public.admin_get_order((select id from o)) -> 'customer_notes' -> 'last' ->> 'body'),
  'Préfère être livrée après 17 h. Appeler avant.', 'fiche commande : dernière note sur le client');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select lives_ok($$select public.submit_review(i.id, 3, 'Beau tissu, livré en retard.') from public.order_items i join o on o.id = i.order_id$$,
  'avis donné');
reset role;
create temp table rv as select id from public.product_reviews;
grant select on rv to authenticated;

-- 3. Réponse de la boutique.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.admin_review_reply((select id from rv), 'Merci')$$, '42501', 'Permission insuffisante.',
  'réponse réservée à « Catalogue »');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.admin_review_reply((select id from rv), repeat('a', 501))$$, '22023',
  'Réponse : 500 caractères au plus.', 'réponse trop longue refusée');
select lives_ok($$select public.admin_review_reply((select id from rv), 'Merci Awa ! Désolés pour le délai.')$$, 'réponse publiée');
select lives_ok($$select public.admin_review_reply((select id from rv), 'Merci Awa ! Désolés pour le délai (pluie).')$$, 'réponse modifiée');
reset role;
select is((select count(*)::int from public.notifications where user_id = '00000000-0000-0000-0000-0000000000c1' and template_code = 'review.replied'),
  1, 'client prévenu une seule fois (à la première réponse)');
select is((public.product_reviews_list('20000000-0000-0000-0000-000000000001') -> 'items' -> 0 ->> 'reply'),
  'Merci Awa ! Désolés pour le délai (pluie).', 'réponse visible dans l''application');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(jsonb_array_length(public.admin_list_reviews('unanswered')) || '/' || jsonb_array_length(public.admin_list_reviews('answered')),
  '0/1', 'filtres « Sans réponse » et « Avec réponse »');
reset role;

select * from finish();
rollback;
