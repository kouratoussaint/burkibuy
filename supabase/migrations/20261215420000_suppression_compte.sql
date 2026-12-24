-- Décisions du 15/12/2026 et lot 9.2.
--   P2 : les livreurs (rôle « Responsable livraison ») encaissent à la livraison.
--   P1 : moyens de paiement détaillés : espèces, Orange Money, Moov Money, autre (« mobile money » reste lisible
--        pour les encaissements déjà saisis et les anciennes versions de l'application).
--   9.2 : suppression de compte par le client (exigence Google Play), choix « Anonymiser » : compte, profil,
--        adresses, avis, favoris, panier, notifications, imports et créations non commandées effacés ; commandes
--        et paiements gardés pour la comptabilité, sans nom, téléphone, adresse détaillée ni note ; commandes en cours
--        annulées (elles ne peuvent plus être livrées sans contact) ; données personnelles retirées du journal
--        d'audit ; fichiers (photo de profil, imports) effacés par une tâche serveur.

-- -----------------------------------------------------------------------------
-- 1. Encaissement par les livreurs
-- -----------------------------------------------------------------------------
insert into public.role_permissions (role_id, permission_code)
select id, 'payments.record' from public.roles where code = 'livraison'
on conflict do nothing;

-- -----------------------------------------------------------------------------
-- 2. Moyens de paiement
-- -----------------------------------------------------------------------------
alter type public.payment_method add value if not exists 'orange_money';
alter type public.payment_method add value if not exists 'moov_money';

-- -----------------------------------------------------------------------------
-- 3. Ce qui survit à un compte supprimé : rattachement facultatif
-- -----------------------------------------------------------------------------
alter table public.orders alter column owner_id drop not null;
alter table public.orders alter column contact_phone drop not null;
alter table public.orders drop constraint orders_owner_id_fkey;
alter table public.orders add constraint orders_owner_id_fkey
  foreign key (owner_id) references auth.users (id) on delete set null;

alter table public.change_requests alter column requested_by drop not null;
alter table public.change_requests drop constraint change_requests_requested_by_fkey;
alter table public.change_requests add constraint change_requests_requested_by_fkey
  foreign key (requested_by) references auth.users (id) on delete set null;

-- Devis et créations liés à une commande restent (pièces de la commande) ; les autres sont effacés.
alter table public.price_quotes alter column owner_id drop not null;
alter table public.price_quotes drop constraint price_quotes_owner_id_fkey;
alter table public.price_quotes add constraint price_quotes_owner_id_fkey
  foreign key (owner_id) references auth.users (id) on delete set null;

alter table public.creations alter column owner_id drop not null;
alter table public.creations drop constraint creations_owner_id_fkey;
alter table public.creations add constraint creations_owner_id_fkey
  foreign key (owner_id) references auth.users (id) on delete set null;

-- -----------------------------------------------------------------------------
-- 4. Journal d'audit : effacement des données personnelles d'un compte supprimé, et seulement cela
-- -----------------------------------------------------------------------------
create or replace function private.forbid_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Seule exception : mise à jour (jamais suppression) pendant l'effacement d'un compte (delete_my_account).
  if tg_op = 'UPDATE' and current_setting('burkibuy.account_erasure', true) = 'on' then
    return new;
  end if;
  raise exception 'Le journal d''audit est en ajout seul.' using errcode = '42501';
end;
$$;

-- Journal du stock : pendant l'effacement d'un compte, seul l'auteur d'un mouvement peut être retiré (mis à vide).
create or replace function private.stock_movements_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' and current_setting('burkibuy.test_purge', true) = 'on' then
    return old;
  end if;
  if tg_op = 'UPDATE' and current_setting('burkibuy.account_erasure', true) = 'on'
     and new.actor_id is null and (to_jsonb(new) - 'actor_id') = (to_jsonb(old) - 'actor_id') then
    return new;
  end if;
  raise exception 'Le journal du stock est en ajout seul.' using errcode = '42501';
end;
$$;

-- Fichiers à effacer du stockage par la tâche serveur (workflow « erase-files »).
create table private.pending_file_erasure (
  id         bigint generated always as identity primary key,
  bucket     text not null,
  path       text not null,
  created_at timestamptz not null default now(),
  unique (bucket, path)
);
revoke all on private.pending_file_erasure from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 5. Aperçu avant suppression
-- -----------------------------------------------------------------------------
create or replace function private.order_is_open(p_status public.order_status)
returns boolean
language sql
immutable
set search_path = ''
as $$ select p_status not in ('delivered', 'collected', 'closed', 'cancelled', 'returned') $$;
revoke all on function private.order_is_open(public.order_status) from public, anon, authenticated;

create or replace function public.account_deletion_preview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'is_staff', exists (select 1 from public.user_roles where user_id = v_uid),
    'open_orders', (select count(*) from public.orders where owner_id = v_uid and private.order_is_open(status)),
    'kept_orders', (select count(*) from public.orders where owner_id = v_uid and not private.order_is_open(status)),
    'reviews', (select count(*) from public.product_reviews where user_id = v_uid));
