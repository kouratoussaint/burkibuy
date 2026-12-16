-- =============================================================================
-- Jalon 10 · Lot 10.7 — Compte v2
-- 1. Retours et réclamations (politique du 16/12/2026) : demande dans les 7 jours suivant la réception, motif,
--    souhait (échange ou remboursement), description, photo facultative ; traitée par l'équipe (orders.manage).
-- 2. Centre d'aide : FAQ réglable dans la console (réglage public help.faq).
-- 3. Photos de retour effacées 12 mois après la clôture, ou à la suppression du compte.
-- =============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('return-photos', 'return-photos', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;
create policy "return-photos: dépôt pour sa commande" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'return-photos'
              and exists (select 1 from public.orders o
                          where o.id::text = (storage.foldername(name))[1] and o.owner_id = (select auth.uid())));
create policy "return-photos: lecture client ou équipe" on storage.objects
  for select to authenticated
  using (bucket_id = 'return-photos'
         and ((select private.has_permission('orders.manage'))
              or exists (select 1 from public.orders o
                         where o.id::text = (storage.foldername(name))[1] and o.owner_id = (select auth.uid()))));

create table public.return_requests (
  id            uuid primary key default gen_random_uuid(),
  order_id      uuid not null references public.orders (id) on delete cascade,
  order_item_id uuid not null references public.order_items (id) on delete cascade,
  reason        text not null check (reason in ('defective', 'not_conforming', 'size')),
  wish          text not null check (wish in ('exchange', 'refund')),
  description   text check (char_length(description) <= 1000),
  photo_path    text check (photo_path ~ '^[0-9a-f-]{36}/[A-Za-z0-9._-]+$'),
  status        text not null default 'pending' check (status in ('pending', 'accepted', 'rejected', 'closed')),
  staff_note    text check (char_length(staff_note) <= 500),
  created_by    uuid default auth.uid() references auth.users (id) on delete set null,
  decided_by    uuid references auth.users (id) on delete set null,
  created_at    timestamptz not null default now(),
  decided_at    timestamptz
);
create index return_requests_pending_idx on public.return_requests (created_at) where status = 'pending';
create trigger audit_return_requests after insert or update or delete on public.return_requests
  for each row execute function private.audit_row();
alter table public.return_requests enable row level security;
create policy return_requests_read on public.return_requests for select to authenticated
  using ((select private.has_permission('orders.manage'))
         or exists (select 1 from public.orders o where o.id = order_id and o.owner_id = (select auth.uid())));
grant select on public.return_requests to authenticated;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('return.decided', 'orders', 'client', 'Votre demande de retour',
   'Commande {{numero}} : votre demande de retour est {{decision}}. {{note}}',
   'Réponse de la boutique à votre demande de retour.', 'Décision de la boutique sur une demande de retour'),
  ('team.return_request', 'orders', 'team', 'Demande de retour',
   'Commande {{numero}} : {{motif}}.', 'Un client demande un retour.', 'Nouvelle demande de retour d''un client')
on conflict (code) do nothing;

