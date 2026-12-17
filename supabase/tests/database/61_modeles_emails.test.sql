-- ME2 : modèles d'e-mails modifiables (balises, aperçu, enregistrement, retour à l'origine, pied de page, test).
begin;
create extension if not exists pgtap with schema extensions;
select plan(23);
update public.app_settings set value = 'false' where key = 'orders.limit_qty_to_stock';
update public.app_settings set value = '["patron@fasosoft.com"]' where key = 'admin_email.recipients';
update public.app_settings set value = '"https://admin.monmood.bf/admin"' where key = 'admin_email.console_url';
update public.app_settings set value = '{"name":"MON MOOD.","phone":"+22625000000","address":"Ouaga 2000","city":"Ouagadougou"}'
where key = 'shop.identity';

alter sequence public.order_number_seq restart with 1;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'admin@test.bf'),
  ('00000000-0000-0000-0000-0000000000b1', 'vendeur@test.bf'), ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf');
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000b1', id from public.roles where code = 'vendeur';
update public.profiles set whatsapp_e164 = '+22670000001', last_name = 'Ouédraogo', first_name = 'Awa'
where id = '00000000-0000-0000-0000-0000000000c1';
update public.profiles set last_name = 'Kaboré', first_name = 'Issa' where id = '00000000-0000-0000-0000-0000000000b1';
insert into public.products (id, slug, name, status, price_fcfa) values
  ('20000000-0000-0000-0000-000000000001', 'tshirt', 'T-shirt', 'published', 5000);
insert into public.product_variants (id, product_id, sku, size, color_name) values
  ('30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'TS-M', 'M', 'Noir');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select public.admin_email_templates_list()$$, '42501', 'Permission insuffisante.', 'vendeur : liste refusée');
select throws_ok($$select public.admin_email_template_save('order.new', 'x', 'y')$$, '42501', 'Permission insuffisante.',
  'vendeur : enregistrement refusé');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is(jsonb_array_length(public.admin_email_templates_list() -> 'templates'), 16, '16 modèles');
select is((select count(*)::int from jsonb_array_elements(public.admin_email_templates_list() -> 'templates') t
           where (t ->> 'modified')::boolean), 0, 'tous d''origine');
select ok((select t -> 'tags' from jsonb_array_elements(public.admin_email_templates_list() -> 'templates') t
           where t ->> 'event' = 'customer.new') @> '[{"tag":"client.prenom"}]'
          and not (select t -> 'tags' from jsonb_array_elements(public.admin_email_templates_list() -> 'templates') t
           where t ->> 'event' = 'customer.new') @> '[{"tag":"commande.numero"}]', 'balises selon l''action');

-- Modèles d'origine : balises toutes permises et toutes remplacées.
reset role;
select is((select count(*)::int from private.admin_email_catalog() c, private.admin_email_default(c.code) d
           where coalesce(private.bad_tag(c.code, d.subject), private.bad_tag(c.code, d.body)) is not null), 0,
  'modèles d''origine : balises permises');
select is((select count(*)::int from private.admin_email_catalog() c, private.admin_email_default(c.code) d
           where (public.admin_email_preview(c.code, d.subject, d.body) ->> 'body') like '%{{%'), 0,
  'modèles d''origine : tout est remplacé');
set local role authenticated;

-- Aperçu sans commande : exemple fictif.
select is(public.admin_email_preview('order.new', 'Commande {{commande.numero}} de {{client.prenom}}', 'x') ->> 'subject',
  'Commande MM-000131 de Awa', 'aperçu : exemple');
select is(public.admin_email_preview('order.new', 'x', 'x') ->> 'footer',
  E'MON MOOD. · +22625000000 · Ouaga 2000\nE-mail automatique.', 'aperçu : pied de page');

-- Balise inconnue ou hors de l'action.
select throws_ok($$select public.admin_email_template_save('order.new', 'Commande {{commande.numro}}', 'x')$$, '22023',
  '{{commande.numro}} n''existe pas pour « Nouvelle commande d''un client ».', 'balise inconnue');
select throws_ok($$select public.admin_email_template_save('customer.new', 'x', '{{commande.total}}')$$, '22023', null,
  'balise hors de l''action');
select throws_ok($$select public.admin_email_template_save('order.new', ' ', 'x')$$, '22023', 'Objet : 1 à 150 caractères.',
  'objet vide');

select lives_ok($$select public.admin_email_template_save('order.new',
  'Nouvelle commande de {{client.prenom}} · {{commande.total}}',
  E'Bonjour, **{{client.nom_complet}}** vient de commander.\n\n{{commande.articles}}\n\nVille : {{client.ville}}', false)$$,
  'modèle enregistré');
select is((select count(*)::int from jsonb_array_elements(public.admin_email_templates_list() -> 'templates') t
           where (t ->> 'modified')::boolean), 1, 'marqué modifié');
reset role;
select is(private.render_tags('{{avis.commentaire}} {{avis.commentaire}}', '{"avis":{"commentaire":"**x** [a](https://b) \\1"}}', true),
  U&'\E000' || '**x** [a](https://b) \1' || U&'\E001 \E000' || '**x** [a](https://b) \1' || U&'\E001', 'valeur gardée telle quelle');
set local role authenticated;
select lives_ok($$select public.admin_email_footer_save(E'{{boutique.nom}} — {{boutique.ville}}')$$, 'pied de page enregistré');
select throws_ok($$select public.admin_email_footer_save('{{client.nom}}')$$, '22023', null, 'pied de page : boutique seulement');

-- Commande passée dans l'application : le modèle modifié est utilisé.
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select public.admin_create_order('{"user_id":"00000000-0000-0000-0000-0000000000c1"}',
  '[{"product_id":"20000000-0000-0000-0000-000000000001","lines":[{"variant_id":"30000000-0000-0000-0000-000000000001","quantity":2}]}]',
  'pickup', p_channel => 'phone');
reset role;
update public.orders set channel = 'app' where number = 'MM-000001';
set constraints all immediate;
select is((select subject from private.admin_email_outbox where event = 'order.new'),
  'Nouvelle commande de Awa · 10 000 FCFA', 'objet rendu');
select is((select body from private.admin_email_outbox where event = 'order.new'),
  E'Bonjour, **' || U&'\E000' || 'Ouédraogo Awa' || U&'\E001' || E'** vient de commander.\n\n[[articles]]\n\nVille : '
  || U&'\E000' || '—' || U&'\E001', 'texte rendu, valeurs marquées, valeur absente « — »');
select is((select footer || '|' || show_button::text || '|' || jsonb_array_length(articles)
           from private.admin_email_outbox where event = 'order.new'),
  'MON MOOD. — Ouagadougou|false|1', 'pied de page, bouton masqué, articles');
select is((select i ->> 'link' from jsonb_array_elements(public.admin_email_claim(10) -> 'items') i where i ->> 'event' = 'order.new'),
  null, 'sans bouton : pas de lien');

-- Retour à l'origine et test d'un modèle (avec la dernière commande).
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select public.admin_email_template_reset('order.new');
select is((select count(*)::int from jsonb_array_elements(public.admin_email_templates_list() -> 'templates') t
           where (t ->> 'modified')::boolean), 0, 'retour à l''origine');
select public.admin_email_template_test('payment.received');
reset role;
select ok((select subject from private.admin_email_outbox where event = 'payment.received') like 'MON MOOD. · Paiement % · MM-000001',
  'test d''un modèle avec la dernière commande');

select * from finish();
rollback;
