-- Lot 9.2, décision du 15/12/2026 (« on garde ») : à la suppression d'un compte, les commandes en cours ne sont plus
-- annulées. Elles sont menées à leur terme avec leur contact et leur adresse, puis anonymisées automatiquement dès
-- qu'elles sont terminées (livrées, retirées, clôturées, retournées ou annulées), journal d'audit compris.

alter table public.orders add column anonymize_when_done boolean not null default false;
comment on column public.orders.anonymize_when_done is
  'Compte du client supprimé pendant la commande : contact, adresse et note effacés dès qu''elle est terminée.';

-- Anonymisation d'une ligne de commande (contact, note, adresse réduite à la ville).
create or replace function private.orders_anonymize_when_done()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.anonymize_when_done and not private.order_is_open(new.status) then
    new.contact_phone := null;
    new.note := null;
    new.address := case when new.address is null then null else jsonb_build_object('city', new.address ->> 'city') end;
    new.anonymize_when_done := false;
  end if;
  return new;
end;
$$;
revoke all on function private.orders_anonymize_when_done() from public, anon, authenticated;
create trigger orders_anonymize_when_done before update of status on public.orders
  for each row execute function private.orders_anonymize_when_done();

-- Après le journal d'audit de la mise à jour (déclencheurs AFTER exécutés par ordre de nom : audit_orders d'abord),
-- retrait des données personnelles de cette commande dans le journal.
create or replace function private.orders_scrub_audit_when_done()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform set_config('burkibuy.account_erasure', 'on', true);
  update private.audit_logs
  set before = before - array['contact_phone', 'address', 'note'],
      after = after - array['contact_phone', 'address', 'note']
  where entity = 'public.orders' and entity_id = new.id::text;
  perform set_config('burkibuy.account_erasure', 'off', true);
  return null;
end;
$$;
revoke all on function private.orders_scrub_audit_when_done() from public, anon, authenticated;
create trigger orders_scrub_audit_when_done after update of status on public.orders
  for each row when (old.anonymize_when_done and not new.anonymize_when_done)
  execute function private.orders_scrub_audit_when_done();

create or replace function public.delete_my_account(p_confirmation text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_open integer;
  v_done_ids text[];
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

  -- a. Commandes en cours : gardées avec leur contact pour être remises, anonymisées une fois terminées.
  update public.orders set anonymize_when_done = true where owner_id = v_uid and private.order_is_open(status);
  get diagnostics v_open = row_count;

  select coalesce(array_agg(id::text), '{}') into v_done_ids
  from public.orders where owner_id = v_uid and not private.order_is_open(status);
  select coalesce(array_agg(id::text), '{}') into v_review_ids from public.product_reviews where user_id = v_uid;
  select coalesce(array_agg(id::text), '{}') into v_change_ids from public.change_requests where requested_by = v_uid;
  select coalesce(array_agg(id::text), '{}') into v_asset_ids from public.assets where owner_id = v_uid;

  -- b. Commandes terminées : anonymisées tout de suite (la ville reste, pour les statistiques).
  update public.orders
  set contact_phone = null,
      note = null,
      address = case when address is null then null else jsonb_build_object('city', address ->> 'city') end
  where owner_id = v_uid and not private.order_is_open(status);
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

  -- f. Journal d'audit : retrait des données personnelles (les commandes en cours le seront à leur fin).
  update private.audit_logs
  set before = before - array['contact_phone', 'address', 'note'],
      after = after - array['contact_phone', 'address', 'note']
  where entity = 'public.orders' and entity_id = any (v_done_ids);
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
          jsonb_build_object('open_orders_kept', v_open, 'done_orders', cardinality(v_done_ids)));

  return jsonb_build_object('open_orders_kept', v_open, 'done_orders', cardinality(v_done_ids));
end;
$$;
revoke all on function public.delete_my_account(text) from public, anon;
grant execute on function public.delete_my_account(text) to authenticated;