end;
$$;
revoke all on function public.account_deletion_preview() from public, anon;
grant execute on function public.account_deletion_preview() to authenticated;

-- -----------------------------------------------------------------------------
-- 6. Suppression du compte
-- -----------------------------------------------------------------------------
create or replace function public.delete_my_account(p_confirmation text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order record;
  v_cancelled integer := 0;
  v_kept integer;
  v_order_ids text[];
  v_review_ids text[];
  v_change_ids text[];
  v_asset_ids text[];
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if exists (select 1 from public.user_roles where user_id = v_uid) then
    raise exception 'Un compte de l''équipe ne se supprime pas depuis l''application : demandez à un administrateur de retirer vos rôles.'
      using errcode = '22023';
  end if;
  if coalesce(trim(p_confirmation), '') <> 'SUPPRIMER' then
    raise exception 'Tapez SUPPRIMER pour confirmer.' using errcode = '22023';
  end if;

  -- a. Commandes en cours : annulées (stock libéré ou réintégré par le déclencheur de stock).
  for v_order in
    select id, status from public.orders where owner_id = v_uid and private.order_is_open(status) for update
  loop
    update public.orders set status = 'cancelled' where id = v_order.id;
    update public.change_requests set status = 'withdrawn' where order_id = v_order.id and status = 'pending';
    insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
    values (v_order.id, v_order.status, 'cancelled', null, 'Annulée : compte supprimé par le client');
    v_cancelled := v_cancelled + 1;
  end loop;

  select coalesce(array_agg(id::text), '{}') into v_order_ids from public.orders where owner_id = v_uid;
  select coalesce(array_agg(id::text), '{}') into v_review_ids from public.product_reviews where user_id = v_uid;
  select coalesce(array_agg(id::text), '{}') into v_change_ids from public.change_requests where requested_by = v_uid;
  select coalesce(array_agg(id::text), '{}') into v_asset_ids from public.assets where owner_id = v_uid;
  v_kept := cardinality(v_order_ids) - v_cancelled;

  -- b. Commandes gardées pour la comptabilité, sans données personnelles (la ville reste, pour les statistiques).
  update public.orders
  set contact_phone = null,
      note = null,
      address = case when address is null then null else jsonb_build_object('city', address ->> 'city') end
  where owner_id = v_uid;
  update public.change_requests set message = 'Message retiré (compte supprimé).' where requested_by = v_uid;

  -- c. Fichiers à effacer par la tâche serveur : photo de profil et imports.
  insert into private.pending_file_erasure (bucket, path)
  select 'avatars', avatar_path from public.profiles where id = v_uid and avatar_path is not null
  union all
  select 'user-uploads', a.path from public.assets a where a.owner_id = v_uid
  union all
  select 'user-uploads', a.preview_path from public.assets a where a.owner_id = v_uid
  on conflict do nothing;

  -- d. Créations et devis qui ne servent à aucune commande ni demande de modification.
  delete from public.creations c
  where c.owner_id = v_uid
    and not exists (select 1 from public.creation_versions v join public.order_items i on i.creation_version_id = v.id
                    where v.creation_id = c.id)
    and not exists (select 1 from public.creation_versions v join public.change_requests r
                      on r.proposed_creation_version_id = v.id where v.creation_id = c.id);
  delete from public.price_quotes q
  where q.owner_id = v_uid
    and not exists (select 1 from public.order_items i where i.quote_id = q.id)
    and not exists (select 1 from public.change_requests r where r.proposed_quote_id = q.id);

  -- e. Le compte : profil, adresses, avis, favoris, panier, notifications, appareils, imports (en cascade).
  perform set_config('burkibuy.account_erasure', 'on', true);
  delete from auth.users where id = v_uid;

  -- f. Journal d'audit : retrait des données personnelles de ce compte.
  update private.audit_logs
  set before = before - array['contact_phone', 'address', 'note'],
      after = after - array['contact_phone', 'address', 'note']
  where entity = 'public.orders' and entity_id = any (v_order_ids);
  update private.audit_logs
  set before = case when before is null then null else jsonb_build_object('status', before -> 'status') end,
      after = case when after is null then null else jsonb_build_object('status', after -> 'status') end
  where entity = 'public.profiles' and entity_id = v_uid::text;
  update private.audit_logs
  set before = before - 'comment', after = after - 'comment'
  where entity = 'public.product_reviews' and entity_id = any (v_review_ids);
  update private.audit_logs
  set before = before - 'message', after = after - 'message'
  where entity = 'public.change_requests' and entity_id = any (v_change_ids);
  update private.audit_logs
  set before = case when before is null then null else jsonb_build_object('id', before -> 'id') end,
      after = case when after is null then null else jsonb_build_object('id', after -> 'id') end
  where entity = 'public.assets' and entity_id = any (v_asset_ids);
  perform set_config('burkibuy.account_erasure', 'off', true);

  insert into private.audit_logs (actor_id, action, entity, entity_id, before, after)
  values (null, 'account_deleted', 'auth.users', v_uid::text, null,
          jsonb_build_object('cancelled_orders', v_cancelled, 'kept_orders', v_kept));

  return jsonb_build_object('cancelled_orders', v_cancelled, 'kept_orders', v_kept);
end;
$$;
revoke all on function public.delete_my_account(text) from public, anon;
grant execute on function public.delete_my_account(text) to authenticated;

-- -----------------------------------------------------------------------------
-- 7. Tâche serveur d'effacement des fichiers (clé serveur uniquement)
-- -----------------------------------------------------------------------------
create or replace function public.pending_file_erasures(p_limit integer default 500)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'bucket', bucket, 'path', path) order by id), '[]')
  from (select * from private.pending_file_erasure order by id limit least(greatest(coalesce(p_limit, 500), 1), 1000)) f;
