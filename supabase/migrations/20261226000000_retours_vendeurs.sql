-- =============================================================================
-- Retours : le vendeur répond, le client peut contester, BurkiBuy tranche (B11, maquettes V4 validées le 25/12/2026 à 22:45).
-- 1. Le vendeur accepte (et dit comment rendre l'article) ou refuse (avec un motif), dans le délai réglé (48 h).
--    Sans réponse, la demande passe à BurkiBuy.
-- 2. Après un refus du vendeur, le client a quelques jours (3, réglables) pour demander l'avis de BurkiBuy.
--    L'argent de la vente reste bloqué pendant ce temps.
-- 3. Retour accepté : l'article revient (transport à la charge du client), puis celui qui a encaissé rend l'argent :
--    le vendeur payé en espèces (B45), sinon BurkiBuy.
-- Les anciennes versions de l'application marchent toujours : les quatre états de return_requests ne changent pas.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Données et réglages
-- -----------------------------------------------------------------------------
alter table public.return_requests
  add column due_at timestamptz,
  add column reminded_at timestamptz,
  add column escalated_at timestamptz,
  add column escalated_why text check (escalated_why in ('no_answer', 'contest', 'problem')),
  add column answered_by text check (answered_by in ('shop', 'team')),
  add column contest_until timestamptz,
  add column disputed boolean not null default false,
  add column refund_by text check (refund_by in ('shop', 'team')),
  add column refund_fcfa integer,
  add column received_at timestamptz,
  add column restocked boolean not null default false,
  add column refund_ref text check (char_length(refund_ref) <= 100),
  add column closed_at timestamptz;
create index return_requests_due_idx on public.return_requests (due_at) where status = 'pending' and escalated_at is null;

-- Ce que chacun écrit pendant un retour, lu par les fonctions ci-dessous seulement.
create table public.return_messages (
  id         uuid primary key default gen_random_uuid(),
  return_id  uuid not null references public.return_requests (id) on delete cascade,
  author     text not null check (author in ('client', 'shop', 'team')),
  body       text not null check (char_length(body) between 1 and 1000),
  photo_path text check (photo_path ~ '^[0-9a-f-]{36}/[A-Za-z0-9._-]+$'),
  created_at timestamptz not null default now()
);
create index return_messages_return_idx on public.return_messages (return_id, created_at);
alter table public.return_messages enable row level security;
revoke all on public.return_messages from anon, authenticated;

insert into private.setting_specs (key, kind, is_public, label) values
  ('returns.seller_hours', 'integer', true, 'Réponse du vendeur à un retour (heures)'),
  ('returns.remind_hours', 'integer', false, 'Rappel au vendeur avant la fin du délai (heures)'),
  ('returns.contest_days', 'integer', true, 'Délai du client pour contester un refus (jours)'),
  ('returns.client_pays', 'boolean', true, 'Transport du retour à la charge du client')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('returns.seller_hours', '48', true),
  ('returns.remind_hours', '12', false),
  ('returns.contest_days', '3', true),
  ('returns.client_pays', 'true', true)
on conflict (key) do nothing;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('shop.return_new', 'account', 'client', 'Retour demandé', 'Commande {{numero}} : {{motif}}. Répondez dans les {{heures}} h, sinon BurkiBuy décide.',
   'Commande {{numero}} : un client demande un retour.', 'Vendeur : nouvelle demande de retour'),
  ('shop.return_reminder', 'account', 'client', 'Répondez au retour', 'Commande {{numero}} : il vous reste {{heures}} h pour répondre à la demande de retour.',
   'Commande {{numero}} : répondez à la demande de retour.', 'Vendeur : rappel avant la fin du délai de réponse'),
  ('shop.return_escalated', 'account', 'client', 'BurkiBuy décide du retour', 'Commande {{numero}} : {{motif}}. BurkiBuy décide et vous prévient.',
   'Commande {{numero}} : BurkiBuy décide du retour.', 'Vendeur : retour passé à BurkiBuy (délai dépassé ou refus contesté)'),
  ('shop.return_decided', 'account', 'client', 'Retour : décision de BurkiBuy', 'Commande {{numero}} : le retour est {{decision}}. {{note}}',
   'Commande {{numero}} : retour {{decision}}.', 'Vendeur : décision de BurkiBuy sur un retour'),
  ('return.received', 'orders', 'client', 'Article rendu', 'Commande {{numero}} : votre article est bien arrivé. {{suite}}',
   'Votre article est bien arrivé.', 'Client : article rendu, reçu par le vendeur'),
  ('return.done', 'orders', 'client', 'Retour terminé', 'Commande {{numero}} : {{suite}}', 'Votre retour est terminé.', 'Client : remboursement ou échange fait'),
  ('team.return_decide', 'orders', 'team', 'Retour à trancher', 'Commande {{numero}}, {{boutique}} : {{motif}}.', '{{boutique}} : {{motif}}.',
   'Équipe : retour à trancher (sans réponse, contesté ou problème)'),
  ('team.return_refund', 'orders', 'team', 'Client à rembourser', 'Commande {{numero}}, {{boutique}} : article rendu, remboursez {{montant}} au client.',
   '{{boutique}} : remboursez {{montant}}.', 'Équipe : article rendu, remboursement à faire')
on conflict (code) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Étape d'un retour
-- -----------------------------------------------------------------------------
create function private.return_reason_label(p text) returns text language sql immutable set search_path = '' as $$
  select case p when 'defective' then 'article défectueux' when 'not_conforming' then 'article non conforme' else 'taille qui ne convient pas' end
$$;
-- shop : le vendeur répond ; team : BurkiBuy tranche ; refused : le client peut contester ; to_receive : l'article revient ;
-- to_refund, to_exchange : article reçu ; rejected : refus définitif ; closed : terminé.
create function private.return_stage(r public.return_requests) returns text language sql stable security definer set search_path = '' as $$
  select case
    when r.status = 'closed' then 'closed'
    when r.status = 'pending' then case when r.escalated_at is not null
      or private.is_platform_shop((select o.shop_id from public.orders o where o.id = r.order_id)) then 'team' else 'shop' end
    when r.status = 'rejected' then case when r.contest_until > now() then 'refused' else 'rejected' end
    when r.disputed then 'team'
    when r.received_at is null then 'to_receive'
    when r.wish = 'refund' then 'to_refund' else 'to_exchange' end
$$;
-- L'argent de la vente reste bloqué tant que la demande peut encore changer.
create function private.return_holds(r public.return_requests) returns boolean language sql stable security definer set search_path = '' as $$
  select r.status = 'pending' or (r.status = 'rejected' and r.contest_until > now())
$$;
-- File de l'équipe : à trancher ; chez les vendeurs ; à terminer par BurkiBuy (remboursements, retours de ses propres ventes).
create function private.return_bucket(r public.return_requests) returns text language sql stable security definer set search_path = '' as $$
  select case s.stage when 'team' then 'to_decide' when 'closed' then 'done' when 'rejected' then 'done'
           when 'to_refund' then case when coalesce(r.refund_by, 'team') = 'team' then 'to_finish' else 'at_shops' end
           when 'shop' then 'at_shops' when 'refused' then 'at_shops'
           else case when private.is_platform_shop((select o.shop_id from public.orders o where o.id = r.order_id)) then 'to_finish' else 'at_shops' end end
  from (select private.return_stage(r) as stage) s
$$;
-- Prix de l'article après sa part de remise ; celui qui a encaissé rembourse.
create function private.return_refund(r public.return_requests, out fcfa integer, out payer text) language sql stable security definer set search_path = '' as $$
  select round(i.total_fcfa::numeric * (o.items_total_fcfa - o.discount_fcfa) / nullif(o.items_total_fcfa, 0))::integer,
         case when not private.is_platform_shop(o.shop_id) and exists (select 1 from public.payments p where p.order_id = o.id and p.voided_at is null and p.collected_by = 'seller')
              then 'shop' else 'team' end
  from public.orders o join public.order_items i on i.order_id = o.id where o.id = r.order_id and i.id = r.order_item_id
$$;

-- Tout ce qu'il faut pour afficher un retour. p_side : client, shop ou team.
create function private.return_json(r public.return_requests, p_side text) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', r.id, 'order_id', r.order_id, 'order_item_id', r.order_item_id, 'order_number', o.number, 'stage', private.return_stage(r), 'status', r.status,
    'reason', r.reason, 'wish', r.wish, 'created_at', r.created_at, 'due_at', case when r.status = 'pending' and r.escalated_at is null then r.due_at end,
    'why', case when private.return_stage(r) = 'team' then r.escalated_why end,
    'contest_until', case when r.status = 'rejected' and r.contest_until > now() then r.contest_until end,
    'decided_at', r.decided_at, 'decided_by', r.answered_by, 'note', r.staff_note, 'received_at', r.received_at, 'closed_at', r.closed_at,
    'refund_fcfa', coalesce(r.refund_fcfa, m.fcfa), 'refund_by', coalesce(r.refund_by, m.payer), 'refund_ref', r.refund_ref,
    'delivered_at', (select max(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status in ('delivered', 'collected')),
    'client_pays', private.setting_on('returns.client_pays'),
    'shop', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'is_platform', private.is_platform_shop(s.id)),
    'item', jsonb_build_object('name', i.product_name, 'quantity', i.quantity, 'total_fcfa', i.total_fcfa, 'thumb', private.product_thumb(i.product_id),
      'options', (select string_agg(concat_ws(', ', case when l.size is not null then 'Taille ' || l.size end, l.color_name, case when l.quantity > 1 then 'quantité ' || l.quantity end), ' ; ' order by l.color_name, l.size)
                  from public.order_item_lines l where l.order_item_id = i.id)),
    'customer', case when p_side <> 'client' then coalesce(nullif(private.person_name(o.owner_id), ''), 'Client') end,
    'customer_id', case when p_side = 'team' then o.owner_id end,
    -- Le numéro du client sert à récupérer l'article (B11) : pas avant l'accord.
    'phone', case when p_side = 'team' or (p_side = 'shop' and r.status = 'accepted') then o.contact_phone end,
    'thread', (select coalesce(jsonb_agg(jsonb_build_object('author', t.author, 'body', t.body, 'photo', t.photo, 'at', t.at) order by t.at), '[]')
               from (select 'client' as author, r.description as body, r.photo_path as photo, r.created_at as at where r.description is not null or r.photo_path is not null
                     union all select x.author, x.body, x.photo_path, x.created_at from public.return_messages x where x.return_id = r.id) t))
  from public.orders o join public.shops s on s.id = coalesce(o.shop_id, '00000000-0000-4000-8000-000000000001')
  join public.order_items i on i.id = r.order_item_id
  cross join lateral private.return_refund(r) m
  where o.id = r.order_id
