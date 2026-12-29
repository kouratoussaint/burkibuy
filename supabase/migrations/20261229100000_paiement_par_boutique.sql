-- =============================================================================
-- Lot « paiement par boutique » (maquettes P validées le 29/12/2026 à 14:34, réponses de 14:06 et 14:19).
--  * Paiement à la livraison réglé boutique par boutique, par BurkiBuy (console) ; coupé pour les nouvelles boutiques.
--  * Une partie payée à la commande n'est envoyée à la boutique qu'une fois le paiement vérifié par BurkiBuy.
--  * Une capture vise une partie, ou plusieurs : l'équipe choisit les parties qu'elle paie (somme égale au montant lu).
--  * Le vendeur ne voit que sa partie, y compris le montant d'une capture en vérification.
--  * Le client confirme la réception (et les espèces remises au vendeur) : « J'ai bien reçu ».
--  * Argent du vendeur disponible dès cette confirmation (réglable) ; sinon après le délai de retour (1 jour au moins) ;
--    « Sans délai (tests) » : disponible tout de suite, aucun retour possible.
--  * Les mots « retrait » et « demande de retrait » remplacent « versement ».
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Réglages
-- -----------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values
  ('payments.cod_default', 'boolean', false, 'Paiement à la livraison pour les nouvelles boutiques'),
  ('payouts.release_on_confirm', 'boolean', false, 'Argent disponible dès que le client confirme la réception'),
  ('returns.no_delay', 'boolean', true, 'Sans délai de retour (tests)')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('payments.cod_default', 'false', false),
  ('payouts.release_on_confirm', 'true', false),
  ('returns.no_delay', 'false', true)
on conflict (key) do nothing;
update private.setting_specs set label = 'Montant minimum d''un retrait' where key = 'payouts.min_amount';
update private.setting_specs set label = 'Retrait envoyé en (heures)' where key = 'payouts.delay_hours';
update private.setting_specs set label = 'Pièce d''identité au premier retrait' where key = 'payouts.identity_required';
update public.permissions set description = 'Envoyer les retraits des vendeurs et vérifier leurs règlements' where code = 'shops.payouts';

-- -----------------------------------------------------------------------------
-- 2. Paiement à la livraison, boutique par boutique
-- -----------------------------------------------------------------------------
alter table public.shops add column cod_enabled boolean not null default false;
comment on column public.shops.cod_enabled is 'Paiement à la livraison accepté ; réglé par BurkiBuy depuis la console.';
-- Les boutiques déjà ouvertes gardent le paiement à la livraison (D86) ; BurkiBuy le coupe ensuite boutique par boutique.
update public.shops set cod_enabled = true;
grant select (cod_enabled) on public.shops to anon, authenticated;

create or replace function private.shop_cod_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.cod_enabled := new.is_platform or private.setting_on('payments.cod_default');
  return new;
end;
$$;
revoke all on function private.shop_cod_default() from public, anon, authenticated;
create trigger shops_cod_default before insert on public.shops for each row execute function private.shop_cod_default();

