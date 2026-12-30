-- Lot 3 (20261230210000) : console plus belle (journal lisible, annonces programmées, fenêtres boutique et client).
begin;
create extension if not exists pgtap with schema extensions;
select plan(33);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000b1', 'client@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now());
update public.profiles set first_name = 'Awa', last_name = 'Traoré' where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.shops (id, owner_id, name, seller_type, city) values
  ('50000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Awa Mode', 'individual', 'Ouagadougou');
insert into public.shop_private (shop_id, whatsapp_e164) values ('50000000-0000-4000-8000-000000000001', '+22670000009') on conflict do nothing;
insert into public.products (id, shop_id, slug, name, price_fcfa, status, published_at) values
  ('70000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001', 'lot3-1', 'Robe pagne', 9000, 'published', now()),
  ('70000000-0000-4000-8000-000000000002', '50000000-0000-4000-8000-000000000001', 'lot3-2', 'Sac pagne', 5000, 'draft', null);
insert into public.orders (id, number, owner_id, shop_id, status, fulfillment, items_total_fcfa, total_fcfa, contact_phone, created_at, released_at, idempotency_key)
values ('80000000-0000-4000-8000-000000000001', 'BB-900001', '00000000-0000-0000-0000-0000000000b1', '50000000-0000-4000-8000-000000000001', 'received', 'pickup', 9000, 9000, '+22670000001',
        now() - interval '5 hours', now() - interval '5 hours', gen_random_uuid());
set local session_replication_role = replica;
insert into public.order_items (order_id, product_id, product_name, title, quantity, quote_id, price_detail, total_fcfa, position)
values ('80000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000001', 'Robe pagne', 'Robe pagne', 2, gen_random_uuid(), '{}', 9000, 1),
       ('80000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000002', 'Sac pagne', 'Sac pagne', 1, gen_random_uuid(), '{}', 0, 2);