$$;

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
               coalesce(sum(l.amount_fcfa) filter (where l.amount_fcfa <= 0 and l.available_at <= now()
                 or l.available_at <= now() and not exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r))), 0) as released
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
               case when l.amount_fcfa > 0 and l.available_at > now() then l.available_at end as available_at,
               l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r)) as held_by_return
        from l left join public.orders o on o.id = l.order_id left join public.shop_payouts p on p.id = l.payout_id
        order by l.id desc limit 500) x)));
end;
$function$;

CREATE OR REPLACE FUNCTION public.console_header()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
                         then (select count(*) from public.return_requests r where private.return_bucket(r) in ('to_decide', 'to_finish')) end,
    'reports_open', case when private.has_permission('shops.read')
                         then (select count(*) from public.shop_reports where status = 'open') end,
    'payouts_pending', case when private.has_permission('shops.payouts')
                            then (select count(*) from public.shop_payouts where status = 'requested')
                                 + (select count(*) from public.shop_settlements where status = 'pending') end,
    'brands_pending', case when private.has_permission('catalog.manage')
                           then (select count(*) from public.brands where pending) end,
    'badges_pending', case when private.has_permission('shops.verify')
                           then (select count(*) from public.shop_badge_requests where status = 'pending') end
  );
end;
$function$;

