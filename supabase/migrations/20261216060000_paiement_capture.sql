-- =============================================================================
-- Jalon 10 · Lot 10.5 — Paiement mobile par capture (D25, D26)
-- Le client paie par Orange Money ou Moov Money aux numéros de la boutique (réglables), puis envoie la capture
-- de la transaction. L'équipe (payments.record) la vérifie : validée, elle devient un encaissement ordinaire
-- (reçu numéroté, record_payment) ; refusée, le client reçoit le motif. Captures dans un bucket privé, effacées
-- 12 mois après leur vérification ou à la suppression du compte.
-- =============================================================================

-- Réglages (16/12/2026 : numéros fournis par la boutique ; codes d'accès au menu, à vérifier par la boutique).
insert into private.setting_specs (key, kind, is_public, label) values
  ('payments.mobile_money', 'json', true, 'Paiement mobile (numéros, titulaire, code)');
insert into public.app_settings (key, value, is_public) values (
  'payments.mobile_money',
  '{"orange_money": {"enabled": true, "number": "+22667402044", "holder": "KOURA Toussaint", "ussd": "*144*2#"},
    "moov_money": {"enabled": true, "number": "+22671222228", "holder": "KOURA Toussaint", "ussd": "*555#"}}'::jsonb,
  true)
on conflict (key) do nothing;

-- Bucket privé des captures : <commande>/<fichier>.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment-proofs', 'payment-proofs', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create policy "payment-proofs: dépôt pour sa commande" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'payment-proofs'
              and exists (select 1 from public.orders o
                          where o.id::text = (storage.foldername(name))[1] and o.owner_id = (select auth.uid())));
create policy "payment-proofs: lecture client ou caisse" on storage.objects
  for select to authenticated
  using (bucket_id = 'payment-proofs'
         and ((select private.has_permission('payments.record'))
              or exists (select 1 from public.orders o
                         where o.id::text = (storage.foldername(name))[1] and o.owner_id = (select auth.uid()))));

create table public.payment_proofs (
  id            uuid primary key default gen_random_uuid(),
  order_id      uuid not null references public.orders (id) on delete cascade,
  method        public.payment_method not null check (method in ('orange_money', 'moov_money')),
  amount_fcfa   integer not null check (amount_fcfa > 0),
  image_path    text check (image_path ~ '^[0-9a-f-]{36}/[A-Za-z0-9._-]+$'),
  status        text not null default 'pending' check (status in ('pending', 'validated', 'rejected')),
  reject_reason text check (char_length(reject_reason) <= 300),
  payment_id    uuid references public.payments (id) on delete set null,
  submitted_by  uuid default auth.uid() references auth.users (id) on delete set null,
  reviewed_by   uuid references auth.users (id) on delete set null,
  created_at    timestamptz not null default now(),
  reviewed_at   timestamptz
);
create index payment_proofs_pending_idx on public.payment_proofs (created_at) where status = 'pending';
create index payment_proofs_order_idx on public.payment_proofs (order_id);
create trigger audit_payment_proofs after insert or update or delete on public.payment_proofs
  for each row execute function private.audit_row();
alter table public.payment_proofs enable row level security;
create policy payment_proofs_read on public.payment_proofs for select to authenticated
  using ((select private.has_permission('payments.record'))
         or exists (select 1 from public.orders o where o.id = order_id and o.owner_id = (select auth.uid())));
grant select on public.payment_proofs to authenticated;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('payment.proof_rejected', 'orders', 'client', 'Capture de paiement refusée',
   'La capture envoyée pour la commande {{numero}} n''a pas pu être validée : {{motif}}. Vous pouvez en envoyer une autre.',
   'Votre capture de paiement doit être renvoyée.', 'Capture de paiement refusée par la boutique'),
  ('team.payment_proof', 'orders', 'team', 'Capture de paiement à vérifier',
   'Commande {{numero}} : {{montant}} par {{moyen}}.', 'Une capture de paiement attend votre vérification.',
   'Nouvelle capture de paiement envoyée par un client')
on conflict (code) do nothing;

