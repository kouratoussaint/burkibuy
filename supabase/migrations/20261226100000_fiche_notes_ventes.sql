-- Fiche article et cartes : nombre de ventes toujours montré, même à zéro (demande du 26/12/2026 à 01:48).
-- Le seuil reste réglable dans la console : 0 = toujours, N = à partir de N ventes.
update public.app_settings set value = '0' where key = 'shop.sales_badge_min' and value = '10';

-- L'application applique elle-même le seuil réglé ; le « 10 » écrit ici rendait un seuil plus bas sans effet.
create or replace function public.product_sales_counts()
returns table (product_id uuid, sold bigint) language sql stable security definer set search_path = '' as $$
  select i.product_id, sum(i.quantity)::bigint
  from public.order_items i
  join public.orders o on o.id = i.order_id
  where o.status <> 'cancelled' and private.product_is_public(i.product_id)
  group by i.product_id
  having sum(i.quantity) >= private.setting_int('shop.sales_badge_min', 0);
$$;

create or replace function private.site_card(i private.site_item)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', i.id, 'slug', i.slug, 'name', i.name, 'brand', i.brand_name, 'thumb', private.product_thumb(i.id),
    'shop_id', i.shop_id, 'shop', i.shop_name, 'shop_city', i.shop_city, 'verified', i.verified,
    'price', i.price, 'regular', i.regular, 'on_promo', i.on_promo, 'varies', i.varies,
    'ends_at', case when i.flash then i.ends_at end,
    -- Part déjà vendue depuis le début de la vente flash ; rien tant que rien n'est vendu.
    'sold_percent', case when i.flash then (
      select case when x.n > 0 then least(round(x.n * 100.0 / (x.n + i.available)), 100)::integer end
      from (select sum(l.quantity) as n from public.order_items l join public.orders o on o.id = l.order_id
            where l.product_id = i.id and o.status <> 'cancelled' and o.created_at >= coalesce(i.starts_at, i.published_at)) x) end,
    'rating', i.rating, 'reviews', i.reviews,
    'sold', case when private.setting_on('shop.sales_badge_cards') and i.sold >= private.setting_int('shop.sales_badge_min', 0) then i.sold end,
    'in_stock', i.in_stock, 'variant_id', i.variant_id, 'today', i.today, 'lead_hours', i.lead_hours);
$$;

create or replace function public.site_product(p_slug text, p_city text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id uuid;
  v jsonb;
begin
  select p.id into v_id from public.products p where p.slug = p_slug or p.id::text = p_slug limit 1;
  with i as materialized (select x as item, x.* from private.site_items(p_city) x),
  me as (select i.* from i where i.id = v_id)
  select private.site_card(me.item) || jsonb_build_object(
    'sold', case when private.setting_on('shop.sales_badge_product') and me.sold >= private.setting_int('shop.sales_badge_min', 0) then me.sold end,
    'description', p.description, 'brand_slug', me.brand_slug, 'available', me.available, 'published_at', p.published_at,
    'path', (select coalesce(jsonb_agg(private.site_category(x.id) order by x.o desc), '[]') from unnest(me.path) with ordinality x (id, o)),
    'variants', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'size', v.size, 'color', v.color_name, 'hex', v.color_hex,
                        'material', v.material, 'available', v.availability = 'available', 'regular', pr.regular, 'price', pr.current_price)
                        order by v.position, v.id), '[]')
                 from public.product_variants v cross join lateral private.variant_price(v.id, now()) pr
                 where v.product_id = me.id and v.archived_at is null and pr.regular is not null),
    'media', (select coalesce(jsonb_agg(jsonb_build_object('path', m.path, 'alt', m.alt_text,
                     'color', (select w.color_name from public.product_variants w where w.id = m.variant_id)) order by m.position, m.created_at), '[]')
              from public.product_media m where m.product_id = me.id and m.kind::text <> 'model_3d'),
    'size_guide', (select jsonb_build_object('title', g.title, 'columns', g.columns, 'rows', g.rows, 'note', g.note) from public.size_guides g
                   where g.product_id = me.id or g.category_id = any (me.path) or (g.product_id is null and g.category_id is null)
                   order by (g.product_id is null), (g.category_id is null), array_position(me.path, g.category_id) limit 1),
    'seller', (select s.card || jsonb_build_object('is_platform', z.is_platform) from private.site_shops(array[me.shop_id]) s join public.shops z on z.id = s.id),
    'return_days', (select greatest(private.setting_int('returns.window_days', 7), coalesce(s.return_days, 0)) from public.shops s where s.id = me.shop_id),
    'pickup', me.pickup,
    'delivery_fee', private.delivery_fee_settings(p_city),
    'same_shop', (select coalesce(jsonb_agg(private.site_card(z.item) order by z.recent desc, z.published_at desc), '[]') from (
                    select i.* from i where i.shop_id = me.shop_id and i.id <> me.id and i.in_stock order by i.recent desc, i.published_at desc limit 6) z),
    'similar', (select coalesce(jsonb_agg(private.site_card(z.item) order by z.near desc, z.recent desc, z.published_at desc), '[]') from (
                  select i.*, (select count(*) from unnest(i.path) c where c = any (me.path)) as near
                  from i where i.path && me.path and i.id <> me.id and i.in_stock and i.shop_id <> me.shop_id
                  order by near desc, i.recent desc, i.published_at desc limit 6) z))
  into v from me join public.products p on p.id = me.id;
  if v is null then
    raise exception 'Cet article n''est plus en vente.' using errcode = 'P0002';
  end if;
  return v;
end;
$$;

-- Conditions d'utilisation, article 9 : phrase approuvée le 26/12/2026 à 01:48 (B59). La ligne sur l'article
-- défectueux disait l'inverse pour les frais de retour : ces mots en sont retirés.
-- Ne touche pas un texte déjà modifié dans la console à cet endroit.
with maj as (
  update public.legal_documents set version = '2026-12-26', published_at = now(), body = replace(body,
    $t$- **Article défectueux ou non conforme** : échange ou remboursement au choix, frais de retour et de nouvel envoi à la charge de la boutique.$t$,
    $t$- **Article défectueux ou non conforme** : échange ou remboursement au choix, nouvel envoi à la charge de la boutique.
- **Transport de l'article rendu** : si votre retour est accepté, le transport de l'article rendu est à votre charge.$t$)
  where id = 'cgu' and version = '2026-12-25.3' and strpos(body, $t$- **Article défectueux ou non conforme** : échange ou remboursement au choix, frais de retour et de nouvel envoi à la charge de la boutique.$t$) > 0
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Article 9 : transport de l''article rendu à la charge du client' from maj;
update public.app_settings set value = '"2026-12-26"'
where key = 'legal.terms_version' and exists (select 1 from public.legal_documents where id = 'cgu' and version = '2026-12-26');