-- -----------------------------------------------------------------------------
-- 3. Demande, réponse, contestation, décision, suite
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_return_request(p_order_item_id uuid, p_reason text, p_wish text, p_description text DEFAULT NULL::text, p_photo_path text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
  v_received timestamptz;
  v_id uuid;
  v_ours boolean;
  u uuid;
begin
  select o.* into v_order from public.orders o join public.order_items i on i.order_id = o.id
  where i.id = p_order_item_id and o.owner_id = auth.uid();
  if not found then raise exception 'Article introuvable.' using errcode = 'P0002'; end if;
  if not coalesce((select value = 'true'::jsonb from public.app_settings where key = 'returns.enabled'), true) then
    raise exception 'La boutique ne prend pas de retour en ce moment. Contactez-la sur WhatsApp.' using errcode = '22023';
  end if;
  if v_order.status not in ('delivered', 'collected', 'closed') then
    raise exception 'Un retour se demande après la réception de la commande.' using errcode = '22023';
  end if;
  select max(e.created_at) into v_received from public.order_events e
  where e.order_id = v_order.id and e.to_status in ('delivered', 'collected');
  if coalesce(v_received, v_order.updated_at) < now() - make_interval(days => private.order_return_days(v_order.id)) then
    raise exception 'Le délai de % jours après la réception est dépassé. Contactez la boutique.',
      private.order_return_days(v_order.id) using errcode = '22023';
  end if;
  if exists (select 1 from public.return_requests where order_item_id = p_order_item_id and status in ('pending', 'accepted')) then
    raise exception 'Une demande est déjà en cours pour cet article.' using errcode = '22023';
  end if;
  if p_photo_path is not null and split_part(p_photo_path, '/', 1) <> v_order.id::text then
    raise exception 'Photo invalide.' using errcode = '22023';
  end if;
  v_ours := private.is_platform_shop(v_order.shop_id);
  -- Boutique de BurkiBuy : l'équipe répond ; boutique d'un vendeur : il a le délai réglé dans la console (B11).
  insert into public.return_requests (order_id, order_item_id, reason, wish, description, photo_path, due_at)
  values (v_order.id, p_order_item_id, p_reason, p_wish, nullif(btrim(p_description), ''), p_photo_path,
          case when not v_ours then now() + make_interval(hours => greatest(private.setting_int('returns.seller_hours', 48), 1)) end)
  returning id into v_id;
  if not v_ours then
    perform private.notify((select owner_id from public.shops where id = v_order.shop_id), 'shop.return_new',
      jsonb_build_object('numero', v_order.number, 'motif', private.return_reason_label(p_reason),
                         'heures', greatest(private.setting_int('returns.seller_hours', 48), 1)),
      jsonb_build_object('route', '/ma-boutique/retours/' || v_id, 'order_id', v_order.id, 'return_id', v_id));
    return v_id;
  end if;
  for u in select private.users_with_permission('orders.manage') loop
    perform private.notify(u, 'team.return_request',
      jsonb_build_object('numero', v_order.number, 'motif', case p_reason when 'defective' then 'article défectueux'
        when 'not_conforming' then 'article non conforme' else 'taille qui ne convient pas' end),
      jsonb_build_object('route', '/admin/retours'));
  end loop;
  return v_id;
end;
$function$;

create function private.return_to_team(p_id uuid, p_why text) returns void language plpgsql security definer set search_path = '' as $$
declare
  v record;
  u uuid;
  v_text text := case p_why when 'no_answer' then 'le vendeur n''a pas répondu' when 'contest' then 'le client conteste le refus' else 'le vendeur signale un problème' end;
begin
  select o.id, o.number, s.name, s.owner_id into v from public.return_requests r join public.orders o on o.id = r.order_id join public.shops s on s.id = o.shop_id where r.id = p_id;
  for u in select private.users_with_permission('orders.manage') loop
    perform private.notify(u, 'team.return_decide', jsonb_build_object('numero', v.number, 'boutique', v.name, 'motif', v_text),
      jsonb_build_object('route', '/admin/retours', 'order_id', v.id, 'return_id', p_id));
  end loop;
  if p_why <> 'problem' then
    perform private.notify(v.owner_id, 'shop.return_escalated', jsonb_build_object('numero', v.number,
      'motif', case p_why when 'no_answer' then 'le délai de réponse est passé' else 'le client n''est pas d''accord avec votre refus' end),
      jsonb_build_object('route', '/ma-boutique/retours/' || p_id, 'order_id', v.id, 'return_id', p_id));
  end if;
end;
$$;

-- Réponse du vendeur.
create function public.answer_return(p_id uuid, p_accept boolean, p_note text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r public.return_requests;
  o public.orders;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_days integer := greatest(private.setting_int('returns.contest_days', 3), 0);
begin
  select x.* into r from public.return_requests x join public.orders y on y.id = x.order_id
  where x.id = p_id and y.shop_id = private.my_shop_id() for update of x;
  if auth.uid() is null or not found then raise exception 'Demande introuvable.' using errcode = 'P0002'; end if;
  if private.return_stage(r) <> 'shop' then
    raise exception 'Cette demande a déjà une réponse, ou BurkiBuy s''en occupe.' using errcode = '22023';
  end if;
  if p_accept is null then raise exception 'Choisissez une réponse.' using errcode = '22023'; end if;
  if v_note is null then
    raise exception '%', case when p_accept then 'Dites au client comment vous rendre l''article.' else 'Indiquez la raison du refus.' end using errcode = '22023';
  end if;
  if char_length(v_note) > 500 then raise exception '500 caractères au plus.' using errcode = '22023'; end if;
  select * into o from public.orders where id = r.order_id;
  insert into public.return_messages (return_id, author, body) values (p_id, 'shop', v_note);
  update public.return_requests set status = case when p_accept then 'accepted' else 'rejected' end, staff_note = v_note, answered_by = 'shop',
    decided_by = auth.uid(), decided_at = now(), contest_until = case when not p_accept and v_days > 0 then now() + make_interval(days => v_days) end,
    refund_fcfa = (private.return_refund(r)).fcfa, refund_by = (private.return_refund(r)).payer
  where id = p_id returning * into r;
  perform private.notify(o.owner_id, 'return.decided', jsonb_build_object('numero', o.number, 'decision', case when p_accept then 'acceptée' else 'refusée' end,
      'note', v_note || case when not p_accept and v_days > 0 then format(' Pas d''accord ? Demandez l''avis de BurkiBuy dans les %s jours.', v_days) else '' end),
    jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id, 'return_id', p_id));
  return private.return_json(r, 'shop');
end;
$$;

-- Le client n'est pas d'accord avec le refus du vendeur.
create function public.contest_return(p_id uuid, p_note text, p_photo_path text default null) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r public.return_requests;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  select x.* into r from public.return_requests x join public.orders y on y.id = x.order_id where x.id = p_id and y.owner_id = auth.uid() for update of x;
  if auth.uid() is null or not found then raise exception 'Demande introuvable.' using errcode = 'P0002'; end if;
  if private.return_stage(r) <> 'refused' then
    raise exception 'Il n''est plus possible de demander l''avis de BurkiBuy pour ce retour.' using errcode = '22023';
  end if;
  if v_note is null or char_length(v_note) > 1000 then
    raise exception 'Expliquez pourquoi vous n''êtes pas d''accord (1 000 caractères au plus).' using errcode = '22023';
  end if;
  if p_photo_path is not null and split_part(p_photo_path, '/', 1) <> r.order_id::text then raise exception 'Photo invalide.' using errcode = '22023'; end if;
  insert into public.return_messages (return_id, author, body, photo_path) values (p_id, 'client', v_note, p_photo_path);
  update public.return_requests set status = 'pending', escalated_at = now(), escalated_why = 'contest', contest_until = null where id = p_id returning * into r;
  perform private.return_to_team(p_id, 'contest');
  return private.return_json(r, 'client');
end;
$$;

-- Décision de BurkiBuy. « closed » : ancien bouton « Clôturer » de l'application.
create or replace function public.decide_return_request(p_id uuid, p_status text, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
declare
  r public.return_requests;
  o public.orders;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_word text := case p_status when 'accepted' then 'accepté' else 'refusé' end;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('accepted', 'rejected', 'closed') then
    raise exception 'Décision inconnue.' using errcode = '22023';
  end if;
  select * into r from public.return_requests where id = p_id for update;
  if not found then raise exception 'Demande introuvable.' using errcode = 'P0002'; end if;
  if r.status = 'closed' then raise exception 'Ce retour est terminé.' using errcode = '22023'; end if;
  if p_status = 'rejected' and v_note is null then
    raise exception 'Indiquez la raison du refus.' using errcode = '22023';
  end if;
  select * into o from public.orders where id = r.order_id;
  if p_status = 'closed' then
    update public.return_requests set status = 'closed', disputed = false, closed_at = now(), staff_note = coalesce(v_note, staff_note), decided_by = auth.uid(), decided_at = now() where id = p_id;
    return;
  end if;
  if v_note is not null then
    insert into public.return_messages (return_id, author, body) values (p_id, 'team', left(v_note, 1000));
  end if;
  update public.return_requests set status = p_status, staff_note = left(v_note, 500), answered_by = 'team', decided_by = auth.uid(), decided_at = now(),
    contest_until = null, disputed = false, refund_fcfa = (private.return_refund(r)).fcfa, refund_by = (private.return_refund(r)).payer,
    escalated_at = coalesce(escalated_at, now()) where id = p_id;
  perform private.notify(o.owner_id, 'return.decided',
    jsonb_build_object('numero', o.number, 'decision', case p_status when 'accepted' then 'acceptée' else 'refusée' end, 'note', coalesce(v_note, '')),
    jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id, 'return_id', p_id));
  if not private.is_platform_shop(o.shop_id) then
    perform private.notify((select owner_id from public.shops where id = o.shop_id), 'shop.return_decided',
      jsonb_build_object('numero', o.number, 'decision', v_word, 'note', coalesce(v_note, '')),
      jsonb_build_object('route', '/ma-boutique/retours/' || p_id, 'order_id', o.id, 'return_id', p_id));
  end if;
end;
$$;

-- Suite d'un retour accepté, par le vendeur ou l'équipe : received (p_restock : l'article retourne en stock), refunded (p_note :
-- référence), exchanged, problem (p_note obligatoire ; le vendeur demande à BurkiBuy de trancher).
create function public.return_step(p_id uuid, p_step text, p_note text default null, p_restock boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r public.return_requests;
  o public.orders;
  i public.order_items;
  v_team boolean := private.has_permission('orders.manage');
  v_shop boolean;
  v_stage text;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_money text;
  u uuid;
begin
  select * into r from public.return_requests where id = p_id for update;
  select * into o from public.orders where id = r.order_id;
  v_shop := o.shop_id is not null and o.shop_id = private.my_shop_id();
  if auth.uid() is null or o.id is null or not (v_team or v_shop) then raise exception 'Demande introuvable.' using errcode = 'P0002'; end if;
  v_stage := private.return_stage(r);
  v_money := private.fcfa(coalesce(r.refund_fcfa, 0));
  if p_step = 'received' and v_stage = 'to_receive' then
    if p_restock then
      select * into i from public.order_items where id = r.order_item_id;
      perform private.stock_apply(i.product_id, 'adjustment', i.quantity, 0, 'Retour de la commande ' || o.number, o.id);
    end if;
    update public.return_requests set received_at = now(), restocked = coalesce(p_restock, false) where id = p_id returning * into r;
    perform private.notify(o.owner_id, 'return.received', jsonb_build_object('numero', o.number, 'suite',
        case when r.wish = 'exchange' then 'L''échange arrive.' when r.refund_by = 'shop' then 'Le vendeur vous rend ' || v_money || '.' else 'BurkiBuy vous rembourse ' || v_money || '.' end),
      jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id, 'return_id', p_id));
    if r.wish = 'refund' and r.refund_by = 'shop' then
      perform private.notify((select owner_id from public.shops where id = o.shop_id), 'shop.return_cash', jsonb_build_object('numero', o.number, 'montant', v_money),
        jsonb_build_object('route', '/ma-boutique/retours/' || p_id, 'order_id', o.id, 'return_id', p_id));
    elsif r.wish = 'refund' and not private.is_platform_shop(o.shop_id) then
      for u in select private.users_with_permission('orders.manage') loop
        perform private.notify(u, 'team.return_refund', jsonb_build_object('numero', o.number, 'montant', v_money, 'boutique', (select name from public.shops where id = o.shop_id)),
          jsonb_build_object('route', '/admin/retours', 'order_id', o.id, 'return_id', p_id));
      end loop;
    end if;
  elsif (p_step = 'refunded' and v_stage = 'to_refund' and (v_team or r.refund_by = 'shop')) or (p_step = 'exchanged' and v_stage = 'to_exchange') then
    update public.return_requests set status = 'closed', closed_at = now(), refund_ref = case when p_step = 'refunded' then left(v_note, 100) end where id = p_id returning * into r;
    perform private.notify(o.owner_id, 'return.done', jsonb_build_object('numero', o.number, 'suite',
        case when p_step = 'exchanged' then 'l''échange est fait.' else 'vous êtes remboursé de ' || v_money || '.' end),
      jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id, 'return_id', p_id));
  elsif p_step = 'problem' and v_shop and v_stage in ('to_receive', 'to_refund', 'to_exchange') then
    if v_note is null or char_length(v_note) > 1000 then raise exception 'Décrivez le problème (1 000 caractères au plus).' using errcode = '22023'; end if;
    insert into public.return_messages (return_id, author, body) values (p_id, 'shop', v_note);
    update public.return_requests set disputed = true, escalated_at = now(), escalated_why = 'problem' where id = p_id returning * into r;
    perform private.return_to_team(p_id, 'problem');
  else
    raise exception 'Cette étape n''est pas possible maintenant. Actualisez la page.' using errcode = '22023';
  end if;
  return private.return_json(r, case when v_shop then 'shop' else 'team' end);