create or replace function public.submit_payment_proof(p_order_id uuid, p_method public.payment_method,
                                                       p_amount_fcfa integer, p_image_path text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_balance integer;
  v_id uuid;
  u uuid;
begin
  select * into v_order from public.orders where id = p_order_id and owner_id = auth.uid();
  if not found then raise exception 'Commande introuvable.' using errcode = 'P0002'; end if;
  if v_order.status = 'cancelled' then raise exception 'Cette commande est annulée.' using errcode = '22023'; end if;
  if p_method not in ('orange_money', 'moov_money') then
    raise exception 'Moyen de paiement mobile inconnu.' using errcode = '22023';
  end if;
  if coalesce(((select value from public.app_settings where key = 'payments.mobile_money') -> p_method::text ->> 'enabled')::boolean, false) is not true then
    raise exception 'Ce moyen de paiement n''est pas proposé par la boutique.' using errcode = '22023';
  end if;
  v_balance := v_order.total_fcfa - private.order_paid(p_order_id)
               - coalesce((select sum(amount_fcfa) from public.payment_proofs
                           where order_id = p_order_id and status = 'pending'), 0);
  if p_amount_fcfa is null or p_amount_fcfa <= 0 then
    raise exception 'Indiquez le montant payé.' using errcode = '22023';
  end if;
  if p_amount_fcfa > v_balance then
    raise exception 'Montant supérieur au reste à payer (% FCFA).', greatest(v_balance, 0) using errcode = '22023';
  end if;
  if p_image_path is null or split_part(p_image_path, '/', 1) <> p_order_id::text then
    raise exception 'Capture manquante.' using errcode = '22023';
  end if;
  insert into public.payment_proofs (order_id, method, amount_fcfa, image_path)
  values (p_order_id, p_method, p_amount_fcfa, p_image_path) returning id into v_id;
  for u in select private.users_with_permission('payments.record') loop
    perform private.notify(u, 'team.payment_proof',
      jsonb_build_object('numero', v_order.number, 'montant', p_amount_fcfa || ' FCFA',
                         'moyen', case p_method when 'orange_money' then 'Orange Money' else 'Moov Money' end),
      jsonb_build_object('route', '/admin/captures'));
  end loop;
  return v_id;
end;
$$;
revoke all on function public.submit_payment_proof(uuid, public.payment_method, integer, text) from public, anon;
grant execute on function public.submit_payment_proof(uuid, public.payment_method, integer, text) to authenticated;

-- Vérification : validée (encaissement au montant constaté) ou refusée (motif obligatoire).
create or replace function public.review_payment_proof(p_id uuid, p_accept boolean, p_amount_fcfa integer default null,
                                                       p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.payment_proofs;
  v_order public.orders;
  v_result jsonb;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into p from public.payment_proofs where id = p_id for update;
  if not found then raise exception 'Capture introuvable.' using errcode = 'P0002'; end if;
  if p.status <> 'pending' then raise exception 'Capture déjà vérifiée.' using errcode = '22023'; end if;
  select * into v_order from public.orders where id = p.order_id;
  if p_accept then
    v_result := public.record_payment(p.order_id, coalesce(p_amount_fcfa, p.amount_fcfa), p.method, p.id,
                                      'Capture vérifiée', null);
    update public.payment_proofs set status = 'validated', payment_id = (v_result ->> 'id')::uuid,
      amount_fcfa = coalesce(p_amount_fcfa, p.amount_fcfa), reviewed_by = auth.uid(), reviewed_at = now()
    where id = p_id;
    return v_result;
  end if;
  if v_reason is null then raise exception 'Indiquez le motif du refus.' using errcode = '22023'; end if;
  update public.payment_proofs set status = 'rejected', reject_reason = left(v_reason, 300),
    reviewed_by = auth.uid(), reviewed_at = now()
  where id = p_id;
  perform private.notify(v_order.owner_id, 'payment.proof_rejected',
    jsonb_build_object('numero', v_order.number, 'motif', v_reason),
    jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id));
  return jsonb_build_object('status', 'rejected');
end;
$$;
revoke all on function public.review_payment_proof(uuid, boolean, integer, text) from public, anon;
grant execute on function public.review_payment_proof(uuid, boolean, integer, text) to authenticated;

-- Captures à vérifier (console), avec le numéro et le client.
create or replace function public.pending_payment_proofs()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'order_id', p.order_id, 'number', o.number, 'method', p.method, 'amount_fcfa', p.amount_fcfa,
      'image_path', p.image_path, 'created_at', p.created_at, 'customer', coalesce(private.person_name(o.owner_id), 'Compte supprimé'),
      'total_fcfa', o.total_fcfa, 'balance_fcfa', greatest(o.total_fcfa - private.order_paid(o.id), 0))
      order by p.created_at), '[]')
    from public.payment_proofs p join public.orders o on o.id = p.order_id
    where p.status = 'pending');
end;
$$;
revoke all on function public.pending_payment_proofs() from public, anon;
grant execute on function public.pending_payment_proofs() to authenticated;

-- Effacement : compte supprimé (expéditeur effacé) ou 12 mois après vérification.
create or replace function private.proof_owner_erased()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.submitted_by is null and old.submitted_by is not null and new.image_path is not null then
    insert into private.pending_file_erasure (bucket, path) values ('payment-proofs', new.image_path)
    on conflict do nothing;
    new.image_path := null;
  end if;
  return new;
end;
$$;
revoke all on function private.proof_owner_erased() from public, anon;
create trigger payment_proofs_owner_erased before update of submitted_by on public.payment_proofs
  for each row execute function private.proof_owner_erased();

create or replace function public.pending_file_erasures(p_limit integer default 500)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 500), 1), 1000);
begin
  -- Captures vérifiées depuis plus de 12 mois : le reçu reste la pièce comptable.
  insert into private.pending_file_erasure (bucket, path)
  select 'payment-proofs', image_path from public.payment_proofs
  where image_path is not null and status <> 'pending' and reviewed_at < now() - interval '12 months'
  on conflict do nothing;
  update public.payment_proofs set image_path = null
  where image_path is not null and status <> 'pending' and reviewed_at < now() - interval '12 months';
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'bucket', bucket, 'path', path) order by id), '[]')
          from (select * from private.pending_file_erasure order by id limit v_limit) f);
end;
$$;
revoke all on function public.pending_file_erasures(integer) from public, anon, authenticated;
grant execute on function public.pending_file_erasures(integer) to service_role;
