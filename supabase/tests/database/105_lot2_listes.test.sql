-- Lot 2 (20261230200000) : listes, suppression en groupe, filtres.
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000b1', 'client@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'issa@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.shops (id, owner_id, name, seller_type, city) values
  ('50000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Awa Mode', 'individual', 'Ouagadougou'),
  ('50000000-0000-4000-8000-000000000002', '00000000-0000-0000-0000-0000000000c2', 'Faso Électro', 'individual', 'Bobo-Dioulasso');
insert into public.categories (id, slug, name, status) values ('c0000000-0000-4000-8000-000000000001', 'lot2', 'Lot 2', 'published');
insert into public.products (id, shop_id, slug, name, category_id, price_fcfa, status, published_at)
select ('70000000-0000-4000-8000-00000000000' || n)::uuid, ('50000000-0000-4000-8000-00000000000' || b)::uuid, 'lot2-' || n, nom, 'c0000000-0000-4000-8000-000000000001', prix, 'published', now()
from (values (1, 1, 'Lot2 vendu', 9000), (2, 1, 'Lot2 jamais vendu', 5000), (3, 1, 'Lot2 retiré', 7000), (4, 2, 'Lot2 radio', 3000)) v (n, b, nom, prix);
insert into public.product_stock (product_id, on_hand) select id, case when slug = 'lot2-4' then 0 else 5 end from public.products where slug like 'lot2-%'
on conflict (product_id) do update set on_hand = excluded.on_hand;
insert into public.orders (id, number, owner_id, shop_id, status, fulfillment, items_total_fcfa, total_fcfa, contact_phone, created_at, idempotency_key)
values ('80000000-0000-4000-8000-000000000001', 'BB-900001', '00000000-0000-0000-0000-0000000000b1', '50000000-0000-4000-8000-000000000001', 'cancelled', 'pickup', 9000, 9000, '+22670000001', '2026-12-20 12:00+00', gen_random_uuid());
-- Une ligne de commande sans son devis : seul le lien avec l'article compte ici.
set local session_replication_role = replica;
insert into public.order_items (order_id, product_id, product_name, title, quantity, quote_id, price_detail, total_fcfa, position)
values ('80000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000001', 'Lot2 vendu', 'Lot2 vendu', 1, gen_random_uuid(), '{}', 9000, 1);
set local session_replication_role = origin;
create function pg_temp.be(p text) returns void language sql as
$$ select set_config('request.jwt.claims', format('{"sub": "00000000-0000-0000-0000-0000000000%s", "role": "authenticated"}', p), true) $$;
create function pg_temp.names(p jsonb) returns text language sql as
$$ select string_agg(x ->> 'name', ', ' order by o) from jsonb_array_elements(p) with ordinality t (x, o) $$;

select pg_temp.be('a1');
update public.products set withdrawn_at = now(), withdrawn_reason = 'Interdit', status = 'draft' where slug = 'lot2-3';
select is(pg_temp.names(public.admin_list_products('lot2', p_sort => 'price_desc') -> 'items'), 'Lot2 vendu, Lot2 retiré, Lot2 jamais vendu, Lot2 radio', 'Toutes les boutiques, triées par prix');
select is(pg_temp.names(public.admin_list_products('lot2', p_shop_ids => array['50000000-0000-4000-8000-000000000002']::uuid[]) -> 'items'), 'Lot2 radio', 'Filtre par boutique');
select is(pg_temp.names(public.admin_list_products('lot2', 'out') -> 'items'), 'Lot2 radio', 'En rupture');
select is(public.admin_list_products('lot2') #>> '{counts,published}', '3', 'Compteurs');
select is((public.admin_list_products('lot2') #>> '{items,0,can_edit}')::boolean, private.staff_edits_shop('50000000-0000-4000-8000-000000000001'), 'Droit de modifier, article d''un vendeur');
select throws_ok($$select public.admin_list_products(p_sort => 'x')$$, '22023', 'Tri inconnu.', 'Tri inconnu refusé');

select pg_temp.be('c1');
select throws_ok($$select public.admin_list_products()$$, '42501', 'Permission insuffisante.', 'Un vendeur ne lit pas la liste de l''équipe');
select is(public.products_delete_preview(array(select id from public.products where slug in ('lot2-1', 'lot2-2', 'lot2-3'))), '{"deleted": 1, "archived": 1, "kept": 1}'::jsonb, 'Annonce avant de supprimer');
select throws_ok($$select public.products_delete_preview(array['70000000-0000-4000-8000-000000000004']::uuid[])$$, '42501', 'Un article choisi n''est pas à vous.', 'Pas l''article d''un autre');
select throws_ok($$select public.admin_bulk_products(array['70000000-0000-4000-8000-000000000004']::uuid[], 'delete')$$, '42501', 'Un article choisi n''est pas à vous.', 'Ne supprime pas l''article d''un autre');
select is(public.admin_bulk_products(array(select id from public.products where slug in ('lot2-1', 'lot2-2', 'lot2-3')), 'delete'), '{"done": 1, "archived": 1, "skipped": ["Lot2 retiré"]}'::jsonb, 'Supprime, archive, laisse');
select is((select status::text from public.products where slug = 'lot2-1'), 'archived', 'Déjà vendu : archivé');
select is((select count(*)::integer from public.products where slug = 'lot2-2'), 0, 'Jamais vendu : supprimé');
select is((public.admin_bulk_products(array['70000000-0000-4000-8000-000000000001']::uuid[], 'restore') ->> 'done')::integer, 1, 'Restaurer');
select is((select status::text from public.products where slug = 'lot2-1'), 'draft', 'Restauré en brouillon');

select pg_temp.be('a1');
select is(jsonb_array_length(public.admin_list_orders(p_search => 'BB-900001', p_from => '2026-12-20', p_to => '2026-12-20') -> 'items'), 1, 'Commandes du jour');
select is(jsonb_array_length(public.admin_list_orders(p_search => 'BB-900001', p_from => '2026-12-21') -> 'items'), 0, 'Commandes après le jour');
select is(public.admin_list_orders(p_search => 'BB-900001') #>> '{items,0,shop_id}', '50000000-0000-4000-8000-000000000001', 'Boutique de la commande');
select is(public.admin_list_customers('client@test.bf', p_filter => 'buyers') ->> 'total', '1', 'Clients qui ont commandé');
select is(public.admin_list_customers('client@test.bf', p_filter => 'suspended') ->> 'total', '0', 'Clients suspendus');
select throws_ok($$select public.admin_list_customers(p_filter => 'x')$$, '22023', 'Filtre inconnu.', 'Filtre inconnu refusé');
select ok(not has_function_privilege('anon', 'public.admin_list_products(text, text, uuid[], uuid[], text, integer, integer)', 'execute')
      and not has_function_privilege('anon', 'public.products_delete_preview(uuid[])', 'execute'), 'Fermé aux visiteurs');
select * from finish();
rollback;
