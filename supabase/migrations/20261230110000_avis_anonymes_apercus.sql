-- =============================================================================
-- Avis : photo du client, avis anonyme au choix ; aperçu sur appui partout (demande du 30/12/2026 à 03:44 ; B88).
--  * product_reviews.anonymous : nom masqué (« A*a Z***o »), initiales à la place de la photo. L'équipe garde le vrai nom.
--  * avatars : une photo de profil n'est lisible par tous que si son propriétaire a un avis en ligne non anonyme.
--  * peek(genre, id, côté) : carte d'un article, d'une boutique, d'une commande ou d'un client, selon les droits.
-- =============================================================================
alter table public.product_reviews add column anonymous boolean not null default false;
comment on column public.product_reviews.anonymous is 'Choix du client : ni photo ni nom lisible à côté de son avis (B88).';

-- « Zongo » devient « Z***o » : première et dernière lettres gardées, une étoile par autre lettre.
create or replace function private.mask_name(p_name text)
returns text language sql immutable set search_path = '' as $$
  select string_agg(case when char_length(w) <= 1 then w when char_length(w) = 2 then left(w, 1) || '*'
                         else left(w, 1) || repeat('*', char_length(w) - 2) || right(w, 1) end, ' ' order by n)
  from regexp_split_to_table(trim(p_name), '\s+') with ordinality t(w, n) where w <> '';
$$;
create or replace function private.review_author(p_user uuid, p_anonymous boolean)
returns text language sql stable security definer set search_path = '' as $$
  select case when p_anonymous
    then coalesce((select nullif(concat_ws(' ', private.mask_name(p.first_name), private.mask_name(p.last_name)), '') from public.profiles p where p.id = p_user), 'Client BurkiBuy')
    else private.review_author(p_user) end;
$$;
create or replace function private.review_initials(p_user uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(upper(concat(left(trim(p.first_name), 1), left(trim(p.last_name), 1))), ''), 'C') from public.profiles p where p.id = p_user;
$$;
create or replace function private.review_avatar(r public.product_reviews)
returns text language sql stable security definer set search_path = '' as $$
  select p.avatar_path from public.profiles p where p.id = r.user_id and not r.anonymous;
$$;
create or replace function private.avatar_is_public(p_path text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles p join public.product_reviews r on r.user_id = p.id
                 where p.avatar_path = p_path and not r.anonymous and r.status = 'visible' and private.product_is_public(r.product_id));
$$;
revoke all on function private.mask_name(text), private.review_author(uuid, boolean), private.review_initials(uuid),
  private.review_avatar(public.product_reviews) from public, anon, authenticated;
revoke all on function private.avatar_is_public(text) from public;
grant execute on function private.avatar_is_public(text) to anon, authenticated;
create policy "avatars: photo des auteurs d'avis non anonymes" on storage.objects for select to anon, authenticated
  using (bucket_id = 'avatars' and private.avatar_is_public(name));

CREATE OR REPLACE FUNCTION public.product_reviews_list(p_product_id uuid, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
                        private.review_author(r.user_id, r.anonymous) as author,
                        (select string_agg(concat_ws(' · ', nullif(l.size, ''), nullif(l.color_name, '')), ', ')
                         from public.order_item_lines l where l.order_item_id = r.order_item_id) as variant
                 from public.review_photos ph join public.product_reviews r on r.id = ph.review_id
                 where r.product_id = p_product_id and r.status = 'visible' and ph.status = 'visible'
                 order by r.created_at desc, ph.position limit 24) s),
    'items', (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
      select r.id, r.rating, r.comment, r.created_at, private.review_author(r.user_id, r.anonymous) as author, private.review_initials(r.user_id) as initials, private.review_avatar(r) as avatar,
             (select string_agg(concat_ws(' · ', nullif(l.size, ''), nullif(l.color_name, '')), ', ')
              from public.order_item_lines l where l.order_item_id = r.order_item_id) as variant,
             r.reply, r.replied_at, private.reply_author(r) as reply_by, private.review_public_photos(r.id) as photos
      from public.product_reviews r
      where r.product_id = p_product_id and r.status = 'visible'
      order by r.created_at desc
      limit least(greatest(coalesce(p_limit, 20), 1), 50) offset greatest(coalesce(p_offset, 0), 0)) x)
  )
  where private.product_is_public(p_product_id);
$function$;