create or replace function public.admin_set_shop_cod(p_shop_id uuid, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_permission('shops.manage');
  if p_enabled is null then
    raise exception 'Choix manquant.' using errcode = '22023';
  end if;
  update public.shops set cod_enabled = p_enabled where id = p_shop_id;
  if not found then
    raise exception 'Boutique introuvable.' using errcode = 'P0002';
  end if;
  perform private.log_shop('cod', p_shop_id, jsonb_build_object('cod_enabled', p_enabled));
end;
$$;
revoke all on function public.admin_set_shop_cod(uuid, boolean) from public, anon;
grant execute on function public.admin_set_shop_cod(uuid, boolean) to authenticated;

-- -----------------------------------------------------------------------------
-- 3. Parties payées d'abord, confirmation du client
-- -----------------------------------------------------------------------------
alter table public.orders
  -- Payée à la commande : la boutique ne la reçoit qu'une fois le paiement vérifié.
  add column pay_first boolean not null default false,
  -- Envoyée à la boutique (création, ou paiement vérifié pour une partie payée d'abord).
  add column released_at timestamptz default now(),
  -- « J'ai bien reçu » touché par le client.
  add column received_confirmed_at timestamptz;
update public.orders set released_at = created_at;
alter table public.payments add column client_confirmed_at timestamptz;
comment on column public.payments.client_confirmed_at is 'Espèces remises au vendeur, confirmées par le client.';
alter table public.payment_proofs add column part_ids uuid[];
comment on column public.payment_proofs.part_ids is 'Parties que le client a voulu payer (capture commune) ; l''équipe choisit au moment de valider.';

-- Le vendeur voit sa partie une fois envoyée.
create or replace function private.order_for_seller(o public.orders)
returns boolean
language sql
stable
set search_path = ''
as $$ select o.released_at is not null $$;
revoke all on function private.order_for_seller(public.orders) from public, anon, authenticated;

-- Moyens mobiles ouverts (pour une partie payée d'abord).
create or replace function private.mobile_money_open()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select coalesce((select bool_or(coalesce((m.value ->> 'enabled')::boolean, false))
                       from public.app_settings s, jsonb_each(s.value) m where s.key = 'payments.mobile_money'), false) $$;
revoke all on function private.mobile_money_open() from public, anon, authenticated;

-- Montant d'une capture en vérification pour une partie : la partie seule, jamais le total commun.
create or replace function private.part_proof_pending(o public.orders)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select case when exists (select 1 from public.payment_proofs p where p.order_id = o.id and p.status = 'pending' and not p.group_wide)
              then least((select sum(p.amount_fcfa) from public.payment_proofs p where p.order_id = o.id and p.status = 'pending' and not p.group_wide)::integer,
                         greatest(o.total_fcfa - private.order_paid(o.id), 0))
              when exists (select 1 from public.payment_proofs p join public.orders g on g.id = p.order_id
                           where g.group_id = o.group_id and p.status = 'pending' and p.group_wide
                             and (p.part_ids is null or o.id = any (p.part_ids)))
              then greatest(o.total_fcfa - private.order_paid(o.id), 0) end;
$$;
revoke all on function private.part_proof_pending(public.orders) from public, anon, authenticated;

-- Paiement vérifié d'une partie payée d'abord : elle part chez la boutique, qui est prévenue.
create or replace function private.release_paid_part()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_shop public.shops;
begin
  select * into o from public.orders where id = new.order_id for update;
  if not found or o.released_at is not null or o.status = 'cancelled' or private.order_paid(o.id) < o.total_fcfa then
    return null;
  end if;
  update public.orders set released_at = now() where id = o.id;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (o.id, o.status, o.status, null, 'Paiement vérifié : commande envoyée à la boutique', false);
  select * into v_shop from public.shops where id = o.shop_id;
  if not v_shop.is_platform and v_shop.owner_id is not null then
    perform private.notify(v_shop.owner_id, 'shop.order_received', jsonb_build_object('numero', o.number, 'boutique', v_shop.name,
      'total', replace(to_char(o.total_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
      jsonb_build_object('route', '/ma-boutique/commandes/' || o.id, 'order_id', o.id));
  end if;
  return null;
end;
$$;
revoke all on function private.release_paid_part() from public, anon, authenticated;
create trigger payments_release_part after insert on public.payments for each row execute function private.release_paid_part();

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('shop.order_confirmed', 'account', 'client', 'Le client a bien reçu', 'Le client a confirmé la réception de la commande {{numero}}.',
   'Commande {{numero}} reçue par le client.', 'Vendeur : le client confirme la réception')
on conflict (code) do nothing;

-- « J'ai bien reçu » : une fois la partie remise ; confirme aussi les espèces reçues par le vendeur.
create or replace function public.confirm_order_received(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_shop public.shops;
begin
  select * into o from public.orders where id = p_order_id and owner_id = auth.uid() for update;
  if auth.uid() is null or not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if o.status not in ('delivered', 'collected', 'closed') then
    raise exception 'Cette partie n''est pas encore remise.' using errcode = '22023';
  end if;
  if o.received_confirmed_at is null then
    update public.orders set received_confirmed_at = now() where id = o.id;
    update public.payments set client_confirmed_at = now()
    where order_id = o.id and collected_by = 'seller' and voided_at is null and client_confirmed_at is null;
    insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
    values (o.id, o.status, o.status, auth.uid(), 'Le client a confirmé la réception', false);
    select * into v_shop from public.shops where id = o.shop_id;
    if not v_shop.is_platform and v_shop.owner_id is not null then
      perform private.notify(v_shop.owner_id, 'shop.order_confirmed', jsonb_build_object('numero', o.number),
        jsonb_build_object('route', '/ma-boutique/commandes/' || o.id, 'order_id', o.id));
    end if;
  end if;
  return public.get_order(o.id);
end;
$$;
revoke all on function public.confirm_order_received(uuid) from public, anon;
grant execute on function public.confirm_order_received(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Argent disponible : confirmation du client, délai de retour, sans délai (tests)
-- -----------------------------------------------------------------------------
-- Moment où une ligne du grand livre devient retirable (le grand livre ne change pas : seul le calcul change).
create or replace function private.ledger_free_at(p_order_id uuid, p_available timestamptz, p_created timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select case when private.setting_on('returns.no_delay') then least(p_available, p_created)
              when private.setting_on('payouts.release_on_confirm') and c.at is not null then least(p_available, greatest(p_created, c.at))
              else p_available end
  from (select (select o.received_confirmed_at from public.orders o where o.id = p_order_id) as at) c;
$$;
revoke all on function private.ledger_free_at(uuid, timestamptz, timestamptz) from public, anon, authenticated;

-- Disponible : délai de retour, ou confirmation du client, ou sans délai (tests).
CREATE OR REPLACE FUNCTION private.shop_balance(p_shop_id uuid)
 RETURNS TABLE(available integer, pending integer, debt integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select greatest(least(x.released, x.total), 0)::integer,
         greatest(x.total - greatest(least(x.released, x.total), 0), 0)::integer,
         greatest(-x.total, 0)::integer
  from (select coalesce(sum(l.amount_fcfa), 0) as total,
               coalesce(sum(l.amount_fcfa) filter (where l.amount_fcfa <= 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) <= now()
                 or private.ledger_free_at(l.order_id, l.available_at, l.created_at) <= now() and not exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r))), 0) as released
        from public.shop_ledger l where l.shop_id = p_shop_id) x;
$function$;

CREATE OR REPLACE FUNCTION public.my_shop_money()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    'return_days', case when private.setting_on('returns.no_delay') then 0
                   else greatest(private.setting_int('returns.window_days', 7), coalesce(v_shop.return_days, 0)) end,
    'release_on_confirm', private.setting_on('payouts.release_on_confirm'),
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
               case when l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() then private.ledger_free_at(l.order_id, l.available_at, l.created_at) end as available_at,
               -- En attente du client : disponible dès qu'il confirme la réception.
               l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() and private.setting_on('payouts.release_on_confirm')
                 and (select o2.received_confirmed_at from public.orders o2 where o2.id = l.order_id) is null as awaiting_client,
               l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r)) as held_by_return
        from public.shop_ledger l left join public.orders o on o.id = l.order_id left join public.shop_payouts p on p.id = l.payout_id
        where l.shop_id = v_shop.id order by l.id desc limit 100) x));
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_shop_month(p_month date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop uuid := private.my_shop_id();
  v_from date := date_trunc('month', p_month)::date;
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  if v_from is null then
    raise exception 'Mois inconnu.' using errcode = '22023';
  end if;
  return (
    with l as (select * from public.shop_ledger x where x.shop_id = v_shop
               and private.local_day(x.created_at) >= v_from and private.local_day(x.created_at) < (v_from + interval '1 month')::date)
    select jsonb_build_object(
      'month', (select jsonb_build_object('from', v_from, 'sales_fcfa', coalesce(sum(sales_fcfa), 0), 'delivery_fcfa', coalesce(sum(delivery_fcfa), 0),
                  'commission_fcfa', coalesce(sum(commission_fcfa), 0), 'earnings_fcfa', coalesce(sum(sales_fcfa + delivery_fcfa - commission_fcfa), 0)) from l),
      'movements', (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]') from (
        select l.id, l.kind, l.amount_fcfa, l.cash_fcfa, l.commission_fcfa, l.created_at, l.order_id,
               o.number as order_number, p.number as payout_number,
               case when l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() then private.ledger_free_at(l.order_id, l.available_at, l.created_at) end as available_at,
               -- En attente du client : disponible dès qu'il confirme la réception.
               l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() and private.setting_on('payouts.release_on_confirm')
                 and (select o2.received_confirmed_at from public.orders o2 where o2.id = l.order_id) is null as awaiting_client,
               l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r)) as held_by_return
        from l left join public.orders o on o.id = l.order_id left join public.shop_payouts p on p.id = l.payout_id
        order by l.id desc limit 500) x)));
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_payout(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    raise exception 'Retrait introuvable.' using errcode = 'P0002';
  end if;
  select * into s from public.shops where id = p.shop_id;
  if p.status = 'requested' then
    update public.shop_payouts set taken_at = now(), taken_by = auth.uid() where id = p_id;
  end if;
  -- D'où vient l'argent : ce qui a été libéré depuis le retrait précédent.
  select coalesce(max(l.id), 0) into v_from from public.shop_ledger l join public.shop_payouts x on x.id = l.payout_id
  where l.shop_id = p.shop_id and x.status = 'paid' and x.requested_at < p.requested_at;
  select coalesce(jsonb_agg(jsonb_build_object('kind', l.kind, 'order_number', o.number, 'order_id', o.id, 'amount_fcfa', l.amount_fcfa,
                                               'cash', l.cash_fcfa > 0) order by l.id), '[]'), coalesce(sum(l.amount_fcfa), 0)
  into v_lines, v_sum
  from public.shop_ledger l left join public.orders o on o.id = l.order_id
  where l.shop_id = p.shop_id and l.id > v_from and l.kind in ('order', 'return', 'correction', 'settlement')
    and l.created_at <= p.requested_at and private.ledger_free_at(l.order_id, l.available_at, l.created_at) <= p.requested_at and l.amount_fcfa <> 0;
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
$function$;

-- Sans délai (tests) : aucun retour, argent disponible tout de suite.
CREATE OR REPLACE FUNCTION private.order_return_days(p_order_id uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ select case when private.setting_on('returns.no_delay') then 0 else greatest(private.setting_int('returns.window_days', 7),
        coalesce((select s.return_days from public.orders o join public.shops s on s.id = o.shop_id where o.id = p_order_id), 0)) end $function$;

drop function private.place_order_parts(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb);
CREATE OR REPLACE FUNCTION private.place_order_parts(p_idempotency_key uuid, p_fulfillment fulfillment_mode, p_address_id uuid, p_note text, p_expected_total_fcfa integer, p_promo_code text, p_modes jsonb, p_pay_now jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_group uuid := gen_random_uuid();
  v_set public.pricing_rule_sets;
  v_address public.addresses;
  v_snapshot jsonb;
  v_phone text;
  v_profile_phone text;
  v_item record;
  v_quote jsonb;
  v_items jsonb := '[]';
  v_items_total integer := 0;
  v_fee integer;
  v_part_fee integer;
  v_fees integer := 0;
  v_discount integer := 0;
  v_part_discount integer;
  v_before bigint := 0;
  v_code_id uuid;
  v_code text;
  v_shops jsonb;
  v_base text;
  v_prefix text;
  v_digits integer;
  v_parts integer;
  v_part integer := 0;
  v_position integer;
  v_item_id uuid;
  v_entry jsonb;
  v_first uuid;
  v_mode public.fulfillment_mode;
  v_pay_first boolean;
  v_shop_name text;
  s record;
begin
  if p_idempotency_key is null then
    raise exception 'Clé de commande manquante.' using errcode = '22023';
  end if;
  -- Rejeu : la même clé renvoie la même commande (verrou contre deux envois simultanés).
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text || p_idempotency_key::text, 0));
  select * into v_order from public.orders where owner_id = v_uid and idempotency_key = p_idempotency_key order by part limit 1;
  if found then
    return private.order_group_result(v_order.group_id, true);
  end if;
  if p_pay_now is not null and jsonb_typeof(p_pay_now) <> 'array' then
    raise exception 'Choix de paiement inconnu.' using errcode = '22023';
  end if;
  if p_modes is not null and (jsonb_typeof(p_modes) <> 'object'
     or exists (select 1 from jsonb_each_text(p_modes) m where m.value is null or m.value not in ('delivery', 'pickup'))) then
    raise exception 'Mode de remise inconnu.' using errcode = '22023';
  end if;

  -- Grille active : frais de livraison et articles personnalisés seulement (D20).
  select * into v_set from public.pricing_rule_sets where status = 'active';
  select whatsapp_e164 into v_profile_phone from public.profiles where id = v_uid;

  -- Une part par vendeur, dans l'ordre du panier.
  select coalesce(jsonb_agg(jsonb_build_object('shop_id', x.shop_id, 'mode', coalesce(p_modes ->> x.shop_id::text, p_fulfillment::text))
                            order by x.first_at, x.shop_id), '[]')
  into v_shops
  from (select p.shop_id, min(i.created_at) as first_at from public.cart_items i join public.products p on p.id = i.product_id
        where i.owner_id = v_uid group by p.shop_id) x;

  for s in select t.*, sh.name, sh.is_platform, sh.pickup_enabled from private.order_parts_rows(v_shops) t join public.shops sh on sh.id = t.shop_id order by t.rank loop
    if s.mode = 'delivery' or s.is_platform then
      if not coalesce((select (value #>> '{}')::boolean from public.app_settings
                       where key = case s.mode when 'delivery' then 'orders.delivery_enabled' else 'orders.pickup_enabled' end), false) then
        raise exception 'Ce mode de remise n''est pas proposé pour le moment.' using errcode = '22023';
      end if;
    elsif not s.pickup_enabled or not private.setting_on('marketplace.pickup_enabled') then
      raise exception '« % » ne propose pas le retrait : choisissez la livraison.', s.name using errcode = '22023';
    end if;
  end loop;

  -- Contact et adresse (instantanés).
  v_phone := v_profile_phone;
  if exists (select 1 from private.order_parts_rows(v_shops) where mode = 'delivery') or (p_fulfillment = 'delivery' and v_shops = '[]') then
    select * into v_address from public.addresses where id = p_address_id and user_id = v_uid;
    if not found then
      raise exception 'Choisissez une adresse de livraison.' using errcode = '22023';
    end if;
    v_snapshot := jsonb_strip_nulls(jsonb_build_object('label', v_address.label, 'city', v_address.city,
      'district', v_address.district, 'sector', v_address.sector, 'landmark', v_address.landmark,
      'phone', v_address.phone));
    v_phone := coalesce(v_address.phone, v_phone);
    v_fee := private.delivery_fee(v_set.id, v_address.city);
    if v_fee is null then
      raise exception 'Livraison indisponible pour « % » : choisissez le retrait ou une autre adresse.',
        v_address.city using errcode = '22023';
    end if;
  end if;
  if v_phone is null then
    raise exception 'Ajoutez votre numéro WhatsApp à votre profil pour être contacté.' using errcode = '22023';
  end if;

  -- Lignes du panier : devis recalculés et enregistrés (le prix de l'app est ignoré).
  for v_item in
    select i.*, p.name as product_name, p.shop_id,
           (select jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity))
            from public.cart_item_lines l where l.cart_item_id = i.id) as lines
    from public.cart_items i join public.products p on p.id = i.product_id
    where i.owner_id = v_uid
    order by i.created_at, i.id
    for update of i
  loop
    begin
      v_quote := public.compute_quote(v_item.product_id, coalesce(v_item.lines, '[]'),
        p_creation_version_id => v_item.creation_version_id, p_template_version_id => v_item.template_version_id,
        p_techniques => v_item.techniques, p_save => true);
    exception when sqlstate '22023' or sqlstate 'P0002' then
      raise exception '« % » : %', v_item.title, sqlerrm using errcode = '22023';
    end;
    v_items := v_items || jsonb_build_object('item', to_jsonb(v_item), 'quote', v_quote);
    v_items_total := v_items_total + (v_quote ->> 'total_fcfa')::integer;
  end loop;
  if jsonb_array_length(v_items) = 0 then
    raise exception 'Votre panier est vide.' using errcode = '22023';
  end if;

  if nullif(btrim(p_promo_code), '') is not null then
    select d.code_id, d.code, d.discount into v_code_id, v_code, v_discount from private.promo_discount(p_promo_code, v_items_total, v_uid) d;
  end if;
  select count(*), coalesce(sum(case when mode = 'delivery' then v_fee end), 0) into v_parts, v_fees from private.order_parts_rows(v_shops);
  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_items_total + v_fees - v_discount then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_items_total + v_fees - v_discount using errcode = '22023';
  end if;

  select coalesce(max(value #>> '{}') filter (where key = 'orders.number_prefix'), 'BB-'),
         coalesce(max((value #>> '{}')::integer) filter (where key = 'orders.number_digits'), 6)
  into v_prefix, v_digits
  from public.app_settings where key in ('orders.number_prefix', 'orders.number_digits');
  v_base := v_prefix || lpad(nextval('public.order_number_seq')::text, greatest(v_digits, 1), '0');

  for s in select t.shop_id, t.mode, (select sum((e #>> '{quote,total_fcfa}')::integer)::integer from jsonb_array_elements(v_items) e
                                       where (e #>> '{item,shop_id}')::uuid = t.shop_id) as total
           from private.order_parts_rows(v_shops) t order by t.rank loop
    v_part := v_part + 1;
    v_mode := s.mode;
    -- Payée à la commande : boutique sans paiement à la livraison, ou choix du client.
    select not sh.cod_enabled or coalesce(p_pay_now @> to_jsonb(s.shop_id::text), false), sh.name into v_pay_first, v_shop_name
    from public.shops sh where sh.id = s.shop_id;
    if v_pay_first and not private.mobile_money_open() then
      raise exception '« % » demande le paiement à la commande, indisponible pour le moment.', v_shop_name using errcode = '22023';
    end if;
    v_part_fee := case when v_mode = 'delivery' then v_fee else 0 end;
    -- La remise se partage selon le montant de chaque part, sans perdre un franc.
    v_part_discount := (v_discount * (v_before + s.total) / greatest(v_items_total, 1) - v_discount * v_before / greatest(v_items_total, 1))::integer;
    v_before := v_before + s.total;
    insert into public.orders (number, group_id, group_number, part, parts, shop_id, commission_rate, handed_by,
                               owner_id, fulfillment, address, contact_phone, note, items_total_fcfa,
                               delivery_fee_fcfa, discount_fcfa, promo_code, total_fcfa, rule_set_id, is_sample_pricing, idempotency_key, pay_first, released_at)
    values (v_base || case when v_parts > 1 then '-' || v_part else '' end, v_group, v_base, v_part, v_parts, s.shop_id,
            private.shop_commission_rate(s.shop_id),
            private.order_handed_by(s.shop_id, case when v_mode = 'delivery' then v_address.city end),
            v_uid, v_mode, case when v_mode = 'delivery' then v_snapshot end,
            case when v_mode = 'delivery' then v_phone else coalesce(v_profile_phone, v_phone) end,
            nullif(trim(p_note), ''), s.total, v_part_fee, v_part_discount, v_code,
            s.total + v_part_fee - v_part_discount, v_set.id,
            -- Tarifs fictifs : une ligne chiffrée par la grille d'essai, ou sa livraison.
            coalesce((select bool_or(coalesce((e #>> '{quote,rule_set,is_sample}')::boolean, false))
                      from jsonb_array_elements(v_items) e where (e #>> '{item,shop_id}')::uuid = s.shop_id), false)
              or (v_mode = 'delivery' and coalesce(v_set.is_sample, false)
                  and not private.delivery_fee_in_settings(v_address.city)),
            p_idempotency_key, v_pay_first, case when v_pay_first then null else now() end)
    returning * into v_order;
    if v_part = 1 then
      v_first := v_order.id;
    end if;

    v_position := 0;
    for v_entry in select e from jsonb_array_elements(v_items) e where (e #>> '{item,shop_id}')::uuid = s.shop_id loop
      v_position := v_position + 1;
      insert into public.order_items (order_id, position, product_id, product_name, title, creation_version_id,
                                      template_version_id, techniques, quantity, quote_id, total_fcfa, price_detail)
      values (v_order.id, v_position, (v_entry #>> '{item,product_id}')::uuid, v_entry #>> '{item,product_name}',
              v_entry #>> '{item,title}', (v_entry #>> '{item,creation_version_id}')::uuid,
              (v_entry #>> '{item,template_version_id}')::uuid,
              coalesce((select jsonb_object_agg(z ->> 'zone_code', z ->> 'technique_code')
                        from jsonb_array_elements(v_entry #> '{quote,zones}') z), '{}'),
              (v_entry #>> '{quote,quantity}')::integer, (v_entry #>> '{quote,quote_id}')::uuid,
              (v_entry #>> '{quote,total_fcfa}')::integer, (v_entry -> 'quote') - 'quote_id' - 'expires_at')
      returning id into v_item_id;
      insert into public.order_item_lines (order_item_id, variant_id, sku, size, color_name, quantity)
      select v_item_id, v.id, v.sku, v.size, v.color_name, (l ->> 'quantity')::integer
      from jsonb_array_elements(v_entry #> '{quote,variants}') l
      join public.product_variants v on v.id = (l ->> 'variant_id')::uuid;
    end loop;
    insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
    values (v_order.id, null, 'received', v_uid, 'Commande reçue');
  end loop;

  if nullif(btrim(p_promo_code), '') is not null then
    insert into public.promo_code_uses (code_id, order_id, user_id, discount_fcfa) values (v_code_id, v_first, v_uid, v_discount);
  end if;
  delete from public.cart_items where owner_id = v_uid;
  return private.order_group_result(v_group, false);
end;
$function$;
revoke all on function private.place_order_parts(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb, jsonb) from public, anon, authenticated;

drop function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb, jsonb);
CREATE OR REPLACE FUNCTION public.place_order(p_idempotency_key uuid, p_fulfillment fulfillment_mode, p_address_id uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_expected_total_fcfa integer DEFAULT NULL::integer, p_promo_code text DEFAULT NULL::text, p_loyalty jsonb DEFAULT NULL::jsonb, p_modes jsonb DEFAULT NULL::jsonb, p_pay_now jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_result jsonb;
  v_order public.orders;
  v_total integer;
  r record;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if p_loyalty is null or jsonb_typeof(p_loyalty) <> 'object' then
    perform private.promo_checked(v_uid, p_promo_code);
    return private.place_order_parts(p_idempotency_key, p_fulfillment, p_address_id, p_note, p_expected_total_fcfa, p_promo_code, p_modes, p_pay_now);
  end if;
  if coalesce((select is_anonymous from auth.users where id = v_uid), false) then
    raise exception 'Créez votre compte pour utiliser vos points.' using errcode = '22023';
  end if;
  if nullif(btrim(p_promo_code), '') is not null and not coalesce((private.loyalty_cfg() ->> 'with_promo')::boolean, false) then
    raise exception 'Les points ne se cumulent pas avec un code promo : choisissez l''un ou l''autre.' using errcode = '22023';
  end if;
  perform private.promo_checked(v_uid, p_promo_code);
  v_result := private.place_order_parts(p_idempotency_key, p_fulfillment, p_address_id, p_note, null, p_promo_code, p_modes, p_pay_now);
  if (v_result ->> 'replayed')::boolean then
    return v_result;
  end if;
  -- Les points réduisent la part qui contient l'article choisi.
  select o.* into v_order from public.orders o
  where o.group_id = (select group_id from public.orders where id = (v_result ->> 'id')::uuid)
  order by exists (select 1 from public.order_items i join public.order_item_lines l on l.order_item_id = i.id
                   where i.order_id = o.id and l.variant_id::text = p_loyalty ->> 'variant_id') desc, o.part limit 1 for update;
  select * into r from private.loyalty_reward(v_uid, v_order.id, p_loyalty);
  r.discount := least(r.discount, v_order.items_total_fcfa - v_order.discount_fcfa);
  update public.orders set discount_fcfa = discount_fcfa + r.discount, loyalty_points_used = r.points,
                           loyalty_discount_fcfa = r.discount, total_fcfa = total_fcfa - r.discount,
                           loyalty_reward = jsonb_strip_nulls(jsonb_build_object('variant_id', p_loyalty ->> 'variant_id',
                                                                                 'points', r.points, 'tier', p_loyalty -> 'tier'))
   where id = v_order.id returning * into v_order;
  insert into public.loyalty_ledger (user_id, kind, points, order_id, label, created_by)
  values (v_uid, 'used', -r.points, v_order.id, 'Réduction utilisée · ' || v_order.number || ' (' || r.product_name || ')', v_uid);
  v_result := private.order_group_result(v_order.group_id, false);
  v_total := (v_result ->> 'total_fcfa')::integer;
  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_total then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_total using errcode = '22023';
  end if;
  return v_result || jsonb_build_object('loyalty_points_used', r.points, 'loyalty_discount_fcfa', r.discount);
end;
$function$;
revoke all on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb, jsonb, jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.get_cart()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_item record;
  v_items jsonb := '[]';
  v_lines jsonb;
  v_doc jsonb;
  v_zones jsonb;
  v_quote jsonb;
  v_error text;
  v_total integer := 0;
  v_sample boolean := false;
  v_complete boolean := true;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  for v_item in
    select i.*, p.name as product_name, s.id as shop_id, s.name as shop_name, s.city as shop_city, s.district as shop_district,
           s.logo_path as shop_logo, s.verified_at is not null as shop_verified, s.is_platform as shop_platform,
           case when s.is_platform then true else s.pickup_enabled and private.setting_on('marketplace.pickup_enabled') end as shop_pickup,
           s.cod_enabled as shop_cod
    from public.cart_items i join public.products p on p.id = i.product_id join public.shops s on s.id = p.shop_id
    where i.owner_id = v_uid order by i.created_at, i.id
  loop
    select coalesce(jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity, 'size', v.size,
             'color_name', v.color_name, 'color_hex', v.color_hex, 'label', v.label) order by v.position, v.size), '[]')
    into v_lines
    from public.cart_item_lines l join public.product_variants v on v.id = l.variant_id
    where l.cart_item_id = v_item.id;

    select document into v_doc from public.creation_versions where id = v_item.creation_version_id;
    if v_doc is null then
      select document into v_doc from public.template_versions where id = v_item.template_version_id;
    end if;
    -- Zones imprimées et techniques possibles (M1).
    select coalesce(jsonb_agg(jsonb_build_object(
             'zone_code', z ->> 'zone_code', 'zone_name', pz.name,
             'techniques', (select coalesce(jsonb_agg(jsonb_build_object('code', t.code, 'name', t.name)
                                                      order by t.position, t.code), '[]')
                            from public.zone_techniques zt join public.techniques t on t.code = zt.technique_code
                            where zt.zone_id = pz.id and t.active))), '[]')
    into v_zones
    from jsonb_array_elements(coalesce(v_doc -> 'zones', '[]')) z
    left join public.personalization_zones pz on pz.id = (z ->> 'zone_id')::uuid
    where exists (select 1 from jsonb_array_elements(coalesce(z -> 'elements', '[]')) e
                  where coalesce((e ->> 'visible')::boolean, true));

    v_quote := null;
    v_error := null;
    begin
      v_quote := public.compute_quote(v_item.product_id,
        (select coalesce(jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity)), '[]')
         from public.cart_item_lines l where l.cart_item_id = v_item.id),
        p_creation_version_id => v_item.creation_version_id, p_template_version_id => v_item.template_version_id,
        p_techniques => v_item.techniques);
      v_total := v_total + (v_quote ->> 'total_fcfa')::integer;
      v_sample := v_sample or coalesce((v_quote #>> '{rule_set,is_sample}')::boolean, false);
    exception when sqlstate '22023' or sqlstate 'P0002' or sqlstate '55000' then
      v_error := sqlerrm;
      v_complete := false;
    end;

    v_items := v_items || jsonb_build_object(
      'id', v_item.id, 'product_id', v_item.product_id, 'product_name', v_item.product_name, 'title', v_item.title,
      'creation_version_id', v_item.creation_version_id, 'template_version_id', v_item.template_version_id,
      'techniques', v_item.techniques, 'lines', v_lines, 'zones', v_zones, 'quote', v_quote, 'error', v_error,
      'shop', jsonb_build_object('id', v_item.shop_id, 'name', v_item.shop_name, 'city', v_item.shop_city, 'district', v_item.shop_district,
                                 'logo_path', v_item.shop_logo, 'verified', v_item.shop_verified, 'is_platform', v_item.shop_platform,
                                 'pickup', v_item.shop_pickup, 'cod', v_item.shop_cod));
  end loop;
  return jsonb_build_object('items', v_items, 'total_fcfa', v_total, 'is_sample', v_sample,
                            'complete', v_complete and jsonb_array_length(v_items) > 0);
end;
$function$;

CREATE OR REPLACE FUNCTION private.on_order_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
  v_vars jsonb;
  v_data jsonb;
  v_team uuid;
  v_prev_template text;
  v_note text;
  v_shop public.shops;
  v_paid integer;
begin
  select * into v_order from public.orders where id = new.order_id;
  v_vars := jsonb_build_object('numero', v_order.number,
                               'total', replace(to_char(v_order.total_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA');
  v_data := jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id);
  select * into v_shop from public.shops where id = v_order.shop_id;
  -- Message de l'équipe seulement (pas celui du client, ni un texte automatique de l'application).
  v_note := case when new.actor_id is distinct from v_order.owner_id then new.comment end;

  -- Une commande chez plusieurs vendeurs : une seule confirmation de réception, avec le numéro commun.
  if new.from_status is null and v_order.parts > 1 then
    if v_order.part = 1 then
      perform private.notify(v_order.owner_id, private.order_template(new.to_status),
        v_vars || jsonb_build_object('numero', v_order.group_number), v_data, v_note);
    end if;
  elsif new.client_visible and new.from_status is distinct from new.to_status then
    -- Pas de doublon quand deux statuts internes partagent le même message (ex. contrôle → revue), sauf message.
    v_prev_template := case when new.from_status is null then null else private.order_template(new.from_status) end;
    if private.order_template(new.to_status) is distinct from v_prev_template or v_note is not null then
      perform private.notify(v_order.owner_id, private.order_template(new.to_status), v_vars, v_data, v_note);
    end if;
  end if;

  -- Le vendeur est prévenu de ses commandes ; l'équipe l'est pour celles de BurkiBuy, puis en cas de retard.
  if not private.is_platform_shop(v_order.shop_id) then
    if v_shop.owner_id is not null and v_shop.owner_id is distinct from new.actor_id then
      if new.to_status = 'received' and new.from_status is null and v_order.released_at is not null then
        perform private.notify(v_shop.owner_id, 'shop.order_received', v_vars || jsonb_build_object('boutique', v_shop.name),
          jsonb_build_object('route', '/ma-boutique/commandes/' || v_order.id, 'order_id', v_order.id));
      elsif new.to_status = 'cancelled' and new.from_status is distinct from 'cancelled' and v_order.released_at is not null then
        perform private.notify(v_shop.owner_id, 'shop.order_cancelled', v_vars,
          jsonb_build_object('route', '/ma-boutique/commandes/' || v_order.id, 'order_id', v_order.id));
      end if;
    end if;
  end if;
  if new.to_status = 'cancelled' and new.from_status is distinct from 'cancelled' then
    v_paid := private.order_paid(v_order.id);
    if v_paid > 0 then
      for v_team in select private.users_with_permission('payments.void') loop
        perform private.notify(v_team, 'team.order.refund', v_vars || jsonb_build_object('montant',
          replace(to_char(v_paid, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
          jsonb_build_object('route', '/admin/commandes/' || v_order.id, 'order_id', v_order.id));
      end loop;
    end if;
  end if;

  for v_team in select private.users_with_permission('orders.manage') loop
    continue when v_team = new.actor_id;
    if new.to_status = 'received' and new.from_status is null and private.is_platform_shop(v_order.shop_id) then
      perform private.notify(v_team, 'team.order.received', v_vars, v_data);
    elsif new.to_status = 'cancelled' and new.actor_id = v_order.owner_id then
      perform private.notify(v_team, 'team.order.cancelled', v_vars, v_data);
    elsif new.from_status = new.to_status and new.comment = 'Demande de modification envoyée' then
      perform private.notify(v_team, 'team.change_request', v_vars, v_data);
    end if;
  end loop;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION private.watch_seller_orders()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  o public.orders;
  v_team uuid;
  v_n integer := 0;
  v_name text;
begin
  for o in select * from public.orders x where x.status = 'received' and not private.is_platform_shop(x.shop_id)
             and (x.reminded_at is null or x.alerted_at is null) and x.released_at is not null
             and x.released_at < now() - make_interval(hours => least(greatest(private.setting_int('orders.seller_remind_hours', 2), 1), private.order_late_hours()))
           order by x.created_at for update skip locked loop
    if o.reminded_at is null then
      perform private.remind_seller(o);
      v_n := v_n + 1;
    end if;
    if o.alerted_at is null and private.order_is_late(o) then
      select name into v_name from public.shops where id = o.shop_id;
      update public.orders set alerted_at = now() where id = o.id;
      for v_team in select private.users_with_permission('orders.manage') loop
        perform private.notify(v_team, 'team.order.late', jsonb_build_object('numero', o.number, 'boutique', v_name,
          'heures', private.order_late_hours()), jsonb_build_object('route', '/admin/commandes/' || o.id || '/vendeurs', 'order_id', o.id));
      end loop;
      if private.setting_on('orders.seller_auto_cancel') then
        update public.orders set status = 'cancelled' where id = o.id;
        insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
        values (o.id, o.status, 'cancelled', null, 'Annulée : le vendeur n''a pas répondu');
      end if;
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end;
$function$;

CREATE OR REPLACE FUNCTION private.order_is_late(o orders)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ select o.status = 'received' and not private.is_platform_shop(o.shop_id)
             and o.released_at < now() - make_interval(hours => private.order_late_hours()) $function$;

CREATE OR REPLACE FUNCTION public.my_shop_orders(p_filter text DEFAULT 'all'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_search text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop uuid := private.my_shop_id();
  v_search text := nullif(private.fold_text(left(p_search, 80)), '');
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  if p_filter is null or p_filter not in ('all', 'to_confirm', 'to_prepare', 'to_deliver', 'done') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(t, n), '{}') from (
                 select private.seller_order_tab(status) as t, count(*) as n from public.orders where shop_id = v_shop and released_at is not null group by 1) c),
    'oldest_at', (select min(released_at) from public.orders where shop_id = v_shop and status = 'received'),
    'alert_hours', private.order_late_hours(),
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select o.id, o.number, o.status, private.seller_order_tab(o.status) as tab, o.fulfillment, o.handed_by, o.total_fcfa,
             o.items_total_fcfa as items_fcfa, coalesce(o.released_at, o.created_at) as created_at,
             o.address ->> 'city' as city, coalesce(nullif(private.person_name(o.owner_id), ''), 'Client') as customer,
             private.order_paid(o.id) as paid_fcfa,
             (select string_agg(concat_ws(', ', i.product_name, (select string_agg(concat_ws(' ', l.color_name, l.size), ' / ')
                                                                from public.order_item_lines l where l.order_item_id = i.id))
                                || case when i.quantity > 1 then ' × ' || i.quantity else '' end, ' ; ' order by i.position)
              from public.order_items i where i.order_id = o.id) as summary,
             (select coalesce(jsonb_agg(t.path), '[]') from (
                select private.product_thumb(i.product_id) as path from public.order_items i where i.order_id = o.id order by i.position limit 3) t
              where t.path is not null) as thumbs
      from public.orders o
      where o.shop_id = v_shop and o.released_at is not null and (p_filter = 'all' or private.seller_order_tab(o.status) = p_filter)
        and (v_search is null
             or strpos(private.fold_text(o.number), v_search) > 0
             or strpos(private.fold_text(private.person_name(o.owner_id)), v_search) > 0
             or exists (select 1 from public.order_items i where i.order_id = o.id and strpos(private.fold_text(i.product_name), v_search) > 0))
      order by case when private.seller_order_tab(o.status) <> 'done' then o.created_at end, o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_shop_order(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  o public.orders;
begin
  select * into o from public.orders where id = p_order_id and shop_id = private.my_shop_id() and released_at is not null;
  if auth.uid() is null or not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment, 'handed_by', o.handed_by, 'created_at', o.created_at,
    'confirm_before', case when o.status = 'received' then o.released_at + make_interval(hours => private.order_late_hours()) end,
    'estimated_at', case when o.fulfillment = 'delivery' then
        coalesce((select min(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status = 'approved'), o.created_at)
        + make_interval(hours => private.delivery_lead_hours(o.address ->> 'city', o.shop_id)) end,
    'customer', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client'),
    -- Coordonnées du client : seulement tant qu'elles servent à cette commande (B11).
    'phone', case when o.status <> 'cancelled' then o.contact_phone end,
    'address', case when o.status = 'cancelled' then jsonb_build_object('city', o.address ->> 'city') else o.address - 'label' - 'phone' end,
    'note', o.note, 'total_fcfa', o.total_fcfa, 'discount_fcfa', o.discount_fcfa, 'delivery_fee_fcfa', o.delivery_fee_fcfa,
    'paid_fcfa', private.order_paid(o.id), 'balance_fcfa', greatest(o.total_fcfa - private.order_paid(o.id), 0),
    -- Capture en vérification : seulement le montant de cette partie (jamais le total commun).
    'proof_pending', private.part_proof_pending(o) is not null, 'proof_fcfa', private.part_proof_pending(o),
    'received_confirmed_at', o.received_confirmed_at,
    'cash_confirmed', exists (select 1 from public.payments p where p.order_id = o.id and p.collected_by = 'seller' and p.voided_at is null
                              and p.client_confirmed_at is not null),
    'release_on_confirm', private.setting_on('payouts.release_on_confirm'), 'return_days', private.order_return_days(o.id),
    'handed_at', (select max(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status in ('delivered', 'collected')),
    'money', private.seller_money(o), 'actions', to_jsonb(private.seller_actions(o)),
    'cancel_reason', (select e.comment from public.order_events e where e.order_id = o.id and e.to_status = 'cancelled' order by e.id desc limit 1),
    'steps', (select coalesce(jsonb_object_agg(e.to_status, e.at), '{}') from (
                select to_status, max(created_at) as at from public.order_events
                where order_id = o.id and from_status is distinct from to_status group by to_status) e),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'name', i.product_name, 'quantity', i.quantity, 'total_fcfa', i.total_fcfa,
                'thumb', private.product_thumb(i.product_id),
                'available', (select s.on_hand - s.reserved from public.product_stock s where s.product_id = i.product_id),
                'lines', (select coalesce(jsonb_agg(jsonb_build_object('size', l.size, 'color_name', l.color_name, 'quantity', l.quantity)
                                                    order by l.color_name, l.size), '[]') from public.order_item_lines l where l.order_item_id = i.id))
                order by i.position), '[]') from public.order_items i where i.order_id = o.id));
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_shop_order_step(p_order_id uuid, p_action text, p_reason text DEFAULT NULL::text, p_payment text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  o public.orders;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_to public.order_status;
  v_balance integer;
  v_payment public.payments;
begin
  select * into o from public.orders where id = p_order_id and shop_id = private.my_shop_id() and released_at is not null for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if p_action is null or not p_action = any (private.seller_actions(o)) then
    raise exception 'Cette commande a changé entre-temps : rechargez-la.' using errcode = '22023';
  end if;
  if p_action in ('refuse', 'absent') and v_reason is null then
    raise exception 'Indiquez un motif.' using errcode = '22023';
  end if;
  if char_length(coalesce(v_reason, '')) > 300 then
    raise exception 'Motif trop long (300 caractères au plus).' using errcode = '22023';
  end if;
  v_to := (case p_action
    when 'confirm' then 'approved'
    when 'refuse' then 'cancelled'
    when 'ready' then case when o.fulfillment = 'pickup' then 'ready_for_pickup' else 'ready' end
    when 'depart' then 'out_for_delivery'
    when 'absent' then 'delivery_failed'
    when 'deliver' then case when o.fulfillment = 'pickup' then 'collected' else 'delivered' end end)::public.order_status;
  v_balance := greatest(o.total_fcfa - private.order_paid(o.id), 0);
  if p_action = 'deliver' and v_balance > 0 and (p_payment is null or p_payment not in ('cash', 'mobile')) then
    raise exception 'Indiquez comment le client a payé.' using errcode = '22023';
  end if;

  -- « Prête » : le stock sort à ce moment-là, par l'étape de préparation.
  if p_action = 'ready' and o.status = 'approved' then
    update public.orders set status = 'production_preparation' where id = o.id;
  end if;
  update public.orders set status = v_to where id = o.id;
  if v_to = 'cancelled' then
    update public.change_requests set status = 'withdrawn' where order_id = o.id and status = 'pending';
  end if;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (o.id, o.status, v_to, auth.uid(), case when p_action = 'refuse' then 'Refusée par le vendeur : ' || v_reason else v_reason end);

  if p_action = 'deliver' and v_balance > 0 then
    if p_payment = 'cash' then
      insert into public.payments (order_id, receipt_number, amount_fcfa, method, note, idempotency_key, collected_by)
      values (o.id, 'REC-' || lpad(nextval('public.payment_receipt_seq')::text, 6, '0'), v_balance, 'cash',
              'Espèces reçues par le vendeur', gen_random_uuid(), 'seller')
      returning * into v_payment;
      insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
      values (o.id, v_to, v_to, auth.uid(), 'Encaissement ' || v_payment.receipt_number || ' : ' || v_balance || ' FCFA (vendeur)', false);
      perform private.notify(o.owner_id, 'order.payment_received', jsonb_build_object('numero', o.number, 'recu', v_payment.receipt_number,
        'montant', replace(to_char(v_balance, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
        jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id));
    else
      insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
      values (o.id, v_to, v_to, auth.uid(), 'Le vendeur indique un paiement mobile à BurkiBuy : ' || v_balance || ' FCFA, capture attendue du client', false);
    end if;
  end if;
  if p_action = 'deliver' then
    perform private.order_close_if_paid(o.id);
  end if;
  return public.my_shop_order(o.id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_shop()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'id', s.id, 'name', s.name, 'description', s.description, 'seller_type', s.seller_type, 'city', s.city,
    'district', s.district, 'logo_path', s.logo_path, 'pickup_enabled', s.pickup_enabled, 'cod_enabled', s.cod_enabled, 'return_days', s.return_days,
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
$function$;

CREATE OR REPLACE FUNCTION public.admin_shops(p_search text DEFAULT NULL::text, p_filter text DEFAULT 'all'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    'cod_count', (select count(*) from public.shops where cod_enabled and status <> 'closed'),
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select s.id, s.name, s.seller_type, s.city, s.district, s.status, s.is_platform, s.pickup_enabled, s.cod_enabled, s.logo_path, s.created_at,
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
$function$;

CREATE OR REPLACE FUNCTION private.order_shop_info(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'shop', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'district', s.district, 'logo_path', s.logo_path,
                               'verified', s.verified_at is not null, 'is_platform', s.is_platform),
    'handed_by', o.handed_by, 'group_id', o.group_id, 'group_number', coalesce(o.group_number, o.number), 'part', o.part, 'parts', o.parts,
    'late', private.order_is_late(o), 'reminded_at', o.reminded_at,
    'cod_enabled', s.cod_enabled, 'pay_first', o.pay_first, 'awaiting_payment', o.released_at is null and o.status <> 'cancelled',
    'part_proof_fcfa', private.part_proof_pending(o), 'received_confirmed_at', o.received_confirmed_at,
    'can_confirm_receipt', o.status in ('delivered', 'collected', 'closed') and o.received_confirmed_at is null,
    'cash_to_confirm_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p where p.order_id = o.id and p.collected_by = 'seller'
                             and p.voided_at is null and p.client_confirmed_at is null))
    -- Une demande de modification s'adresse à l'équipe : le vendeur d'une boutique ne la reçoit pas.
    || case when s.is_platform then '{}'::jsonb
            else jsonb_build_object('can_request_change', false, 'pickup_place', to_jsonb(concat_ws(', ', 'Chez ' || s.name, s.district, s.city))) end
    -- Le vendeur livre lui-même : le client peut l'appeler pendant la livraison.
    || case when o.handed_by = 'seller' and o.status = 'out_for_delivery'
            then jsonb_build_object('courier', jsonb_build_object('first_name', s.name, 'phone', v.whatsapp_e164)) else '{}'::jsonb end
  from public.orders o join public.shops s on s.id = coalesce(o.shop_id, '00000000-0000-4000-8000-000000000001')
  left join public.shop_private v on v.shop_id = s.id
  where o.id = p_order_id;
$function$;

drop function public.submit_payment_proof(uuid, public.payment_method, integer, text, boolean);
CREATE OR REPLACE FUNCTION public.submit_payment_proof(p_order_id uuid, p_method payment_method, p_amount_fcfa integer, p_image_path text, p_group boolean DEFAULT false, p_parts uuid[] DEFAULT NULL::uuid[])
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
  v_balance integer;
  v_group_balance integer;
  v_id uuid;
  u uuid;
begin
  select * into v_order from public.orders where id = p_order_id and owner_id = auth.uid();
  if not found then raise exception 'Commande introuvable.' using errcode = 'P0002'; end if;
  if v_order.status = 'cancelled' then raise exception 'Cette commande est annulée.' using errcode = '22023'; end if;
  if not coalesce((select value = 'true'::jsonb from public.app_settings where key = 'payments.proofs_enabled'), true) then
    raise exception 'L''envoi de captures n''est pas proposé par la boutique.' using errcode = '22023';
  end if;
  if p_method not in ('orange_money', 'moov_money') then
    raise exception 'Moyen de paiement mobile inconnu.' using errcode = '22023';
  end if;
  if coalesce(((select value from public.app_settings where key = 'payments.mobile_money') -> p_method::text ->> 'enabled')::boolean, false) is not true then
    raise exception 'Ce moyen de paiement n''est pas proposé par la boutique.' using errcode = '22023';
  end if;
  v_group_balance := private.order_group_balance(v_order.group_id)
    - coalesce((select sum(p.amount_fcfa) from public.payment_proofs p join public.orders g on g.id = p.order_id
                where g.group_id = v_order.group_id and p.status = 'pending'), 0);
  v_balance := case when coalesce(p_group, false) then v_group_balance else least(v_group_balance,
    v_order.total_fcfa - private.order_paid(p_order_id)
               - coalesce((select sum(amount_fcfa) from public.payment_proofs
                           where order_id = p_order_id and status = 'pending' and not group_wide), 0)) end;
  if p_amount_fcfa is null or p_amount_fcfa <= 0 then
    raise exception 'Indiquez le montant payé.' using errcode = '22023';
  end if;
  if p_amount_fcfa > v_balance then
    raise exception 'Montant supérieur au reste à payer (% FCFA).', greatest(v_balance, 0) using errcode = '22023';
  end if;
  if p_image_path is null or split_part(p_image_path, '/', 1) <> p_order_id::text then
    raise exception 'Capture manquante.' using errcode = '22023';
  end if;
  if p_parts is not null and exists (select 1 from unnest(p_parts) x(id)
                                     where not exists (select 1 from public.orders g where g.id = x.id and g.group_id = v_order.group_id
                                                         and g.status <> 'cancelled')) then
    raise exception 'Partie inconnue.' using errcode = '22023';
  end if;
  insert into public.payment_proofs (order_id, method, amount_fcfa, image_path, group_wide, part_ids)
  values (p_order_id, p_method, p_amount_fcfa, p_image_path, coalesce(p_group, false) and v_order.parts > 1,
          case when coalesce(p_group, false) and v_order.parts > 1 then nullif(p_parts, '{}') end) returning id into v_id;
  for u in select private.users_with_permission('payments.record') loop
    perform private.notify(u, 'team.payment_proof',
      jsonb_build_object('numero', case when p_group then coalesce(v_order.group_number, v_order.number) else v_order.number end, 'montant', p_amount_fcfa || ' FCFA',
                         'moyen', case p_method when 'orange_money' then 'Orange Money' else 'Moov Money' end),
      jsonb_build_object('route', '/admin/captures'));
  end loop;
  return v_id;
end;
$function$;
revoke all on function public.submit_payment_proof(uuid, public.payment_method, integer, text, boolean, uuid[]) from public, anon;
grant execute on function public.submit_payment_proof(uuid, public.payment_method, integer, text, boolean, uuid[]) to authenticated;

drop function public.review_payment_proof(uuid, boolean, integer, text);
CREATE OR REPLACE FUNCTION public.review_payment_proof(p_id uuid, p_accept boolean, p_amount_fcfa integer DEFAULT NULL::integer, p_reason text DEFAULT NULL::text, p_parts uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.payment_proofs;
  v_order public.orders;
  v_result jsonb;
  v_rest integer;
  v_part record;
  v_due integer;
  v_one jsonb;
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
    if p.group_wide then
      v_rest := coalesce(p_amount_fcfa, p.amount_fcfa);
      if v_rest is null or v_rest <= 0 or v_rest > private.order_group_balance(v_order.group_id) then
        raise exception 'Montant supérieur au reste à payer (% FCFA).', private.order_group_balance(v_order.group_id) using errcode = '22023';
      end if;
      -- L'équipe choisit les parties payées : leur reste doit faire exactement le montant lu (réponse du 29/12/2026).
      if p_parts is not null then
        if cardinality(p_parts) = 0 then
          raise exception 'Cochez au moins une partie.' using errcode = '22023';
        end if;
        if exists (select 1 from unnest(p_parts) x(id) where not exists (select 1 from public.orders o where o.id = x.id
                     and o.group_id = v_order.group_id and o.status <> 'cancelled' and o.total_fcfa > private.order_paid(o.id))) then
          raise exception 'Une partie cochée est annulée, déjà payée ou d''une autre commande.' using errcode = '22023';
        end if;
        select coalesce(sum(o.total_fcfa - private.order_paid(o.id)), 0) into v_due from public.orders o where o.id = any (p_parts);
        if v_due <> v_rest then
          raise exception 'Les parties cochées font % FCFA : cochez les parties qui font exactement %.', v_due, v_rest using errcode = '22023';
        end if;
      end if;
      for v_part in select o.id, o.part, o.total_fcfa - private.order_paid(o.id) as due from public.orders o
                    where o.group_id = v_order.group_id and o.status <> 'cancelled' and (p_parts is null or o.id = any (p_parts))
                    order by o.part loop
        continue when v_part.due <= 0 or v_rest <= 0;
        v_one := public.record_payment(v_part.id, least(v_part.due, v_rest), p.method,
          md5(p.id::text || ':' || v_part.part)::uuid, 'Capture vérifiée', null);
        v_rest := v_rest - least(v_part.due, v_rest);
        v_result := coalesce(v_result, v_one);
      end loop;
    else
    v_result := public.record_payment(p.order_id, coalesce(p_amount_fcfa, p.amount_fcfa), p.method, p.id,
                                      'Capture vérifiée', null);
    end if;
    update public.payment_proofs set status = 'validated', payment_id = (v_result ->> 'id')::uuid, part_ids = coalesce(p_parts, part_ids),
      amount_fcfa = coalesce(p_amount_fcfa, p.amount_fcfa), reviewed_by = auth.uid(), reviewed_at = now()
    where id = p_id;
    return v_result;
  end if;
  if v_reason is null then raise exception 'Indiquez le motif du refus.' using errcode = '22023'; end if;
  update public.payment_proofs set status = 'rejected', reject_reason = left(v_reason, 300),
    reviewed_by = auth.uid(), reviewed_at = now()
  where id = p_id;
  perform private.notify(v_order.owner_id, 'payment.proof_rejected',
    jsonb_build_object('numero', case when p.group_wide then coalesce(v_order.group_number, v_order.number) else v_order.number end, 'motif', v_reason),
    jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id));
  return jsonb_build_object('status', 'rejected');
end;
$function$;
revoke all on function public.review_payment_proof(uuid, boolean, integer, text, uuid[]) from public, anon;
grant execute on function public.review_payment_proof(uuid, boolean, integer, text, uuid[]) to authenticated;

CREATE OR REPLACE FUNCTION public.admin_payment_proofs(p_status text DEFAULT NULL::text, p_limit integer DEFAULT 100, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_status is not null and p_status not in ('pending', 'validated', 'rejected') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select jsonb_build_object(
                 'all', count(*), 'pending', count(*) filter (where status = 'pending'),
                 'validated', count(*) filter (where status = 'validated'),
                 'rejected', count(*) filter (where status = 'rejected'))
               from public.payment_proofs),
    'items', (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
      select p.id, p.order_id, case when p.group_wide then coalesce(o.group_number, o.number) else o.number end as number, p.method, p.amount_fcfa, p.image_path, p.status, p.reject_reason,
             p.created_at, p.reviewed_at, private.person_name(p.reviewed_by) as reviewed_by,
             pa.receipt_number, pa.amount_fcfa as validated_fcfa,
             o.owner_id as customer_id, coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer,
             case when p.group_wide then private.order_group_balance(o.group_id) else greatest(o.total_fcfa - private.order_paid(o.id), 0) end as balance_fcfa,
             p.group_wide, case when p.group_wide then (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'number', g.number, 'shop', s.name,
               'due_fcfa', greatest(g.total_fcfa - private.order_paid(g.id), 0), 'awaiting_payment', g.released_at is null,
               'cod_enabled', s.cod_enabled,
               -- Pré-cochée : celles que le client a voulu payer, sinon les parties payées d'abord.
               'intended', case when p.part_ids is not null then g.id = any (p.part_ids) else g.released_at is null end) order by g.part), '[]')
             from public.orders g join public.shops s on s.id = g.shop_id where g.group_id = o.group_id and g.status <> 'cancelled')
             else jsonb_build_array(jsonb_build_object('id', o.id, 'number', o.number, 'shop', (select name from public.shops where id = o.shop_id),
               'due_fcfa', greatest(o.total_fcfa - private.order_paid(o.id), 0), 'awaiting_payment', o.released_at is null, 'intended', true)) end as parts
      from public.payment_proofs p
      join public.orders o on o.id = p.order_id
      left join public.payments pa on pa.id = p.payment_id
      where p_status is null or p.status = p_status
      order by p.created_at desc
      limit least(greatest(coalesce(p_limit, 100), 1), 300) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$function$;

CREATE OR REPLACE FUNCTION public.pending_payment_proofs()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'order_id', p.order_id, 'number', case when p.group_wide then coalesce(o.group_number, o.number) else o.number end, 'method', p.method, 'amount_fcfa', p.amount_fcfa,
      'image_path', p.image_path, 'created_at', p.created_at, 'customer', coalesce(private.person_name(o.owner_id), 'Compte supprimé'),
      'total_fcfa', o.total_fcfa, 'balance_fcfa', case when p.group_wide then private.order_group_balance(o.group_id) else greatest(o.total_fcfa - private.order_paid(o.id), 0) end,
      'group_wide', p.group_wide, 'parts', case when p.group_wide then (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'number', g.number, 'shop', s.name,
               'due_fcfa', greatest(g.total_fcfa - private.order_paid(g.id), 0), 'awaiting_payment', g.released_at is null,
               'cod_enabled', s.cod_enabled,
               -- Pré-cochée : celles que le client a voulu payer, sinon les parties payées d'abord.
               'intended', case when p.part_ids is not null then g.id = any (p.part_ids) else g.released_at is null end) order by g.part), '[]')
             from public.orders g join public.shops s on s.id = g.shop_id where g.group_id = o.group_id and g.status <> 'cancelled')
             else jsonb_build_array(jsonb_build_object('id', o.id, 'number', o.number, 'shop', (select name from public.shops where id = o.shop_id),
               'due_fcfa', greatest(o.total_fcfa - private.order_paid(o.id), 0), 'awaiting_payment', o.released_at is null, 'intended', true)) end)
      order by p.created_at), '[]')
    from public.payment_proofs p join public.orders o on o.id = p.order_id
    where p.status = 'pending');
end;
$function$;

CREATE OR REPLACE FUNCTION private.close_shop(p_shop_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    raise exception 'Il vous reste de l''argent à recevoir : masquez vos articles et faites votre demande de retrait avant de fermer la boutique.' using errcode = '22023';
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
$function$;

CREATE OR REPLACE FUNCTION private.open_payout(p_id uuid)
 RETURNS shop_payouts
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.shop_payouts;
begin
  perform private.require_permission('shops.payouts');
  select * into p from public.shop_payouts where id = p_id for update;
  if not found or p.status <> 'requested' then
    raise exception 'Cette demande est déjà traitée.' using errcode = '22023';
  end if;
  if (select owner_id from public.shops where id = p.shop_id) = auth.uid() then
    raise exception 'Vous ne pouvez pas traiter le retrait de votre propre boutique.' using errcode = '42501';
  end if;
  return p;
end;
$function$;

CREATE OR REPLACE FUNCTION private.watch_payouts()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        jsonb_build_object('route', '/admin/retraits/' || p.id, 'payout_id', p.id));
    end loop;
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_pay_payout(p_id uuid, p_reference text, p_proof_path text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.shop_payouts := private.open_payout(p_id);
  v_reference text := nullif(btrim(coalesce(p_reference, '')), '');
begin
  if v_reference is null or char_length(v_reference) > 60 then
    raise exception 'Indiquez la référence de la transaction.' using errcode = '22023';
  end if;
  if exists (select 1 from public.shop_payouts where status = 'paid' and method = p.method and upper(reference) = upper(v_reference)) then
    raise exception 'Cette référence est déjà utilisée par un autre retrait.' using errcode = '22023';
  end if;
  if p_proof_path is not null and (p_proof_path !~ ('^' || p.shop_id::text || '/[A-Za-z0-9._-]+$')
     or not exists (select 1 from storage.objects o where o.bucket_id = 'shop-payments' and o.name = p_proof_path)) then
    raise exception 'Capture introuvable : envoyez-la de nouveau.' using errcode = '22023';
  end if;
  update public.shop_payouts set status = 'paid', reference = v_reference, proof_path = p_proof_path, decided_at = now(), decided_by = auth.uid()
  where id = p_id;
  perform private.notify((select owner_id from public.shops where id = p.shop_id and owner_id is not null), 'shop.payout_paid',
    jsonb_build_object('montant', private.fcfa(p.amount_fcfa), 'moyen', private.money_method(p.method), 'reference', v_reference),
    jsonb_build_object('route', '/ma-boutique/retraits', 'payout_id', p.id));
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_refuse_payout(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    jsonb_build_object('route', '/ma-boutique/retraits', 'payout_id', p.id));
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_shop_payout(p_amount_fcfa integer, p_method payment_method, p_phone text, p_holder text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      jsonb_build_object('route', '/admin/retraits/' || v_payout.id, 'payout_id', v_payout.id));
  end loop;
  return private.payout_json(v_payout);
end;
$function$;

CREATE OR REPLACE FUNCTION public.submit_shop_settlement(p_amount_fcfa integer, p_method payment_method, p_image_path text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      jsonb_build_object('route', '/admin/retraits', 'shop_id', v_shop));
  end loop;
end;
$function$;

update public.notification_templates set title_tpl = 'Demande de retrait refusée',
  description = 'Vendeur : demande de retrait refusée' where code = 'shop.payout_refused';
update public.notification_templates set description = 'Vendeur : retrait envoyé' where code = 'shop.payout_paid';
update public.notification_templates set title_tpl = 'Retrait à envoyer', description = 'Équipe : demande de retrait' where code = 'team.payout.requested';
update public.notification_templates set title_tpl = 'Retrait en retard', body_tpl = 'Le retrait de {{montant}} pour {{boutique}} a dépassé son délai.',
  description = 'Équipe : retrait en retard' where code = 'team.payout.late';

CREATE OR REPLACE FUNCTION public.admin_list_orders(p_status order_status DEFAULT NULL::order_status, p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_shop_id uuid DEFAULT NULL::uuid, p_late boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_search text := nullif(trim(coalesce(p_search, '')), '');
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(status, n), '{}')
               from (select status, count(*) as n from public.orders where p_shop_id is null or shop_id = p_shop_id group by status) c),
    'late', (select count(*) from public.orders o where private.order_is_late(o) and (p_shop_id is null or o.shop_id = p_shop_id)),
    'items', (select coalesce(jsonb_agg(row_to_json(x)::jsonb order by x.created_at desc), '[]') from (
      select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, o.created_at, o.is_sample_pricing,
             o.released_at is null and o.status <> 'cancelled' as awaiting_payment,
             nullif(trim(concat_ws(' ', p.last_name, p.first_name)), '') as customer_name,
             (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
             exists (select 1 from public.change_requests r where r.order_id = o.id and r.status = 'pending')
               as pending_change,
             o.address ->> 'city' as city, o.handed_by, o.part, o.parts, coalesce(o.group_number, o.number) as group_number,
             (select s.name from public.shops s where s.id = o.shop_id and not s.is_platform) as shop_name, private.order_is_late(o) as late,
             (select coalesce(jsonb_agg(t.path), '[]') from (
                select private.product_thumb(i.product_id) as path from public.order_items i
                where i.order_id = o.id and i.product_id is not null order by i.position limit 3) t
              where t.path is not null) as thumbs,
             (select coalesce(sum(pa.amount_fcfa), 0) from public.payments pa
              where pa.order_id = o.id and pa.voided_at is null) as paid_fcfa,
             coalesce(
               (select pf.method::text from public.payment_proofs pf
                where pf.order_id = o.id and pf.status <> 'rejected' order by pf.created_at desc limit 1),
               (select pa.method::text from public.payments pa
                where pa.order_id = o.id and pa.voided_at is null order by pa.received_at desc limit 1)
             ) as pay_method,
             exists (select 1 from public.payment_proofs pf where pf.order_id = o.id and pf.status = 'pending')
               as proof_pending
      from public.orders o left join public.profiles p on p.id = o.owner_id
      where (p_status is null or o.status = p_status)
        and (p_shop_id is null or o.shop_id = p_shop_id)
        and (not coalesce(p_late, false) or private.order_is_late(o))
        and (v_search is null or o.number ilike '%' || v_search || '%'
             or concat_ws(' ', p.last_name, p.first_name) ilike '%' || v_search || '%'
             or o.contact_phone like '%' || regexp_replace(v_search, '\s', '', 'g') || '%')
      order by o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)
    ) x)
  );
end;
$function$;

-- Parties à payer tout de suite, pour l'écran qui suit la commande.
CREATE OR REPLACE FUNCTION private.order_group_result(p_group_id uuid, p_replayed boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'id', (array_agg(o.id order by o.part))[1], 'number', coalesce(max(o.group_number), max(o.number)),
    'status', (array_agg(o.status order by o.part))[1], 'total_fcfa', sum(o.total_fcfa), 'replayed', p_replayed,
    'discount_fcfa', sum(o.discount_fcfa), 'parts', count(*),
    'orders', jsonb_agg(jsonb_build_object('id', o.id, 'number', o.number, 'total_fcfa', o.total_fcfa, 'pay_first', o.pay_first,
                                             'shop', (select s.name from public.shops s where s.id = o.shop_id)) order by o.part))
  from public.orders o where o.group_id = p_group_id;
$function$;
