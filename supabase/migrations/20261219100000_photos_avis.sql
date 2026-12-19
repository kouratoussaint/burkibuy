-- =============================================================================
-- Lot R2 (D110, réponses du 19/12/2026 à 12:19) : photos dans les avis.
--   Q1 : jusqu'à 8 photos par avis. Q2 : publiées tout de suite, modérées après (comme les avis).
--   Q3 : l'équipe peut masquer une seule photo, avec un motif communiqué au client.
--   Q4 : bande « Photos des clients » et filtre « Avec photos » sur la fiche article.
--   Q5 : pas de case de confirmation. Q6 : textes juridiques en correction mineure (sans nouvelle acceptation).
-- Les photos sont dans un bucket privé : seules celles d'un avis en ligne, d'un article public, sont lisibles sans
-- compte (liens signés). Un avis masqué masque ses photos. Effacées avec l'avis ou le compte (lot 9.2).
-- =============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('review-photos', 'review-photos', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create table public.review_photos (
  id            uuid primary key default gen_random_uuid(),
  review_id     uuid not null references public.product_reviews (id) on delete cascade,
  path          text not null unique check (path ~ '^[0-9a-f-]{36}/[A-Za-z0-9._-]+$'),
  position      smallint not null default 0 check (position between 0 and 7),
  status        text not null default 'visible' check (status in ('visible', 'hidden')),
  hidden_reason text check (char_length(hidden_reason) <= 300),
  hidden_by     uuid references auth.users (id) on delete set null,
  hidden_at     timestamptz,
  created_at    timestamptz not null default now(),
  check ((status = 'hidden') = (hidden_reason is not null))
);
comment on table public.review_photos is 'Photos d''un avis client (R2) : écriture par RPC, lecture publique par RPC et liens signés.';
create index review_photos_review_idx on public.review_photos (review_id, position);
create trigger audit_review_photos after update or delete on public.review_photos
  for each row execute function private.audit_row();

alter table public.review_photos enable row level security;
create policy "photos d'avis : les siennes ou équipe catalogue" on public.review_photos for select to authenticated
  using ((select private.has_permission('catalog.manage'))
         or exists (select 1 from public.product_reviews r where r.id = review_id and r.user_id = (select auth.uid())));
revoke all on public.review_photos from anon, authenticated;
grant select on public.review_photos to authenticated;

-- Une photo retirée (par le client, avec son avis ou son compte) est effacée du stockage par erase-files.
create or replace function private.review_photo_erased()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into private.pending_file_erasure (bucket, path) values ('review-photos', old.path) on conflict do nothing;
  return old;
end;
$$;
revoke all on function private.review_photo_erased() from public, anon, authenticated;
create trigger review_photos_erased after delete on public.review_photos
  for each row execute function private.review_photo_erased();

-- Lecture sans compte : photo en ligne d'un avis en ligne d'un article public.
create or replace function private.review_photo_is_public(p_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.review_photos ph join public.product_reviews r on r.id = ph.review_id
                 where ph.path = p_path and ph.status = 'visible' and r.status = 'visible'
                   and private.product_is_public(r.product_id));
$$;
revoke all on function private.review_photo_is_public(text) from public;
grant execute on function private.review_photo_is_public(text) to anon, authenticated;

create policy "review-photos: dépôt dans son dossier" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'review-photos' and (storage.foldername(name))[1] = (select auth.uid())::text
              and not (select private.is_guest()));
