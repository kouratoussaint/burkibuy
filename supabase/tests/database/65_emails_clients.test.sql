-- E-mails aux clients (D96) : mise en file depuis les notifications, adresse, préférences, rendu à l'envoi, quota,
-- reçu joint, modèles, désabonnement, commande saisie avec e-mail facultatif.
begin;
create extension if not exists pgtap with schema extensions;
select plan(36);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';
update public.app_settings set value = '"https://fasosoft.com/projets/burkibuy/admin/"' where key = 'admin_email.console_url';
update public.app_settings set value = '["equipe@test.bf"]' where key = 'admin_email.recipients';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf', now()), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now());
insert into auth.users (id, is_anonymous) values ('00000000-0000-0000-0000-0000000000d1', true);
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
update public.profiles set whatsapp_e164 = '+22670000001', last_name = 'Ouédraogo', first_name = 'Awa'
where id = '00000000-0000-0000-0000-0000000000c1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt Burkina Fière', 'published', 4000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'BF-M', 'M', 'Noir');
create temp table items as select '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]}]'::jsonb as j;
grant select on items to authenticated;

-- 1. Coupé au déploiement : rien en file.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select public.admin_create_order('{"user_id":"00000000-0000-0000-0000-0000000000c1"}', (select j from items), 'pickup')$$,
  'commande saisie');
reset role;
select is((select count(*)::int from private.client_email_outbox), 0, 'envoi aux clients coupé : rien en file');

-- 2. Activation (console) : réglages contrôlés.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.client_email_settings()$$, '42501', 'Permission insuffisante.', 'vendeur : pas d''accès aux réglages');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.client_email_save('{"enabled":true,"reply_to":"pas-une-adresse"}')$$, '22023',
  'Adresse « Répondre à » invalide.', 'adresse de réponse contrôlée');
select lives_ok($$select public.client_email_save('{"enabled":true,"reply_to":"contact@fasosoft.com","attach_receipt":true,"daily_limit":300,"events":{"promo.announcement":false}}')$$,
  'envoi activé');
select is((select string_agg(e ->> 'code', ',') from jsonb_array_elements(public.client_email_settings() -> 'events') e
           where not (e ->> 'enabled')::boolean), 'promo.announcement', 'annonces coupées par défaut, le reste activé');

-- 3. Commande d'un client avec compte : e-mail « Commande reçue » rendu à l'envoi.
select lives_ok($$select public.admin_create_order('{"user_id":"00000000-0000-0000-0000-0000000000c1"}', (select j from items), 'pickup')$$,
  'deuxième commande');
reset role;
select is((select string_agg(event, ',') from private.client_email_outbox), 'order.received', 'une notification → un e-mail en file');
create temp table c as select public.client_email_claim('orders') as j;
select is((select j -> 'items' -> 0 -> 'to' from c), '["awa@test.bf"]'::jsonb, 'adresse du compte');
select is((select j -> 'items' -> 0 ->> 'subject' from c), 'Votre commande MM-000002 est bien reçue', 'objet rendu');
select ok((select j -> 'items' -> 0 ->> 'body' from c) like E'Bonjour \uE000Awa\uE001,%[[articles]]%',
  'texte : prénom (valeur protégée) et tableau des articles');
select is((select jsonb_array_length(j -> 'items' -> 0 -> 'articles') from c), 1, 'articles joints');
select is((select j -> 'items' -> 0 ->> 'link' from c), 'https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy',
  'bouton « Ouvrir l''application » : lien du Play Store');
select is((select j -> 'items' -> 0 -> 'unsubscribe' from c), 'null'::jsonb, 'e-mail de commande : pas de lien de désabonnement');
select is((select j ->> 'reply_to' from c), 'contact@fasosoft.com', 'adresse de réponse transmise');
select lives_ok($$select public.client_email_done(jsonb_build_array(jsonb_build_object('id', (select (j -> 'items' -> 0 ->> 'id')::bigint from c), 'status', 'sent')))$$,
  'envoi enregistré');
select is((public.mail_quota() ->> 'orders')::int || '/' || (public.mail_quota() ->> 'left'), '1/299', 'quota du jour : 1 envoyé, 299 restants');

-- 4. Commande saisie pour un nouveau client avec e-mail facultatif.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.admin_create_order('{"phone":"76123456","last_name":"Sawadogo","email":"pas valide"}', (select j from items), 'pickup')$$,
  '22023', 'Adresse e-mail du client invalide.', 'e-mail facultatif contrôlé');
select lives_ok($$select public.admin_create_order('{"phone":"76123456","last_name":"Sawadogo","email":"Fatou@Test.bf"}', (select j from items), 'pickup')$$,
  'commande saisie avec e-mail');