end;
$$;

-- Le vendeur payé en espèces est prévenu de la somme à rendre quand l'article est revenu, et non plus dès l'accord.
create or replace function private.return_to_ledger() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.refund_counted is distinct from old.refund_counted then
    perform private.sync_order_ledger(new.order_id, 'return');
  end if;
  return null;
end;
$$;
-- Un retour accepté puis refusé après un problème rend les points de fidélité retirés.
create function private.loyalty_return_undone() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_points integer;
begin
  if old.status = 'accepted' and new.status = 'rejected' and new.wish = 'refund' then
    select -sum(points) into v_points from public.loyalty_ledger where order_id = new.order_id and kind = 'removed';
    if v_points > 0 then
      insert into public.loyalty_ledger (user_id, kind, points, order_id, label)
      select o.owner_id, 'removed', v_points, o.id, 'Points rendus : retour refusé, commande ' || o.number from public.orders o where o.id = new.order_id and o.owner_id is not null;
    end if;
  end if;
  return null;
end;
$$;
create trigger return_requests_loyalty_undone after update of status on public.return_requests for each row execute function private.loyalty_return_undone();

-- -----------------------------------------------------------------------------
-- 4. Listes
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_open_returns()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
            'id', r.id, 'order_id', r.order_id, 'order_item_id', r.order_item_id, 'reason', r.reason, 'wish', r.wish,
            'description', r.description, 'photo_path', r.photo_path, 'status', r.status, 'staff_note', r.staff_note,
            'created_at', r.created_at, 'decided_at', r.decided_at,
            'orders', jsonb_build_object('number', o.number),
            'customer_id', o.owner_id,
            'customer_name', coalesce(private.person_name(o.owner_id), 'Compte supprimé'))
          order by r.created_at), '[]')
          from public.return_requests r join public.orders o on o.id = r.order_id
          where private.return_bucket(r) in ('to_decide', 'to_finish'));
