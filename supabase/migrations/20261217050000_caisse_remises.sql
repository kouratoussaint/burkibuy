-- Lot C4 (17/12/2026) : argent liquide détenu par chaque livreur ou caissier et remises d'espèces à la boutique.
-- Détenu = espèces encaissées (paiements « Espèces » non annulés qu'il a reçus) − remises enregistrées.
-- Le gérant (payments.void) enregistre une remise, voit les soldes de tous et la clôture du jour ; chacun
-- (payments.record) voit son propre solde. Les paiements mobiles ne sont pas de l'argent en main.

create table public.cash_handovers (
  id           uuid primary key default gen_random_uuid(),
  from_user    uuid not null references auth.users (id) on delete restrict,
  amount_fcfa  integer not null check (amount_fcfa > 0),
  received_by  uuid references auth.users (id) on delete set null default auth.uid(),
  note         text check (char_length(note) <= 200),
  created_at   timestamptz not null default now(),
  voided_at    timestamptz,
  voided_by    uuid references auth.users (id) on delete set null,
  void_reason  text check (char_length(void_reason) <= 200)
);
comment on table public.cash_handovers is 'Remises d''espèces d''un membre de l''équipe à la boutique (lot C4). Écriture par RPC.';
create index cash_handovers_from_idx on public.cash_handovers (from_user, created_at desc);
alter table public.cash_handovers enable row level security;
create policy "remises: gérant ou intéressé" on public.cash_handovers for select to authenticated
  using (private.has_permission('payments.void') or from_user = auth.uid());
create trigger cash_handovers_audit after insert or update or delete on public.cash_handovers
  for each row execute function private.audit_row();

create or replace function private.cash_held(p_user uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select ((select coalesce(sum(p.amount_fcfa), 0) from public.payments p
           where p.received_by = p_user and p.method = 'cash' and p.voided_at is null)
        - (select coalesce(sum(h.amount_fcfa), 0) from public.cash_handovers h
           where h.from_user = p_user and h.voided_at is null))::integer;
$$;
revoke all on function private.cash_held(uuid) from public, anon, authenticated;

-- Soldes, remises récentes et clôture d'un jour (gérant : toute l'équipe ; sinon : soi-même).
create or replace function public.cash_overview(p_day date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_all boolean := private.has_permission('payments.void');
  v_day date := coalesce(p_day, (now() at time zone 'Africa/Ouagadougou')::date);
  v_start timestamptz := v_day::timestamp at time zone 'Africa/Ouagadougou';
  v_end timestamptz := (v_day + 1)::timestamp at time zone 'Africa/Ouagadougou';
begin
  if not (v_all or private.has_permission('payments.record')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'can_manage', v_all,
    'day', v_day,
    'people', (select coalesce(jsonb_agg(jsonb_build_object(
        'user_id', u.id, 'name', private.person_name(u.id), 'held_fcfa', private.cash_held(u.id),
        'day_cash_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                          where p.received_by = u.id and p.method = 'cash' and p.voided_at is null
                            and p.received_at >= v_start and p.received_at < v_end),
        'day_mobile_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                            where p.received_by = u.id and p.method <> 'cash' and p.voided_at is null
                              and p.received_at >= v_start and p.received_at < v_end),
        'day_handed_fcfa', (select coalesce(sum(h.amount_fcfa), 0) from public.cash_handovers h
                            where h.from_user = u.id and h.voided_at is null
                              and h.created_at >= v_start and h.created_at < v_end),
        'last_handover_at', (select max(h.created_at) from public.cash_handovers h
                             where h.from_user = u.id and h.voided_at is null))
      order by private.cash_held(u.id) desc, private.person_name(u.id)), '[]')
      from (select distinct p.received_by as id from public.payments p where p.received_by is not null
            union select h.from_user from public.cash_handovers h) u
      where v_all or u.id = v_uid),
    'handovers', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', h.id, 'from_user', h.from_user, 'from_name', private.person_name(h.from_user),
        'amount_fcfa', h.amount_fcfa, 'received_by_name', private.person_name(h.received_by), 'note', h.note,
        'created_at', h.created_at, 'voided', h.voided_at is not null, 'void_reason', h.void_reason)
      order by h.created_at desc), '[]')
      from (select * from public.cash_handovers h where v_all or h.from_user = v_uid
            order by h.created_at desc limit 100) h)
  );
end;
$$;
revoke all on function public.cash_overview(date) from public, anon;
grant execute on function public.cash_overview(date) to authenticated;

create or replace function public.record_cash_handover(p_from uuid, p_amount integer, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_held integer;
  v_id uuid;
begin
  if not private.has_permission('payments.void') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Indiquez le montant remis.' using errcode = '22023';
  end if;
  -- Une remise à la fois par personne (deux gérants ne comptent pas deux fois le même argent).
  perform pg_advisory_xact_lock(hashtextextended('cash:' || p_from::text, 0));
  v_held := private.cash_held(p_from);
  if p_amount > v_held then
    raise exception 'Montant supérieur aux espèces détenues (% FCFA).',
      replace(to_char(v_held, 'FM999,999,999'), ',', U&'\202F') using errcode = '22023';
  end if;
  insert into public.cash_handovers (from_user, amount_fcfa, note)
  values (p_from, p_amount, nullif(btrim(p_note), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'held_fcfa', v_held - p_amount);
end;
$$;
revoke all on function public.record_cash_handover(uuid, integer, text) from public, anon;
grant execute on function public.record_cash_handover(uuid, integer, text) to authenticated;

create or replace function public.void_cash_handover(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('payments.void') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'Indiquez le motif de l''annulation.' using errcode = '22023';
  end if;
  update public.cash_handovers set voided_at = now(), voided_by = auth.uid(), void_reason = btrim(p_reason)
   where id = p_id and voided_at is null;
  if not found then
    raise exception 'Remise introuvable ou déjà annulée.' using errcode = 'P0002';
  end if;
end;
$$;
revoke all on function public.void_cash_handover(uuid, text) from public, anon;
grant execute on function public.void_cash_handover(uuid, text) to authenticated;
