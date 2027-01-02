-- Lot 10 (20270102010000) : position et repère vocal, questions sur un article, rendez-vous du jour.
begin;
create extension if not exists pgtap with schema extensions;
select plan(45);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'autre@test.bf', now()), ('00000000-0000-0000-0000-0000000000c3', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
update public.profiles set whatsapp_e164 = '+22670000003', first_name = 'Mariam', last_name = 'Zongo' where id = '00000000-0000-0000-0000-0000000000c3';
insert into public.categories (id, name, slug, status, position) values ('c0000000-0000-4000-8000-000000000001', 'Mode essai', 'mode-essai', 'published', 900);
update public.app_settings set value = 'true' where key = 'payments.cod_default';
create function pg_temp.be(p text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true) $$;
create function pg_temp.sql(p text) returns void language plpgsql security definer as $$ begin execute p; end $$;
create function pg_temp.val(p text) returns text language plpgsql security definer as $$ declare r text; begin execute p into r; return r; end $$;
create function pg_temp.prod(p text) returns uuid language sql security definer as $$ select id from public.products where name = p $$;
create function pg_temp.q() returns uuid language sql security definer as $$ select id from public.product_questions order by created_at desc limit 1 $$;
create function pg_temp.notes(p text, c text) returns integer language sql security definer as
$$ select count(*)::integer from public.notifications where user_id = ('00000000-0000-0000-0000-0000000000' || p)::uuid and template_code = c $$;

set local role authenticated;
select pg_temp.be('c1');
select public.open_shop('Awa Mode', 'individual', 'Ouagadougou', '+22670000001', true);
select public.create_product_full(jsonb_build_object('category_id', 'c0000000-0000-4000-8000-000000000001', 'name', n, 'price_fcfa', p, 'shop_id', public.my_shop() #>> '{id}', 'publish', true), '[]', '[]', '{}', 20, 1)
from (values ('Robe', 20000), ('Foulard', 3000), ('Sac', 10000)) x (n, p);

-- Position et repère vocal
select pg_temp.be('c3');
select throws_ok($$insert into public.addresses (user_id, city, lat) values (auth.uid(), 'Ouagadougou', 12.3)$$, '23514', null, 'Position complète ou rien');
select throws_ok($$insert into public.addresses (user_id, city, voice_path, voice_seconds) values (auth.uid(), 'Ouagadougou', '00000000-0000-0000-0000-0000000000c2/a.m4a', 9)$$, '22023', 'Repère vocal invalide.', 'Repère d''une autre personne refusé');
select lives_ok($$insert into public.addresses (id, user_id, city, district, lat, lng, voice_path, voice_seconds) values ('70000000-0000-4000-8000-000000000001', auth.uid(), 'Ouagadougou', 'Gounghin', 12.36, -1.53, '00000000-0000-0000-0000-0000000000c3/a.m4a', 9)$$, 'Adresse avec position et voix');
select public.add_to_cart(pg_temp.prod('Robe'), (select jsonb_build_array(jsonb_build_object('variant_id', v.id, 'quantity', 1)) from public.product_variants v where v.product_id = pg_temp.prod('Robe')));
select lives_ok($$select public.place_order(gen_random_uuid(), 'delivery', '70000000-0000-4000-8000-000000000001')$$, 'Commande passée');
select is(pg_temp.val('select address ->> ''lat'' from public.orders'), '12.36', 'La commande garde la position');
select is(pg_temp.val('select address ->> ''voice_seconds'' from public.orders'), '9', 'et le repère vocal');
select is(pg_temp.val('select private.address_voice_readable(''00000000-0000-0000-0000-0000000000c3/a.m4a'')'), 'true', 'La cliente s''écoute');
select pg_temp.be('c2');
select is(pg_temp.val('select private.address_voice_readable(''00000000-0000-0000-0000-0000000000c3/a.m4a'')'), 'false', 'Pas une autre personne');
select pg_temp.be('c1');
select is(pg_temp.val('select private.address_voice_readable(''00000000-0000-0000-0000-0000000000c3/a.m4a'')'), 'true', 'Le vendeur écoute pendant la commande');
select is(public.my_shop_order((pg_temp.val('select id from public.orders'))::uuid) #>> '{address,lng}', '-1.53', 'Le vendeur a la position');
select pg_temp.sql($$delete from public.addresses where id = '70000000-0000-4000-8000-000000000001'$$);
select is(pg_temp.val('select count(*) from private.pending_file_erasure where bucket = ''address-voices'''), '0', 'Adresse effacée : la commande en cours garde le repère');
select pg_temp.sql($$update public.orders set status = 'cancelled'$$);
select is(pg_temp.val('select (address ?| array[''lat'', ''voice''])::text from public.orders'), 'false', 'Commande finie : position et voix oubliées');
select is(pg_temp.val('select count(*) from private.pending_file_erasure where bucket = ''address-voices'''), '1', 'et fichier à effacer');
select is(pg_temp.val($$select count(*) from private.audit_logs where entity = 'public.orders' and (after #> '{address}' ? 'lat' or before #> '{address}' ? 'lat')$$), '0', 'Journal nettoyé aussi');
select is(pg_temp.val('select private.address_voice_readable(''00000000-0000-0000-0000-0000000000c3/a.m4a'')'), 'false', 'Le vendeur n''écoute plus');

-- Questions
select throws_ok($$select public.ask_question(pg_temp.prod('Robe'), 'Une question ?')$$, '22023', null, 'Pas sur son propre article');
select pg_temp.be('c3');
select throws_ok($$select public.ask_question(pg_temp.prod('Robe'), ' ')$$, '22023', null, 'Question vide refusée');
select is(public.ask_question(pg_temp.prod('Robe'), 'Taille L ? Appelez 70 12 34 56') ->> 'question', 'Taille L ? Appelez •••', 'Numéro masqué');
select is(pg_temp.notes('c1', 'shop.question_new'), 1, 'Le vendeur est prévenu');
select is(jsonb_array_length(public.product_questions_list(pg_temp.prod('Robe')) -> 'mine'), 1, 'La cliente voit sa question en attente');
select throws_ok($$select public.answer_question(pg_temp.q(), 'Oui')$$, 'P0002', null, 'Une cliente ne répond pas');
select pg_temp.be('c2');
select is(public.product_questions_list(pg_temp.prod('Robe')) -> 'mine', '[]', 'Les autres ne la voient pas encore');
select pg_temp.be('c1');
select is(public.my_shop_questions() #>> '{counts,todo}', '1', 'Une question à répondre');
select is(public.answer_question(pg_temp.q(), 'Oui, il en reste 3.') ->> 'answer_by', 'Awa Mode', 'Réponse de la boutique');
select is(pg_temp.notes('c3', 'question.answered'), 1, 'La cliente est prévenue');
select public.answer_question(pg_temp.q(), 'Oui, il en reste 2.');
select is(pg_temp.notes('c3', 'question.answered'), 1, 'une seule fois');
select lives_ok($$select public.report_question(pg_temp.q())$$, 'Le vendeur signale');
select throws_ok($$select public.admin_list_questions()$$, '42501', null, 'Liste de l''équipe fermée au vendeur');
select pg_temp.be('a1');
select is(public.admin_list_questions('reported') #>> '{counts,reported}', '1', 'L''équipe voit le signalement');
select throws_ok($$select public.admin_set_question_visibility(pg_temp.q(), false)$$, '22023', null, 'Motif exigé');
select public.admin_set_question_visibility(pg_temp.q(), false, 'Hors sujet');
set local role anon;
select is(public.product_questions_list((select id from public.products where name = 'Robe')) -> 'items', '[]', 'Masquée pour le public');
set local role authenticated;

-- Rendez-vous du jour
select throws_ok($$select public.admin_update_settings('{"daily.rdv": {"on": true, "time": "23:00", "week": ["deal","deal","deal","deal","deal","deal","deal"]}}')$$, '22023', null, 'Pas la nuit');
select pg_temp.sql($$update public.app_settings set value = jsonb_set(value, '{week}', '["deal","deal","deal","deal","deal","deal","deal"]') where key = 'daily.rdv'$$);
select is(pg_temp.val($$select private.daily_topic(current_date)$$), 'none', 'Sans vraie promo : rien');
select is(public.daily_offer() ->> 'product_id', null, 'Pas d''offre du jour');
select pg_temp.sql($$update public.products set promo_price_fcfa = case name when 'Robe' then 15000 else 9000 end where name in ('Robe', 'Sac')$$);
select is(public.daily_offer() ->> 'product_id', pg_temp.prod('Robe')::text, 'La plus forte baisse');
select is(pg_temp.val($$select private.daily_message('deal', current_date) ->> 'message'$$), 'Robe à 15 000 F. Et une autre promo.', 'Message');
-- À une heure quelconque de la journée, la fonction d'envoi est essayée avec l'heure courante.
select pg_temp.sql($$insert into public.device_tokens (user_id, token, platform) values ('00000000-0000-0000-0000-0000000000c3', 'jeton-essai-rendez-vous', 'android')$$);
select pg_temp.sql($$alter table public.app_settings disable trigger app_settings_daily$$);
select pg_temp.sql($$update public.app_settings set value = jsonb_set(value, '{time}', to_jsonb(to_char(now() at time zone 'Africa/Ouagadougou', 'HH24:MI'))) where key = 'daily.rdv'$$);
select is(pg_temp.val('select private.send_daily()'), '1', 'Envoyé à la cliente qui a un téléphone');
select is(pg_temp.val('select private.send_daily()'), '0', 'Une seule fois par jour');
select is(pg_temp.notes('c3', 'promo.daily'), 1, 'Une notification');
select pg_temp.be('c3');
select public.daily_opened((pg_temp.val('select id from private.daily_sends'))::uuid);
select pg_temp.be('a1');
select is(public.admin_daily_results() - 'topics', '{"sent": 1, "people": 1, "opened": 1, "orders": 0, "sales_fcfa": 0, "muted": 0, "slowed": 0}', 'Résultats');
-- Sept envois ignorés : un par semaine.
select pg_temp.sql($$insert into private.daily_sends (day, topic) select current_date - n, 'deal' from generate_series(1, 7) n$$);
select pg_temp.sql($$update private.daily_deliveries set opened_at = null$$);
select pg_temp.sql($$insert into private.daily_deliveries (send_id, user_id, sent_at) select id, '00000000-0000-0000-0000-0000000000c3', day from private.daily_sends where day < current_date$$);
select is(pg_temp.val($$select private.daily_slowed('00000000-0000-0000-0000-0000000000c3')$$), 'true', 'Rien ouvert : ralentie');
select pg_temp.sql($$delete from private.daily_sends where day = current_date$$);
select is(pg_temp.val('select private.send_daily()'), '0', 'Pas de nouvel envoi cette semaine');
select pg_temp.sql($$delete from private.daily_sends$$);
select pg_temp.sql($$insert into public.announcements (title, message, audience, sent_at) values ('Annonce', 'Bonjour à tous', 'all', now())$$);
select is(pg_temp.val('select private.send_daily()'), '0', 'Jour d''annonce : pas de second message');
select is(public.admin_daily_test(), 'L''offre du jour : 5 000 F de moins', 'Essai à soi-même');
select pg_temp.be('c1');
select throws_ok($$select public.admin_daily_test()$$, '42501', null, 'Pas pour un vendeur');
select * from finish();
rollback;