CREATE OR REPLACE FUNCTION public.site_shop(p_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select x.card || jsonb_build_object(
    'description', s.description, 'is_platform', s.is_platform,
    'return_days', greatest(private.setting_int('returns.window_days', 7), coalesce(s.return_days, 0)),
    'rayons', (select coalesce(jsonb_agg(private.site_category(c.id) || jsonb_build_object('count', c.n) order by c.n desc), '[]')
               from (select i.category_id as id, count(*) as n from private.site_items(null, null, array[p_id]) i
                     where i.category_id is not null group by i.category_id) c),
    'avis', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
               select r.id, r.rating, r.comment, r.created_at, r.reply, private.reply_author(r) as reply_by, private.review_author(r.user_id, r.anonymous) as author, private.review_initials(r.user_id) as initials, private.review_avatar(r) as avatar, p.name as product, p.slug
               from public.product_reviews r join public.products p on p.id = r.product_id
               where p.shop_id = p_id and r.status = 'visible' and private.product_is_public(p.id)
               order by r.created_at desc limit 30) r))
  from private.site_shops(array[p_id]) x join public.shops s on s.id = x.id;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_reviews(p_status text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_contact boolean := private.has_permission('customers.read');
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select r.id, r.rating, r.comment, r.status, r.hidden_reason, r.created_at, r.product_id, r.anonymous,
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
             'created_at', o.created_at, 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'city', o.address ->> 'city',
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
$function$;

CREATE OR REPLACE FUNCTION private.get_order_core(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_staff boolean := private.has_permission('orders.read');
begin
  select * into v_order from public.orders where id = p_order_id;
  if not found or (v_order.owner_id is distinct from v_uid and not v_staff) then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'id', v_order.id, 'number', v_order.number, 'status', v_order.status, 'fulfillment', v_order.fulfillment,
    'address', v_order.address, 'contact_phone', v_order.contact_phone, 'note', v_order.note,
    'items_total_fcfa', v_order.items_total_fcfa, 'delivery_fee_fcfa', v_order.delivery_fee_fcfa,
    'total_fcfa', v_order.total_fcfa, 'due_fcfa', private.order_due(v_order.id), 'delivery_apart', v_order.delivery_apart, 'is_sample_pricing', v_order.is_sample_pricing,
    'created_at', v_order.created_at,
    'delivery_date', v_order.delivery_date,
    'paid_fcfa', private.order_paid(v_order.id),
    'balance_fcfa', greatest(private.order_due(v_order.id) - private.order_paid(v_order.id), 0),
    'payments', (select coalesce(jsonb_agg(jsonb_build_object(
                   'id', p.id, 'receipt_number', p.receipt_number, 'amount_fcfa', p.amount_fcfa, 'method', p.method,
                   'reference', p.reference, 'received_at', p.received_at, 'voided', p.voided_at is not null,
                   'void_reason', p.void_reason, 'received_by', private.person_name(p.received_by))
                 order by p.received_at), '[]')
                 from public.payments p where p.order_id = v_order.id),
    'pickup_place', (select value from public.app_settings where key = 'orders.pickup_place'),
    'can_cancel', v_order.owner_id = v_uid
                  and private.order_status_allowed('orders.client_cancel_statuses', v_order.status),
    'can_request_change', v_order.owner_id = v_uid
                  and private.order_status_allowed('orders.change_request_statuses', v_order.status)
                  and not exists (select 1 from public.change_requests r
                                  where r.order_id = v_order.id and r.status = 'pending'),
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', i.id, 'position', i.position, 'product_name', i.product_name, 'title', i.title,
        'quantity', i.quantity, 'total_fcfa', i.total_fcfa, 'techniques', i.techniques,
        'creation_version_id', i.creation_version_id, 'template_version_id', i.template_version_id,
        'version_no', cv.version_no,
        -- Dernière version enregistrée de la création, si elle diffère (proposable en modification).
        'newer_version_no', case when c.current_version_id is distinct from i.creation_version_id
                                 and c.owner_id = v_uid then nv.version_no end,
        'lines', (select coalesce(jsonb_agg(jsonb_build_object('size', l.size, 'color_name', l.color_name,
                    'quantity', l.quantity) order by l.size), '[]')
                  from public.order_item_lines l where l.order_item_id = i.id),
        'product_id', i.product_id,
        -- Avis du client sur cette ligne (lot 7.3) et possibilité d'en donner un.
        'review', (select jsonb_build_object('id', r.id, 'rating', r.rating, 'comment', r.comment,
                                             'status', r.status, 'hidden_reason', r.hidden_reason, 'anonymous', r.anonymous)
                   from public.product_reviews r where r.order_item_id = i.id),
        'can_review', v_order.owner_id = v_uid and v_order.status in ('delivered', 'collected', 'closed')
      ) order by i.position), '[]')
      from public.order_items i
      left join public.creation_versions cv on cv.id = i.creation_version_id
      left join public.creations c on c.id = cv.creation_id
      left join public.creation_versions nv on nv.id = c.current_version_id
      where i.order_id = v_order.id),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('to_status', e.to_status, 'comment', e.comment,
        'created_at', e.created_at) order by e.id), '[]')
      from public.order_events e where e.order_id = v_order.id and (e.client_visible or v_staff)),
    'change_requests', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'message', r.message,
        'status', r.status, 'order_item_id', r.order_item_id, 'price_delta_fcfa', r.price_delta_fcfa,
        'proposed_version_no', pv.version_no, 'decision_note', r.decision_note, 'created_at', r.created_at)
        order by r.created_at desc), '[]')
      from public.change_requests r left join public.creation_versions pv on pv.id = r.proposed_creation_version_id
      where r.order_id = v_order.id)
  );
