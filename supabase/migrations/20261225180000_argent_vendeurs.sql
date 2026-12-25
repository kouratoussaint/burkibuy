-- =============================================================================
-- Lot V3 : l'argent des vendeurs (décisions B7 à B9, B18, B19, B41 à B44 ; maquettes V3 validées le 25/12/2026 à 15:29).
--  * Un grand livre par boutique, en ajout seul : une ligne par vente terminée, versement, règlement ou correction.
--    Le solde se recalcule toujours à partir de ces lignes.
--  * Le vendeur demande un versement ; BurkiBuy l'envoie et note la référence.
--  * La commission due sur les espèces s'accumule ; à la limite réglée, la boutique est bloquée puis rouverte seule.
-- Tout passe par des fonctions : aucune table n'est lisible directement.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Droit et réglages
-- -----------------------------------------------------------------------------
insert into public.permissions (code, module, description) values
  ('shops.payouts', 'boutiques', 'Verser l''argent des vendeurs et vérifier leurs règlements')
on conflict (code) do nothing;
insert into public.role_permissions (role_id, permission_code)
select id, 'shops.payouts' from public.roles where code = 'super_admin'
on conflict do nothing;

insert into private.setting_specs (key, kind, is_public, label) values
  ('payouts.min_amount', 'money', false, 'Montant minimum d''un versement'),
  ('payouts.delay_hours', 'integer', false, 'Versement en (heures)'),
  ('payouts.identity_required', 'boolean', false, 'Pièce d''identité au premier versement'),
  ('payouts.debt_limit', 'money', false, 'Limite de dette avant blocage'),
  ('payouts.debt_warn_percent', 'integer', false, 'Prévenir le vendeur à (pourcentage de la limite)'),
  ('payouts.debt_block', 'boolean', false, 'Bloquer automatiquement'),
  ('payouts.debt_reopen', 'boolean', false, 'Rouvrir dès le paiement vérifié')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('payouts.min_amount', '5000', false),
  ('payouts.delay_hours', '24', false),
  ('payouts.identity_required', 'true', false),
  ('payouts.debt_limit', '10000', false),
  ('payouts.debt_warn_percent', '80', false),
  ('payouts.debt_block', 'true', false),
  ('payouts.debt_reopen', 'true', false)
on conflict (key) do nothing;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('shop.payout_paid', 'account', 'client', 'Votre argent est envoyé', '{{montant}} envoyés sur votre {{moyen}}. Référence : {{reference}}.',
   '{{montant}} envoyés sur votre {{moyen}}.', 'Vendeur : versement fait (V3)'),
  ('shop.payout_refused', 'account', 'client', 'Versement refusé', 'Votre demande de {{montant}} est refusée : {{motif}}. L''argent reste disponible dans Mon argent.',
   'Demande de {{montant}} refusée.', 'Vendeur : versement refusé (V3)'),
  ('shop.debt_warning', 'account', 'client', 'Somme due à BurkiBuy', 'Vous devez {{montant}} de commission. À {{limite}}, votre boutique ne reçoit plus de commandes.',
   'Vous devez {{montant}} de commission.', 'Vendeur : dette proche de la limite (V3)'),
  ('shop.debt_blocked', 'account', 'client', 'Votre boutique est bloquée', 'Réglez {{montant}} à BurkiBuy pour la rouvrir. Terminez vos commandes en cours normalement.',
   'Réglez {{montant}} pour rouvrir votre boutique.', 'Vendeur : boutique bloquée par la dette (V3)'),
  ('shop.settlement_accepted', 'account', 'client', 'Règlement reçu', 'BurkiBuy a bien reçu {{montant}}.', 'BurkiBuy a bien reçu {{montant}}.',
   'Vendeur : règlement vérifié (V3)'),
  ('shop.settlement_rejected', 'account', 'client', 'Règlement refusé', 'Votre capture de {{montant}} est refusée : {{motif}}.', 'Capture de {{montant}} refusée.',
   'Vendeur : règlement refusé (V3)'),
  ('team.payout.requested', 'account', 'team', 'Versement à faire', '{{boutique}} demande {{montant}}.', '{{boutique}} demande {{montant}}.',
   'Équipe : versement demandé (V3)'),
  ('team.payout.late', 'account', 'team', 'Versement en retard', 'Le versement de {{montant}} à {{boutique}} a dépassé son délai.', '{{boutique}} attend {{montant}}.',
   'Équipe : versement en retard (V3)'),
  ('team.settlement.received', 'account', 'team', 'Règlement à vérifier', '{{boutique}} a envoyé une capture de {{montant}}.', '{{boutique}} : {{montant}} à vérifier.',
   'Équipe : règlement d''une dette (V3)')
on conflict (code) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Tables
-- -----------------------------------------------------------------------------
create table public.shop_payout_accounts (
  shop_id    uuid not null references public.shops (id) on delete cascade,
  method     public.payment_method not null check (method in ('orange_money', 'moov_money')),
  phone      text not null check (phone ~ '^\+226[0-9]{8}$'),
  holder     text not null check (char_length(holder) between 2 and 80 and holder = btrim(holder)),
  updated_at timestamptz not null default now(),
  primary key (shop_id, method)
);

create sequence public.shop_payout_number_seq;
revoke all on sequence public.shop_payout_number_seq from anon, authenticated;
create table public.shop_payouts (
  id              uuid primary key default gen_random_uuid(),
  number          text not null unique,
  shop_id         uuid not null references public.shops (id) on delete restrict,
  amount_fcfa     integer not null check (amount_fcfa > 0),
  -- Argent disponible au moment de la demande.
  available_fcfa  integer not null,
  method          public.payment_method not null check (method in ('orange_money', 'moov_money')),
  phone           text not null,
  holder          text not null,
  status          text not null default 'requested' check (status in ('requested', 'paid', 'refused', 'cancelled')),
  requested_at    timestamptz not null default now(),
  due_at          timestamptz not null,
  -- Ouverte par une personne de l'équipe : l'envoi peut être en cours, le vendeur ne peut plus annuler.
  taken_at        timestamptz,
  taken_by        uuid references auth.users (id) on delete set null,
  decided_at      timestamptz,
  decided_by      uuid references auth.users (id) on delete set null,
  reference       text check (char_length(reference) <= 60),
  proof_path      text,
  reason          text check (char_length(reason) <= 300),
  late_alerted_at timestamptz,
  check ((status = 'requested') = (decided_at is null)),
  check (status <> 'paid' or reference is not null),
  check (status <> 'refused' or reason is not null)
);
create unique index shop_payouts_one_open_idx on public.shop_payouts (shop_id) where status = 'requested';
create unique index shop_payouts_reference_idx on public.shop_payouts (method, upper(reference)) where status = 'paid';
create index shop_payouts_status_idx on public.shop_payouts (status, due_at);