create policy "review-photos: retrait dans son dossier" on storage.objects
  for delete to authenticated
  using (bucket_id = 'review-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "review-photos: lecture publique des photos en ligne" on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'review-photos' and private.review_photo_is_public(name));
create policy "review-photos: lecture par le client ou l'équipe" on storage.objects
  for select to authenticated
  using (bucket_id = 'review-photos'
         and ((storage.foldername(name))[1] = (select auth.uid())::text
              or (select private.has_permission('catalog.manage'))));

-- -----------------------------------------------------------------------------
-- Client : photos de son avis (liste complète, dans l'ordre ; 8 au plus)
-- -----------------------------------------------------------------------------
create or replace function public.set_review_photos(p_review_id uuid, p_paths text[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_paths text[] := coalesce(p_paths, '{}');
  v_path text;
  i integer;
begin
  if not exists (select 1 from public.product_reviews where id = p_review_id and user_id = v_uid) then
    raise exception 'Avis introuvable.' using errcode = 'P0002';
  end if;
  if cardinality(v_paths) > 8 then
    raise exception 'Huit photos au plus par avis.' using errcode = '22023';
  end if;
  if cardinality(v_paths) <> (select count(distinct x) from unnest(v_paths) x) then
    raise exception 'La même photo est envoyée deux fois.' using errcode = '22023';
  end if;
  foreach v_path in array v_paths loop
    if v_path is null or v_path !~ ('^' || v_uid::text || '/[A-Za-z0-9._-]+$')
       or not exists (select 1 from storage.objects o where o.bucket_id = 'review-photos' and o.name = v_path)
       or exists (select 1 from public.review_photos ph where ph.path = v_path and ph.review_id <> p_review_id) then
      raise exception 'Photo introuvable : envoyez-la de nouveau.' using errcode = '22023';
    end if;
  end loop;
  delete from public.review_photos where review_id = p_review_id and not (path = any (v_paths));
  for i in 1 .. cardinality(v_paths) loop
    insert into public.review_photos (review_id, path, position) values (p_review_id, v_paths[i], i - 1)
    on conflict (path) do update set position = excluded.position;
  end loop;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', ph.id, 'path', ph.path, 'status', ph.status,
                                                       'hidden_reason', ph.hidden_reason) order by ph.position), '[]')
          from public.review_photos ph where ph.review_id = p_review_id);
end;
$$;
revoke all on function public.set_review_photos(uuid, text[]) from public, anon;
grant execute on function public.set_review_photos(uuid, text[]) to authenticated;

-- -----------------------------------------------------------------------------
-- Équipe : masquer ou remettre une photo (catalog.manage), motif communiqué au client
-- -----------------------------------------------------------------------------
insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description)
values ('review.photo_hidden', 'account', 'client', 'Une photo de votre avis a été masquée',
        '« {{article}} » : {{motif}}', 'Une photo de votre avis a été masquée.',
        'Client : une photo de son avis masquée par la boutique, avec le motif (R2)')
on conflict (code) do nothing;

