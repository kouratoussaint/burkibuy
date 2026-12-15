-- =============================================================================
-- Jalon 8 · Lot 8.3 — Encaissements (paiement à la réception)
--   Un rôle autorisé (payments.record : responsable, caissier) enregistre un paiement reçu ; chaque paiement a
--   un numéro de reçu (REC-000001), visible du client avec le reste à payer. Rejeu sans doublon (clé
--   d'idempotence). Pas de paiement au-delà du reste à payer. Annulation (payments.void) avec motif, tracée.
--   Une commande livrée ou retirée et entièrement payée est clôturée automatiquement ; elle est rouverte si un
--   encaissement est annulé.
--   Moyens proposés : espèces, mobile money, autre (référence et note facultatives) — à confirmer.
-- =============================================================================

create type public.payment_method as enum ('cash', 'mobile_money', 'other');
create sequence public.payment_receipt_seq;

create table public.payments (
  id              uuid primary key default gen_random_uuid(),
  order_id        uuid not null references public.orders (id) on delete cascade,
  receipt_number  text not null unique,
  amount_fcfa     integer not null check (amount_fcfa > 0),
  method          public.payment_method not null,
  reference       text check (char_length(reference) <= 80),
  note            text check (char_length(note) <= 300),
  received_by     uuid default auth.uid() references auth.users (id) on delete set null,
  received_at     timestamptz not null default now(),
  idempotency_key uuid not null unique,
  voided_at       timestamptz,
  voided_by       uuid references auth.users (id) on delete set null,
  void_reason     text check (char_length(void_reason) <= 300),
  check ((voided_at is null) = (void_reason is null))
);
comment on table public.payments is 'Encaissements à la réception (lot 8.3). Écriture uniquement par RPC.';
create index payments_order_idx on public.payments (order_id);
create index payments_received_idx on public.payments (received_at desc);
create trigger audit_payments after insert or update or delete on public.payments
  for each row execute function private.audit_row();

alter table public.payments enable row level security;
create policy "payments: client propriétaire ou équipe" on public.payments for select to authenticated
  using ((select private.has_permission('orders.read'))
         or exists (select 1 from public.orders o where o.id = order_id and o.owner_id = (select auth.uid())));
revoke all on public.payments from anon, authenticated;
grant select on public.payments to authenticated;

create or replace function private.order_paid(p_order_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(amount_fcfa), 0)::integer from public.payments where order_id = p_order_id and voided_at is null;
$$;
revoke all on function private.order_paid(uuid) from public;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('order.payment_received', 'orders', 'client', 'Paiement reçu',
   'Nous avons reçu {{montant}} pour la commande {{numero}} (reçu {{recu}}). Merci !',
   'Votre paiement a bien été reçu.', 'Client : paiement enregistré')
on conflict (code) do nothing;

-- Clôture automatique : livrée ou retirée et entièrement payée.
create or replace function private.order_close_if_paid(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if v_order.status in ('delivered', 'collected') and private.order_paid(p_order_id) >= v_order.total_fcfa then
    update public.orders set status = 'closed' where id = p_order_id;
    insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
    values (p_order_id, v_order.status, 'closed', null, 'Commande remise et payée : clôturée', true);
  end if;
end;
$$;
revoke all on function private.order_close_if_paid(uuid) from public;

-- Après l'étape « Livrée » ou « Retirée » (événement enregistré), clôture si tout est payé.
create or replace function private.order_close_on_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.to_status in ('delivered', 'collected') and new.from_status is distinct from new.to_status then
    perform private.order_close_if_paid(new.order_id);
  end if;
  return null;
end;
$$;
revoke all on function private.order_close_on_event() from public;
create trigger order_events_close_when_paid after insert on public.order_events
  for each row execute function private.order_close_on_event();

create or replace function public.record_payment(
  p_order_id uuid,
  p_amount_fcfa integer,
  p_method public.payment_method,
  p_idempotency_key uuid,
  p_reference text default null,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_existing public.payments;
  v_payment public.payments;
  v_balance integer;
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_idempotency_key is null then
    raise exception 'Clé d''encaissement manquante.' using errcode = '22023';
  end if;
  select * into v_existing from public.payments where idempotency_key = p_idempotency_key;
  if found then
    return jsonb_build_object('id', v_existing.id, 'receipt_number', v_existing.receipt_number, 'replayed', true);
  end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if v_order.status = 'cancelled' then
    raise exception 'Cette commande est annulée.' using errcode = '22023';
  end if;
  v_balance := v_order.total_fcfa - private.order_paid(p_order_id);
  if p_amount_fcfa is null or p_amount_fcfa <= 0 then
    raise exception 'Indiquez le montant reçu.' using errcode = '22023';
  end if;
  if p_amount_fcfa > v_balance then
    raise exception 'Montant supérieur au reste à payer (% FCFA).', greatest(v_balance, 0) using errcode = '22023';
  end if;
  insert into public.payments (order_id, receipt_number, amount_fcfa, method, reference, note, idempotency_key)
  values (p_order_id, 'REC-' || lpad(nextval('public.payment_receipt_seq')::text, 6, '0'), p_amount_fcfa, p_method,
          nullif(btrim(p_reference), ''), nullif(btrim(p_note), ''), p_idempotency_key)
  returning * into v_payment;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (p_order_id, v_order.status, v_order.status, auth.uid(),
          'Encaissement ' || v_payment.receipt_number || ' : ' || p_amount_fcfa || ' FCFA', false);
  perform private.notify(v_order.owner_id, 'order.payment_received',
    jsonb_build_object('numero', v_order.number, 'recu', v_payment.receipt_number,
                       'montant', replace(to_char(p_amount_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
    jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id));
  perform private.order_close_if_paid(p_order_id);
  return jsonb_build_object('id', v_payment.id, 'receipt_number', v_payment.receipt_number, 'replayed', false,
                            'balance_fcfa', greatest(v_balance - p_amount_fcfa, 0));
end;
$$;
revoke all on function public.record_payment(uuid, integer, public.payment_method, uuid, text, text) from public, anon;
grant execute on function public.record_payment(uuid, integer, public.payment_method, uuid, text, text) to authenticated;

create or replace function public.void_payment(p_payment_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payment public.payments;
  v_order public.orders;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not private.has_permission('payments.void') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_payment from public.payments where id = p_payment_id for update;
  if not found then
    raise exception 'Encaissement introuvable.' using errcode = 'P0002';
  end if;
  if v_payment.voided_at is not null then
    raise exception 'Cet encaissement est déjà annulé.' using errcode = '22023';
  end if;
  if v_reason is null then
    raise exception 'Indiquez le motif de l''annulation.' using errcode = '22023';
  end if;
  update public.payments set voided_at = now(), voided_by = auth.uid(), void_reason = left(v_reason, 300)
  where id = p_payment_id;
  select * into v_order from public.orders where id = v_payment.order_id for update;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (v_order.id, v_order.status, v_order.status, auth.uid(),
          'Encaissement ' || v_payment.receipt_number || ' annulé : ' || v_reason, false);
  -- Une commande clôturée redevient livrée ou retirée : il reste à payer.
  if v_order.status = 'closed' then
    update public.orders set status = case when v_order.fulfillment = 'delivery' then 'delivered' else 'collected' end::public.order_status
    where id = v_order.id;
    insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
    values (v_order.id, 'closed', case when v_order.fulfillment = 'delivery' then 'delivered' else 'collected' end::public.order_status,
            auth.uid(), 'Réouverte : encaissement annulé', false);
  end if;
end;
$$;
revoke all on function public.void_payment(uuid, text) from public, anon;
grant execute on function public.void_payment(uuid, text) to authenticated;

-- Journal de caisse : encaissements d'une période, totaux par moyen (payments.record ou payments.void).
create or replace function public.admin_list_payments(p_from date default current_date, p_to date default current_date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.has_permission('payments.record') or private.has_permission('payments.void')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                'id', p.id, 'receipt_number', p.receipt_number, 'order_id', p.order_id, 'order_number', o.number,
                'amount_fcfa', p.amount_fcfa, 'method', p.method, 'reference', p.reference, 'note', p.note,
                'received_at', p.received_at, 'received_by', private.person_name(p.received_by),
                'voided', p.voided_at is not null, 'void_reason', p.void_reason) order by p.received_at desc), '[]')
              from public.payments p join public.orders o on o.id = p.order_id
              where p.received_at >= p_from and p.received_at < p_to + 1),
    'total_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.payments
                   where voided_at is null and received_at >= p_from and received_at < p_to + 1),
    'by_method', (select coalesce(jsonb_object_agg(method, total), '{}') from (
                    select method, sum(amount_fcfa) as total from public.payments
                    where voided_at is null and received_at >= p_from and received_at < p_to + 1 group by method) m),
    'can_void', private.has_permission('payments.void'));
end;
$$;
revoke all on function public.admin_list_payments(date, date) from public, anon;
grant execute on function public.admin_list_payments(date, date) to authenticated;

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
    'delivery_date', v_order.delivery_date,
    'paid_fcfa', private.order_paid(v_order.id),
    'balance_fcfa', greatest(v_order.total_fcfa - private.order_paid(v_order.id), 0),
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

create or replace function public.courier_deliveries(p_all boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_all boolean := coalesce(p_all, false) and private.has_permission('orders.manage');
begin
  if not private.has_permission('deliveries.manage') and not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.sort_date, x.number), '[]') from (
    select o.id, o.number, o.status, o.address, o.contact_phone, o.total_fcfa, o.delivery_date, o.courier_id,
           coalesce(o.delivery_date, '9999-12-31'::date) as sort_date,
           greatest(o.total_fcfa - private.order_paid(o.id), 0) as balance_fcfa,
           private.person_name(o.courier_id) as courier_name,
           nullif(trim(concat_ws(' ', p.first_name, p.last_name)), '') as customer_name,
           (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
           private.available_transitions(o) as transitions
    from public.orders o
    left join public.profiles p on p.id = o.owner_id
    where o.fulfillment = 'delivery'
      and (v_all or o.courier_id = auth.uid())
      and (o.status in ('approved', 'production_preparation', 'ready', 'out_for_delivery', 'delivery_failed', 'returned')
           or (o.status = 'delivered' and o.updated_at >= current_date))
  ) x);
end;
$$;