select is((public.admin_find_customer('76123456') ->> 'email'), 'fatou@test.bf', 'fiche : adresse facultative enregistrée');
reset role;
select is((public.client_email_claim('orders') -> 'items' -> 0 -> 'to'), '["fatou@test.bf"]'::jsonb, 'e-mail envoyé à l''adresse facultative');

-- 5. Préférences du client : commandes coupées, promotions coupées par défaut.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select is((public.get_my_notification_preferences() ->> 'email') || '/' || (public.get_my_notification_preferences() ->> 'email_promotions'),
  'awa@test.bf/false', 'préférences : adresse du compte, promotions coupées par défaut');
select lives_ok($$select public.set_my_notification_preferences('{"email_orders":false}')$$, 'e-mails de commande coupés');
reset role;
select private.notify('00000000-0000-0000-0000-0000000000c1', 'order.approved', '{"numero":"MM-000002"}',
                      jsonb_build_object('order_id', (select id from public.orders where number = 'MM-000002')));
select private.notify('00000000-0000-0000-0000-0000000000c1', 'alert.back_in_stock', '{"article":"T-shirt Burkina Fière"}', '{}');
select public.client_email_claim('orders');
select public.client_email_claim('promotions');
select is((select string_agg(reason, ' | ' order by id) from private.client_email_outbox where status = 'skipped' and user_id = '00000000-0000-0000-0000-0000000000c1'),
  'E-mails de commande coupés par le client | Promotions coupées par le client', 'choix du client respectés et notés');

-- 6. Promotions acceptées : lien de désabonnement signé, page publique sans connexion.
update public.notification_preferences set email_promotions = true, email_orders = true where user_id = '00000000-0000-0000-0000-0000000000c1';
select private.notify('00000000-0000-0000-0000-0000000000c1', 'alert.back_in_stock', '{"article":"T-shirt Burkina Fière"}', '{}');
create temp table p as select public.client_email_claim('promotions') as j;
select ok((select j -> 'items' -> 0 ->> 'unsubscribe' from p) ~ '^https://fasosoft.com/projets/burkibuy/admin/desabonnement\?t=[0-9a-f]{64}$',
  'lien « Ne plus recevoir ces e-mails »');
create temp table t as select (select token from private.email_tokens where user_id = '00000000-0000-0000-0000-0000000000c1') as token;
grant select on t to anon;
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select is(public.email_unsubscribe((select token from t)), '{"email":"a•••@test.bf","promotions":false}'::jsonb,
  'désabonnement sans connexion, adresse masquée');
select throws_ok($$select public.email_unsubscribe(repeat('0', 64))$$, 'P0002', 'Lien invalide ou expiré.', 'jeton inconnu refusé');
reset role;

-- 7. Paiement reçu : reçu joint (comme le client le voit).
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select public.record_payment((select id from public.orders where number = 'MM-000002'), 3000, 'cash', gen_random_uuid())$$,
  'encaissement');
reset role;
create temp table r as select public.client_email_claim('orders') as j;
select is((select i -> 'receipt' ->> 'amount_fcfa' from r, jsonb_array_elements(j -> 'items') i where i ->> 'event' = 'payment.received'),
  '3000', 'reçu PDF : données du reçu jointes');
select is((select i ->> 'footer' from r, jsonb_array_elements(j -> 'items') i where i ->> 'event' = 'payment.received'),
  'BurkiBuy · WhatsApp +22667402044', 'pied de page : ville absente retirée');

-- 8. Modèles : balises contrôlées, aperçu, programme de fidélité en pause.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select throws_ok($$select public.client_email_template_save('order.received', 'Commande {{commande.lien}}', 'x')$$, '22023',
  '{{commande.lien}} n''existe pas pour « Commande reçue ».', 'balise réservée à l''équipe refusée');
select is(public.client_email_preview('alert.price_drop', 'Baisse : {{article.nom}}', 'x') ->> 'subject', 'Baisse : T-shirt Ouaga Vibes',
  'aperçu avec un exemple');
select lives_ok($$select public.client_email_template_test('order.received')$$, 'essai envoyé à l''équipe');
reset role;
update public.app_settings set value = jsonb_set(value, '{enabled}', 'false') where key = 'loyalty.config';
select ok(position('points' in private.client_email_render('order.received', private.client_email_sample('order.received')) ->> 'body') = 0,
  'fidélité en pause : la ligne des points disparaît');

-- 9. Console : e-mails d'un client ; l'adresse d'un compte ne se change pas.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((public.admin_customer_emails('00000000-0000-0000-0000-0000000000c1') ->> 'source'), 'compte', 'fiche client : adresse du compte');
select throws_ok($$select public.admin_set_customer_email('00000000-0000-0000-0000-0000000000c1', 'autre@test.bf')$$, '22023',
  'Ce client a un compte : son adresse est celle de connexion, il la change lui-même.', 'adresse d''un compte non modifiable');
reset role;

select * from finish();
rollback;