-- Le vendeur règle sa dette par mobile money ; BurkiBuy vérifie la capture.
create table public.shop_settlements (
  id          uuid primary key default gen_random_uuid(),
  shop_id     uuid not null references public.shops (id) on delete restrict,
  method      public.payment_method not null check (method in ('orange_money', 'moov_money')),
  amount_fcfa integer not null check (amount_fcfa > 0),
  image_path  text not null unique,
  status      text not null default 'pending' check (status in ('pending', 'accepted', 'rejected')),
  reason      text check (char_length(reason) <= 300),
  created_at  timestamptz not null default now(),
  decided_at  timestamptz,
  decided_by  uuid references auth.users (id) on delete set null,
  check ((status = 'pending') = (decided_at is null))
);
create unique index shop_settlements_one_open_idx on public.shop_settlements (shop_id) where status = 'pending';

create table public.shop_ledger (
  id              bigint generated always as identity primary key,
  shop_id         uuid not null references public.shops (id) on delete restrict,
  kind            text not null check (kind in ('order', 'return', 'correction', 'payout', 'payout_back', 'settlement')),
  -- Positif : pour le vendeur ; négatif : pour BurkiBuy ou déjà versé.
  amount_fcfa     integer not null,
  order_id        uuid references public.orders (id) on delete restrict,
  payout_id       uuid references public.shop_payouts (id) on delete restrict,
  settlement_id   uuid references public.shop_settlements (id) on delete restrict,
  -- Détail d'une vente, pour les chiffres du mois.
  sales_fcfa      integer not null default 0,
  delivery_fcfa   integer not null default 0,
  commission_fcfa integer not null default 0,
  cash_fcfa       integer not null default 0,
  available_at    timestamptz not null default now(),
  created_at      timestamptz not null default now()
);
comment on table public.shop_ledger is 'Grand livre des boutiques, en ajout seul : une erreur se corrige par une nouvelle ligne.';
create index shop_ledger_shop_idx on public.shop_ledger (shop_id, created_at desc);
create index shop_ledger_order_idx on public.shop_ledger (order_id);

alter table public.shop_payout_accounts enable row level security;
alter table public.shop_payouts enable row level security;
alter table public.shop_settlements enable row level security;
alter table public.shop_ledger enable row level security;
revoke all on public.shop_payout_accounts, public.shop_payouts, public.shop_settlements, public.shop_ledger from anon, authenticated;
create trigger audit_shop_payouts after insert or update or delete on public.shop_payouts
  for each row execute function private.audit_row();
create trigger audit_shop_settlements after insert or update or delete on public.shop_settlements
  for each row execute function private.audit_row();
create trigger audit_shop_payout_accounts after insert or update or delete on public.shop_payout_accounts
  for each row execute function private.audit_row();

create or replace function private.ledger_is_append_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Le grand livre ne se modifie pas : ajoutez une ligne de correction.' using errcode = '42501';
end;
$$;
create trigger shop_ledger_append_only before update or delete on public.shop_ledger
  for each row execute function private.ledger_is_append_only();

alter table public.shop_private
  add column debt_blocked_at timestamptz,
  add column debt_warned_at  timestamptz;
comment on column public.shop_private.debt_blocked_at is 'Suspendue par la limite de dette (et non par une personne) : elle rouvre seule.';

-- Un retour remboursé reste compté après sa clôture.
alter table public.return_requests add column refund_counted boolean not null default false;
update public.return_requests set refund_counted = true where status = 'accepted' and wish = 'refund';

-- Pièce d'identité du premier versement : même dossier privé que le badge, sans demande de badge.
alter table public.shop_documents alter column request_id drop not null;
alter table public.shop_documents add column shop_id uuid references public.shops (id) on delete cascade;
alter table public.shop_documents add constraint shop_documents_one_owner check ((request_id is null) <> (shop_id is null));
create unique index shop_documents_identity_idx on public.shop_documents (shop_id, kind) where shop_id is not null;

-- Captures des règlements (vendeur) et des versements (équipe).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('shop-payments', 'shop-payments', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;
create policy "shop-payments: dépôt par le vendeur ou l'équipe" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'shop-payments'
              and (private.owns_shop(private.shop_of_path((storage.foldername(name))[1]))
                   or (select private.has_permission('shops.payouts'))));
create policy "shop-payments: lecture par le vendeur ou l'équipe" on storage.objects
  for select to authenticated
  using (bucket_id = 'shop-payments'
         and (private.owns_shop(private.shop_of_path((storage.foldername(name))[1]))
              or (select private.has_permission('shops.payouts'))));

-- -----------------------------------------------------------------------------
-- 3. Solde
-- -----------------------------------------------------------------------------
-- available : retirable maintenant ; pending : après le délai de retour (ou un retour en cours) ; debt : dû à BurkiBuy.
create or replace function private.shop_balance(p_shop_id uuid)
returns table (available integer, pending integer, debt integer)
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(least(x.released, x.total), 0)::integer,
         greatest(x.total - greatest(least(x.released, x.total), 0), 0)::integer,
         greatest(-x.total, 0)::integer
  from (select coalesce(sum(l.amount_fcfa), 0) as total,
               coalesce(sum(l.amount_fcfa) filter (where l.amount_fcfa <= 0 and l.available_at <= now()
                 or l.available_at <= now() and not exists (select 1 from public.return_requests r where r.order_id = l.order_id and r.status = 'pending')), 0) as released
        from public.shop_ledger l where l.shop_id = p_shop_id) x;
$$;