create or replace function public.set_review_photo_visibility(p_photo_id uuid, p_visible boolean, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_photo public.review_photos;
  r public.product_reviews;
  v_order uuid;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not coalesce(p_visible, true) and v_reason is null then
    raise exception 'Indiquez le motif du masquage (communiqué au client).' using errcode = '22023';
  end if;
  if char_length(coalesce(v_reason, '')) > 300 then
    raise exception 'Motif : 300 caractères au plus.' using errcode = '22023';
  end if;
  select * into v_photo from public.review_photos where id = p_photo_id for update;
  if not found then
    raise exception 'Photo introuvable.' using errcode = 'P0002';
  end if;
  update public.review_photos
     set status = case when p_visible then 'visible' else 'hidden' end,
         hidden_reason = case when p_visible then null else v_reason end,
         hidden_by = case when p_visible then null else auth.uid() end,
         hidden_at = case when p_visible then null else now() end
   where id = p_photo_id;
  if not p_visible and v_photo.status = 'visible' then
    select * into r from public.product_reviews where id = v_photo.review_id;
    select i.order_id into v_order from public.order_items i where i.id = r.order_item_id;
    perform private.notify(r.user_id, 'review.photo_hidden',
      jsonb_build_object('article', (select name from public.products where id = r.product_id), 'motif', v_reason),
      jsonb_build_object('route', '/commandes/' || v_order, 'order_id', v_order));
  end if;
end;
$$;
revoke all on function public.set_review_photo_visibility(uuid, boolean, text) from public, anon;
grant execute on function public.set_review_photo_visibility(uuid, boolean, text) to authenticated;

-- -----------------------------------------------------------------------------
-- Lecture publique : photos en ligne de chaque avis, bande « Photos des clients », avis avec photos
-- -----------------------------------------------------------------------------
create or replace function private.review_public_photos(p_review uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', ph.id, 'path', ph.path) order by ph.position), '[]')
  from public.review_photos ph where ph.review_id = p_review and ph.status = 'visible';
$$;
revoke all on function private.review_public_photos(uuid) from public, anon, authenticated;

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
             r.reply, r.replied_at, private.review_public_photos(r.id) as photos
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
-- Console : photos de chaque avis, filtre « Avec photos », compteurs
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
           r.reply, r.replied_at,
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
create or replace function public.admin_review_stats()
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
  return (select jsonb_build_object(
    'total', count(*),
    'average', round(avg(rating)::numeric, 1),
    'visible', count(*) filter (where status = 'visible'),
    'hidden', count(*) filter (where status = 'hidden'),
    'week', count(*) filter (where created_at >= now() - interval '7 days'),
    'low', count(*) filter (where rating <= 2),
    'with_photos', count(*) filter (where exists (select 1 from public.review_photos ph where ph.review_id = r.id)),
    'hidden_photos', (select count(*) from public.review_photos where status = 'hidden'),
    'by_rating', jsonb_build_object('1', count(*) filter (where rating = 1), '2', count(*) filter (where rating = 2),
                                    '3', count(*) filter (where rating = 3), '4', count(*) filter (where rating = 4),
                                    '5', count(*) filter (where rating = 5)))
    from public.product_reviews r);
end;
$$;
revoke all on function public.admin_review_stats() from public, anon;
grant execute on function public.admin_review_stats() to authenticated;

-- -----------------------------------------------------------------------------
-- Textes juridiques : correction mineure (Q6), même version, sans nouvelle acceptation. Chaque phrase n'est
-- remplacée que si le texte publié la contient encore telle quelle (un texte déjà modifié dans la console reste
-- tel quel) ; la correction est inscrite dans l'historique des versions.
-- -----------------------------------------------------------------------------
do $legal$
declare
  v_old text;
  v_new text;
  d public.legal_documents;
begin
  select * into d from public.legal_documents where id = 'confidentialite';
  if found then
    v_new := d.body;
    v_new := replace(v_new, '- **Avis** : note et commentaire sur les articles reçus.',
      '- **Avis** : note, commentaire et photos éventuelles (8 au plus) des articles reçus. Un avis en ligne et ses photos sont visibles de tous dans la boutique, avec votre prénom et l''initiale de votre nom.');
    v_new := replace(v_new, '| Avis | Jusqu''à leur retrait ou la suppression du compte |',
      '| Avis et leurs photos | Jusqu''à leur retrait ou la suppression du compte |');
    v_new := replace(v_new, 'les avis, les favoris et alertes',
      'les avis et leurs photos, les favoris et alertes');
    if v_new <> d.body then
      update public.legal_documents set body = v_new, published_at = now() where id = 'confidentialite';
      insert into public.legal_versions (document_id, version, title, body, minor, note)
      values ('confidentialite', d.version, d.title, v_new, true, 'Photos dans les avis (R2)');
    end if;
  end if;
  select * into d from public.legal_documents where id = 'cgu';
  if found then
    v_new := d.body;
    v_new := replace(v_new, '- Vous pouvez noter et commenter un article une fois la commande livrée ou retirée, et modifier ou retirer votre avis.',
      '- Vous pouvez noter et commenter un article une fois la commande livrée ou retirée, y joindre jusqu''à 8 photos de l''article, et modifier ou retirer votre avis.');
    v_new := replace(v_new, '- Un avis doit porter sur l''article et rester courtois.',
      '- Un avis et ses photos doivent porter sur l''article et rester courtois.');
    v_new := replace(v_new, '- La boutique peut masquer un avis qui ne respecte pas ces règles.',
      '- La boutique peut masquer un avis, ou une seule de ses photos, qui ne respecte pas ces règles.');
    if v_new <> d.body then
      update public.legal_documents set body = v_new, published_at = now() where id = 'cgu';
      insert into public.legal_versions (document_id, version, title, body, minor, note)
      values ('cgu', d.version, d.title, v_new, true, 'Photos dans les avis (R2)');
    end if;
  end if;
end;
$legal$;