set local session_replication_role = origin;
create function pg_temp.be(p text) returns void language sql as
$$ select set_config('request.jwt.claims', format('{"sub": "00000000-0000-0000-0000-0000000000%s", "role": "authenticated"}', p), true) $$;
-- Dernière opération d'un domaine, en clair.
create function pg_temp.line(p text) returns text language sql as
$$ select concat_ws(' | ', x #>> '{line,tone}', x #>> '{line,title}', x #>> '{line,detail}') from jsonb_array_elements(public.admin_audit_log(p_entity => p, p_limit => 1) -> 'items') x $$;

select pg_temp.be('a1');
-- Journal
select is(pg_temp.line('public.products'), 'create | Article créé | Sac pagne, Awa Mode', 'Création');
update public.products set price_fcfa = 9500 where slug = 'lot3-1';
select is(pg_temp.line('public.products'), 'update | Article modifié | Robe pagne : prix 9 000 F, puis 9 500 F', 'Changement de prix');
update public.products set promo_price_fcfa = 8000 where slug = 'lot3-1';
select is(pg_temp.line('public.products'), 'update | Article modifié | Robe pagne : prix promo 8 000 F', 'Prix promo ajouté');
update public.products set withdrawn_at = now(), withdrawn_reason = 'Contrefaçon', status = 'archived' where slug = 'lot3-2';
select is(pg_temp.line('public.products'), 'delete | Article retiré de la vente | Sac pagne, motif : Contrefaçon', 'Retrait par l''équipe');
update public.app_settings set value = '3' where key = 'announcements.weekly_max';
select is(pg_temp.line('public.app_settings'), 'update | Réglage modifié | Annonces par semaine : 2, puis 3', 'Réglage');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000c1', id from public.roles where code = 'livraison';
select matches(pg_temp.line('public.user_roles'), '^access \| Rôle donné \| Traoré Awa, ', 'Droits');
delete from public.user_roles where user_id = '00000000-0000-0000-0000-0000000000c1';
select matches(pg_temp.line('public.user_roles'), '^access \| Rôle retiré \| Traoré Awa, ', 'Droits retirés');
select public.admin_set_shop_suspended('50000000-0000-4000-8000-000000000001', true, 'Contrefaçon');
select is(pg_temp.line('public.shops'), 'delete | Boutique suspendue | Awa Mode, motif : Contrefaçon', 'Suspension');
select public.admin_set_shop_suspended('50000000-0000-4000-8000-000000000001', false, null);
select is(pg_temp.line('public.shops'), 'update | Boutique rouverte | Awa Mode', 'Réouverture');
select public.admin_set_commission(7.5, '50000000-0000-4000-8000-000000000001');
select is(pg_temp.line('public.shops'), 'money | Commission réglée | Awa Mode, 7,5 %', 'Commission');
select is((select count(*)::integer from jsonb_array_elements(public.admin_audit_log(p_limit => 200) -> 'items') x where coalesce(x #>> '{line,title}', '') = '' or x -> 'line' ->> 'title' ~ '[a-z]_[a-z]'), 0,
          'Aucun titre vide ni nom technique');

-- Fenêtre d'une boutique
select is(public.admin_shop_sheet('50000000-0000-4000-8000-000000000001') -> 'counts', '{"products": 1, "orders": 1, "reviews": 0}'::jsonb, 'Compteurs des onglets');
select is(public.admin_shop_sheet('50000000-0000-4000-8000-000000000001') #>> '{to_confirm,count}', '1', 'Une commande à confirmer');
select is(public.admin_shop_sheet('50000000-0000-4000-8000-000000000001') #>> '{top,0,name}', 'Robe pagne', 'Meilleures ventes');
select is(public.admin_shop_sheet('50000000-0000-4000-8000-000000000001') #>> '{money,requested_fcfa}', '0', 'Argent');
select is(public.admin_remind_shop('50000000-0000-4000-8000-000000000001'), 1, 'Relancer');
select is((select count(*)::integer from public.notifications where template_code = 'shop.order_reminder' and user_id = '00000000-0000-0000-0000-0000000000c1'), 1, 'Le vendeur est prévenu');
select throws_ok($$select public.admin_remind_shop('50000000-0000-4000-8000-000000000001')$$, '22023', 'Cette boutique a déjà reçu un rappel il y a moins d''une heure.', 'Pas deux rappels de suite');
select is(public.admin_get_customer('00000000-0000-0000-0000-0000000000b1') #>> '{titles,80000000-0000-4000-8000-000000000001}', 'Robe pagne et 1 autre', 'Articles d''une commande du client');
select is(public.console_overview() #>> '{recent,0,shop}', 'Awa Mode', 'Boutique des dernières commandes');
select is(jsonb_array_length(public.admin_list_reviews(p_shop_id => '50000000-0000-4000-8000-000000000001')), 0, 'Avis d''une boutique');
select is(public.admin_review_stats() ->> 'unanswered', (select count(*)::text from public.product_reviews where reply is null and status = 'visible'), 'Avis sans réponse');

-- Annonces
update public.app_settings set value = '2' where key = 'announcements.weekly_max';
select is((public.send_announcement('Promo du jour', 'Jusqu''à 30 % de réduction.', 'all', p_target => 'promo') ->> 'recipients')::integer, 2, 'Envoi immédiat');
select is((select data ->> 'route' from public.notifications where template_code = 'promo.announcement' limit 1), '/decouvrir/promo', 'La page Promo s''ouvre');
select is((public.send_announcement('Bonne année', 'Merci d''être avec BurkiBuy.', 'all', p_at => now() + interval '2 days') ->> 'recipients')::integer, 0, 'Programmée, pas encore envoyée');
select is(public.list_announcements() #>> '{0,scheduled}', 'true', 'Les annonces programmées sont en tête');
select throws_ok($$select public.send_announcement('Encore une', 'Une troisième annonce.', 'all')$$, '22023', 'Limite atteinte : 2 annonce(s) sur 7 jours (réglable dans Paramètres).', 'La limite compte les annonces programmées');
select throws_ok($$select public.send_announcement('Hier', 'Une date passée.', 'all', p_at => now() - interval '1 day')$$, '22023', 'Choisissez une date à venir, dans les 90 jours.', 'Pas de date passée');
update public.announcements set scheduled_at = now() - interval '1 minute' where sent_at is null;
select is(private.send_due_announcements(), 1, 'L''heure venue, elle part');
select is(private.send_due_announcements(), 0, 'Une seule fois');
select is((select x ->> 'received' || '/' || (x ->> 'read') from jsonb_array_elements(public.list_announcements()) x where x ->> 'title' = 'Bonne année'), '2/0', 'Reçues et lues');

select pg_temp.be('b1');
select throws_ok($$select public.admin_remind_shop('50000000-0000-4000-8000-000000000001')$$, '42501', null, 'Un client ne relance pas une boutique');
select throws_ok($$select public.cancel_announcement(gen_random_uuid())$$, '42501', 'Permission insuffisante.', 'Un client n''annule pas une annonce');
select * from finish();
rollback;