create or replace function private.fcfa(p_amount integer)
returns text
language sql
immutable
set search_path = ''
as $$ select replace(to_char(p_amount, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA' $$;

create or replace function private.money_method(p_method public.payment_method)
returns text
language sql
immutable
set search_path = ''
as $$ select case p_method when 'orange_money' then 'Orange Money' when 'moov_money' then 'Moov Money' else 'mobile money' end $$;

create or replace function private.show_shop(p_shop_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.shops set status = 'open' where id = p_shop_id and status = 'suspended';
  update public.shop_private set suspended_reason = null, debt_blocked_at = null where shop_id = p_shop_id;
  update public.products set status = 'published', hidden_by_shop = false
  where shop_id = p_shop_id and hidden_by_shop and status = 'draft' and withdrawn_at is null;
  update public.products set hidden_by_shop = false where shop_id = p_shop_id and hidden_by_shop;
$$;

-- Prévient, bloque ou rouvre une boutique selon ce qu'elle doit.
create or replace function private.check_shop_debt(p_shop_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop public.shops;
  v_priv public.shop_private;
  v_debt integer;
  v_limit integer := private.setting_int('payouts.debt_limit', 10000);
  v_blocks boolean := private.setting_on('payouts.debt_block');
  v_vars jsonb;
  v_data jsonb := jsonb_build_object('route', '/ma-boutique/argent', 'shop_id', p_shop_id);
begin
  select * into v_shop from public.shops where id = p_shop_id for update;
  if not found or v_shop.is_platform or v_shop.owner_id is null then
    return;
  end if;
  select * into v_priv from public.shop_private where shop_id = p_shop_id;
  select b.debt into v_debt from private.shop_balance(p_shop_id) b;
  v_vars := jsonb_build_object('boutique', v_shop.name, 'montant', private.fcfa(v_debt), 'limite', private.fcfa(v_limit));

  if v_blocks and v_limit > 0 and v_debt >= v_limit then
    if v_shop.status = 'open' then
      update public.products set status = 'draft', hidden_by_shop = true where shop_id = p_shop_id and status = 'published';
      update public.shops set status = 'suspended' where id = p_shop_id;
      update public.shop_private set suspended_reason = 'Somme due à BurkiBuy', debt_blocked_at = now(), debt_warned_at = now()
      where shop_id = p_shop_id;
      perform private.log_shop('debt_blocked', p_shop_id, jsonb_build_object('debt', v_debt));
      perform private.notify(v_shop.owner_id, 'shop.debt_blocked', v_vars, v_data);
    end if;
    return;
  end if;
  if v_priv.debt_blocked_at is not null and v_shop.status = 'suspended' and private.setting_on('payouts.debt_reopen') then
    perform private.show_shop(p_shop_id);
    perform private.log_shop('debt_reopened', p_shop_id, jsonb_build_object('debt', v_debt));
    perform private.notify(v_shop.owner_id, 'shop.reopened', v_vars, v_data);
  end if;
  if v_blocks and v_limit > 0 and v_debt * 100::bigint >= v_limit::bigint * least(greatest(private.setting_int('payouts.debt_warn_percent', 80), 1), 100) then
    if v_priv.debt_warned_at is null then
      update public.shop_private set debt_warned_at = now() where shop_id = p_shop_id;
      perform private.notify(v_shop.owner_id, 'shop.debt_warning', v_vars, v_data);
    end if;
  elsif v_priv.debt_warned_at is not null then
    update public.shop_private set debt_warned_at = null where shop_id = p_shop_id;
  end if;
end;
$$;

create or replace function private.on_shop_ledger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.check_shop_debt(new.shop_id);
  return null;
end;
$$;
create trigger shop_ledger_debt after insert on public.shop_ledger for each row execute function private.on_shop_ledger();

-- Limite changée dans la console : appliquée tout de suite à toutes les boutiques.
create or replace function private.on_debt_settings()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop uuid;
begin
  for v_shop in select id from public.shops where not is_platform and status <> 'closed' loop
    perform private.check_shop_debt(v_shop);
  end loop;
  return null;
end;
$$;
create trigger app_settings_debt after update on public.app_settings for each row
  when (new.key like 'payouts.debt%' and new.value is distinct from old.value) execute function private.on_debt_settings();

-- -----------------------------------------------------------------------------
-- 4. Ventes : une commande remise et payée entre dans le grand livre
-- -----------------------------------------------------------------------------
-- Compare ce que la commande doit donner au vendeur à ce qui est déjà inscrit, et inscrit la différence : rejouer ne
-- change rien, une commande rouverte ou un retour remboursé s'enlèvent d'eux-mêmes.
create or replace function private.sync_order_ledger(p_order_id uuid, p_kind text default 'order')
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_money jsonb;
  v_refunded integer := 0;
  v_sales integer := 0;
  v_delivery integer := 0;
  v_commission integer := 0;
  v_cash integer := 0;
  v_kept numeric := 0;
  v_net integer;
  v_done record;
  v_handed timestamptz;
  v_at timestamptz;
begin
  select * into o from public.orders where id = p_order_id for update;
  if not found or private.is_platform_shop(o.shop_id) then
    return;
  end if;
  if o.status = 'closed' then
    v_money := private.seller_money(o);
    select coalesce(sum(i.total_fcfa), 0) into v_refunded from public.order_items i
    where i.order_id = o.id and exists (select 1 from public.return_requests r where r.order_item_id = i.id and r.refund_counted);
    v_sales := o.items_total_fcfa - v_refunded;
    v_delivery := (v_money ->> 'delivery_fcfa')::integer;
    -- Commission sur les articles gardés par le client, après remise (B7).
    v_commission := case when o.items_total_fcfa > 0
      then round((o.items_total_fcfa - o.discount_fcfa)::numeric * v_sales / o.items_total_fcfa * coalesce(o.commission_rate, 0) / 100)::integer else 0 end;
    v_kept := case when o.items_total_fcfa > 0 then (o.items_total_fcfa - o.discount_fcfa)::numeric * v_refunded / o.items_total_fcfa else 0 end;
    select coalesce(sum(amount_fcfa), 0) into v_cash from public.payments
    where order_id = o.id and voided_at is null and collected_by = 'seller';
    -- Retour remboursé d'une vente en espèces : le vendeur a l'argent, il le rend lui-même au client.
    v_cash := greatest(v_cash - round(v_kept)::integer, 0);
  end if;
  v_net := v_sales + v_delivery - v_commission - v_cash;
  select count(*) as n, coalesce(sum(amount_fcfa), 0) as amount, coalesce(sum(sales_fcfa), 0) as sales, coalesce(sum(delivery_fcfa), 0) as delivery,
         coalesce(sum(commission_fcfa), 0) as commission, coalesce(sum(cash_fcfa), 0) as cash, max(available_at) as at
  into v_done from public.shop_ledger where order_id = o.id;
  if v_net = v_done.amount and v_sales = v_done.sales and v_delivery = v_done.delivery and v_commission = v_done.commission and v_cash = v_done.cash then
    return;
  end if;
  if v_done.n > 0 then
    v_at := greatest(v_done.at, now());
  elsif v_net > 0 then
    -- Argent retirable après le délai de retour de la boutique, compté depuis la remise (B18).
    select max(created_at) into v_handed from public.order_events where order_id = o.id and to_status in ('delivered', 'collected');
    v_at := greatest(coalesce(v_handed, now()) + make_interval(days => private.order_return_days(o.id)), now());
  else
    v_at := now();
  end if;
  insert into public.shop_ledger (shop_id, kind, amount_fcfa, order_id, sales_fcfa, delivery_fcfa, commission_fcfa, cash_fcfa, available_at)
  values (o.shop_id, case when v_done.n = 0 then 'order' when p_kind = 'return' then 'return' else 'correction' end, v_net - v_done.amount, o.id,
          v_sales - v_done.sales, v_delivery - v_done.delivery, v_commission - v_done.commission, v_cash - v_done.cash, v_at);
end;
$$;

create or replace function private.order_to_ledger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status is distinct from old.status and 'closed' in (new.status, old.status) then
    perform private.sync_order_ledger(new.id);
  end if;
  return null;
end;
$$;
create trigger orders_ledger after update of status on public.orders for each row execute function private.order_to_ledger();

create or replace function private.return_refund_counted()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.refund_counted := case when new.wish <> 'refund' then false when new.status = 'accepted' then true
                             when new.status = 'closed' then old.refund_counted else false end;
  return new;
end;
$$;
create trigger return_requests_refund before update of status on public.return_requests for each row execute function private.return_refund_counted();
create or replace function private.return_to_ledger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.refund_counted is distinct from old.refund_counted then
    perform private.sync_order_ledger(new.order_id, 'return');
  end if;
  return null;
end;
$$;
create trigger return_requests_ledger after update of status on public.return_requests for each row execute function private.return_to_ledger();

-- Commandes de vendeurs déjà terminées avant ce lot.
do $$
declare
  v_id uuid;
begin
  for v_id in select id from public.orders where status = 'closed' and not private.is_platform_shop(shop_id) order by created_at loop
    perform private.sync_order_ledger(v_id);
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- 5. Espace vendeur
-- -----------------------------------------------------------------------------
create or replace function private.shop_has_identity(p_shop_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.shop_documents d left join public.shop_badge_requests b on b.id = d.request_id
                 where d.kind = 'id_front' and (d.shop_id = p_shop_id or (b.shop_id = p_shop_id and b.status <> 'rejected')));
$$;

-- Minimum d'un versement. Un vendeur qui n'a plus d'article en ligne peut retirer tout son reste, même plus petit.
create or replace function private.payout_min(p_shop_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select case when exists (select 1 from public.products where shop_id = p_shop_id and status = 'published') or b.pending > 0 or b.available = 0
              then m.v else least(m.v, b.available) end
  from private.shop_balance(p_shop_id) b, (select greatest(private.setting_int('payouts.min_amount', 5000), 1) as v) m;
$$;

create or replace function private.payout_json(p public.shop_payouts)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object('id', p.id, 'number', p.number, 'amount_fcfa', p.amount_fcfa, 'method', p.method, 'phone', p.phone, 'holder', p.holder,
    'status', p.status, 'requested_at', p.requested_at, 'due_at', p.due_at, 'decided_at', p.decided_at, 'reference', p.reference, 'reason', p.reason,
    'can_cancel', p.status = 'requested' and (p.taken_at is null or p.taken_at < now() - interval '1 hour'));
$$;

create or replace function public.my_shop_money()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_shop public.shops;
  v_month date := date_trunc('month', now() at time zone 'Africa/Ouagadougou')::date;
  b record;
begin
  select * into v_shop from public.shops where id = private.my_shop_id();
  if auth.uid() is null or not found then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  select * into b from private.shop_balance(v_shop.id);
  return jsonb_build_object(
    'available_fcfa', b.available, 'pending_fcfa', b.pending, 'debt_fcfa', b.debt,
    'debt_limit_fcfa', case when private.setting_on('payouts.debt_block') then private.setting_int('payouts.debt_limit', 10000) else 0 end,
    'debt_warning', (select debt_warned_at is not null from public.shop_private where shop_id = v_shop.id),
    'blocked', (select debt_blocked_at is not null from public.shop_private where shop_id = v_shop.id),
    'auto_reopen', private.setting_on('payouts.debt_reopen'),
    'min_amount_fcfa', private.payout_min(v_shop.id), 'delay_hours', private.setting_int('payouts.delay_hours', 24),
    'return_days', greatest(private.setting_int('returns.window_days', 7), coalesce(v_shop.return_days, 0)),
    'commission_rate', private.shop_commission_rate(v_shop.id),
    'identity_needed', private.setting_on('payouts.identity_required') and not private.shop_has_identity(v_shop.id),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('method', method, 'phone', phone, 'holder', holder) order by updated_at desc), '[]')
                 from public.shop_payout_accounts where shop_id = v_shop.id),
    'payout', (select private.payout_json(p) from public.shop_payouts p where p.shop_id = v_shop.id and p.status = 'requested'),
    'settlement', (select jsonb_build_object('amount_fcfa', s.amount_fcfa, 'method', s.method, 'status', s.status, 'reason', s.reason, 'created_at', s.created_at)
                   from public.shop_settlements s where s.shop_id = v_shop.id order by s.created_at desc limit 1),
    -- Pourquoi il doit : ventes en espèces depuis le dernier règlement, leur commission, et le reste.
    'debt_reason', (select jsonb_build_object('cash_fcfa', c.cash, 'commission_fcfa', c.fee, 'other_fcfa', b.debt - c.fee)
                    from (select coalesce(sum(cash_fcfa), 0) as cash, coalesce(sum(commission_fcfa), 0) as fee from public.shop_ledger l
                          where l.shop_id = v_shop.id and l.order_id in (select order_id from public.shop_ledger where cash_fcfa > 0)
                            and l.id > coalesce((select max(id) from public.shop_ledger where shop_id = v_shop.id and kind = 'settlement'), 0)) c),
    'month', (select jsonb_build_object('from', v_month, 'sales_fcfa', coalesce(sum(sales_fcfa), 0), 'delivery_fcfa', coalesce(sum(delivery_fcfa), 0),
                'commission_fcfa', coalesce(sum(commission_fcfa), 0), 'earnings_fcfa', coalesce(sum(sales_fcfa + delivery_fcfa - commission_fcfa), 0))
              from public.shop_ledger where shop_id = v_shop.id and private.local_day(created_at) >= v_month),
    'movements', (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]') from (
        select l.id, l.kind, l.amount_fcfa, l.cash_fcfa, l.commission_fcfa, l.created_at, l.order_id,
               o.number as order_number, p.number as payout_number,
               case when l.amount_fcfa > 0 and l.available_at > now() then l.available_at end as available_at,
               l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and r.status = 'pending') as held_by_return
        from public.shop_ledger l left join public.orders o on o.id = l.order_id left join public.shop_payouts p on p.id = l.payout_id
        where l.shop_id = v_shop.id order by l.id desc limit 100) x));
