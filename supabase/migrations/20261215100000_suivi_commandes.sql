-- =============================================================================
-- Jalon 6 · Lot 6.5 — Suivi de commande, annulation par le client, demandes de modification
-- M6 (jusqu'à quel statut le client peut annuler, avec quels frais) n'est pas tranché : les statuts
-- autorisés sont des réglages, avec une valeur prudente (annulation seulement tant que la commande
-- est « reçue », modification demandée seulement avant la fabrication). Aucun frais d'annulation
-- (paiement à la réception, rien n'est encaissé avant). La décision sur une demande de modification
-- revient à l'équipe (module Commandes du jalon 7).
-- =============================================================================

insert into public.app_settings (key, value, is_public) values
  ('orders.client_cancel_statuses', '["received"]'::jsonb, true),                       -- M6 : à confirmer
  ('orders.change_request_statuses',
   '["received", "technical_check", "human_review", "correction_requested"]'::jsonb, true) -- à confirmer
on conflict (key) do nothing;

create or replace function private.order_status_allowed(p_setting text, p_status public.order_status)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((select value ? p_status::text from public.app_settings where key = p_setting), false);
$$;
revoke all on function private.order_status_allowed(text, public.order_status) from public;

-- -----------------------------------------------------------------------------
-- Demandes de modification
-- -----------------------------------------------------------------------------
create type public.change_request_status as enum ('pending', 'accepted', 'rejected', 'withdrawn');

create table public.change_requests (
  id                           uuid primary key default gen_random_uuid(),
  order_id                     uuid not null references public.orders (id) on delete cascade,
  order_item_id                uuid references public.order_items (id) on delete cascade,
  requested_by                 uuid not null references auth.users (id) on delete restrict,
  message                      text not null check (char_length(trim(message)) between 3 and 1000),
  -- Nouvelle version proposée par le client (même création que la ligne), avec son devis.
  proposed_creation_version_id uuid references public.creation_versions (id) on delete restrict,
  proposed_quote_id            uuid references public.price_quotes (id) on delete restrict,
  price_delta_fcfa             integer,
  status                       public.change_request_status not null default 'pending',
  decided_by                   uuid references auth.users (id) on delete set null,
  decided_at                   timestamptz,
  decision_note                text,
  created_at                   timestamptz not null default now(),
  check ((proposed_creation_version_id is null) = (proposed_quote_id is null)),
  check ((proposed_creation_version_id is null) or order_item_id is not null)
);
comment on table public.change_requests is
  'Demandes de modification (lot 6.5). Création et retrait par le client (RPC) ; décision par l''équipe (J7).';
-- Une seule demande en attente par commande.
create unique index change_requests_one_pending on public.change_requests (order_id) where status = 'pending';
create trigger audit_change_requests after insert or update or delete on public.change_requests
  for each row execute function private.audit_row();

alter table public.change_requests enable row level security;
create policy "demandes: les siennes ou équipe" on public.change_requests for select to authenticated
  using (requested_by = (select auth.uid()) or (select private.has_permission('orders.read')));
revoke all on public.change_requests from anon, authenticated;
grant select on public.change_requests to authenticated;

-- -----------------------------------------------------------------------------
-- get_order : tout le suivi d'une commande du client (ou de l'équipe), avec les actions permises.
-- -----------------------------------------------------------------------------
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
                  from public.order_item_lines l where l.order_item_id = i.id)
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

-- -----------------------------------------------------------------------------
-- cancel_order : annulation par le client, tant que le statut le permet (M6, réglage).
-- Rejouer l'annulation d'une commande déjà annulée ne fait rien.
-- -----------------------------------------------------------------------------
create or replace function public.cancel_order(p_order_id uuid, p_reason text default null)
returns public.order_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
begin
  select * into v_order from public.orders where id = p_order_id and owner_id = v_uid for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if v_order.status = 'cancelled' then
    return v_order.status;
  end if;
  if not private.order_status_allowed('orders.client_cancel_statuses', v_order.status) then
    raise exception 'Cette commande ne peut plus être annulée depuis l''application : contactez l''atelier.'
      using errcode = '22023';
  end if;
  if char_length(coalesce(p_reason, '')) > 500 then
    raise exception 'Motif trop long (500 caractères au plus).' using errcode = '22023';
  end if;
  update public.orders set status = 'cancelled' where id = p_order_id;
  update public.change_requests set status = 'withdrawn' where order_id = p_order_id and status = 'pending';
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (p_order_id, v_order.status, 'cancelled', v_uid,
          'Annulée par le client' || coalesce(' : ' || nullif(trim(p_reason), ''), ''));
  return 'cancelled';