end;
$function$;

create function public.my_shop_returns(p_filter text default 'to_answer', p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_shop uuid := private.my_shop_id();
begin
  if auth.uid() is null or v_shop is null then raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002'; end if;
  return (with x as (select r, case private.return_stage(r) when 'shop' then 'to_answer' when 'closed' then 'done' when 'rejected' then 'done' else 'open' end as tab
                     from public.return_requests r join public.orders o on o.id = r.order_id where o.shop_id = v_shop)
    select jsonb_build_object('seller_hours', greatest(private.setting_int('returns.seller_hours', 48), 1),
      'counts', jsonb_build_object('to_answer', count(*) filter (where tab = 'to_answer'), 'open', count(*) filter (where tab = 'open'), 'done', count(*) filter (where tab = 'done')),
      'items', (select coalesce(jsonb_agg(private.return_json(y.r, 'shop') order by y.k, y.at), '[]') from (
        select z.r, case when z.tab = 'done' then -extract(epoch from (z.r).created_at) else 0 end as k, (z.r).created_at as at from x z
        where p_filter = 'all' or z.tab = p_filter order by 2, 3 limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) y))
    from x);
end;
$$;
create function public.my_shop_return(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v jsonb;
begin
  select private.return_json(r, 'shop') into v from public.return_requests r join public.orders o on o.id = r.order_id where r.id = p_id and o.shop_id = private.my_shop_id();
  if auth.uid() is null or v is null then raise exception 'Demande introuvable.' using errcode = 'P0002'; end if;
  return v;
end;
$$;
create function public.my_returns(p_order_id uuid default null) returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.return_json(r, 'client') order by r.created_at desc), '[]')
  from public.return_requests r join public.orders o on o.id = r.order_id
  where auth.uid() is not null and o.owner_id = auth.uid() and (p_order_id is null or o.id = p_order_id)
