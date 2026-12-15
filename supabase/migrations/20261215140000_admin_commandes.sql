-- =============================================================================
-- Jalon 6 · Lot 6.7 — Module Commandes de l'administration
-- Liste et fiche équipe, transitions de statut contrôlées par le serveur (table des transitions,
-- permission, précondition, verrou optimiste), décision sur les demandes de modification, notes internes.
-- La validation (vers « approved ») exige une revue humaine approuvée : elle arrive avec le module
-- de revue du jalon 7 ; d'ici là, cette transition est refusée par le serveur.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Transitions autorisées (rapport de phase 1 §7.5) : des données, ajustables sans redéploiement.
-- permission_code null = transition réservée au système (contrôle technique, clôture…).
-- -----------------------------------------------------------------------------
create table public.order_status_transitions (
  from_status      public.order_status not null,
  to_status        public.order_status not null,
  permission_code  text references public.permissions (code) on delete restrict,
  precondition     text check (precondition in ('human_review_approved', 'fulfillment_delivery', 'fulfillment_pickup')),
  requires_comment boolean not null default false,
  primary key (from_status, to_status),
  check (from_status <> to_status)
);
comment on table public.order_status_transitions is
  'Transitions de statut autorisées (lot 6.7). permission_code null : système uniquement.';

insert into public.order_status_transitions (from_status, to_status, permission_code, precondition, requires_comment) values
  ('received', 'technical_check', null, null, false),
  ('technical_check', 'human_review', null, null, false),
  ('technical_check', 'correction_requested', null, null, false),
  ('human_review', 'approved', 'reviews.perform', 'human_review_approved', false),
  ('human_review', 'correction_requested', 'reviews.perform', null, true),
  ('correction_requested', 'technical_check', null, null, false),
  ('approved', 'production_preparation', 'production.manage', null, false),
  ('production_preparation', 'in_production', 'production.manage', null, false),
  ('in_production', 'quality_control', 'production.manage', null, false),
  ('quality_control', 'ready', 'quality.record', null, false),
  ('quality_control', 'in_production', 'quality.record', null, true),
  ('ready', 'ready_for_pickup', 'deliveries.manage', 'fulfillment_pickup', false),
  ('ready', 'out_for_delivery', 'deliveries.manage', 'fulfillment_delivery', false),
  ('out_for_delivery', 'delivered', 'deliveries.manage', null, false),
  ('out_for_delivery', 'delivery_failed', 'deliveries.manage', null, true),
  ('delivery_failed', 'out_for_delivery', 'deliveries.manage', null, false),
  ('delivery_failed', 'returned', 'deliveries.manage', null, true),
  ('returned', 'out_for_delivery', 'deliveries.manage', null, false),
  ('ready_for_pickup', 'collected', 'deliveries.manage', null, false),
  ('delivered', 'closed', null, null, false),
  ('collected', 'closed', null, null, false);
-- Annulation par l'équipe (orders.cancel), avec motif, tant que la commande n'est pas remise.
insert into public.order_status_transitions (from_status, to_status, permission_code, requires_comment)
select s, 'cancelled', 'orders.cancel', true
from unnest(array['received', 'technical_check', 'human_review', 'correction_requested', 'approved',
                  'production_preparation', 'in_production', 'quality_control', 'ready', 'ready_for_pickup',
                  'out_for_delivery', 'delivery_failed', 'returned']::public.order_status[]) s;

alter table public.order_status_transitions enable row level security;
create policy "transitions: lecture équipe" on public.order_status_transitions for select to authenticated
  using ((select private.has_permission('orders.read')));
revoke all on public.order_status_transitions from anon, authenticated;
grant select on public.order_status_transitions to authenticated;

create or replace function private.transition_precondition_ok(p_code text, p_order public.orders)
returns boolean
language plpgsql
stable
set search_path = ''
as $$
begin
  if p_code is null then
    return true;
  end if;
  return case p_code
    -- Module de revue humaine : jalon 7. Aucune validation possible sans revue approuvée.
    when 'human_review_approved' then false
    when 'fulfillment_delivery' then p_order.fulfillment = 'delivery'
    when 'fulfillment_pickup' then p_order.fulfillment = 'pickup'
    else false
  end;
end;
$$;
revoke all on function private.transition_precondition_ok(text, public.orders) from public;

-- Transitions que l'utilisateur courant peut déclencher depuis le statut actuel.
create or replace function private.available_transitions(p_order public.orders)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'to_status', t.to_status, 'requires_comment', t.requires_comment,
           'blocked_reason', case when t.precondition = 'human_review_approved'
                                  then 'Validation après revue humaine (module de revue, jalon 7).' end)
           order by t.to_status = 'cancelled', t.to_status), '[]')
  from public.order_status_transitions t
  where t.from_status = p_order.status and t.permission_code is not null
    and private.has_permission(t.permission_code)
    and (t.precondition is null or t.precondition = 'human_review_approved'
         or private.transition_precondition_ok(t.precondition, p_order));