end;
$$;
revoke all on function public.cancel_order(uuid, text) from public, anon;
grant execute on function public.cancel_order(uuid, text) to authenticated;

-- -----------------------------------------------------------------------------
-- request_order_change : message, et éventuellement la dernière version enregistrée de la
-- création d'une ligne (chiffrée avec les mêmes quantités et techniques ; écart de prix indiqué).
-- -----------------------------------------------------------------------------
create or replace function public.request_order_change(
  p_order_id uuid,
  p_message text,
  p_order_item_id uuid default null,
  p_propose_latest_version boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_item public.order_items;
  v_version uuid;
  v_lines jsonb;
  v_quote jsonb;
  v_id uuid;
begin
  select * into v_order from public.orders where id = p_order_id and owner_id = v_uid for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if not private.order_status_allowed('orders.change_request_statuses', v_order.status) then
    raise exception 'La commande est déjà en fabrication : contactez l''atelier.' using errcode = '22023';
  end if;
  if exists (select 1 from public.change_requests where order_id = p_order_id and status = 'pending') then
    raise exception 'Une demande est déjà en attente pour cette commande.' using errcode = '22023';
  end if;
  if char_length(trim(coalesce(p_message, ''))) not between 3 and 1000 then
    raise exception 'Décrivez la modification souhaitée (3 à 1 000 caractères).' using errcode = '22023';
  end if;
  if p_order_item_id is not null then
    select * into v_item from public.order_items where id = p_order_item_id and order_id = p_order_id;
    if not found then
      raise exception 'Article introuvable dans cette commande.' using errcode = 'P0002';
    end if;
  end if;

  if coalesce(p_propose_latest_version, false) then
    if v_item.creation_version_id is null then
      raise exception 'Choisissez un article personnalisé pour proposer une nouvelle version.' using errcode = '22023';
    end if;
    select c.current_version_id into v_version
    from public.creation_versions cv join public.creations c on c.id = cv.creation_id
    where cv.id = v_item.creation_version_id and c.owner_id = v_uid;
    if v_version is null or v_version = v_item.creation_version_id then
      raise exception 'Enregistrez d''abord une nouvelle version de la création.' using errcode = '22023';
    end if;
    select jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity)) into v_lines
    from public.order_item_lines l where l.order_item_id = v_item.id;
    v_quote := public.compute_quote(v_item.product_id, v_lines, p_creation_version_id => v_version,
                                    p_techniques => v_item.techniques, p_save => true);
  end if;

  insert into public.change_requests (order_id, order_item_id, requested_by, message, proposed_creation_version_id,
                                      proposed_quote_id, price_delta_fcfa)
  values (p_order_id, p_order_item_id, v_uid, trim(p_message), v_version, (v_quote ->> 'quote_id')::uuid,
          (v_quote ->> 'total_fcfa')::integer - v_item.total_fcfa)
  returning id into v_id;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (p_order_id, v_order.status, v_order.status, v_uid, 'Demande de modification envoyée');
  return v_id;
end;
$$;
revoke all on function public.request_order_change(uuid, text, uuid, boolean) from public, anon;
grant execute on function public.request_order_change(uuid, text, uuid, boolean) to authenticated;

create or replace function public.withdraw_change_request(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.change_requests set status = 'withdrawn'
  where id = p_id and requested_by = auth.uid() and status = 'pending';
  if not found then
    raise exception 'Demande introuvable ou déjà traitée.' using errcode = 'P0002';
  end if;
end;
$$;
revoke all on function public.withdraw_change_request(uuid) from public, anon;
grant execute on function public.withdraw_change_request(uuid) to authenticated;