$$;
create function public.admin_returns(p_filter text default 'to_decide', p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.has_permission('orders.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  return (with x as (select r, private.return_bucket(r) as tab from public.return_requests r)
    select jsonb_build_object('seller_hours', greatest(private.setting_int('returns.seller_hours', 48), 1),
      'counts', jsonb_build_object('to_decide', count(*) filter (where tab = 'to_decide'), 'at_shops', count(*) filter (where tab = 'at_shops'),
                                   'to_finish', count(*) filter (where tab = 'to_finish'), 'done', count(*) filter (where tab = 'done')),
      'items', (select coalesce(jsonb_agg(private.return_json(y.r, 'team') order by y.k, y.at), '[]') from (
        select z.r, case when z.tab = 'done' then -extract(epoch from (z.r).created_at) else 0 end as k, coalesce((z.r).escalated_at, (z.r).created_at) as at from x z
        where p_filter = 'all' or z.tab = p_filter order by 2, 3 limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) y))
    from x);
end;
$$;

-- -----------------------------------------------------------------------------
-- 5. Délais, photos, droits
-- -----------------------------------------------------------------------------
create function private.watch_returns() returns integer language plpgsql security definer set search_path = '' as $$
declare
  r public.return_requests;
  v_n integer := 0;
  v_left integer;
begin
  for r in select x.* from public.return_requests x where x.status = 'pending' and x.escalated_at is null and x.due_at is not null
             and (x.due_at <= now() or x.reminded_at is null and x.due_at <= now() + make_interval(hours => greatest(private.setting_int('returns.remind_hours', 12), 0)))
           order by x.due_at for update skip locked loop
    if r.due_at <= now() then
      update public.return_requests set escalated_at = now(), escalated_why = 'no_answer' where id = r.id;
      perform private.return_to_team(r.id, 'no_answer');
    else
      v_left := greatest(ceil(extract(epoch from r.due_at - now()) / 3600)::integer, 1);
      update public.return_requests set reminded_at = now() where id = r.id;
      perform private.notify(s.owner_id, 'shop.return_reminder', jsonb_build_object('numero', o.number, 'heures', v_left),
        jsonb_build_object('route', '/ma-boutique/retours/' || r.id, 'order_id', o.id, 'return_id', r.id))
      from public.orders o join public.shops s on s.id = o.shop_id where o.id = r.order_id;
    end if;
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$$;
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('burkibuy-retours', '*/10 * * * *', 'select private.watch_returns()');
  end if;
exception when others then
  raise warning 'Suivi des retours non programmé : %', sqlerrm;
end;
$$;

-- Demandes en cours avant ce lot : le délai du vendeur part maintenant.
update public.return_requests r set due_at = now() + interval '48 hours' from public.orders o
where o.id = r.order_id and r.status = 'pending' and not private.is_platform_shop(o.shop_id);

CREATE OR REPLACE FUNCTION private.return_owner_erased()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.created_by is null and old.created_by is not null and new.photo_path is not null then
    insert into private.pending_file_erasure (bucket, path) values ('return-photos', new.photo_path) on conflict do nothing;
    new.photo_path := null;
    new.description := null;
  end if;
  if new.created_by is null and old.created_by is not null then
    insert into private.pending_file_erasure (bucket, path)
    select 'return-photos', photo_path from public.return_messages where return_id = new.id and photo_path is not null on conflict do nothing;
    delete from public.return_messages where return_id = new.id and author = 'client';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.pending_file_erasures(p_limit integer DEFAULT 500)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 500), 1), 1000);