end;
$function$;

drop function public.submit_review(uuid, integer, text);
CREATE OR REPLACE FUNCTION public.submit_review(p_order_item_id uuid, p_rating integer, p_comment text DEFAULT NULL::text, p_anonymous boolean DEFAULT NULL::boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_item_id uuid;
  v_product uuid;
  v_status public.order_status;
  v_comment text := nullif(trim(coalesce(p_comment, '')), '');
  v_id uuid;
begin
  select i.id, i.product_id, o.status into v_item_id, v_product, v_status
  from public.order_items i join public.orders o on o.id = i.order_id
  where i.id = p_order_item_id and o.owner_id = v_uid;
  if v_item_id is null then
    raise exception 'Article introuvable dans vos commandes.' using errcode = 'P0002';
  end if;
  if v_status not in ('delivered', 'collected', 'closed') then
    raise exception 'Vous pourrez donner votre avis une fois l''article reçu.' using errcode = '22023';
  end if;
  if p_rating is null or p_rating not between 1 and 5 then
    raise exception 'Choisissez une note de 1 à 5.' using errcode = '22023';
  end if;
  if char_length(coalesce(v_comment, '')) > 1000 then
    raise exception 'Commentaire trop long (1 000 caractères au plus).' using errcode = '22023';
  end if;
  insert into public.product_reviews (product_id, order_item_id, user_id, rating, comment, anonymous)
  values (v_product, v_item_id, v_uid, p_rating, v_comment, coalesce(p_anonymous, false))
  on conflict (order_item_id) do update
    set rating = excluded.rating, comment = excluded.comment,
        -- Ancienne application : le choix déjà fait est gardé.
        anonymous = coalesce(p_anonymous, public.product_reviews.anonymous),
        -- Un avis modifié après masquage revient en ligne : l'atelier peut le masquer de nouveau.
        status = 'visible', hidden_reason = null, hidden_by = null
  returning id into v_id;
  return v_id;
end;
$function$;
revoke all on function public.submit_review(uuid, integer, text, boolean) from public, anon;
grant execute on function public.submit_review(uuid, integer, text, boolean) to authenticated;

-- Aperçu sur appui. p_side : 'team' (équipe), 'shop' (le vendeur, sa boutique seulement) ou 'client'.
-- p_id peut être une commande pour un client ou une boutique : l'écran n'a pas toujours leur identifiant.
create or replace function public.peek(p_kind text, p_id uuid, p_side text default 'client')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_team boolean := p_side = 'team';
  v_mine uuid := case when p_side = 'shop' then private.my_shop_id() end;
  v_id uuid := p_id;
  o public.orders;
  v jsonb;
begin
  if coalesce(p_side, '') not in ('team', 'shop', 'client') or coalesce(p_kind, '') not in ('product', 'shop', 'order', 'customer') then
    raise exception 'Aperçu inconnu.' using errcode = '22023';
  end if;
  if v_team and not (private.has_permission('orders.read') or private.has_permission('customers.read') or private.has_permission('catalog.manage')
      or private.has_permission('stock.read') or private.has_permission('payments.record') or private.has_permission('deliveries.manage')
      or private.has_permission('stats.read') or private.has_permission('shops.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;

  if p_kind = 'product' then
    select jsonb_build_object('id', p.id, 'slug', p.slug, 'name', p.name, 'thumb', private.product_thumb(p.id),
             'price_fcfa', coalesce(i.price, p.price_fcfa), 'regular_fcfa', coalesce(i.regular, p.price_fcfa), 'varies', coalesce(i.varies, false),
             'rating', i.rating, 'reviews', coalesce(i.reviews, 0), 'in_stock', coalesce(i.in_stock, false), 'online', i.id is not null,
             'shop', s.name, 'shop_id', s.id, 'verified', s.verified_at is not null, 'city', s.city)
           || case when v_team or p.shop_id = v_mine then jsonb_build_object('sold', coalesce(i.sold, 0), 'status', p.status,
                'stock', (select k.on_hand - k.reserved from public.product_stock k where k.product_id = p.id),
                'can_open', v_mine is not null or private.has_permission('catalog.manage')) else '{}'::jsonb end
      into v
    from public.products p join public.shops s on s.id = coalesce(p.shop_id, '00000000-0000-4000-8000-000000000001')
    left join private.site_items(null, array[p_id]) i on i.id = p.id
    where p.id = p_id and (v_team or p.shop_id = v_mine or i.id is not null);
    return v;
  end if;

  if p_kind = 'order' then
    select * into o from public.orders x where x.id = p_id
      and (v_team or (x.shop_id = v_mine and x.released_at is not null) or (p_side = 'client' and x.owner_id = v_uid));
    if not found then return null; end if;
    if v_team then return public.admin_order_peek(p_id); end if;
    v := private.order_peek_json(p_id) - 'customer_id' || jsonb_build_object('can_open', true);
    if p_side = 'shop' then  -- l'argent des articles, sans la livraison
      v := v || jsonb_build_object('total_fcfa', private.order_due(p_id), 'customer', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client'));
    end if;
    return v;
  end if;

  if p_kind = 'customer' then
    if v_team then
      if exists (select 1 from public.profiles where id = p_id) then return public.admin_customer_peek(p_id, null); end if;
      return public.admin_customer_peek(null, p_id);
    end if;
    -- Vendeur : ce client dans sa boutique seulement, sans téléphone (les coordonnées restent sur la commande en cours).
    select * into o from public.orders x where x.id = p_id and x.shop_id = v_mine and x.released_at is not null;
    if not found then return null; end if;
    return (select jsonb_build_object('name', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client'), 'city', o.address ->> 'city',
              'since', min(x.created_at), 'can_open', false,
              'stats', jsonb_build_object('orders_count', count(*),
                'ordered_fcfa', coalesce(sum(x.items_total_fcfa) filter (where x.status <> 'cancelled'), 0)),
              'reviews_count', (select count(*) from public.product_reviews r join public.products p on p.id = r.product_id
                                where p.shop_id = v_mine and r.user_id = o.owner_id and not r.anonymous))
            from public.orders x where x.shop_id = v_mine and x.owner_id = o.owner_id and x.released_at is not null);
  end if;

  if not exists (select 1 from public.shops where id = v_id) then
    select x.shop_id into v_id from public.orders x where x.id = p_id
      and (v_team or x.shop_id = v_mine or (p_side = 'client' and x.owner_id = v_uid));
  end if;
  select c.card || case when v_team then jsonb_build_object('status', s.status, 'can_open', private.has_permission('shops.read')) else '{}'::jsonb end
    into v from public.shops s join private.site_shops(array[v_id]) c on c.id = s.id where s.id = v_id;
  if v is null and v_team then  -- boutique suspendue ou fermée
    select jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'logo_path', s.logo_path, 'verified', s.verified_at is not null,
             'products', (select count(*) from public.products p where p.shop_id = s.id and p.status = 'published'), 'status', s.status,
             'created_at', s.created_at, 'can_open', private.has_permission('shops.read')) into v
    from public.shops s where s.id = v_id;
  end if;
  return v;
end;
$$;
revoke all on function public.peek(text, uuid, text) from public;
grant execute on function public.peek(text, uuid, text) to anon, authenticated;