end;
$$;

create or replace function public.my_shop_payouts()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_shop uuid := private.my_shop_id();
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  return (select coalesce(jsonb_agg(private.payout_json(p) order by p.requested_at desc, p.number desc), '[]')
          from (select * from public.shop_payouts where shop_id = v_shop order by requested_at desc, number desc limit 200) p);
end;
$$;

create or replace function private.my_locked_shop()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop uuid := private.my_shop_id();
begin
  if v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  perform private.require_shop(v_shop);
  -- Une opération d'argent à la fois par boutique.
  perform 1 from public.shops where id = v_shop for update;
  return v_shop;
end;
$$;

-- Pièce d'identité déjà déposée dans le dossier privé de la boutique (B19).
create or replace function public.save_shop_identity(p_front text, p_back text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop uuid := private.my_locked_shop();
  v_path text;
begin
  foreach v_path in array array[p_front, p_back] loop
    if v_path is null or v_path !~ ('^' || v_shop::text || '/[A-Za-z0-9._-]+$') or private.shop_document_is_used(v_path)
       or not exists (select 1 from storage.objects o where o.bucket_id = 'shop-documents' and o.name = v_path) then
      raise exception 'Document introuvable : envoyez-le de nouveau.' using errcode = '22023';
    end if;
  end loop;
  if p_front = p_back then
    raise exception 'Ajoutez le recto et le verso.' using errcode = '22023';
  end if;
  delete from public.shop_documents where shop_id = v_shop;
  insert into public.shop_documents (shop_id, kind, path) values (v_shop, 'id_front', p_front), (v_shop, 'id_back', p_back);
  perform private.log_shop('identity_sent', v_shop);
end;
$$;

create or replace function public.request_shop_payout(p_amount_fcfa integer, p_method public.payment_method, p_phone text, p_holder text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop uuid := private.my_locked_shop();
  v_holder text := btrim(regexp_replace(coalesce(p_holder, ''), '\s+', ' ', 'g'));
  v_min integer := private.payout_min(v_shop);
  v_available integer;
  v_payout public.shop_payouts;
  v_name text;
  v_team uuid;
begin
  if exists (select 1 from public.shop_payouts where shop_id = v_shop and status = 'requested') then
    raise exception 'Une demande est déjà en cours.' using errcode = '22023';
  end if;
  if private.setting_on('payouts.identity_required') and not private.shop_has_identity(v_shop) then
    raise exception 'Ajoutez d''abord votre pièce d''identité.' using errcode = '22023';
  end if;
  if p_method is null or p_method not in ('orange_money', 'moov_money') then
    raise exception 'Choisissez Orange Money ou Moov Money.' using errcode = '22023';
  end if;
  if coalesce(p_phone, '') !~ '^\+226[0-9]{8}$' then
    raise exception 'Numéro invalide : 8 chiffres attendus.' using errcode = '22023';
  end if;
  if char_length(v_holder) not between 2 and 80 then
    raise exception 'Indiquez le nom du compte mobile money.' using errcode = '22023';
  end if;
  select b.available into v_available from private.shop_balance(v_shop) b;
  if p_amount_fcfa is null or p_amount_fcfa <= 0 or p_amount_fcfa < v_min then
    raise exception 'Le montant minimum est de %.', private.fcfa(v_min) using errcode = '22023';
  end if;
  if p_amount_fcfa > v_available then
    raise exception 'Vous pouvez demander % au plus.', private.fcfa(v_available) using errcode = '22023';
  end if;
  insert into public.shop_payout_accounts (shop_id, method, phone, holder) values (v_shop, p_method, p_phone, v_holder)
  on conflict (shop_id, method) do update set phone = excluded.phone, holder = excluded.holder, updated_at = now();
  insert into public.shop_payouts (number, shop_id, amount_fcfa, available_fcfa, method, phone, holder, due_at)
  values ('VR-' || lpad(nextval('public.shop_payout_number_seq')::text, 6, '0'), v_shop, p_amount_fcfa, v_available, p_method, p_phone, v_holder,
          now() + make_interval(hours => greatest(private.setting_int('payouts.delay_hours', 24), 1)))
  returning * into v_payout;
  insert into public.shop_ledger (shop_id, kind, amount_fcfa, payout_id) values (v_shop, 'payout', -p_amount_fcfa, v_payout.id);
  select name into v_name from public.shops where id = v_shop;
  for v_team in select private.users_with_permission('shops.payouts') loop
    perform private.notify(v_team, 'team.payout.requested', jsonb_build_object('boutique', v_name, 'montant', private.fcfa(p_amount_fcfa)),
      jsonb_build_object('route', '/admin/versements/' || v_payout.id, 'payout_id', v_payout.id));
  end loop;
  return private.payout_json(v_payout);
end;
$$;

create or replace function public.cancel_shop_payout(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop uuid := private.my_locked_shop();
  v_payout public.shop_payouts;
begin
  select * into v_payout from public.shop_payouts where id = p_id and shop_id = v_shop for update;
  if not found or v_payout.status <> 'requested' then
    raise exception 'Cette demande est déjà traitée.' using errcode = '22023';
  end if;
  if v_payout.taken_at > now() - interval '1 hour' then
    raise exception 'BurkiBuy envoie déjà cet argent : la demande ne peut plus être annulée.' using errcode = '22023';
  end if;
  update public.shop_payouts set status = 'cancelled', decided_at = now(), decided_by = auth.uid() where id = p_id;
  insert into public.shop_ledger (shop_id, kind, amount_fcfa, payout_id) values (v_shop, 'payout_back', v_payout.amount_fcfa, p_id);
end;
$$;

create or replace function public.submit_shop_settlement(p_amount_fcfa integer, p_method public.payment_method, p_image_path text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shop uuid := private.my_locked_shop();
  v_debt integer;
  v_name text;
  v_team uuid;
begin
  select b.debt into v_debt from private.shop_balance(v_shop) b;
  if v_debt = 0 then
    raise exception 'Vous ne devez rien à BurkiBuy.' using errcode = '22023';
  end if;
  if exists (select 1 from public.shop_settlements where shop_id = v_shop and status = 'pending') then
    raise exception 'BurkiBuy vérifie déjà une capture.' using errcode = '22023';
  end if;
  if p_method is null or p_method not in ('orange_money', 'moov_money') then
    raise exception 'Choisissez Orange Money ou Moov Money.' using errcode = '22023';
  end if;
  if p_amount_fcfa is null or p_amount_fcfa <= 0 or p_amount_fcfa > v_debt then
    raise exception 'Indiquez le montant envoyé, % au plus.', private.fcfa(v_debt) using errcode = '22023';
  end if;
  if p_image_path is null or p_image_path !~ ('^' || v_shop::text || '/[A-Za-z0-9._-]+$')
     or not exists (select 1 from storage.objects o where o.bucket_id = 'shop-payments' and o.name = p_image_path) then
    raise exception 'Capture introuvable : envoyez-la de nouveau.' using errcode = '22023';
  end if;
  insert into public.shop_settlements (shop_id, method, amount_fcfa, image_path) values (v_shop, p_method, p_amount_fcfa, p_image_path);
  select name into v_name from public.shops where id = v_shop;
  for v_team in select private.users_with_permission('shops.payouts') loop
    perform private.notify(v_team, 'team.settlement.received', jsonb_build_object('boutique', v_name, 'montant', private.fcfa(p_amount_fcfa)),
      jsonb_build_object('route', '/admin/versements', 'shop_id', v_shop));
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- 6. Console
-- -----------------------------------------------------------------------------
create or replace function public.admin_payouts(p_status text default 'requested')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_permission('shops.payouts');
  if p_status is null or p_status not in ('requested', 'paid', 'refused') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(status, n), '{}') from (select status, count(*) as n from public.shop_payouts group by status) c),
    'due_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where status = 'requested'),
    'delay_hours', private.setting_int('payouts.delay_hours', 24),
    'debt_limit_fcfa', private.setting_int('payouts.debt_limit', 10000),
    'items', (select coalesce(jsonb_agg(private.payout_json(p) || jsonb_build_object('shop',
                  jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'seller_type', s.seller_type, 'logo_path', s.logo_path))
                  order by case when p.status = 'requested' then p.due_at end, p.decided_at desc), '[]')
              from (select * from public.shop_payouts where status = p_status
                    order by case when status = 'requested' then due_at end, decided_at desc limit 200) p
              join public.shops s on s.id = p.shop_id),
    'debtors', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'logo_path', s.logo_path, 'debt_fcfa', b.debt,
                    'blocked', v.debt_blocked_at is not null, 'warned', v.debt_warned_at is not null) order by b.debt desc), '[]')
                from public.shops s join public.shop_private v on v.shop_id = s.id cross join lateral private.shop_balance(s.id) b
                where not s.is_platform and b.debt > 0),
    'settlements', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'shop', jsonb_build_object('id', s.id, 'name', s.name, 'logo_path', s.logo_path),
                        'method', t.method, 'amount_fcfa', t.amount_fcfa, 'image_path', t.image_path, 'created_at', t.created_at) order by t.created_at), '[]')
                    from public.shop_settlements t join public.shops s on s.id = t.shop_id where t.status = 'pending'));
