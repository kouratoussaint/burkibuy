-- Lot V1-A : boutiques des vendeurs et droits par boutique (B5 à B19).
begin;
create extension if not exists pgtap with schema extensions;
select plan(64);

insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'gerant@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'mariam@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c4', 'client@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a2', id from public.roles where code = 'manager';

create function pg_temp.as_user(p text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.shop(p_owner text) returns uuid language sql security definer as
$$ select id from public.shops where owner_id = ('00000000-0000-0000-0000-0000000000' || p_owner)::uuid and status <> 'closed' $$;

-- 1. Boutique de BurkiBuy.
select is((select count(*)::int from public.shops where is_platform and status = 'open'), 1, 'BurkiBuy a sa boutique');
select is((select count(*)::int from public.products where shop_id <> '00000000-0000-4000-8000-000000000001'), 0,
  'Les articles existants appartiennent à BurkiBuy');

-- 2. Ouvrir une boutique.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated","is_anonymous":true}';
select throws_ok($$select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', true)$$, '42501', NULL, 'Invité : pas de boutique');
select pg_temp.as_user('c1');
select throws_ok($$select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '+22670000001', false)$$, '22023', NULL, 'Conditions des vendeurs obligatoires');
select throws_ok($$select public.open_shop('Burki Buy officiel', 'individual', 'Bobo-Dioulasso', '+22670000001', true)$$, '22023', NULL, 'Nom BurkiBuy réservé');
select throws_ok($$select public.open_shop('Awa Mode', 'individual', 'Bobo-Dioulasso', '70000001', true)$$, '22023', NULL, 'WhatsApp vérifié');
select lives_ok($$select public.open_shop('  Awa   Mode ', 'individual', 'Bobo-Dioulasso', '+22670000001', true, 'Belleville', null, true)$$, 'Inscription libre');
select is((select status || ':' || name from public.shops where id = pg_temp.shop('c1')), 'open:Awa Mode', 'Boutique ouverte tout de suite');
select throws_ok($$select public.open_shop('Autre', 'individual', 'Bobo-Dioulasso', '+22670000001', true)$$, '23505', NULL, 'Une boutique par compte');
select pg_temp.as_user('c2');
select throws_ok($$select public.open_shop('AWA MODE', 'individual', 'Banfora', '+22670000002', true)$$, '23505', NULL, 'Nom déjà pris');
select lives_ok($$select public.open_shop('Issa Tech', 'company', 'Banfora', '+22670000002', true)$$, 'Seconde boutique');

-- 3. Lecture : vitrine publique, rien de plus.
select throws_ok($$select owner_id from public.shops$$, '42501', NULL, 'Propriétaire non lisible');
select throws_ok($$select * from public.shop_private$$, '42501', NULL, 'WhatsApp et commission non lisibles');
select throws_ok($$select * from public.shop_documents$$, '42501', NULL, 'Pièces non lisibles');
select throws_ok($$update public.shops set verified_at = now()$$, '42501', NULL, 'Un vendeur ne se donne pas le badge');
reset role;
set local role anon;
select is((select count(*)::int from (select id, name, verified_at from public.shops) s), 3, 'Visiteur : boutiques ouvertes');
reset role;
set local role authenticated;

-- 4. Réglages.
select pg_temp.as_user('c1');
select throws_ok($$select public.update_shop(pg_temp.shop('c1'), '{"return_days": 3}')$$, '22023', NULL, 'Retours : jamais moins que le délai commun');
select lives_ok($$select public.update_shop(pg_temp.shop('c1'), '{"return_days": 14, "description": "Robes"}')$$, 'Retours : plus long accepté');
select throws_ok($$select public.update_shop(pg_temp.shop('c1'), '{"verified_at": "2026-12-25"}')$$, '22023', NULL, 'Champ interdit refusé');
select throws_ok($$select public.update_shop(pg_temp.shop('c2'), '{"description": "x"}')$$, '42501', NULL, 'Pas la boutique d''un autre');

-- 5. Équipe.
select lives_ok($$select public.invite_shop_member(pg_temp.shop('c1'), 'Mariam@test.bf', 'vendeur')$$, 'Invitation par e-mail');
select lives_ok($$select public.invite_shop_member(pg_temp.shop('c1'), 'inconnu@test.bf', 'manager')$$, 'Même réponse sans compte');
select throws_ok($$select public.invite_shop_member(pg_temp.shop('c1'), 'x@test.bf', 'super_admin')$$, '22023', NULL, 'Rôle d''administration refusé');
select pg_temp.as_user('c4');
select is(public.my_shop_invitations(), '[]'::jsonb, 'Une autre personne ne voit pas l''invitation');
select pg_temp.as_user('c3');
select is(jsonb_array_length(public.my_shop_invitations()), 1, 'La personne invitée la voit');
select ok(not private.has_shop_permission(pg_temp.shop('c1'), 'orders.read'), 'Aucun droit avant d''accepter');
select lives_ok($$select public.answer_shop_invitation((public.my_shop_invitations() -> 0 ->> 'id')::uuid, true)$$, 'Invitation acceptée');
select ok(private.has_shop_permission(pg_temp.shop('c1'), 'orders.manage') and private.has_shop_permission(pg_temp.shop('c1'), 'stock.manage'),
  'Vendeur(se) : commandes et stock de sa boutique');
select ok(not private.has_shop_permission(pg_temp.shop('c1'), 'catalog.manage') and not private.has_shop_permission(pg_temp.shop('c1'), 'customers.read')
  and not private.has_shop_permission(pg_temp.shop('c1'), 'shop.manage'), 'Ni catalogue, ni fichier clients, ni équipe');
select ok(not private.has_shop_permission(pg_temp.shop('c2'), 'orders.read'), 'Aucun droit dans une autre boutique');
select is((select count(*)::int from public.my_permissions()), 0, 'Aucun droit dans la console BurkiBuy');
select throws_ok($$select public.shop_team(pg_temp.shop('c1'))$$, '42501', NULL, 'L''équipe est gérée par le propriétaire');
reset role;
insert into public.role_permissions (role_id, permission_code) select id, 'settings.manage' from public.roles where code = 'vendeur';
set local role authenticated;
select ok(not private.has_shop_permission(pg_temp.shop('c1'), 'settings.manage'), 'Un rôle élargi ne déborde pas dans la boutique');
select pg_temp.as_user('c1');
select lives_ok($$select public.set_shop_member_role(pg_temp.shop('c1'), '00000000-0000-0000-0000-0000000000c3', 'manager')$$, 'Changement de rôle');
select ok(private.has_shop_permission(pg_temp.shop('c1'), 'shop.manage') and not private.has_permission('orders.read'),
  'Propriétaire : tout dans sa boutique, rien dans la console');

-- 6. Badge et pièces.
select throws_ok($$select public.request_shop_badge(pg_temp.shop('c1'), 'individual',
  jsonb_build_array(jsonb_build_object('kind', 'id_front', 'path', pg_temp.shop('c1') || '/recto.jpg')))$$, '22023', NULL, 'Pièce non envoyée refusée');
select lives_ok($$insert into storage.objects (bucket_id, name) values ('shop-documents', pg_temp.shop('c1') || '/recto.jpg')$$, 'Dépôt dans son dossier');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('shop-documents', pg_temp.shop('c2') || '/recto.jpg')$$, '42501', NULL,
  'Pas dans le dossier d''un autre');
