-- Corrections de l'audit de l'application (demande du 26/12/2026 à 08:13), décisions B63 à B65.
--  1. Panier : le même article ajouté deux fois fait une seule ligne, quantité additionnée.
--  2. Avis : le vendeur répond aux avis de ses articles ; chaque réponse porte le nom de qui l'a écrite.
--  3. Fiche article : frais de livraison de la ville du client, lus sans compte.

-- -----------------------------------------------------------------------------
-- 1. Panier
-- -----------------------------------------------------------------------------
create or replace function public.add_to_cart(
  p_product_id uuid,
  p_lines jsonb,
  p_creation_id uuid default null,
  p_template_version_id uuid default null,
  p_techniques jsonb default '{}'
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_version uuid;
  v_title text;
  v_quote jsonb;
  v_id uuid;
  v_set uuid[];
  v_lines jsonb;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if num_nonnulls(p_creation_id, p_template_version_id) > 1 then
    raise exception 'Choisissez une création ou un modèle, pas les deux.' using errcode = '22023';
  end if;
  if p_creation_id is not null then
    select current_version_id, title into v_version, v_title
    from public.creations where id = p_creation_id and owner_id = v_uid;
    if not found then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
    if v_version is null then
      raise exception 'Enregistrez la création avant de l''ajouter au panier.' using errcode = '22023';
    end if;
  elsif p_template_version_id is not null then
    select t.name into v_title from public.template_versions v join public.templates t on t.id = v.template_id
    where v.id = p_template_version_id;
  else
    -- Article de la boutique (D20) : vendu tel quel, à son prix.
    select name into v_title from public.products where id = p_product_id;
  end if;

  -- Validation complète (article, variantes, quantités, techniques, grille) par le devis serveur.
  v_quote := public.compute_quote(p_product_id, p_lines, p_creation_version_id => v_version,
                                  p_template_version_id => p_template_version_id, p_techniques => p_techniques);

  -- Le même article, dans la même option, déjà au panier : la quantité s'ajoute, sans nouvelle ligne.
  if v_version is null and p_template_version_id is null then
    -- Un ajout à la fois par panier : deux appuis rapides ne font pas deux lignes.
    perform pg_advisory_xact_lock(hashtextextended('panier:' || v_uid::text, 0));
    v_set := array(select (v ->> 'variant_id')::uuid from jsonb_array_elements(v_quote -> 'variants') v order by 1);
    select i.id into v_id from public.cart_items i
    where i.owner_id = v_uid and i.product_id = p_product_id and i.creation_version_id is null and i.template_version_id is null
      and array(select l.variant_id from public.cart_item_lines l where l.cart_item_id = i.id order by 1) = v_set
    order by i.created_at limit 1;
    if v_id is not null then
      select jsonb_agg(jsonb_build_object('variant_id', t.id, 'quantity', t.n)) into v_lines
      from (select x.id, sum(x.n)::integer as n
            from (select variant_id as id, quantity as n from public.cart_item_lines where cart_item_id = v_id
                  union all
                  select (v ->> 'variant_id')::uuid, (v ->> 'quantity')::integer from jsonb_array_elements(v_quote -> 'variants') v) x
            group by x.id) t;
      perform private.cart_store(v_id, p_product_id, public.compute_quote(p_product_id, v_lines));
      return v_id;
    end if;
  end if;

  if (select count(*) from public.cart_items where owner_id = v_uid) >= 50 then
    raise exception 'Le panier est plein (50 lignes au plus).' using errcode = '22023';
  end if;
  insert into public.cart_items (owner_id, product_id, creation_version_id, template_version_id, title)
  values (v_uid, p_product_id, v_version, p_template_version_id, coalesce(v_title, 'Article'))
  returning id into v_id;
  perform private.cart_store(v_id, p_product_id, v_quote);
  return v_id;
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. Réponses aux avis
-- -----------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values
  ('marketplace.review_replies', 'boolean', true, 'Les vendeurs répondent aux avis')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values ('marketplace.review_replies', 'true', true)
on conflict (key) do nothing;

-- Les réponses déjà écrites viennent toutes de l'équipe BurkiBuy.
alter table public.product_reviews
  add column reply_from text not null default 'burkibuy' check (reply_from in ('burkibuy', 'shop'));
comment on column public.product_reviews.reply_from is 'Auteur de la réponse : équipe BurkiBuy ou boutique de l''article.';

create function private.reply_author(r public.product_reviews)
returns text language sql stable set search_path = '' as $$
  select case when r.reply is null then null
              when r.reply_from = 'shop' then (select s.name from public.products p join public.shops s on s.id = p.shop_id where p.id = r.product_id)
              else 'BurkiBuy' end;
$$;
revoke all on function private.reply_author(public.product_reviews) from public, anon, authenticated;

create or replace function public.admin_review_reply(p_review_id uuid, p_reply text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reply text := nullif(btrim(coalesce(p_reply, '')), '');
  r public.product_reviews;
  v_first boolean;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_reply is not null and char_length(v_reply) > 500 then
    raise exception 'Réponse : 500 caractères au plus.' using errcode = '22023';
  end if;
  select * into r from public.product_reviews where id = p_review_id for update;
  if not found then
    raise exception 'Avis introuvable.' using errcode = 'P0002';
  end if;
  v_first := r.reply is null and v_reply is not null;
  update public.product_reviews
     set reply = v_reply,
         replied_at = case when v_reply is null then null else now() end,
         replied_by = case when v_reply is null then null else auth.uid() end,
         reply_from = 'burkibuy'
   where id = p_review_id
  returning * into r;
  if v_first and r.status = 'visible' then
    perform private.notify(r.user_id, 'review.replied',
      jsonb_build_object('article', (select name from public.products where id = r.product_id), 'reponse', left(v_reply, 120),
                         'note', r.rating::text, 'commentaire', coalesce(r.comment, ''), 'reponse_complete', v_reply),
      jsonb_build_object('route', '/boutique/produit/' || r.product_id, 'product_id', r.product_id));
  end if;
  return jsonb_build_object('id', r.id, 'reply', r.reply, 'replied_at', r.replied_at);
end;
$$;

-- Le vendeur répond aux avis visibles de ses propres articles. Une réponse de BurkiBuy reste en place.
-- p_reply vide : sa réponse est supprimée. Le client est prévenu à la première réponse seulement.
create function public.seller_review_reply(p_review_id uuid, p_reply text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reply text := nullif(btrim(coalesce(p_reply, '')), '');
  r public.product_reviews;
  v_first boolean;
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  select x.* into r from public.product_reviews x join public.products p on p.id = x.product_id
  where x.id = p_review_id and x.status = 'visible' and p.shop_id in (select private.my_shop_ids())
  for update of x;
  if not found then
    raise exception 'Avis introuvable.' using errcode = 'P0002';
  end if;
  if not private.setting_on('marketplace.review_replies') then
    raise exception 'Les réponses aux avis sont coupées pour le moment.' using errcode = '42501';
  end if;
  if r.reply is not null and r.reply_from = 'burkibuy' then
    raise exception 'BurkiBuy a déjà répondu à cet avis.' using errcode = '22023';
  end if;
  if char_length(v_reply) > 500 then
    raise exception 'Réponse : 500 caractères au plus.' using errcode = '22023';
  end if;
  v_first := r.replied_by is null and v_reply is not null;
  -- replied_by reste après une suppression : le client n'est pas prévenu une seconde fois.
  update public.product_reviews
     set reply = v_reply, replied_at = case when v_reply is null then null else now() end,
         replied_by = coalesce(case when v_reply is null then r.replied_by end, auth.uid()),
         reply_from = case when v_reply is null then 'burkibuy' else 'shop' end
   where id = p_review_id
  returning * into r;
  if v_first then
    perform private.notify(r.user_id, 'review.replied',
      jsonb_build_object('article', (select name from public.products where id = r.product_id), 'reponse', left(v_reply, 120),
                         'note', r.rating::text, 'commentaire', coalesce(r.comment, ''), 'reponse_complete', v_reply),
      jsonb_build_object('route', '/boutique/produit/' || r.product_id, 'product_id', r.product_id));
  end if;
  return jsonb_build_object('id', r.id, 'reply', r.reply, 'replied_at', r.replied_at);
end;
$$;
revoke all on function public.seller_review_reply(uuid, text) from public, anon;
grant execute on function public.seller_review_reply(uuid, text) to authenticated;

create or replace function public.product_reviews_list(p_product_id uuid, p_limit integer default 20, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'average', (select round(avg(rating), 1) from public.product_reviews
                where product_id = p_product_id and status = 'visible'),
    'count', (select count(*) from public.product_reviews where product_id = p_product_id and status = 'visible'),
    'distribution', (select coalesce(jsonb_object_agg(rating, n), '{}') from (
                       select rating, count(*) as n from public.product_reviews
                       where product_id = p_product_id and status = 'visible' group by rating) d),
    'with_photos', (select count(*) from public.product_reviews r
                    where r.product_id = p_product_id and r.status = 'visible'
                      and exists (select 1 from public.review_photos ph where ph.review_id = r.id and ph.status = 'visible')),
    'photos_count', (select count(*) from public.review_photos ph join public.product_reviews r on r.id = ph.review_id
                     where r.product_id = p_product_id and r.status = 'visible' and ph.status = 'visible'),
    -- Bande « Photos des clients » : les 24 plus récentes, chacune avec son avis (la visionneuse l'affiche dessous).
    'photos', (select coalesce(jsonb_agg(s order by s.created_at desc, s.position), '[]') from (
                 select ph.id, ph.path, ph.position, r.created_at, r.id as review_id, r.rating, r.comment,
                        private.review_author(r.user_id) as author,
                        (select string_agg(concat_ws(' · ', nullif(l.size, ''), nullif(l.color_name, '')), ', ')
                         from public.order_item_lines l where l.order_item_id = r.order_item_id) as variant
                 from public.review_photos ph join public.product_reviews r on r.id = ph.review_id
                 where r.product_id = p_product_id and r.status = 'visible' and ph.status = 'visible'
                 order by r.created_at desc, ph.position limit 24) s),
    'items', (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
      select r.id, r.rating, r.comment, r.created_at, private.review_author(r.user_id) as author,
             (select string_agg(concat_ws(' · ', nullif(l.size, ''), nullif(l.color_name, '')), ', ')
              from public.order_item_lines l where l.order_item_id = r.order_item_id) as variant,
             r.reply, r.replied_at, private.reply_author(r) as reply_by, private.review_public_photos(r.id) as photos
      from public.product_reviews r
      where r.product_id = p_product_id and r.status = 'visible'
      order by r.created_at desc
      limit least(greatest(coalesce(p_limit, 20), 1), 50) offset greatest(coalesce(p_offset, 0), 0)) x)
  )
  where private.product_is_public(p_product_id);
$$;

create or replace function public.site_shop(p_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select x.card || jsonb_build_object(
    'description', s.description, 'is_platform', s.is_platform,
    'return_days', greatest(private.setting_int('returns.window_days', 7), coalesce(s.return_days, 0)),
    'rayons', (select coalesce(jsonb_agg(private.site_category(c.id) || jsonb_build_object('count', c.n) order by c.n desc), '[]')
               from (select i.category_id as id, count(*) as n from private.site_items(null, null, array[p_id]) i
                     where i.category_id is not null group by i.category_id) c),
    'avis', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
               select r.id, r.rating, r.comment, r.created_at, r.reply, private.reply_author(r) as reply_by, private.review_author(r.user_id) as author, p.name as product, p.slug
               from public.product_reviews r join public.products p on p.id = r.product_id
               where p.shop_id = p_id and r.status = 'visible' and private.product_is_public(p.id)
               order by r.created_at desc limit 30) r))
  from private.site_shops(array[p_id]) x join public.shops s on s.id = x.id;
$$;

CREATE OR REPLACE FUNCTION public.marketplace_info()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'open_enabled', private.setting_on('marketplace.open_enabled'),
    'badge_enabled', private.setting_on('marketplace.badge_enabled'),
    'pickup_enabled', private.setting_on('marketplace.pickup_enabled'),
    'reports_enabled', private.setting_on('marketplace.reports_enabled'),
    'commission_rate', (select m.commission_rate from private.marketplace m),
    'payout_min_fcfa', greatest(private.setting_int('payouts.min_amount', 5000), 1),
    'payout_delay_hours', greatest(private.setting_int('payouts.delay_hours', 24), 1),
    'review_replies', private.setting_on('marketplace.review_replies'),
    'brand_proposals', private.setting_on('marketplace.brand_proposals'),
    'max_photos', greatest(private.setting_int('marketplace.max_photos', 10), 0));
$function$;

-- -----------------------------------------------------------------------------
-- 3. Frais de livraison affichés sur la fiche : null si la ville n'est pas livrée ; sans ville, le tarif le plus bas.
-- -----------------------------------------------------------------------------
create function public.delivery_fee_for(p_city text default null)
returns integer language sql stable security definer set search_path = '' as $$
  select private.delivery_fee_settings(nullif(btrim(left(p_city, 80)), ''));
$$;
revoke all on function public.delivery_fee_for(text) from public;
grant execute on function public.delivery_fee_for(text) to anon, authenticated;

-- -----------------------------------------------------------------------------
-- 4. Équipe : auteur de chaque réponse ; accueil avec les commandes à confirmer de BurkiBuy et celles des vendeurs
-- -----------------------------------------------------------------------------
create or replace function public.admin_list_reviews(p_status text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_contact boolean := private.has_permission('customers.read');
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select r.id, r.rating, r.comment, r.status, r.hidden_reason, r.created_at, r.product_id,
           r.reply, r.replied_at, private.reply_author(r) as reply_by,
           (select coalesce(jsonb_agg(jsonb_build_object('id', ph.id, 'path', ph.path, 'status', ph.status,
                                                         'hidden_reason', ph.hidden_reason) order by ph.position), '[]')
              from public.review_photos ph where ph.review_id = r.id) as photos,
           p.name as product_name, private.review_author(r.user_id) as author, o.number as order_number,
           private.product_thumb(r.product_id) as thumb,
           jsonb_build_object(
             'id', r.user_id,
             'name', private.person_name(r.user_id),
             'since', pr.created_at,
             'city', (select a.city from public.addresses a where a.user_id = r.user_id order by a.is_default desc limit 1),
             'whatsapp', case when v_contact then pr.whatsapp_e164 end,
             'can_open', v_contact,
             'stats', private.customer_stats(r.user_id),
             'reviews_count', (select count(*) from public.product_reviews x where x.user_id = r.user_id)) as customer,
           jsonb_build_object(
             'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
             'created_at', o.created_at, 'total_fcfa', o.total_fcfa, 'city', o.address ->> 'city',
             'paid_fcfa', private.order_paid(o.id),
             'pay_method', (select pa.method::text from public.payments pa where pa.order_id = o.id and pa.voided_at is null
                            order by pa.received_at desc limit 1),
             'articles', (select coalesce(sum(q.quantity), 0) from public.order_items q where q.order_id = o.id),
             'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                          select private.product_thumb(q.product_id) as path from public.order_items q
                          where q.order_id = o.id order by q.position limit 3) t where t.path is not null),
             'can_open', private.has_permission('orders.read')) as "order"
    from public.product_reviews r
    join public.products p on p.id = r.product_id
    join public.order_items i on i.id = r.order_item_id
    join public.orders o on o.id = i.order_id
    left join public.profiles pr on pr.id = r.user_id
    where p_status is null
       or (p_status in ('visible', 'hidden') and r.status = p_status)
       or (p_status = 'unanswered' and r.reply is null and r.status = 'visible')
       or (p_status = 'answered' and r.reply is not null)
       or (p_status = 'photos' and exists (select 1 from public.review_photos ph where ph.review_id = r.id))
    order by r.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x);