end;
$$;

-- Ouvrir une demande la réserve : le vendeur ne peut plus l'annuler pendant l'envoi.
create or replace function public.admin_payout(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.shop_payouts;
  s public.shops;
  v_from bigint;
  v_lines jsonb;
  v_sum integer;
begin
  perform private.require_permission('shops.payouts');
  select * into p from public.shop_payouts where id = p_id for update;
  if not found then
    raise exception 'Versement introuvable.' using errcode = 'P0002';
  end if;
  select * into s from public.shops where id = p.shop_id;
  if p.status = 'requested' then
    update public.shop_payouts set taken_at = now(), taken_by = auth.uid() where id = p_id;
  end if;
  -- D'où vient l'argent : ce qui a été libéré depuis le versement précédent.
  select coalesce(max(l.id), 0) into v_from from public.shop_ledger l join public.shop_payouts x on x.id = l.payout_id
  where l.shop_id = p.shop_id and x.status = 'paid' and x.requested_at < p.requested_at;
  select coalesce(jsonb_agg(jsonb_build_object('kind', l.kind, 'order_number', o.number, 'order_id', o.id, 'amount_fcfa', l.amount_fcfa,
                                               'cash', l.cash_fcfa > 0) order by l.id), '[]'), coalesce(sum(l.amount_fcfa), 0)
  into v_lines, v_sum
  from public.shop_ledger l left join public.orders o on o.id = l.order_id
  where l.shop_id = p.shop_id and l.id > v_from and l.kind in ('order', 'return', 'correction', 'settlement')
    and l.created_at <= p.requested_at and l.available_at <= p.requested_at and l.amount_fcfa <> 0;
  return private.payout_json(p) || jsonb_build_object(
    'shop', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'seller_type', s.seller_type, 'logo_path', s.logo_path,
                               'owner_name', private.person_name(s.owner_id)),
    'lines', v_lines, 'carried_fcfa', p.available_fcfa - v_sum, 'left_fcfa', p.available_fcfa - p.amount_fcfa,
    'proof_path', p.proof_path, 'decided_by', private.person_name(p.decided_by),
    'own_shop', coalesce(s.owner_id = auth.uid(), false),
    'can_verify', private.has_permission('shops.verify'),
    'identity', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind) order by d.kind desc), '[]')
                 from public.shop_documents d left join public.shop_badge_requests b on b.id = d.request_id
                 where d.kind in ('id_front', 'id_back') and (d.shop_id = s.id or b.shop_id = s.id)));