select throws_ok($$select public.request_shop_badge(pg_temp.shop('c1'), 'company',
  jsonb_build_array(jsonb_build_object('kind', 'id_front', 'path', pg_temp.shop('c1') || '/recto.jpg')), 'Awa SARL')$$, '22023', NULL, 'Entreprise : RCCM ou IFU');
select lives_ok($$select public.request_shop_badge(pg_temp.shop('c1'), 'individual',
  jsonb_build_array(jsonb_build_object('kind', 'id_front', 'path', pg_temp.shop('c1') || '/recto.jpg')))$$, 'Demande de badge');
select pg_temp.as_user('c3');
select is((select count(*)::int from storage.objects where bucket_id = 'shop-documents'), 0, 'Gérant de la boutique : pièces invisibles');
select pg_temp.as_user('a2');
select throws_ok($$select public.admin_badge_requests()$$, '42501', NULL, 'Gérant(e) BurkiBuy : pas de contrôle des pièces');
select pg_temp.as_user('a1');
select is((select count(*)::int from storage.objects where bucket_id = 'shop-documents'), 0, 'Contrôle : pièce illisible tant qu''elle n''est pas ouverte');
select is(public.admin_open_shop_document((public.admin_badge_requests() -> 0 -> 'documents' -> 0 ->> 'id')::uuid), pg_temp.shop('c1') || '/recto.jpg',
  'Ouverture d''une pièce');