$$;
revoke all on function private.available_transitions(public.orders) from public;

-- -----------------------------------------------------------------------------
-- Notes internes (jamais visibles du client)
-- -----------------------------------------------------------------------------
create table public.order_notes (
  id         uuid primary key default gen_random_uuid(),
  order_id   uuid not null references public.orders (id) on delete cascade,
  author_id  uuid references auth.users (id) on delete set null,
  body       text not null check (char_length(trim(body)) between 1 and 1000),
  created_at timestamptz not null default clock_timestamp()
);
create index order_notes_order_idx on public.order_notes (order_id, created_at);
alter table public.order_notes enable row level security;
create policy "notes: équipe" on public.order_notes for select to authenticated
  using ((select private.has_permission('orders.read')));
revoke all on public.order_notes from anon, authenticated;
grant select on public.order_notes to authenticated;

create or replace function public.add_order_note(p_order_id uuid, p_body text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.orders where id = p_order_id) then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if char_length(trim(coalesce(p_body, ''))) not between 1 and 1000 then
    raise exception 'Note vide ou trop longue (1 000 caractères au plus).' using errcode = '22023';
  end if;
  insert into public.order_notes (order_id, author_id, body) values (p_order_id, auth.uid(), trim(p_body))
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.add_order_note(uuid, text) from public, anon;
grant execute on function public.add_order_note(uuid, text) to authenticated;

-- -----------------------------------------------------------------------------
-- Liste équipe
-- -----------------------------------------------------------------------------
create or replace function public.admin_list_orders(
  p_status public.order_status default null,
  p_search text default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_search text := nullif(trim(coalesce(p_search, '')), '');
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(status, n), '{}')
               from (select status, count(*) as n from public.orders group by status) c),
    'items', (select coalesce(jsonb_agg(row_to_json(x)::jsonb order by x.created_at desc), '[]') from (
      select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, o.created_at, o.is_sample_pricing,
             nullif(trim(concat_ws(' ', p.first_name, p.last_name)), '') as customer_name,
             (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
             exists (select 1 from public.change_requests r where r.order_id = o.id and r.status = 'pending')
               as pending_change
      from public.orders o left join public.profiles p on p.id = o.owner_id
      where (p_status is null or o.status = p_status)
        and (v_search is null or o.number ilike '%' || v_search || '%'
             or concat_ws(' ', p.first_name, p.last_name) ilike '%' || v_search || '%'
             or o.contact_phone like '%' || regexp_replace(v_search, '\s', '', 'g') || '%')
      order by o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)
    ) x)
  );
end;
$$;
revoke all on function public.admin_list_orders(public.order_status, text, integer, integer) from public, anon;
grant execute on function public.admin_list_orders(public.order_status, text, integer, integer) to authenticated;

-- Fiche équipe : suivi complet + client, notes internes, transitions et décisions permises.
create or replace function public.admin_get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_order from public.orders where id = p_order_id;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return public.get_order(p_order_id) || jsonb_build_object(
    'customer', (select jsonb_build_object('name', nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''),
                                           'whatsapp', p.whatsapp_e164, 'email', u.email)
                 from public.profiles p join auth.users u on u.id = p.id where p.id = v_order.owner_id),
    'notes', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'created_at', n.created_at,
                'author', nullif(trim(concat_ws(' ', a.first_name, a.last_name)), '')) order by n.created_at), '[]')
              from public.order_notes n left join public.profiles a on a.id = n.author_id
              where n.order_id = p_order_id),
    'transitions', private.available_transitions(v_order),
    'can_decide_changes', private.has_permission('orders.manage'),
    'updated_at', v_order.updated_at
  );