end;
$$;

create or replace function private.open_payout(p_id uuid)
returns public.shop_payouts
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.shop_payouts;
begin
  perform private.require_permission('shops.payouts');
  select * into p from public.shop_payouts where id = p_id for update;
  if not found or p.status <> 'requested' then
    raise exception 'Cette demande est déjà traitée.' using errcode = '22023';
  end if;
  if (select owner_id from public.shops where id = p.shop_id) = auth.uid() then
    raise exception 'Vous ne pouvez pas traiter le versement de votre propre boutique.' using errcode = '42501';
  end if;
  return p;
end;
$$;

create or replace function public.admin_pay_payout(p_id uuid, p_reference text, p_proof_path text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.shop_payouts := private.open_payout(p_id);
  v_reference text := nullif(btrim(coalesce(p_reference, '')), '');
begin
  if v_reference is null or char_length(v_reference) > 60 then
    raise exception 'Indiquez la référence de la transaction.' using errcode = '22023';
  end if;
  if exists (select 1 from public.shop_payouts where status = 'paid' and method = p.method and upper(reference) = upper(v_reference)) then
    raise exception 'Cette référence est déjà utilisée par un autre versement.' using errcode = '22023';
  end if;
  if p_proof_path is not null and (p_proof_path !~ ('^' || p.shop_id::text || '/[A-Za-z0-9._-]+$')
     or not exists (select 1 from storage.objects o where o.bucket_id = 'shop-payments' and o.name = p_proof_path)) then
    raise exception 'Capture introuvable : envoyez-la de nouveau.' using errcode = '22023';
  end if;
  update public.shop_payouts set status = 'paid', reference = v_reference, proof_path = p_proof_path, decided_at = now(), decided_by = auth.uid()
  where id = p_id;
  perform private.notify((select owner_id from public.shops where id = p.shop_id and owner_id is not null), 'shop.payout_paid',
    jsonb_build_object('montant', private.fcfa(p.amount_fcfa), 'moyen', private.money_method(p.method), 'reference', v_reference),
    jsonb_build_object('route', '/ma-boutique/versements', 'payout_id', p.id));
end;
$$;

create or replace function public.admin_refuse_payout(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.shop_payouts := private.open_payout(p_id);
  v_reason text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if v_reason is null then
    raise exception 'Indiquez le motif du refus.' using errcode = '22023';
  end if;
  update public.shop_payouts set status = 'refused', reason = v_reason, decided_at = now(), decided_by = auth.uid() where id = p_id;
  insert into public.shop_ledger (shop_id, kind, amount_fcfa, payout_id) values (p.shop_id, 'payout_back', p.amount_fcfa, p_id);
  perform private.notify((select owner_id from public.shops where id = p.shop_id), 'shop.payout_refused',
    jsonb_build_object('montant', private.fcfa(p.amount_fcfa), 'motif', v_reason),
    jsonb_build_object('route', '/ma-boutique/versements', 'payout_id', p.id));
end;
$$;

create or replace function public.admin_decide_settlement(p_id uuid, p_accept boolean, p_amount_fcfa integer default null, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  t public.shop_settlements;
  v_reason text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
  v_amount integer;
  v_owner uuid;
begin
  perform private.require_permission('shops.payouts');
  select * into t from public.shop_settlements where id = p_id for update;
  if not found or t.status <> 'pending' then
    raise exception 'Cette capture est déjà traitée.' using errcode = '22023';
  end if;
  select owner_id into v_owner from public.shops where id = t.shop_id;
  if v_owner = auth.uid() then
    raise exception 'Vous ne pouvez pas vérifier le règlement de votre propre boutique.' using errcode = '42501';
  end if;
  if p_accept is null or (not p_accept and v_reason is null) then
    raise exception 'Indiquez le motif du refus.' using errcode = '22023';
  end if;
  if p_accept then
    v_amount := coalesce(p_amount_fcfa, t.amount_fcfa);
    if v_amount <= 0 or v_amount > 10000000 then
      raise exception 'Montant invalide.' using errcode = '22023';
    end if;
    update public.shop_settlements set status = 'accepted', amount_fcfa = v_amount, decided_at = now(), decided_by = auth.uid() where id = p_id;
    insert into public.shop_ledger (shop_id, kind, amount_fcfa, settlement_id) values (t.shop_id, 'settlement', v_amount, p_id);
  else
    v_amount := t.amount_fcfa;
    update public.shop_settlements set status = 'rejected', reason = v_reason, decided_at = now(), decided_by = auth.uid() where id = p_id;
  end if;
  if v_owner is not null then
    perform private.notify(v_owner, case when p_accept then 'shop.settlement_accepted' else 'shop.settlement_rejected' end,
      jsonb_build_object('montant', private.fcfa(v_amount), 'motif', v_reason), jsonb_build_object('route', '/ma-boutique/argent', 'shop_id', t.shop_id));
  end if;
end;
$$;

-- Chiffres par boutique : ventes terminées de la période, soldes d'aujourd'hui.
create or replace function public.admin_shop_figures(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.has_permission('shops.payouts') or private.has_permission('stats.finance')) then
    raise exception 'Permission refusée.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'Période invalide.' using errcode = '22023';
  end if;
  return (
    with sold as (
      select l.shop_id, sum(l.sales_fcfa) as sales, sum(l.commission_fcfa) as commission, count(distinct l.order_id) filter (where l.kind = 'order') as orders
      from public.shop_ledger l where l.order_id is not null and private.local_day(l.created_at) between p_from and p_to group by l.shop_id
      union all
      -- BurkiBuy vend aussi, sans commission ni solde.
      select '00000000-0000-4000-8000-000000000001', sum(o.items_total_fcfa - o.discount_fcfa), 0, count(*)
      from public.orders o where private.is_platform_shop(o.shop_id) and o.status = 'closed'
        and private.local_day((select max(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status = 'closed')) between p_from and p_to
    ), r as (
      select s.id, s.name, s.city, s.is_platform, s.status, v.debt_blocked_at is not null as blocked, v.debt_warned_at is not null as warned,
             coalesce(d.sales, 0)::integer as sales_fcfa, coalesce(d.commission, 0)::integer as commission_fcfa, coalesce(d.orders, 0)::integer as orders,
             b.available as available_fcfa, b.pending as pending_fcfa, b.debt as debt_fcfa
      from public.shops s join public.shop_private v on v.shop_id = s.id left join sold d on d.shop_id = s.id
      cross join lateral private.shop_balance(s.id) b
      where s.status <> 'closed' or d.sales <> 0 or b.available + b.pending + b.debt > 0
    )
    select jsonb_build_object('items', coalesce(jsonb_agg(to_jsonb(r) order by r.is_platform, r.sales_fcfa desc, r.name), '[]'),
      'sales_fcfa', coalesce(sum(sales_fcfa), 0), 'seller_sales_fcfa', coalesce(sum(sales_fcfa) filter (where not is_platform), 0),
      'commission_fcfa', coalesce(sum(commission_fcfa), 0), 'available_fcfa', coalesce(sum(available_fcfa), 0),
      'pending_fcfa', coalesce(sum(pending_fcfa), 0), 'debt_fcfa', coalesce(sum(debt_fcfa), 0), 'debtors', count(*) filter (where debt_fcfa > 0),
      'requested_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where status = 'requested'),
      'requested', (select count(*) from public.shop_payouts where status = 'requested'))
    from r);
end;
$$;

create or replace function private.watch_payouts()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.shop_payouts;
  v_team uuid;
  v_n integer := 0;
begin
  for p in select * from public.shop_payouts where status = 'requested' and late_alerted_at is null and due_at < now() for update skip locked loop
    update public.shop_payouts set late_alerted_at = now() where id = p.id;
    for v_team in select private.users_with_permission('shops.payouts') loop
      perform private.notify(v_team, 'team.payout.late',
        jsonb_build_object('boutique', (select name from public.shops where id = p.shop_id), 'montant', private.fcfa(p.amount_fcfa)),
        jsonb_build_object('route', '/admin/versements/' || p.id, 'payout_id', p.id));
    end loop;
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$$;

-- -----------------------------------------------------------------------------
-- 7. Fonctions existantes : blocage, fermeture, menus
-- -----------------------------------------------------------------------------

create or replace function private.suspend_shop(p_shop_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_shop public.shops;
begin
  select * into v_shop from public.shops where id = p_shop_id for update;
  -- Déjà bloquée par sa dette : la suspension décidée par l'équipe prend le dessus, elle ne rouvre plus seule.
  if v_shop.status = 'suspended' and (select debt_blocked_at from public.shop_private where shop_id = p_shop_id) is not null then
    update public.shop_private set suspended_reason = p_reason, debt_blocked_at = null where shop_id = p_shop_id;
    perform private.notify(v_shop.owner_id, 'shop.suspended', jsonb_build_object('boutique', v_shop.name, 'motif', p_reason),
      jsonb_build_object('shop_id', p_shop_id));
    return;
  end if;
  if not found or v_shop.is_platform or v_shop.status <> 'open' then
    raise exception 'Cette boutique ne peut pas être suspendue.' using errcode = '22023';
  end if;
  update public.products set status = 'draft', hidden_by_shop = true where shop_id = p_shop_id and status = 'published';
  update public.shops set status = 'suspended' where id = p_shop_id;
  update public.shop_private set suspended_reason = p_reason where shop_id = p_shop_id;
  perform private.notify(v_shop.owner_id, 'shop.suspended', jsonb_build_object('boutique', v_shop.name, 'motif', p_reason),
    jsonb_build_object('shop_id', p_shop_id));
end;
$$;

create or replace function public.admin_set_shop_suspended(p_shop_id uuid, p_suspended boolean, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_reason text := nullif(btrim(p_reason), '');
  v_shop public.shops;
  v_debt integer;
begin
  perform private.require_permission('shops.manage');
  if p_suspended then
    if v_reason is null then
      raise exception 'Indiquez le motif de la suspension.' using errcode = '22023';
    end if;
    perform private.suspend_shop(p_shop_id, v_reason);
  else
    select * into v_shop from public.shops where id = p_shop_id and status = 'suspended' for update;
    if not found then
      raise exception 'Cette boutique n''est pas suspendue.' using errcode = '22023';
    end if;
    select b.debt into v_debt from private.shop_balance(p_shop_id) b;
    if private.setting_on('payouts.debt_block') and private.setting_int('payouts.debt_limit', 10000) > 0
       and v_debt >= private.setting_int('payouts.debt_limit', 10000) then
      raise exception 'Cette boutique doit % à BurkiBuy. Vérifiez son règlement ou relevez la limite de dette.', private.fcfa(v_debt) using errcode = '22023';
    end if;
    perform private.show_shop(p_shop_id);
    perform private.notify(v_shop.owner_id, 'shop.reopened', jsonb_build_object('boutique', v_shop.name),
      jsonb_build_object('shop_id', p_shop_id));
  end if;
end;
$$;

create or replace function private.close_shop(p_shop_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  if exists (select 1 from public.order_items i
             join public.products p on p.id = i.product_id
             join public.orders o on o.id = i.order_id
             where p.shop_id = p_shop_id and private.order_is_open(o.status)) then
    raise exception 'Il reste des commandes en cours dans votre boutique : terminez-les avant de la fermer.'
      using errcode = '22023';
  end if;
  if exists (select 1 from public.shop_payouts where shop_id = p_shop_id and status = 'requested')
     or (select b.available + b.pending from private.shop_balance(p_shop_id) b) > 0 then
    raise exception 'Il vous reste de l''argent à recevoir : masquez vos articles et demandez votre versement avant de fermer la boutique.' using errcode = '22023';
  end if;
  if (select b.debt from private.shop_balance(p_shop_id) b) > 0 then
    raise exception 'Réglez d''abord la somme due à BurkiBuy.' using errcode = '22023';
  end if;
  delete from public.shop_documents where shop_id = p_shop_id;
  delete from public.shop_payout_accounts where shop_id = p_shop_id;
  update public.products set status = 'archived', hidden_by_shop = false where shop_id = p_shop_id and status <> 'archived';
  delete from public.shop_badge_requests where shop_id = p_shop_id;
  update public.shop_private set whatsapp_e164 = null where shop_id = p_shop_id;
  update public.shops set status = 'closed', logo_path = null, verified_at = null where id = p_shop_id;
end;
$$;

create or replace function public.my_shop()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
  select jsonb_build_object(
    'id', s.id, 'name', s.name, 'description', s.description, 'seller_type', s.seller_type, 'city', s.city,
    'district', s.district, 'logo_path', s.logo_path, 'pickup_enabled', s.pickup_enabled, 'return_days', s.return_days,
    'return_days_common', private.setting_int('returns.window_days', 7),
    'return_days_max', private.setting_int('marketplace.return_days_max', 90),
    'status', s.status, 'verified', s.verified_at is not null, 'created_at', s.created_at,
    'suspended_reason', case when s.status = 'suspended' then v.suspended_reason end,
    'whatsapp', v.whatsapp_e164, 'debt_blocked', v.debt_blocked_at is not null,
    'commission_rate', private.shop_commission_rate(s.id),
    'badge', (select jsonb_build_object('status', b.status, 'reason', b.reason, 'created_at', b.created_at)
              from public.shop_badge_requests b where b.shop_id = s.id order by b.created_at desc limit 1))
  from public.shops s
  join public.shop_private v on v.shop_id = s.id
  where s.owner_id = (select auth.uid()) and s.status <> 'closed';
$$;

create or replace function public.admin_shops(p_search text DEFAULT NULL::text, p_filter text DEFAULT 'all'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_search text := nullif(btrim(p_search), '');
begin
  perform private.require_permission('shops.read');
  if p_filter is null or p_filter not in ('all', 'open', 'badge_pending', 'suspended', 'closed') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select jsonb_build_object('all', count(*) filter (where s.status <> 'closed'),
                 'open', count(*) filter (where s.status = 'open'), 'suspended', count(*) filter (where s.status = 'suspended'),
                 'closed', count(*) filter (where s.status = 'closed'),
                 'badge_pending', count(*) filter (where exists (select 1 from public.shop_badge_requests b
                                                                 where b.shop_id = s.id and b.status = 'pending')))
               from public.shops s),
    'general_rate', (select commission_rate from private.marketplace),
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select s.id, s.name, s.seller_type, s.city, s.district, s.status, s.is_platform, s.pickup_enabled, s.logo_path, s.created_at,
             s.verified_at is not null as verified,
             exists (select 1 from public.shop_badge_requests b where b.shop_id = s.id and b.status = 'pending') as badge_pending,
             nullif(concat_ws(' ', p.last_name, p.first_name), '') as owner_name, v.whatsapp_e164 as whatsapp,
             v.commission_rate as own_rate, v.suspended_reason, v.carrier, v.debt_blocked_at is not null as debt_blocked,
             (select b.debt from private.shop_balance(s.id) b) as debt_fcfa,
             (select count(*) from public.products pr where pr.shop_id = s.id and pr.status = 'published') as products_online,
             (select count(*) from public.shop_reports r where r.shop_id = s.id and r.status = 'open') as open_reports
      from public.shops s
      join public.shop_private v on v.shop_id = s.id
      left join public.profiles p on p.id = s.owner_id
      where case p_filter when 'all' then s.status <> 'closed'
                          when 'badge_pending' then exists (select 1 from public.shop_badge_requests b
                                                            where b.shop_id = s.id and b.status = 'pending')
                          else s.status = p_filter end
        and (v_search is null or strpos(lower(concat_ws(' ', s.name, s.city, p.last_name, p.first_name, v.whatsapp_e164, s.id)),
                                        lower(v_search)) > 0)
      order by s.is_platform desc, s.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$$;

create or replace function public.console_header()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'name', private.person_name(auth.uid()),
    'roles', (select coalesce(jsonb_agg(r.name order by r.name), '[]') from public.user_roles ur
              join public.roles r on r.id = ur.role_id and r.active
              where ur.user_id = auth.uid()),
    'returns_open', case when private.has_permission('orders.manage')
                         then (select count(*) from public.return_requests where status = 'pending') end,
    'reports_open', case when private.has_permission('shops.read')
                         then (select count(*) from public.shop_reports where status = 'open') end,
    'payouts_pending', case when private.has_permission('shops.payouts')
                            then (select count(*) from public.shop_payouts where status = 'requested')
                                 + (select count(*) from public.shop_settlements where status = 'pending') end,
    'badges_pending', case when private.has_permission('shops.verify')
                           then (select count(*) from public.shop_badge_requests where status = 'pending') end
  );
end;
$$;


-- -----------------------------------------------------------------------------
-- 8. Droits et tâche régulière
-- -----------------------------------------------------------------------------
do $$
declare
  f record;
begin
  for f in select p.oid::regprocedure as sig, n.nspname as ns from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where (n.nspname = 'public' and p.proname in ('my_shop_money', 'my_shop_payouts', 'save_shop_identity', 'request_shop_payout', 'cancel_shop_payout',
                    'submit_shop_settlement', 'admin_payouts', 'admin_payout', 'admin_pay_payout', 'admin_refuse_payout', 'admin_decide_settlement', 'admin_shop_figures'))
              or (n.nspname = 'private' and p.proname in ('ledger_is_append_only', 'shop_balance', 'fcfa', 'money_method', 'show_shop', 'check_shop_debt', 'on_shop_ledger',
                    'on_debt_settings', 'sync_order_ledger', 'order_to_ledger', 'return_refund_counted', 'return_to_ledger', 'shop_has_identity', 'payout_min', 'payout_json',
                    'my_locked_shop', 'open_payout', 'watch_payouts')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.ns = 'public' then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end;
$$;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('burkibuy-versements', '*/10 * * * *', 'select private.watch_payouts()');
  end if;
exception when others then
  raise warning 'Alerte des versements non programmée : %', sqlerrm;
end;
$$;