begin
  insert into private.pending_file_erasure (bucket, path)
  select 'payment-proofs', image_path from public.payment_proofs
  where image_path is not null and status <> 'pending' and reviewed_at < now() - interval '12 months'
  union all
  select 'return-photos', photo_path from public.return_requests
  where photo_path is not null and status in ('rejected', 'closed') and decided_at < now() - interval '12 months'
  union all
  select 'return-photos', m.photo_path from public.return_messages m join public.return_requests r on r.id = m.return_id
  where m.photo_path is not null and r.status in ('rejected', 'closed') and coalesce(r.closed_at, r.decided_at) < now() - interval '12 months'
  on conflict do nothing;
  update public.payment_proofs set image_path = null
  where image_path is not null and status <> 'pending' and reviewed_at < now() - interval '12 months';
  update public.return_requests set photo_path = null
  where photo_path is not null and status in ('rejected', 'closed') and decided_at < now() - interval '12 months';
  update public.return_messages m set photo_path = null from public.return_requests r
  where r.id = m.return_id and m.photo_path is not null and r.status in ('rejected', 'closed')
    and coalesce(r.closed_at, r.decided_at) < now() - interval '12 months';
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'bucket', bucket, 'path', path) order by id), '[]')
          from (select * from private.pending_file_erasure order by id limit v_limit) f);
