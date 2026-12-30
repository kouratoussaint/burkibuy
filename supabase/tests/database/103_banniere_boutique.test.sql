-- Bannière de boutique et catégories regroupées (20261230180000).
begin;
create extension if not exists pgtap with schema extensions;
select plan(25);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'super@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'awa@test.bf', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'autre@test.bf', now());
insert into public.user_roles (user_id, role_id) select '00000000-0000-0000-0000-0000000000a1', id from public.roles where code = 'super_admin';
insert into public.shops (id, owner_id, name, seller_type, city) values
  ('50000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'Awa Mode', 'individual', 'Ouagadougou');
insert into public.shop_private (shop_id, whatsapp_e164) values ('50000000-0000-4000-8000-000000000001', '+22670000001') on conflict do nothing;
insert into storage.objects (bucket_id, name) values
  ('catalog-public', 'boutiques/50000000-0000-4000-8000-000000000001/a.jpg'), ('catalog-public', 'boutiques/50000000-0000-4000-8000-000000000001/b.jpg');
create function pg_temp.as_user(p text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true) $$;
create function pg_temp.up(p text) returns void language sql as
$$ select public.update_shop('50000000-0000-4000-8000-000000000001', jsonb_build_object('banner_path', p)) $$;
create function pg_temp.seen() returns text language sql as $$ select public.site_shop('50000000-0000-4000-8000-000000000001') ->> 'banner' $$;
create function pg_temp.on(k text, v text) returns void language sql security definer as $$ update public.app_settings set value = v::jsonb where key = k $$;

select pg_temp.as_user('c1');
select is(public.my_shop() ->> 'banner_state', 'on', 'Vendeur : bannière possible');
select is(pg_temp.seen(), null, 'Sans bannière : rien');
select lives_ok($$select pg_temp.up('boutiques/50000000-0000-4000-8000-000000000001/a.jpg')$$, 'Le vendeur pose sa bannière');
select is(pg_temp.seen(), 'boutiques/50000000-0000-4000-8000-000000000001/a.jpg', 'En ligne tout de suite');
select throws_ok($$select pg_temp.up('boutiques/50000000-0000-4000-8000-000000000001/absente.jpg')$$, '22023', null, 'Fichier absent : refus');
select throws_ok($$select pg_temp.up('boutiques/50000000-0000-4000-8000-000000000009/a.jpg')$$, '22023', null, 'Dossier d''une autre boutique : refus');
select lives_ok($$select pg_temp.up('boutiques/50000000-0000-4000-8000-000000000001/b.jpg')$$, 'Changer');
select ok(exists (select 1 from private.pending_file_erasure where path like '%/a.jpg'), 'L''ancienne image est à effacer');
select lives_ok($$select public.update_shop('50000000-0000-4000-8000-000000000001', '{"city": "Koudougou"}')$$, 'Autre réglage');
select is(pg_temp.seen(), 'boutiques/50000000-0000-4000-8000-000000000001/b.jpg', 'La bannière ne bouge pas');

select pg_temp.on('marketplace.banners_verified_only', 'true');
select is(pg_temp.seen(), null, 'Réservée aux boutiques vérifiées : plus visible');
select is(public.my_shop() ->> 'banner_state', 'verified_only', 'Le vendeur sait pourquoi');
select throws_ok($$select pg_temp.up('boutiques/50000000-0000-4000-8000-000000000001/a.jpg')$$, '22023', null, 'Ajout refusé sans badge');
update public.shops set verified_at = now() where id = '50000000-0000-4000-8000-000000000001';
select isnt(pg_temp.seen(), null, 'Boutique vérifiée : visible, elle avait été gardée');
select pg_temp.on('marketplace.banners_enabled', 'false');
select is(pg_temp.seen(), null, 'Tout coupé : plus visible');
select is(public.my_shop() ->> 'banner_state', 'off', 'État coupé');
select pg_temp.on('marketplace.banners_enabled', 'true');

select pg_temp.as_user('c2');
select throws_ok($$select pg_temp.up(null)$$, '42501', null, 'Un autre compte ne la touche pas');
select throws_ok($$select public.admin_remove_shop_banner('50000000-0000-4000-8000-000000000001', 'Non')$$, '42501', null, 'Retrait : équipe seulement');
select pg_temp.as_user('a1');
select throws_ok($$select public.admin_remove_shop_banner('50000000-0000-4000-8000-000000000001', ' ')$$, '22023', null, 'Motif obligatoire');
select lives_ok($$select public.admin_remove_shop_banner('50000000-0000-4000-8000-000000000001', 'Numéro affiché')$$, 'Retrait par l''équipe');
select is(pg_temp.seen(), null, 'Retirée');
select ok(exists (select 1 from public.notifications where user_id = '00000000-0000-0000-0000-0000000000c1' and template_code = 'shop.banner_removed' and body like '%Motif : Numéro affiché.%'), 'Vendeur prévenu, avec le motif');
select ok(private.shop_history('50000000-0000-4000-8000-000000000001', 9) @> '[{"kind": "banner_removed"}]', 'Noté dans l''historique');
select ok(not has_column_privilege('anon', 'public.shops', 'banner_path', 'select'), 'Colonne non lisible directement');

-- Catégories regroupées par catégorie principale.
insert into public.products (slug, name, shop_id, category_id, price_fcfa)
select 'g' || row_number() over (), 'G' || row_number() over (), '50000000-0000-4000-8000-000000000001', c.id, 1000
from (select id from public.categories where parent_id = (select id from public.categories where parent_id is null and status = 'published' order by position limit 1) and status = 'published' order by position limit 2) c;
insert into public.product_variants (product_id, sku, options) select id, 'SKU-' || upper(slug), '[]' from public.products where shop_id = '50000000-0000-4000-8000-000000000001';
update public.products set status = 'published', published_at = now() where shop_id = '50000000-0000-4000-8000-000000000001';
select is(jsonb_array_length(public.site_shop('50000000-0000-4000-8000-000000000001') -> 'groups') || '/' || jsonb_array_length(public.site_shop('50000000-0000-4000-8000-000000000001') -> 'rayons')
  || '/' || (public.site_shop('50000000-0000-4000-8000-000000000001') -> 'groups' -> 0 ->> 'count'), '1/2/2', 'Deux types, une seule catégorie principale');
select * from finish();
rollback;