end;
$$;
revoke all on function public.admin_get_order(uuid) from public, anon;
grant execute on function public.admin_get_order(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- transition_order : changement de statut par l'équipe.
-- p_from protège contre deux actions simultanées (verrou optimiste).
-- -----------------------------------------------------------------------------
create or replace function public.transition_order(
  p_order_id uuid,
  p_from public.order_status,
  p_to public.order_status,
  p_comment text default null
)
returns public.order_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_t public.order_status_transitions;
  v_comment text := nullif(trim(coalesce(p_comment, '')), '');
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or not private.has_permission('orders.read') then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if v_order.status <> p_from then
    raise exception 'La commande a changé de statut entre-temps : rechargez la fiche.' using errcode = '40001';
  end if;
  select * into v_t from public.order_status_transitions where from_status = p_from and to_status = p_to;
  if not found then
    raise exception 'Transition interdite.' using errcode = '22023';
  end if;
  if v_t.permission_code is null or not private.has_permission(v_t.permission_code) then
    raise exception 'Permission insuffisante pour cette transition.' using errcode = '42501';
  end if;
  if v_t.precondition is not null and not private.transition_precondition_ok(v_t.precondition, v_order) then
    raise exception '%', case v_t.precondition
      when 'human_review_approved' then 'La validation exige une revue humaine approuvée.'
      else 'Cette étape ne correspond pas au mode de remise de la commande.' end
      using errcode = '22023';
  end if;
  if v_t.requires_comment and v_comment is null then
    raise exception 'Indiquez un motif.' using errcode = '22023';
  end if;
  if char_length(coalesce(v_comment, '')) > 500 then
    raise exception 'Motif trop long (500 caractères au plus).' using errcode = '22023';
  end if;

  update public.orders set status = p_to where id = p_order_id;
  if p_to = 'cancelled' then
    update public.change_requests set status = 'withdrawn' where order_id = p_order_id and status = 'pending';
  end if;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (p_order_id, p_from, p_to, auth.uid(),
          case when p_to = 'cancelled' then 'Annulée par l''atelier : ' || v_comment else v_comment end);
  return p_to;
end;
$$;
revoke all on function public.transition_order(uuid, public.order_status, public.order_status, text) from public, anon;
grant execute on function public.transition_order(uuid, public.order_status, public.order_status, text) to authenticated;

-- -----------------------------------------------------------------------------
-- decide_change_request : l'équipe (orders.manage) accepte ou refuse une demande.
-- Acceptée avec une nouvelle version : la ligne prend la version et son devis (prix accepté par le
-- client en proposant), la commande est recalculée ; une commande en vérification y retourne.
-- -----------------------------------------------------------------------------
insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('order.change_accepted', 'orders', 'client', 'Modification acceptée',
   'Votre demande de modification sur la commande {{numero}} a été acceptée.',
   'Votre demande de modification a été acceptée.', 'Client : demande de modification acceptée'),
  ('order.change_rejected', 'orders', 'client', 'Modification refusée',
   'Votre demande de modification sur la commande {{numero}} n''a pas pu être acceptée.',
   'Une demande de modification n''a pas été acceptée.', 'Client : demande de modification refusée')
on conflict (code) do nothing;

create or replace function public.decide_change_request(p_id uuid, p_accept boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_req public.change_requests;
  v_order public.orders;
  v_quote public.price_quotes;
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_items integer;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_req from public.change_requests where id = p_id for update;
  if not found then
    raise exception 'Demande introuvable.' using errcode = 'P0002';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'Cette demande a déjà été traitée.' using errcode = '22023';
  end if;
  if not coalesce(p_accept, false) and v_note is null then
    raise exception 'Indiquez au client le motif du refus.' using errcode = '22023';
  end if;
  select * into v_order from public.orders where id = v_req.order_id for update;

  if p_accept and v_req.proposed_creation_version_id is not null then
    if not private.order_status_allowed('orders.change_request_statuses', v_order.status) then
      raise exception 'La commande est déjà en fabrication : la nouvelle version ne peut plus être prise.'
        using errcode = '22023';
    end if;
    select * into v_quote from public.price_quotes where id = v_req.proposed_quote_id;
    update public.order_items
      set creation_version_id = v_req.proposed_creation_version_id, quote_id = v_quote.id,
          total_fcfa = v_quote.total_fcfa, price_detail = v_quote.result - 'quote_id' - 'expires_at',
          techniques = coalesce((select jsonb_object_agg(z ->> 'zone_code', z ->> 'technique_code')
                                 from jsonb_array_elements(v_quote.result -> 'zones') z), '{}')
      where id = v_req.order_item_id;
    select sum(total_fcfa) into v_items from public.order_items where order_id = v_order.id;
    update public.orders set items_total_fcfa = v_items, total_fcfa = v_items + delivery_fee_fcfa
      where id = v_order.id;
    if v_order.status in ('human_review', 'correction_requested') then
      update public.orders set status = 'technical_check' where id = v_order.id;
      insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
      values (v_order.id, v_order.status, 'technical_check', auth.uid(), 'Nouvelle version à vérifier');
    end if;
  end if;

  update public.change_requests
    set status = case when p_accept then 'accepted' else 'rejected' end::public.change_request_status,
        decided_by = auth.uid(), decided_at = now(), decision_note = v_note
    where id = p_id;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  select v_order.id, o.status, o.status, auth.uid(),
         case when p_accept then 'Modification acceptée' else 'Modification refusée' end
         || coalesce(' : ' || v_note, '')
  from public.orders o where o.id = v_order.id;
  perform private.notify(v_order.owner_id, case when p_accept then 'order.change_accepted' else 'order.change_rejected' end,
                         jsonb_build_object('numero', v_order.number),
                         jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id));
end;
$$;
revoke all on function public.decide_change_request(uuid, boolean, text) from public, anon;
grant execute on function public.decide_change_request(uuid, boolean, text) to authenticated;