$$;
revoke all on function public.pending_file_erasures(integer) from public, anon, authenticated;
grant execute on function public.pending_file_erasures(integer) to service_role;

create or replace function public.file_erasures_done(p_ids bigint[])
returns integer
language sql
security definer
set search_path = ''
as $$
  with d as (delete from private.pending_file_erasure where id = any (p_ids) returning 1)
  select count(*)::integer from d;
$$;
revoke all on function public.file_erasures_done(bigint[]) from public, anon, authenticated;
grant execute on function public.file_erasures_done(bigint[]) to service_role;

-- -----------------------------------------------------------------------------
-- 8. Rapport par commande : client d'un compte supprimé
-- -----------------------------------------------------------------------------
create or replace function public.admin_orders_report(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('stats.finance') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if p_to - p_from > 365 then
    raise exception 'Choisissez une période d''un an au plus.' using errcode = '22023';
  end if;

  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'number', o.number,
      'day', private.local_day(o.created_at),
      'customer', coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''), o.contact_phone,
                           'Compte supprimé'),
      'status', o.status,
      'fulfillment', o.fulfillment,
      'total_fcfa', o.total_fcfa,
      'ordered_fcfa', case when o.status = 'cancelled' then 0 else o.total_fcfa end,
      'paid_fcfa', x.paid,
      'balance_fcfa', case when o.status = 'cancelled' then 0 else greatest(o.total_fcfa - x.paid, 0) end)
      order by o.created_at, o.number), '[]')
    from public.orders o
    left join public.profiles p on p.id = o.owner_id
    cross join lateral (select private.order_paid(o.id) as paid) x
    where private.local_day(o.created_at) between p_from and p_to
  );
end;
$$;
