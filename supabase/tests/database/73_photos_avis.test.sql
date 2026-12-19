-- Lot R2 : photos dans les avis (8 au plus, publiées tout de suite, une photo masquable avec motif).
begin;
create extension if not exists pgtap with schema extensions;
select plan(25);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf'),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf');
update public.profiles set first_name = 'Awa', last_name = 'Zongo', whatsapp_e164 = '+22670000001'
 where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.user_roles (user_id, role_id)
select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M');

-- Awa commande, reçoit l'article et donne son avis.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.add_to_cart('20000000-0000-0000-0000-000000000001', '[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":1}]');
select public.place_order(gen_random_uuid(), 'pickup');
reset role;
update public.orders set status = 'collected';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
create temp table rv on commit drop as
  select public.submit_review((select id from public.order_items limit 1), 4, 'Tissu épais') as id;
grant select on rv to authenticated, anon;

-- 1. Dépôt des fichiers : dans son dossier seulement.
select lives_ok($$insert into storage.objects (bucket_id, name) values
  ('review-photos', '00000000-0000-0000-0000-0000000000c1/a.jpg'),
  ('review-photos', '00000000-0000-0000-0000-0000000000c1/b.jpg'),
  ('review-photos', '00000000-0000-0000-0000-0000000000c1/c.jpg')$$, 'Dépôt dans son dossier');
select throws_ok($$insert into storage.objects (bucket_id, name) values
  ('review-photos', '00000000-0000-0000-0000-0000000000c2/x.jpg')$$, '42501', null, 'Dépôt refusé dans le dossier d''un autre');

-- 2. Rattachement à l'avis.
select is(jsonb_array_length(public.set_review_photos((select id from rv),
  array['00000000-0000-0000-0000-0000000000c1/a.jpg', '00000000-0000-0000-0000-0000000000c1/b.jpg'])), 2,
  'Deux photos rattachées à l''avis');
select throws_ok($$select public.set_review_photos((select id from rv),
  array(select '00000000-0000-0000-0000-0000000000c1/p' || g || '.jpg' from generate_series(1, 9) g))$$,
  '22023', 'Huit photos au plus par avis.', 'Neuf photos refusées');
select throws_ok($$select public.set_review_photos((select id from rv), array['00000000-0000-0000-0000-0000000000c1/absente.jpg'])$$,
  '22023', null, 'Photo non déposée refusée');
select throws_ok($$select public.set_review_photos((select id from rv), array['00000000-0000-0000-0000-0000000000c2/x.jpg'])$$,
  '22023', null, 'Photo du dossier d''un autre refusée');
select throws_ok($$select public.set_review_photos((select id from rv),
  array['00000000-0000-0000-0000-0000000000c1/a.jpg', '00000000-0000-0000-0000-0000000000c1/a.jpg'])$$,
  '22023', null, 'Même photo deux fois refusée');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}';
select throws_ok($$select public.set_review_photos((select id from rv), '{}')$$, 'P0002', null,
  'Un autre client ne touche pas aux photos de l''avis');
select is((select count(*)::int from public.review_photos), 0, 'Un autre client ne lit pas les photos (RLS)');
reset role;

-- 3. Lecture publique : photos en ligne seulement.
set local role anon;
select is((public.product_reviews_list('20000000-0000-0000-0000-000000000001') ->> 'photos_count')::int, 2, 'Visiteur : 2 photos');
select is((public.product_reviews_list('20000000-0000-0000-0000-000000000001') ->> 'with_photos')::int, 1, 'Visiteur : 1 avis avec photos');
select is(jsonb_array_length(public.product_reviews_list('20000000-0000-0000-0000-000000000001') -> 'items' -> 0 -> 'photos'), 2,
  'Visiteur : photos sous l''avis');
select is(public.product_reviews_list('20000000-0000-0000-0000-000000000001') -> 'photos' -> 0 ->> 'author', 'Awa Z.',
  'Bande des photos : auteur de l''avis');
select is((select count(*)::int from storage.objects where bucket_id = 'review-photos'), 2,
  'Visiteur : fichiers des photos en ligne lisibles (liens signés), pas la photo non rattachée');
reset role;

-- 4. Masquer une photo : motif obligatoire, client prévenu.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select throws_ok($$select public.set_review_photo_visibility((select id from public.review_photos where position = 0), false, 'x')$$,
  '42501', null, 'Client : masquage refusé');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
create temp table ph on commit drop as select id from public.review_photos where position = 0;
grant select on ph to authenticated, anon;
select throws_ok($$select public.set_review_photo_visibility((select id from ph), false)$$, '22023', null, 'Motif obligatoire');
select lives_ok($$select public.set_review_photo_visibility((select id from ph), false, 'Un visage est visible.')$$, 'Photo masquée');
select is((public.admin_review_stats() ->> 'hidden_photos')::int, 1, 'Console : une photo masquée');
select is(jsonb_array_length(public.admin_list_reviews('photos')), 1, 'Console : filtre « Avec photos »');
reset role;
select is((select count(*)::int from public.notifications
            where user_id = '00000000-0000-0000-0000-0000000000c1' and template_code = 'review.photo_hidden'
              and body like '%Un visage est visible.%'), 1,
  'Client prévenu, avec le motif');

set local role anon;
select is((public.product_reviews_list('20000000-0000-0000-0000-000000000001') ->> 'photos_count')::int, 1,
  'Visiteur : la photo masquée disparaît');
reset role;

-- 5. Un avis masqué masque ses photos.
update public.product_reviews set status = 'hidden', hidden_reason = 'Hors sujet';
set local role anon;
select is((select count(*)::int from storage.objects where bucket_id = 'review-photos'), 0, 'Avis masqué : plus aucune photo lisible');
reset role;

-- 6. Photo retirée par le client, puis avis retiré : fichiers à effacer.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.set_review_photos((select id from rv), array['00000000-0000-0000-0000-0000000000c1/a.jpg']);
reset role;
select ok(exists (select 1 from private.pending_file_erasure where bucket = 'review-photos'
                  and path = '00000000-0000-0000-0000-0000000000c1/b.jpg'), 'Photo retirée : fichier à effacer');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select public.delete_my_review((select id from rv));
reset role;
select ok(exists (select 1 from private.pending_file_erasure where bucket = 'review-photos'
                  and path = '00000000-0000-0000-0000-0000000000c1/a.jpg'), 'Avis retiré : ses photos sont à effacer');

-- 7. Textes juridiques : correction mineure, même version, sans nouvelle acceptation.
select ok((select body like '%photos éventuelles (8 au plus)%' from public.legal_documents where id = 'confidentialite')
          and exists (select 1 from public.legal_versions where document_id = 'confidentialite' and minor),
  'Confidentialité : correction mineure inscrite dans l''historique');

select * from finish();
rollback;