end;
$function$;

-- Le vendeur voit les photos des retours de ses commandes.
create function private.return_photo_for_shop(p_folder text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.orders o join public.return_requests r on r.order_id = o.id
                 where o.id::text = p_folder and o.shop_id in (select private.my_shop_ids()))
$$;
revoke all on function private.return_photo_for_shop(text) from public, anon, authenticated;
grant execute on function private.return_photo_for_shop(text) to authenticated;
create policy "return-photos: lecture vendeur" on storage.objects for select to authenticated
  using (bucket_id = 'return-photos' and (select private.return_photo_for_shop((storage.foldername(name))[1])));

-- -----------------------------------------------------------------------------
-- 6. Accueil de l'application (maquette APP-Accueil) : commande en cours et articles déjà achetés
-- -----------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values ('app.home_sections', 'string_list', true, 'Sections de l''accueil de l''application')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('app.home_sections', '["order", "shortcuts", "banners", "flash", "categories", "again", "shops", "brands", "guarantees", "reco"]', true)
on conflict (key) do nothing;

create function public.app_home() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'order', (select jsonb_build_object('id', o.id, 'status', o.status, 'fulfillment', o.fulfillment, 'estimated_at', case when o.fulfillment = 'delivery' then
                         coalesce((select min(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status = 'approved'), o.created_at)
                         + make_interval(hours => private.delivery_lead_hours(o.address ->> 'city', o.shop_id)) end,
                       'shop', s.name, 'thumb', (select private.product_thumb(i.product_id) from public.order_items i where i.order_id = o.id order by i.position limit 1))
              from public.orders o left join public.shops s on s.id = o.shop_id
              where o.owner_id = auth.uid() and o.status not in ('delivered', 'collected', 'closed', 'cancelled', 'returned')
              order by (o.status in ('out_for_delivery', 'ready_for_pickup')) desc, o.created_at desc limit 1),
    'again', (select coalesce(jsonb_agg(x.product_id order by x.at desc), '[]') from (
                select i.product_id, max(o.created_at) as at from public.orders o join public.order_items i on i.order_id = o.id
                where o.owner_id = auth.uid() and o.status in ('delivered', 'collected', 'closed') and i.product_id is not null and private.product_is_public(i.product_id)
                group by i.product_id order by at desc limit 12) x))
$$;
revoke all on function public.app_home() from public, anon;
grant execute on function public.app_home() to authenticated;

revoke all on function private.return_reason_label(text), private.return_stage(public.return_requests), private.return_holds(public.return_requests),
  private.return_bucket(public.return_requests), private.return_refund(public.return_requests), private.return_json(public.return_requests, text),
  private.return_to_team(uuid, text), private.watch_returns(), private.loyalty_return_undone(), private.return_to_ledger() from public, anon, authenticated;
revoke all on function public.answer_return(uuid, boolean, text), public.contest_return(uuid, text, text), public.return_step(uuid, text, text, boolean),
  public.my_shop_returns(text, integer, integer), public.my_shop_return(uuid), public.my_returns(uuid), public.admin_returns(text, integer, integer) from public, anon;
grant execute on function public.answer_return(uuid, boolean, text), public.contest_return(uuid, text, text), public.return_step(uuid, text, text, boolean),
  public.my_shop_returns(text, integer, integer), public.my_shop_return(uuid), public.my_returns(uuid), public.admin_returns(text, integer, integer) to authenticated;