end;
$$;

create or replace function public.console_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_orders boolean := private.has_permission('orders.read');
  v_finance boolean := private.has_permission('stats.finance') or private.has_permission('payments.record');
  v_today date := (now() at time zone 'Africa/Ouagadougou')::date;
  v jsonb := '{}';
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_orders then
    v := v || jsonb_build_object(
      'orders_today', (select count(*) from public.orders
                       where (created_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'to_confirm', (select count(*) from public.orders where status = 'received' and private.is_platform_shop(shop_id)),
      'sellers_to_confirm', (select count(*) from public.orders where status = 'received' and not private.is_platform_shop(shop_id)),
      'late_sellers', (select count(*) from public.orders o where private.order_is_late(o)),
      'to_prepare', (select count(*) from public.orders where status in ('approved', 'production_preparation') and private.is_platform_shop(shop_id)),
      'ready', (select count(*) from public.orders where status in ('ready', 'ready_for_pickup') and handed_by = 'platform'),
      'out_for_delivery', (select count(*) from public.orders where status = 'out_for_delivery' and handed_by = 'platform'),
      'unassigned', (select count(*) from public.orders where fulfillment = 'delivery' and handed_by = 'platform' and courier_id is null
                     and status in ('approved', 'production_preparation', 'ready')),
      'recent', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                   select o.id, o.number, o.status, o.total_fcfa, o.created_at,
                          coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer
                   from public.orders o order by o.created_at desc limit 5) r));
  end if;
  if v_finance then
    v := v || jsonb_build_object(
      'cashed_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and collected_by = 'platform' and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'sales_today', (select coalesce(sum(total_fcfa), 0) from public.orders
                      where status <> 'cancelled' and (created_at at time zone 'Africa/Ouagadougou')::date = v_today));
  end if;
  if private.has_permission('payments.record') then
    v := v || jsonb_build_object('proofs', (select count(*) from public.payment_proofs where status = 'pending'));
  end if;
  if private.has_permission('deliveries.manage') then
    v := v || jsonb_build_object('my_deliveries', (select count(*) from public.orders
      where courier_id = auth.uid() and status in ('approved', 'production_preparation', 'ready', 'out_for_delivery')));
  end if;
  if private.has_permission('stock.read') or private.has_permission('catalog.manage') then
    v := v || jsonb_build_object('low_stock', (select count(*) from public.product_stock s
      join public.products p on p.id = s.product_id and p.status <> 'archived' and private.is_platform_shop(p.shop_id)
      where s.on_hand - s.reserved <= 3));
  end if;
  return v;
end;
$$;
