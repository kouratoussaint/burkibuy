-- =============================================================================
-- Jalon 7 · Lot 7.3 — Avis clients (D20)
-- Un avis par article commandé et reçu (commande livrée, retirée ou terminée) : note de 1 à 5,
-- commentaire facultatif ; le client peut le modifier ou le retirer. L'atelier (catalog.manage) peut
-- masquer un avis, avec un motif communiqué au client. Lecture publique des avis visibles, avec le
-- prénom et l'initiale du nom seulement ; moyenne et nombre d'avis par article.
-- =============================================================================

create table public.product_reviews (
  id            uuid primary key default gen_random_uuid(),
  product_id    uuid not null references public.products (id) on delete cascade,
  order_item_id uuid not null unique references public.order_items (id) on delete cascade,
  user_id       uuid not null references auth.users (id) on delete cascade,
  rating        smallint not null check (rating between 1 and 5),
  comment       text check (char_length(comment) between 1 and 1000),
  status        text not null default 'visible' check (status in ('visible', 'hidden')),
  hidden_reason text check (char_length(hidden_reason) <= 300),
  hidden_by     uuid references auth.users (id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  check ((status = 'hidden') = (hidden_reason is not null))
);
comment on table public.product_reviews is 'Avis clients (lot 7.3) : écriture par RPC, lecture publique par RPC.';
create index product_reviews_product_idx on public.product_reviews (product_id, created_at desc) where status = 'visible';
create trigger product_reviews_updated_at before update on public.product_reviews
  for each row execute function private.set_updated_at();
create trigger audit_product_reviews after update or delete on public.product_reviews
  for each row execute function private.audit_row();

alter table public.product_reviews enable row level security;
create policy "avis: les siens ou équipe catalogue" on public.product_reviews for select to authenticated
  using (user_id = (select auth.uid()) or (select private.has_permission('catalog.manage')));
revoke all on public.product_reviews from anon, authenticated;
grant select on public.product_reviews to authenticated;

-- Nom affiché : prénom et initiale du nom (aucune autre donnée du client).
create or replace function private.review_author(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(nullif(trim(concat_ws(' ', p.first_name,
           case when nullif(trim(p.last_name), '') is not null then upper(left(trim(p.last_name), 1)) || '.' end)), ''),
         'Client MON MOOD.')
  from public.profiles p where p.id = p_user;
$$;
revoke all on function private.review_author(uuid) from public;

-- -----------------------------------------------------------------------------
-- Lecture publique
-- -----------------------------------------------------------------------------
create or replace function public.product_rating_summaries()
returns table (product_id uuid, average numeric, reviews bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select r.product_id, round(avg(r.rating), 1), count(*)
  from public.product_reviews r
  where r.status = 'visible' and private.product_is_public(r.product_id)
  group by r.product_id;
$$;
revoke all on function public.product_rating_summaries() from public;
grant execute on function public.product_rating_summaries() to anon, authenticated;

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
    'items', (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
      select r.id, r.rating, r.comment, r.created_at, private.review_author(r.user_id) as author,
             (select string_agg(concat_ws(' · ', nullif(l.size, ''), nullif(l.color_name, '')), ', ')
              from public.order_item_lines l where l.order_item_id = r.order_item_id) as variant
      from public.product_reviews r
      where r.product_id = p_product_id and r.status = 'visible'
      order by r.created_at desc
      limit least(greatest(coalesce(p_limit, 20), 1), 50) offset greatest(coalesce(p_offset, 0), 0)) x)
  )
  where private.product_is_public(p_product_id);
$$;
revoke all on function public.product_reviews_list(uuid, integer, integer) from public;
grant execute on function public.product_reviews_list(uuid, integer, integer) to anon, authenticated;

-- -----------------------------------------------------------------------------
-- Écriture par le client
-- -----------------------------------------------------------------------------
create or replace function public.submit_review(p_order_item_id uuid, p_rating integer, p_comment text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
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
  insert into public.product_reviews (product_id, order_item_id, user_id, rating, comment)
  values (v_product, v_item_id, v_uid, p_rating, v_comment)
  on conflict (order_item_id) do update
    set rating = excluded.rating, comment = excluded.comment,
        -- Un avis modifié après masquage revient en ligne : l'atelier peut le masquer de nouveau.
        status = 'visible', hidden_reason = null, hidden_by = null
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.submit_review(uuid, integer, text) from public, anon;
grant execute on function public.submit_review(uuid, integer, text) to authenticated;

create or replace function public.delete_my_review(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.product_reviews where id = p_id and user_id = auth.uid();
  if not found then
    raise exception 'Avis introuvable.' using errcode = 'P0002';
  end if;
end;
$$;
revoke all on function public.delete_my_review(uuid) from public, anon;
grant execute on function public.delete_my_review(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- Modération (catalog.manage)
-- -----------------------------------------------------------------------------
create or replace function public.admin_list_reviews(p_status text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select r.id, r.rating, r.comment, r.status, r.hidden_reason, r.created_at, r.product_id,
           p.name as product_name, private.review_author(r.user_id) as author, o.number as order_number
    from public.product_reviews r
    join public.products p on p.id = r.product_id
    join public.order_items i on i.id = r.order_item_id
    join public.orders o on o.id = i.order_id
    where p_status is null or r.status = p_status
    order by r.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x);
end;
$$;
revoke all on function public.admin_list_reviews(text, integer, integer) from public, anon;
grant execute on function public.admin_list_reviews(text, integer, integer) to authenticated;

create or replace function public.set_review_visibility(p_id uuid, p_visible boolean, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not coalesce(p_visible, true) and v_reason is null then
    raise exception 'Indiquez le motif du masquage (communiqué au client).' using errcode = '22023';
  end if;
  update public.product_reviews
    set status = case when p_visible then 'visible' else 'hidden' end,
        hidden_reason = case when p_visible then null else v_reason end,
        hidden_by = case when p_visible then null else auth.uid() end
    where id = p_id;
  if not found then
    raise exception 'Avis introuvable.' using errcode = 'P0002';
  end if;
end;
$$;
revoke all on function public.set_review_visibility(uuid, boolean, text) from public, anon;
grant execute on function public.set_review_visibility(uuid, boolean, text) to authenticated;

-- get_order : avis de chaque ligne et possibilité d'en donner un.
create or replace function public.get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
    'total_fcfa', v_order.total_fcfa, 'is_sample_pricing', v_order.is_sample_pricing,
    'created_at', v_order.created_at,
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
                                             'status', r.status, 'hidden_reason', r.hidden_reason)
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
$$;
revoke all on function public.get_order(uuid) from public, anon;
grant execute on function public.get_order(uuid) to authenticated;