select is((select count(*)::int from storage.objects where bucket_id = 'shop-documents'), 1, 'Pièce lisible après ouverture');
select throws_ok($$select public.admin_decide_badge((public.admin_badge_requests() -> 0 ->> 'id')::uuid, false)$$, '22023', NULL, 'Refus : motif obligatoire');
select lives_ok($$select public.admin_decide_badge((public.admin_badge_requests() -> 0 ->> 'id')::uuid, true)$$, 'Badge accordé');
reset role;
select is((select count(*)::int from private.audit_logs where entity = 'public.shop_documents' and action = 'open'), 1, 'Ouverture inscrite au journal');
select ok((select verified_at is not null from public.shops where id = pg_temp.shop('c1')), 'Boutique vérifiée');

-- 7. Articles : publication libre, retrait, suspension.
insert into public.products (id, slug, name, price_fcfa, status, shop_id) values
  ('10000000-0000-0000-0000-000000000001', 'robe-awa', 'Robe', 18000, 'published', pg_temp.shop('c1')),
  ('10000000-0000-0000-0000-000000000002', 'cigarette-awa', 'Cigarette électronique', 9000, 'published', pg_temp.shop('c1'));
select ok(private.product_is_public('10000000-0000-0000-0000-000000000001'), 'Article en ligne sans vérification');
set local role authenticated;
select pg_temp.as_user('c4');
select lives_ok($$select public.report_shop(pg_temp.shop('c1'), 'forbidden', null, '10000000-0000-0000-0000-000000000002')$$, 'Signalement par un client');
select throws_ok($$select public.admin_handle_report(gen_random_uuid(), 'dismiss')$$, '42501', NULL, 'Un client ne traite pas les signalements');
select pg_temp.as_user('a1');
select lives_ok($$select public.admin_handle_report((public.admin_shop_reports() -> 0 ->> 'id')::uuid, 'remove_product', 'Produit interdit')$$, 'Article retiré');
reset role;
select throws_ok($$update public.products set status = 'published' where id = '10000000-0000-0000-0000-000000000002'$$, '22023', NULL, 'Article retiré : pas de remise en ligne');
set local role authenticated;
select lives_ok($$select public.admin_set_shop_suspended(pg_temp.shop('c1'), true, 'Fraude')$$, 'Suspension');
select ok(not private.product_is_public('10000000-0000-0000-0000-000000000001'), 'Boutique suspendue : articles hors ligne');
select lives_ok($$select public.admin_set_shop_suspended(pg_temp.shop('c1'), false)$$, 'Réouverture');
select ok(private.product_is_public('10000000-0000-0000-0000-000000000001') and not private.product_is_public('10000000-0000-0000-0000-000000000002'),
  'Réouverture : articles de nouveau en ligne, sauf l''article retiré');

select pg_temp.as_user('a2');
select throws_ok($$update public.products set withdrawn_at = null, withdrawn_reason = null where id = '10000000-0000-0000-0000-000000000002'$$, '42501', NULL,
  'Gérant(e) : ne lève pas un retrait');
reset role;
select ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'private' and p.proname in ('close_shop', 'suspend_shop', 'shop_commission_rate', 'log_shop')
    and has_function_privilege('authenticated', p.oid, 'execute')), 'Fonctions internes non appelables');
set local role authenticated;
select pg_temp.as_user('a1');

-- 8. Commission par boutique.
select public.admin_set_commission(8);
select public.admin_set_commission(5.5, pg_temp.shop('c2'));
reset role;
select is((select array[private.shop_commission_rate(pg_temp.shop('c1')), private.shop_commission_rate(pg_temp.shop('c2')),
  private.shop_commission_rate('00000000-0000-4000-8000-000000000001')]), array[8, 5.5, 0]::numeric[], 'Taux général, taux propre, BurkiBuy sans commission');

-- 9. Fermeture : pièces effacées.
set local role authenticated;
select pg_temp.as_user('c1');
select lives_ok($$select public.close_my_shop(pg_temp.shop('c1'), 'FERMER')$$, 'Fermeture par le propriétaire');
reset role;
select ok(exists (select 1 from private.pending_file_erasure where bucket = 'shop-documents')
  and not exists (select 1 from public.shop_documents) and not exists (select 1 from public.shop_members)
  and not private.product_is_public('10000000-0000-0000-0000-000000000001'),
  'Fermeture : pièces à effacer, équipe retirée, articles hors ligne');

-- 10. Compte supprimé : la boutique ferme.
delete from auth.users where id = '00000000-0000-0000-0000-0000000000c2';
select is((select status from public.shops where name = 'Issa Tech'), 'closed', 'Compte supprimé : boutique fermée');

select * from finish();
rollback;