create or replace function public.create_return_request(p_order_item_id uuid, p_reason text, p_wish text,
                                                        p_description text default null, p_photo_path text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_received timestamptz;
  v_id uuid;
  u uuid;
begin
  select o.* into v_order from public.orders o join public.order_items i on i.order_id = o.id
  where i.id = p_order_item_id and o.owner_id = auth.uid();
  if not found then raise exception 'Article introuvable.' using errcode = 'P0002'; end if;
  if v_order.status not in ('delivered', 'collected', 'closed') then
    raise exception 'Un retour se demande après la réception de la commande.' using errcode = '22023';
  end if;
  select max(e.created_at) into v_received from public.order_events e
  where e.order_id = v_order.id and e.to_status in ('delivered', 'collected');
  if coalesce(v_received, v_order.updated_at) < now() - interval '7 days' then
    raise exception 'Le délai de 7 jours après la réception est dépassé. Contactez la boutique.' using errcode = '22023';
  end if;
  if exists (select 1 from public.return_requests where order_item_id = p_order_item_id and status in ('pending', 'accepted')) then
    raise exception 'Une demande est déjà en cours pour cet article.' using errcode = '22023';
  end if;
  if p_photo_path is not null and split_part(p_photo_path, '/', 1) <> v_order.id::text then
    raise exception 'Photo invalide.' using errcode = '22023';
  end if;
  insert into public.return_requests (order_id, order_item_id, reason, wish, description, photo_path)
  values (v_order.id, p_order_item_id, p_reason, p_wish, nullif(btrim(p_description), ''), p_photo_path)
  returning id into v_id;
  for u in select private.users_with_permission('orders.manage') loop
    perform private.notify(u, 'team.return_request',
      jsonb_build_object('numero', v_order.number, 'motif', case p_reason when 'defective' then 'article défectueux'
        when 'not_conforming' then 'article non conforme' else 'taille qui ne convient pas' end),
      jsonb_build_object('route', '/admin/retours'));
  end loop;
  return v_id;
end;
$$;
revoke all on function public.create_return_request(uuid, text, text, text, text) from public, anon;
grant execute on function public.create_return_request(uuid, text, text, text, text) to authenticated;

create or replace function public.decide_return_request(p_id uuid, p_status text, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.return_requests;
  v_order public.orders;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_status not in ('accepted', 'rejected', 'closed') then
    raise exception 'Décision inconnue.' using errcode = '22023';
  end if;
  select * into r from public.return_requests where id = p_id for update;
  if not found then raise exception 'Demande introuvable.' using errcode = 'P0002'; end if;
  if p_status = 'rejected' and nullif(btrim(coalesce(p_note, '')), '') is null then
    raise exception 'Indiquez la raison du refus.' using errcode = '22023';
  end if;
  update public.return_requests set status = p_status, staff_note = nullif(btrim(coalesce(p_note, '')), ''),
    decided_by = auth.uid(), decided_at = now() where id = p_id;
  if p_status in ('accepted', 'rejected') then
    select * into v_order from public.orders where id = r.order_id;
    perform private.notify(v_order.owner_id, 'return.decided',
      jsonb_build_object('numero', v_order.number, 'decision', case p_status when 'accepted' then 'acceptée' else 'refusée' end,
                         'note', coalesce(nullif(btrim(coalesce(p_note, '')), ''), '')),
      jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id));
  end if;
end;
$$;
revoke all on function public.decide_return_request(uuid, text, text) from public, anon;
grant execute on function public.decide_return_request(uuid, text, text) to authenticated;

-- Effacement des photos : compte supprimé.
create or replace function private.return_owner_erased()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.created_by is null and old.created_by is not null and new.photo_path is not null then
    insert into private.pending_file_erasure (bucket, path) values ('return-photos', new.photo_path) on conflict do nothing;
    new.photo_path := null;
    new.description := null;
  end if;
  return new;
end;
$$;
revoke all on function private.return_owner_erased() from public, anon;
create trigger return_requests_owner_erased before update of created_by on public.return_requests
  for each row execute function private.return_owner_erased();

-- Effacements planifiés : captures (12 mois après vérification) et photos de retour (12 mois après décision).
create or replace function public.pending_file_erasures(p_limit integer default 500)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 500), 1), 1000);
begin
  insert into private.pending_file_erasure (bucket, path)
  select 'payment-proofs', image_path from public.payment_proofs
  where image_path is not null and status <> 'pending' and reviewed_at < now() - interval '12 months'
  union all
  select 'return-photos', photo_path from public.return_requests
  where photo_path is not null and status in ('rejected', 'closed') and decided_at < now() - interval '12 months'
  on conflict do nothing;
  update public.payment_proofs set image_path = null
  where image_path is not null and status <> 'pending' and reviewed_at < now() - interval '12 months';
  update public.return_requests set photo_path = null
  where photo_path is not null and status in ('rejected', 'closed') and decided_at < now() - interval '12 months';
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'bucket', bucket, 'path', path) order by id), '[]')
          from (select * from private.pending_file_erasure order by id limit v_limit) f);
end;
$$;
revoke all on function public.pending_file_erasures(integer) from public, anon, authenticated;
grant execute on function public.pending_file_erasures(integer) to service_role;

-- Centre d'aide : questions fréquentes (réglables dans la console).
insert into private.setting_specs (key, kind, is_public, label) values ('help.faq', 'json', true, 'Questions fréquentes');
insert into public.app_settings (key, value, is_public) values ('help.faq', '[
  {"q": "Comment payer ma commande ?", "a": "À la réception, en espèces, par Orange Money ou par Moov Money. Vous pouvez aussi payer à l''avance par mobile money aux numéros affichés dans l''application, puis envoyer la capture de la transaction."},
  {"q": "Quels sont les délais de livraison ?", "a": "24 heures à Bobo-Dioulasso et 48 heures dans les autres villes, à compter de la confirmation. Vous pouvez aussi retirer votre commande à la boutique."},
  {"q": "Puis-je retourner un article ?", "a": "Oui, dans les 7 jours suivant la réception : article non porté, non lavé, avec ses étiquettes. Ouvrez la commande puis « Retourner un article »."},
  {"q": "Comment suivre ma commande ?", "a": "Dans l''onglet Commandes : chaque étape est datée et vous êtes prévenu par notification."},
  {"q": "Comment annuler une commande ?", "a": "Depuis la commande, tant que le bouton « Annuler » est proposé. Ensuite, contactez la boutique sur WhatsApp."}
]'::jsonb, true) on conflict (key) do nothing;
