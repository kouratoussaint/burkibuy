-- FI (17/12/2026) : programme de fidélité. Proposition validée (PROPOSITION_MAILS_FIDELITE_2026-12-17.md) avec les
-- réponses D89 et D90 ; maquettes FI-W-Reglages, FI-W-Client, FI-M-Points, FI-M-Validation validées (« parfait je valide »).
-- Gagner : X points par tranche de Y FCFA d'articles payés (hors livraison, après remises et points) et/ou N points par
-- commande terminée, bonus toutes les K commandes (0 = sans bonus). Une commande compte quand elle est « Livrée » ou
-- « Retirée » (ou « Clôturée ») et entièrement payée ; les commandes passées avant l'ouverture ne comptent pas.
-- Utiliser : valeur fixe (1 point = Z FCFA, jusqu'à P % du prix d'une unité d'un article, minimum M points) ou paliers ;
-- une récompense par commande, sur un article, jamais la livraison ; non cumulable avec un code promo (réglable) ;
-- réservée aux comptes (pas aux sessions invitées). Points rendus si la commande est annulée.
-- Les points sont un journal (loyalty_ledger) : le solde est la somme ; aucune modification directe.

-- -----------------------------------------------------------------------------
-- 1. Réglages
-- -----------------------------------------------------------------------------
insert into public.app_settings (key, value, is_public) values
  ('loyalty.config', '{
     "enabled": true,
     "amount_on": true, "amount_points": 1, "amount_per": 1000, "amount_min": 0,
     "orders_on": true, "order_points": 5, "bonus_points": 0, "bonus_every": 5,
     "mode": "value", "point_value": 10, "max_pct": 100, "min_points": 50,
     "tiers": [{"points": 100, "pct": 10, "cap": null}, {"points": 250, "pct": 25, "cap": null},
               {"points": 500, "pct": 50, "cap": null}, {"points": 1000, "pct": 100, "cap": null}],
     "expiry_months": 12, "notice_days": 30, "with_promo": false}', true),
  ('loyalty.opened_at', to_jsonb(now()), false)
on conflict (key) do nothing;

insert into private.setting_specs (key, kind, is_public, label) values
  ('loyalty.config', 'json', true, 'Fidélité')
on conflict (key) do nothing;

-- Contrôle de chaque enregistrement des réglages de fidélité (console Web, Android ou autre chemin).
create or replace function private.loyalty_check_config()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  c jsonb := new.value;
  k text;
  t jsonb;
  n integer := 0;
  prev integer := 0;
begin
  if new.key <> 'loyalty.config' then
    return new;
  end if;
  if jsonb_typeof(c) <> 'object' then
    raise exception 'Fidélité : réglages invalides.' using errcode = '22023';
  end if;
  foreach k in array array['enabled', 'amount_on', 'orders_on', 'with_promo'] loop
    if jsonb_typeof(c -> k) <> 'boolean' then
      raise exception 'Fidélité : « % » doit être oui ou non.', k using errcode = '22023';
    end if;
  end loop;
  foreach k in array array['amount_points', 'amount_per', 'amount_min', 'order_points', 'bonus_points', 'bonus_every',
                           'point_value', 'max_pct', 'min_points', 'expiry_months', 'notice_days'] loop
    if jsonb_typeof(c -> k) <> 'number' or (c ->> k)::numeric < 0 or (c ->> k)::numeric > 10000000
       or (c ->> k)::numeric <> trunc((c ->> k)::numeric) then
      raise exception 'Fidélité : « % » doit être un nombre entier positif.', k using errcode = '22023';
    end if;
  end loop;
  if (c ->> 'amount_per')::integer < 1 or (c ->> 'point_value')::integer < 1 or (c ->> 'bonus_every')::integer < 1 then
    raise exception 'Fidélité : la tranche, la valeur du point et le rythme du bonus valent au moins 1.' using errcode = '22023';
  end if;
  if (c ->> 'max_pct')::integer not between 1 and 100 then
    raise exception 'Fidélité : la réduction sur un article va de 1 à 100 %%.' using errcode = '22023';
  end if;
  if (c ->> 'expiry_months')::integer > 120 or (c ->> 'notice_days')::integer > 365 then
    raise exception 'Fidélité : expiration (120 mois au plus) ou délai de prévenance (365 jours au plus) trop long.'
      using errcode = '22023';
  end if;
  if c ->> 'mode' not in ('value', 'tiers') then
    raise exception 'Fidélité : système « valeur fixe » ou « paliers ».' using errcode = '22023';
  end if;
  if jsonb_typeof(c -> 'tiers') <> 'array' or jsonb_array_length(c -> 'tiers') > 5 then
    raise exception 'Fidélité : 5 paliers au plus.' using errcode = '22023';
  end if;
  for t in select x from jsonb_array_elements(c -> 'tiers') x loop
    n := n + 1;
    if jsonb_typeof(t -> 'points') <> 'number' or (t ->> 'points')::numeric < 1
       or jsonb_typeof(t -> 'pct') <> 'number' or (t ->> 'pct')::numeric not between 1 and 100
       or (t -> 'cap' is not null and jsonb_typeof(t -> 'cap') not in ('null', 'number'))
       or (jsonb_typeof(t -> 'cap') = 'number' and (t ->> 'cap')::numeric < 1) then
      raise exception 'Fidélité : palier % invalide (points ≥ 1, réduction de 1 à 100 %%, plafond facultatif).', n
        using errcode = '22023';
    end if;
    if (t ->> 'points')::integer <= prev then
      raise exception 'Fidélité : les paliers vont du plus petit au plus grand nombre de points.' using errcode = '22023';
    end if;
    prev := (t ->> 'points')::integer;
  end loop;
  if c ->> 'mode' = 'tiers' and n = 0 then
    raise exception 'Fidélité : ajoutez au moins un palier.' using errcode = '22023';
  end if;
  new.value := jsonb_build_object(
    'enabled', c -> 'enabled', 'amount_on', c -> 'amount_on', 'amount_points', c -> 'amount_points',
    'amount_per', c -> 'amount_per', 'amount_min', c -> 'amount_min', 'orders_on', c -> 'orders_on',
    'order_points', c -> 'order_points', 'bonus_points', c -> 'bonus_points', 'bonus_every', c -> 'bonus_every',
    'mode', c -> 'mode', 'point_value', c -> 'point_value', 'max_pct', c -> 'max_pct', 'min_points', c -> 'min_points',
    'tiers', c -> 'tiers', 'expiry_months', c -> 'expiry_months', 'notice_days', c -> 'notice_days',
    'with_promo', c -> 'with_promo');
  return new;
end;
$$;
create trigger app_settings_loyalty_check before insert or update on public.app_settings
  for each row when (new.key = 'loyalty.config') execute function private.loyalty_check_config();

create or replace function private.loyalty_cfg()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select value from public.app_settings where key = 'loyalty.config'), '{"enabled": false}');
$$;
revoke all on function private.loyalty_cfg() from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 2. Journal des points
-- -----------------------------------------------------------------------------
create table public.loyalty_ledger (
  id              bigint generated always as identity primary key,
  user_id         uuid not null references auth.users (id) on delete cascade,
  kind            text not null check (kind in ('earned', 'used', 'refunded', 'expired', 'removed', 'adjusted')),
  points          integer not null check (points <> 0),
  order_id        uuid references public.orders (id) on delete set null,
  label           text not null check (char_length(label) <= 200),
  reason          text check (char_length(reason) <= 200),
  created_by      uuid references auth.users (id) on delete set null,
  expires_at      timestamptz,
  expired_at      timestamptz,
  notice_sent_at  timestamptz,
  remaining       integer check (remaining >= 0),
  created_at      timestamptz not null default clock_timestamp()
);
comment on column public.loyalty_ledger.remaining is 'Crédit : points encore disponibles (les débits sont pris sur les plus anciens).';
comment on table public.loyalty_ledger is 'Points de fidélité (FI) : un mouvement par ligne, solde = somme. Écrit seulement par le serveur.';
create index loyalty_ledger_user_idx on public.loyalty_ledger (user_id, created_at);
create unique index loyalty_ledger_earned_once on public.loyalty_ledger (order_id) where kind = 'earned';
create unique index loyalty_ledger_used_once on public.loyalty_ledger (order_id) where kind = 'used';
create unique index loyalty_ledger_refunded_once on public.loyalty_ledger (order_id) where kind = 'refunded';
create index loyalty_ledger_expiry_idx on public.loyalty_ledger (expires_at) where expires_at is not null and expired_at is null;
alter table public.loyalty_ledger enable row level security;
create policy "points : les siens, ou l'équipe Clients" on public.loyalty_ledger for select to authenticated
  using (user_id = auth.uid() or private.has_permission('customers.read'));
revoke insert, update, delete on public.loyalty_ledger from authenticated, anon;
create trigger loyalty_ledger_audit after insert on public.loyalty_ledger
  for each row when (new.kind = 'adjusted') execute function private.audit_row();

alter table public.orders
  add column loyalty_points_used integer not null default 0 check (loyalty_points_used >= 0),
  add column loyalty_discount_fcfa integer not null default 0 check (loyalty_discount_fcfa >= 0);
comment on column public.orders.loyalty_discount_fcfa is 'Part de discount_fcfa venant des points de fidélité (FI).';

create or replace function private.loyalty_balance(p_user uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(points), 0)::integer from public.loyalty_ledger where user_id = p_user;
$$;
revoke all on function private.loyalty_balance(uuid) from public, anon, authenticated;

-- Chaque crédit garde son reste ; un débit (utilisé, retiré, ajustement négatif) est pris sur les plus anciens crédits
-- encore valables ; un crédit reçu pendant un solde négatif comble d'abord le manque. Une expiration ne touche que
-- son propre crédit. Ainsi la somme des restes vaut toujours le solde positif.
create or replace function private.loyalty_ledger_before()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_left integer;
  r record;
begin
  perform pg_advisory_xact_lock(hashtext('loyalty:' || new.user_id));
  if new.kind = 'expired' then
    new.remaining := null;
  elsif new.points > 0 then
    new.remaining := greatest(0, new.points - greatest(0, -private.loyalty_balance(new.user_id)));
  else
    new.remaining := null;
    v_left := -new.points;
    for r in select id, remaining from public.loyalty_ledger
             where user_id = new.user_id and remaining > 0 and expired_at is null
             order by created_at, id for update loop
      exit when v_left <= 0;
      update public.loyalty_ledger set remaining = remaining - least(r.remaining, v_left) where id = r.id;
      v_left := v_left - least(r.remaining, v_left);
    end loop;
  end if;
  return new;
end;
$$;
revoke all on function private.loyalty_ledger_before() from public, anon, authenticated;
create trigger loyalty_ledger_before before insert on public.loyalty_ledger
  for each row execute function private.loyalty_ledger_before();

create or replace function private.loyalty_lots(p_user uuid)
returns table (id bigint, points integer, remaining integer, expires_at timestamptz, expired_at timestamptz,
               notice_sent_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select l.id, l.points, coalesce(l.remaining, 0), l.expires_at, l.expired_at, l.notice_sent_at
  from public.loyalty_ledger l where l.user_id = p_user and l.points > 0;
$$;
revoke all on function private.loyalty_lots(uuid) from public, anon, authenticated;

-- Fait expirer les crédits arrivés à échéance (leur reste seulement).
create or replace function private.loyalty_expire(p_user uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  v_total integer := 0;
begin
  perform pg_advisory_xact_lock(hashtext('loyalty:' || p_user));
  for r in select l.id, coalesce(l.remaining, 0) as remaining from public.loyalty_ledger l
           where l.user_id = p_user and l.points > 0 and l.expires_at is not null and l.expires_at <= now()
             and l.expired_at is null order by l.id for update loop
    update public.loyalty_ledger set expired_at = now(), remaining = 0 where id = r.id;
    if r.remaining > 0 then
      insert into public.loyalty_ledger (user_id, kind, points, label)
      values (p_user, 'expired', -r.remaining, 'Points expirés');
      v_total := v_total + r.remaining;
    end if;
  end loop;
  return v_total;
end;
$$;
revoke all on function private.loyalty_expire(uuid) from public, anon, authenticated;

-- Points d'une commande : montant (articles payés après remises et points) + commande + bonus de la N-ième.
create or replace function private.loyalty_points_for(p_base integer, p_nth integer, p_cfg jsonb default null)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  c jsonb := coalesce(p_cfg, private.loyalty_cfg());
  v_amount integer := 0;
  v_order integer := 0;
  v_bonus integer := 0;
begin
  if coalesce((c ->> 'amount_on')::boolean, false) and p_base >= coalesce((c ->> 'amount_min')::integer, 0) then
    v_amount := (p_base / greatest((c ->> 'amount_per')::integer, 1)) * (c ->> 'amount_points')::integer;
  end if;
  if coalesce((c ->> 'orders_on')::boolean, false) then
    v_order := (c ->> 'order_points')::integer;
    if (c ->> 'bonus_points')::integer > 0 and p_nth > 0 and p_nth % greatest((c ->> 'bonus_every')::integer, 1) = 0 then
      v_bonus := (c ->> 'bonus_points')::integer;
    end if;
  end if;
  return jsonb_build_object('amount', v_amount, 'order', v_order, 'bonus', v_bonus, 'total', v_amount + v_order + v_bonus);
end;
$$;
revoke all on function private.loyalty_points_for(integer, integer, jsonb) from public, anon;

-- Commande qui pourra rapporter des points : programme actif, passée après l'ouverture, avec un client.
create or replace function private.loyalty_order_counts(o public.orders)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((private.loyalty_cfg() ->> 'enabled')::boolean, false) and o.owner_id is not null
     and o.created_at >= coalesce((select (value #>> '{}')::timestamptz from public.app_settings where key = 'loyalty.opened_at'),
                                  '-infinity'::timestamptz);
$$;
revoke all on function private.loyalty_order_counts(public.orders) from public, anon, authenticated;

-- Points qu'une commande rapporterait si elle se terminait maintenant (affichage « en attente »).
create or replace function private.loyalty_estimate(p_order_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select (private.loyalty_points_for(o.items_total_fcfa - o.discount_fcfa,
            (select count(*)::integer from public.loyalty_ledger l where l.user_id = o.owner_id and l.kind = 'earned') + 1)
          ->> 'total')::integer
  from public.orders o where o.id = p_order_id;
$$;
revoke all on function private.loyalty_estimate(uuid) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 3. Gagner, rendre, retirer (déclencheurs en fin de transaction : état final de la commande)
-- -----------------------------------------------------------------------------
create or replace function private.loyalty_try_credit(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_cfg jsonb := private.loyalty_cfg();
  v_calc jsonb;
  v_points integer;
  v_months integer := coalesce((v_cfg ->> 'expiry_months')::integer, 0);
begin
  select * into o from public.orders where id = p_order_id;
  if not found or o.status not in ('delivered', 'collected', 'closed') or not private.loyalty_order_counts(o)
     or private.order_paid(o.id) < o.total_fcfa
     or exists (select 1 from public.loyalty_ledger where order_id = o.id and kind = 'earned') then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtext('loyalty:' || o.owner_id));
  v_calc := private.loyalty_points_for(o.items_total_fcfa - o.discount_fcfa,
    (select count(*)::integer from public.loyalty_ledger where user_id = o.owner_id and kind = 'earned') + 1, v_cfg);
  v_points := (v_calc ->> 'total')::integer;
  if v_points <= 0 then
    return;
  end if;
  insert into public.loyalty_ledger (user_id, kind, points, order_id, label, expires_at)
  values (o.owner_id, 'earned', v_points, o.id, 'Commande ' || o.number || ' terminée',
          case when v_months > 0 then now() + make_interval(months => v_months) end)
  on conflict do nothing;
  if found then
    perform private.notify(o.owner_id, 'loyalty.earned',
      jsonb_build_object('numero', o.number, 'points', v_points, 'solde', private.loyalty_balance(o.owner_id)),
      jsonb_build_object('route', '/profil/points'));
  end if;
end;
$$;
revoke all on function private.loyalty_try_credit(uuid) from public, anon, authenticated;

create or replace function private.loyalty_on_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_used integer;
  v_earned integer;
begin
  select * into o from public.orders where id = new.id;
  if not found then
    return null;
  end if;
  if o.status = 'cancelled' then
    -- Points utilisés rendus (une seule fois).
    v_used := (select -points from public.loyalty_ledger where order_id = o.id and kind = 'used');
    if v_used > 0 then
      insert into public.loyalty_ledger (user_id, kind, points, order_id, label, expires_at)
      values (o.owner_id, 'refunded', v_used, o.id, 'Points rendus : commande ' || o.number || ' annulée',
              case when (private.loyalty_cfg() ->> 'expiry_months')::integer > 0
                   then now() + make_interval(months => (private.loyalty_cfg() ->> 'expiry_months')::integer) end)
      on conflict do nothing;
    end if;
  elsif o.status = 'returned' then
    -- Commande retournée : les points qu'elle a rapportés sont retirés (ce qui reste après d'éventuels retraits partiels).
    v_earned := coalesce((select sum(points) from public.loyalty_ledger where order_id = o.id and kind in ('earned', 'removed')), 0);
    if v_earned > 0 then
      insert into public.loyalty_ledger (user_id, kind, points, order_id, label)
      values (o.owner_id, 'removed', -v_earned, o.id, 'Points retirés : commande ' || o.number || ' retournée');
    end if;
  else
    perform private.loyalty_try_credit(o.id);
  end if;
  return null;
end;
$$;
revoke all on function private.loyalty_on_order() from public, anon, authenticated;
create constraint trigger orders_loyalty after update of status on public.orders
  deferrable initially deferred for each row execute function private.loyalty_on_order();

create or replace function private.loyalty_on_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.loyalty_try_credit(new.order_id);
  return null;
end;
$$;
revoke all on function private.loyalty_on_payment() from public, anon, authenticated;
create constraint trigger payments_loyalty after insert on public.payments
  deferrable initially deferred for each row execute function private.loyalty_on_payment();

-- Retour accepté avec remboursement : points retirés au prorata de l'article retourné (un échange ne retire rien).
create or replace function private.loyalty_on_return()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  v_earned integer;
  v_part integer;
begin
  if new.status <> 'accepted' or old.status = 'accepted' or new.wish <> 'refund' then
    return null;
  end if;
  select * into o from public.orders where id = new.order_id;
  v_earned := coalesce((select points from public.loyalty_ledger where order_id = o.id and kind = 'earned'), 0);
  if v_earned <= 0 or o.items_total_fcfa <= 0 then
    return null;
  end if;
  v_part := least(v_earned, ceil(v_earned::numeric * coalesce((select total_fcfa from public.order_items where id = new.order_item_id),
                                                              o.items_total_fcfa) / o.items_total_fcfa)::integer);
  v_part := least(v_part, coalesce((select sum(points) from public.loyalty_ledger where order_id = o.id and kind in ('earned', 'removed')), 0));
  if v_part > 0 then
    insert into public.loyalty_ledger (user_id, kind, points, order_id, label)
    values (o.owner_id, 'removed', -v_part, o.id, 'Points retirés : retour sur la commande ' || o.number);
  end if;
  return null;
end;
$$;
revoke all on function private.loyalty_on_return() from public, anon, authenticated;
create trigger return_requests_loyalty after update of status on public.return_requests
  for each row execute function private.loyalty_on_return();

-- -----------------------------------------------------------------------------
-- 4. Utiliser des points à la commande
-- -----------------------------------------------------------------------------
-- Prix d'une unité d'une combinaison (couleur · taille) dans une commande, tel que calculé à la validation.
create or replace function private.order_unit_price(p_order_id uuid, p_variant_id uuid)
returns table (unit integer, product_name text)
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((v ->> 'unit_base_fcfa')::integer + coalesce((v ->> 'unit_print_fcfa')::integer, 0),
                  i.total_fcfa / greatest(i.quantity, 1)), i.product_name
  from public.order_items i
  join public.order_item_lines l on l.order_item_id = i.id and l.variant_id = p_variant_id
  left join lateral (select x from jsonb_array_elements(coalesce(i.price_detail -> 'variants', '[]')) x
                     where x ->> 'variant_id' = p_variant_id::text limit 1) pv(v) on true
  where i.order_id = p_order_id
  order by i.position limit 1;
$$;
revoke all on function private.order_unit_price(uuid, uuid) from public, anon, authenticated;

-- Récompense demandée : {"variant_id", "points"} (valeur fixe) ou {"variant_id", "tier"} (n° du palier, à partir de 1).
create or replace function private.loyalty_reward(p_user uuid, p_order_id uuid, p_reward jsonb)
returns table (points integer, discount integer, product_name text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  c jsonb := private.loyalty_cfg();
  v_variant uuid;
  v_unit integer;
  v_name text;
  v_points integer;
  v_discount integer;
  v_balance integer;
  v_tier jsonb;
  v_cap integer;
begin
  if not coalesce((c ->> 'enabled')::boolean, false) then
    raise exception 'Le programme de fidélité n''est pas actif.' using errcode = '22023';
  end if;
  begin
    v_variant := (p_reward ->> 'variant_id')::uuid;
  exception when others then
    v_variant := null;
  end;
  select u.unit, u.product_name into v_unit, v_name from private.order_unit_price(p_order_id, v_variant) u;
  if v_unit is null then
    raise exception 'Choisissez un article de la commande pour vos points.' using errcode = '22023';
  end if;
  if c ->> 'mode' = 'tiers' then
    v_tier := c -> 'tiers' -> (coalesce((p_reward ->> 'tier')::integer, 0) - 1);
    if v_tier is null or coalesce((p_reward ->> 'tier')::integer, 0) < 1 then
      raise exception 'Palier de récompense inconnu.' using errcode = '22023';
    end if;
    v_points := (v_tier ->> 'points')::integer;
    v_discount := floor(v_unit * (v_tier ->> 'pct')::numeric / 100)::integer;
    v_cap := (v_tier ->> 'cap')::integer;
    if v_cap is not null then
      v_discount := least(v_discount, v_cap);
    end if;
  else
    v_points := coalesce((p_reward ->> 'points')::integer, 0);
    if v_points < greatest((c ->> 'min_points')::integer, 1) then
      raise exception 'Utilisez au moins % points.', greatest((c ->> 'min_points')::integer, 1) using errcode = '22023';
    end if;
    v_cap := floor(v_unit * (c ->> 'max_pct')::numeric / 100)::integer;
    v_discount := v_points * (c ->> 'point_value')::integer;
    if v_discount > v_cap then
      raise exception 'Au plus % points sur « % ».', ceil(v_cap::numeric / (c ->> 'point_value')::integer)::integer, v_name
        using errcode = '22023';
    end if;
  end if;
  perform private.loyalty_expire(p_user);
  v_balance := private.loyalty_balance(p_user);
  if v_balance < v_points then
    raise exception 'Solde insuffisant : vous avez % points.', v_balance using errcode = '22023';
  end if;
  return query select v_points, v_discount, v_name;
end;
$$;
revoke all on function private.loyalty_reward(uuid, uuid, jsonb) from public, anon, authenticated;

alter function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text) rename to place_order_fi;
alter function public.place_order_fi(uuid, public.fulfillment_mode, uuid, text, integer, text) set schema private;
revoke all on function private.place_order_fi(uuid, public.fulfillment_mode, uuid, text, integer, text) from public, anon, authenticated;

create or replace function public.place_order(
  p_idempotency_key uuid,
  p_fulfillment public.fulfillment_mode,
  p_address_id uuid default null,
  p_note text default null,
  p_expected_total_fcfa integer default null,
  p_promo_code text default null,
  p_loyalty jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_result jsonb;
  v_order public.orders;
  r record;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if p_loyalty is null or jsonb_typeof(p_loyalty) <> 'object' then
    return private.place_order_fi(p_idempotency_key, p_fulfillment, p_address_id, p_note, p_expected_total_fcfa, p_promo_code);
  end if;
  if coalesce((select is_anonymous from auth.users where id = v_uid), false) then
    raise exception 'Créez votre compte pour utiliser vos points.' using errcode = '22023';
  end if;
  if nullif(btrim(p_promo_code), '') is not null and not coalesce((private.loyalty_cfg() ->> 'with_promo')::boolean, false) then
    raise exception 'Les points ne se cumulent pas avec un code promo : choisissez l''un ou l''autre.' using errcode = '22023';
  end if;
  v_result := private.place_order_fi(p_idempotency_key, p_fulfillment, p_address_id, p_note, null, p_promo_code);
  if (v_result ->> 'replayed')::boolean then
    return v_result;
  end if;
  select * into v_order from public.orders where id = (v_result ->> 'id')::uuid for update;
  select * into r from private.loyalty_reward(v_uid, v_order.id, p_loyalty);
  r.discount := least(r.discount, v_order.items_total_fcfa - v_order.discount_fcfa);
  update public.orders set discount_fcfa = discount_fcfa + r.discount, loyalty_points_used = r.points,
                           loyalty_discount_fcfa = r.discount, total_fcfa = total_fcfa - r.discount
   where id = v_order.id returning * into v_order;
  insert into public.loyalty_ledger (user_id, kind, points, order_id, label, created_by)
  values (v_uid, 'used', -r.points, v_order.id, 'Réduction utilisée · ' || v_order.number || ' (' || r.product_name || ')', v_uid);
  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_order.total_fcfa then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_order.total_fcfa using errcode = '22023';
  end if;
  return v_result || jsonb_build_object('total_fcfa', v_order.total_fcfa, 'discount_fcfa', v_order.discount_fcfa,
                                        'loyalty_points_used', r.points, 'loyalty_discount_fcfa', r.discount);
end;
$$;
revoke all on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb) from public, anon;
grant execute on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb) to authenticated;

-- -----------------------------------------------------------------------------
-- 5. Lecture : client (« Mes points ») et équipe (fiche client, réglages)
-- -----------------------------------------------------------------------------
create or replace function private.loyalty_summary(p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg jsonb := private.loyalty_cfg();
  v_next record;
begin
  perform private.loyalty_expire(p_user);
  select l.expires_at, l.remaining into v_next from private.loyalty_lots(p_user) l
  where l.remaining > 0 and l.expires_at is not null and l.expired_at is null order by l.expires_at limit 1;
  return jsonb_build_object(
    'enabled', coalesce((v_cfg ->> 'enabled')::boolean, false),
    'config', v_cfg,
    'balance', private.loyalty_balance(p_user),
    'completed_orders', (select count(*) from public.loyalty_ledger where user_id = p_user and kind = 'earned'),
    'can_spend', not coalesce((select is_anonymous from auth.users where id = p_user), true),
    'next_expiry', case when v_next.expires_at is not null
                        then jsonb_build_object('date', v_next.expires_at, 'points', v_next.remaining) end,
    'pending', coalesce((select jsonb_agg(jsonb_build_object('order_id', o.id, 'number', o.number, 'status', o.status,
                                                             'points', private.loyalty_estimate(o.id)) order by o.created_at desc)
                         from public.orders o
                         where o.owner_id = p_user and o.status not in ('cancelled', 'returned', 'delivery_failed')
                           and private.loyalty_order_counts(o)
                           and not exists (select 1 from public.loyalty_ledger l where l.order_id = o.id and l.kind = 'earned')),
                        '[]'),
    'history', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'kind', l.kind, 'points', l.points, 'label', l.label,
                                                             'reason', l.reason, 'order_id', l.order_id,
                                                             'order_number', (select number from public.orders where id = l.order_id),
                                                             'created_at', l.created_at, 'balance', l.balance)
                                          order by l.created_at desc, l.id desc)
                         from (select x.*, sum(x.points) over (order by x.created_at, x.id) as balance
                               from public.loyalty_ledger x where x.user_id = p_user) l), '[]'));
end;
$$;
revoke all on function private.loyalty_summary(uuid) from public, anon, authenticated;

create or replace function public.my_loyalty()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  return private.loyalty_summary(auth.uid());
end;
$$;
revoke all on function public.my_loyalty() from public, anon;
grant execute on function public.my_loyalty() to authenticated;

create or replace function public.admin_loyalty_customer(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.loyalty_summary(p_user_id)
    || jsonb_build_object('can_adjust', private.has_permission('customers.manage'),
                          'orders', coalesce((select jsonb_object_agg(l.order_id, l.pts) from (
                              select order_id, sum(points) filter (where kind in ('earned', 'removed')) as pts
                              from public.loyalty_ledger where user_id = p_user_id and order_id is not null group by order_id) l
                            where l.pts is not null), '{}'));
end;
$$;
revoke all on function public.admin_loyalty_customer(uuid) from public, anon;
grant execute on function public.admin_loyalty_customer(uuid) to authenticated;

-- Ajustement manuel (+ ou −) avec motif ; noté au journal des opérations.
create or replace function public.admin_loyalty_adjust(p_user_id uuid, p_points integer, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('customers.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'Vous ne pouvez pas ajuster vos propres points.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Client introuvable.' using errcode = 'P0002';
  end if;
  if coalesce(p_points, 0) = 0 or abs(p_points) > 100000 then
    raise exception 'Nombre de points : de 1 à 100 000, à ajouter ou à retirer.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) not between 3 and 200 then
    raise exception 'Motif obligatoire (3 à 200 caractères).' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtext('loyalty:' || p_user_id));
  perform private.loyalty_expire(p_user_id);
  insert into public.loyalty_ledger (user_id, kind, points, label, reason, created_by, expires_at)
  values (p_user_id, 'adjusted', p_points, 'Ajustement : ' || btrim(p_reason)
            || coalesce(' (' || nullif(private.person_name(auth.uid()), '') || ')', ''),
          btrim(p_reason), auth.uid(),
          case when p_points > 0 and (private.loyalty_cfg() ->> 'expiry_months')::integer > 0
               then now() + make_interval(months => (private.loyalty_cfg() ->> 'expiry_months')::integer) end);
  return jsonb_build_object('balance', private.loyalty_balance(p_user_id));
end;
$$;
revoke all on function public.admin_loyalty_adjust(uuid, integer, text) from public, anon;
grant execute on function public.admin_loyalty_adjust(uuid, integer, text) to authenticated;

-- Points en circulation (maquette FI-W-Reglages).
create or replace function public.admin_loyalty_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_held integer;
  v_soon integer;
  v_days integer := greatest(coalesce((private.loyalty_cfg() ->> 'notice_days')::integer, 30), 1);
begin
  if not (private.has_permission('settings.manage') or private.has_permission('customers.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  v_held := (select coalesce(sum(b), 0) from (select greatest(sum(points), 0) as b from public.loyalty_ledger group by user_id) s);
  v_soon := (select coalesce(sum(l.remaining), 0) from (select distinct user_id from public.loyalty_ledger) u
             cross join lateral private.loyalty_lots(u.user_id) l
             where l.remaining > 0 and l.expired_at is null and l.expires_at <= now() + make_interval(days => v_days));
  return jsonb_build_object(
    'points_held', v_held,
    'value_fcfa', v_held * coalesce((private.loyalty_cfg() ->> 'point_value')::integer, 0),
    'expiring_soon', v_soon, 'notice_days', v_days,
    'earned_30d', (select coalesce(sum(points), 0) from public.loyalty_ledger where kind = 'earned' and created_at > now() - interval '30 days'),
    'used_30d', (select coalesce(-sum(points), 0) from public.loyalty_ledger where kind = 'used' and created_at > now() - interval '30 days'),
    'discount_30d', (select coalesce(sum(loyalty_discount_fcfa), 0) from public.orders
                     where loyalty_discount_fcfa > 0 and status <> 'cancelled' and created_at > now() - interval '30 days'));
end;
$$;
revoke all on function public.admin_loyalty_overview() from public, anon;
grant execute on function public.admin_loyalty_overview() to authenticated;

-- Tâche quotidienne (workflow loyalty-daily, rôle service) : expirations et préavis « vos points expirent ».
create or replace function public.loyalty_daily()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  u uuid;
  v_expired integer := 0;
  v_notices integer := 0;
  v_days integer := coalesce((private.loyalty_cfg() ->> 'notice_days')::integer, 0);
  r record;
begin
  for u in select distinct user_id from public.loyalty_ledger
           where expires_at is not null and expired_at is null and expires_at <= now() loop
    v_expired := v_expired + private.loyalty_expire(u);
  end loop;
  if v_days > 0 then
    for r in select l.user_id, min(x.expires_at) as expires_at, sum(x.remaining)::integer as points, array_agg(x.id) as ids
             from (select distinct user_id from public.loyalty_ledger where expires_at is not null and expired_at is null
                     and notice_sent_at is null and expires_at <= now() + make_interval(days => v_days)) l
             cross join lateral private.loyalty_lots(l.user_id) x
             where x.remaining > 0 and x.expired_at is null and x.notice_sent_at is null
               and x.expires_at <= now() + make_interval(days => v_days)
             group by l.user_id loop
      perform private.notify(r.user_id, 'loyalty.expiring',
        jsonb_build_object('points', r.points,
                           'date', to_char(r.expires_at at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY')),
        jsonb_build_object('route', '/profil/points'));
      update public.loyalty_ledger set notice_sent_at = now() where id = any(r.ids);
      v_notices := v_notices + 1;
    end loop;
  end if;
  return jsonb_build_object('expired_points', v_expired, 'notices', v_notices);
end;
$$;
revoke all on function public.loyalty_daily() from public, anon, authenticated;
grant execute on function public.loyalty_daily() to service_role;

-- -----------------------------------------------------------------------------
-- 6. Commandes : points utilisés, gagnés ou en attente
-- -----------------------------------------------------------------------------
create or replace function private.order_loyalty(p_order_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'loyalty_points_used', o.loyalty_points_used,
    'loyalty_discount_fcfa', o.loyalty_discount_fcfa,
    'loyalty_earned', (select sum(points) from public.loyalty_ledger where order_id = o.id and kind in ('earned', 'removed')),
    'loyalty_pending', case when not exists (select 1 from public.loyalty_ledger where order_id = o.id and kind = 'earned')
                             and o.status not in ('cancelled', 'returned', 'delivery_failed')
                             and private.loyalty_order_counts(o)
                            then private.loyalty_estimate(o.id) end)
  from public.orders o where o.id = p_order_id;
$$;
revoke all on function private.order_loyalty(uuid) from public, anon, authenticated;

alter function public.get_order(uuid) rename to get_order_fi;
alter function public.get_order_fi(uuid) set schema private;
revoke all on function private.get_order_fi(uuid) from public, anon, authenticated;
create or replace function public.get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return private.get_order_fi(p_order_id) || coalesce(private.order_loyalty(p_order_id), '{}');
end;
$$;
revoke all on function public.get_order(uuid) from public, anon;
grant execute on function public.get_order(uuid) to authenticated;

alter function public.admin_get_order(uuid) rename to admin_get_order_fi;
alter function public.admin_get_order_fi(uuid) set schema private;
revoke all on function private.admin_get_order_fi(uuid) from public, anon, authenticated;
create or replace function public.admin_get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.admin_get_order_fi(p_order_id) || coalesce(private.order_loyalty(p_order_id), '{}');
end;
$$;
revoke all on function public.admin_get_order(uuid) from public, anon;
grant execute on function public.admin_get_order(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 7. Notifications au client et e-mails à l'administrateur
-- -----------------------------------------------------------------------------
insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('loyalty.earned', 'promotions', 'client', 'Vous avez gagné {{points}} points',
   'Commande {{numero}} : +{{points}} points. Votre solde : {{solde}} points.',
   '+{{points}} points avec votre commande {{numero}}.', 'Client : points de fidélité gagnés (lot FI)'),
  ('loyalty.expiring', 'promotions', 'client', 'Vos points vont expirer',
   '{{points}} points expirent le {{date}}. Utilisez-les à votre prochaine commande.',
   '{{points}} points expirent le {{date}}.', 'Client : points bientôt expirés (lot FI)')
on conflict (code) do nothing;

create or replace function private.admin_email_catalog()
returns table (code text, label text, grp text)
language sql
immutable
set search_path = ''
as $$
  values
    ('order.new', 'Nouvelle commande d''un client', 'Commandes'),
    ('order.staff', 'Commande saisie par l''équipe', 'Commandes'),
    ('order.modified', 'Commande modifiée', 'Commandes'),
    ('order.status', 'Changement d''étape d''une commande', 'Commandes'),
    ('order.cancelled', 'Commande annulée', 'Commandes'),
    ('payment.received', 'Paiement enregistré', 'Paiements'),
    ('payment.voided', 'Paiement annulé', 'Paiements'),
    ('payment.proof', 'Capture de paiement envoyée', 'Paiements'),
    ('cash.handover', 'Remise d''espèces', 'Paiements'),
    ('customer.new', 'Nouveau client (compte créé)', 'Clients'),
    ('review.new', 'Nouvel avis', 'Clients'),
    ('return.request', 'Demande de retour ou d''échange', 'Clients'),
    ('promo.used', 'Code promo utilisé', 'Clients'),
    ('loyalty.used', 'Récompense de fidélité utilisée', 'Clients'),
    ('loyalty.adjusted', 'Ajustement de points', 'Clients'),
    ('stock.low', 'Stock bas ou épuisé', 'Stock');
$$;

create or replace function private.admin_email_tags()
returns table (tag text, family text, label text)
language sql
immutable
set search_path = ''
as $$
  values
    ('client.nom_complet', 'client', 'Nom complet'), ('client.nom', 'client', 'Nom'), ('client.prenom', 'client', 'Prénom'),
    ('client.whatsapp', 'client', 'WhatsApp'), ('client.email', 'client', 'E-mail'), ('client.ville', 'client', 'Ville'),
    ('client.nb_commandes', 'client', 'Nombre de commandes'), ('client.depense_totale', 'client', 'Dépense totale'),
    ('client.type', 'client', 'Type (compte, invité, fiche)'), ('client.points', 'client', 'Points'),
    ('commande.numero', 'commande', 'Numéro'), ('commande.date', 'commande', 'Date'), ('commande.etape', 'commande', 'Étape'),
    ('commande.etape_precedente', 'commande', 'Étape précédente'), ('commande.canal', 'commande', 'Canal'),
    ('commande.mode', 'commande', 'Livraison ou retrait'), ('commande.adresse', 'commande', 'Adresse'),
    ('commande.articles', 'commande', 'Tableau des articles'), ('commande.nb_articles', 'commande', 'Nombre d''articles'),
    ('commande.sous_total', 'commande', 'Sous-total articles'), ('commande.livraison', 'commande', 'Frais de livraison'),
    ('commande.remise', 'commande', 'Remise'), ('commande.code_promo', 'commande', 'Code promo'),
    ('commande.points_utilises', 'commande', 'Points utilisés'),
    ('commande.total', 'commande', 'Total'), ('commande.paye', 'commande', 'Déjà payé'),
    ('commande.reste_a_payer', 'commande', 'Reste à payer'), ('commande.note', 'commande', 'Note du client'),
    ('commande.lien', 'commande', 'Lien vers la console'),
    ('paiement.montant', 'paiement', 'Montant'), ('paiement.moyen', 'paiement', 'Moyen'),
    ('paiement.reference', 'paiement', 'Référence'), ('paiement.recu', 'paiement', 'Numéro de reçu'),
    ('paiement.motif_annulation', 'paiement', 'Motif d''annulation'),
    ('boutique.nom', 'boutique', 'Nom'), ('boutique.telephone', 'boutique', 'Téléphone'),
    ('boutique.whatsapp', 'boutique', 'WhatsApp'), ('boutique.adresse', 'boutique', 'Adresse'),
    ('boutique.ville', 'boutique', 'Ville'), ('boutique.rccm', 'boutique', 'RCCM'), ('boutique.ifu', 'boutique', 'IFU'),
    ('boutique.lien_application', 'boutique', 'Lien de l''application'),
    ('action.auteur', 'action', 'Membre de l''équipe'), ('action.date', 'action', 'Date'), ('action.motif', 'action', 'Motif'),
    ('avis.note', 'avis', 'Note'), ('avis.commentaire', 'avis', 'Commentaire'), ('avis.article', 'avis', 'Article'),
    ('retour.motif', 'retour', 'Motif'), ('retour.souhait', 'retour', 'Souhait'), ('retour.precisions', 'retour', 'Précisions'),
    ('stock.article', 'stock', 'Article'), ('stock.disponible', 'stock', 'Disponible'), ('stock.seuil', 'stock', 'Seuil d''alerte'),
    ('stock.en_stock', 'stock', 'En stock'), ('stock.reserve', 'stock', 'Réservé'),
    ('caisse.membre', 'caisse', 'Membre'), ('caisse.montant', 'caisse', 'Montant remis'),
    ('caisse.reste_detenu', 'caisse', 'Reste détenu'), ('caisse.note', 'caisse', 'Note'),
    ('promo.code', 'promo', 'Code'), ('promo.remise', 'promo', 'Remise'),
    ('fidelite.points', 'fidelite', 'Points du mouvement'), ('fidelite.remise', 'fidelite', 'Réduction obtenue'),
    ('fidelite.article', 'fidelite', 'Article réduit'), ('fidelite.solde', 'fidelite', 'Nouveau solde'),
    ('fidelite.motif', 'fidelite', 'Motif');
$$;

create or replace function private.admin_email_families(p_event text)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select case p_event
    when 'order.new' then '{client,commande,boutique,action}'
    when 'order.staff' then '{client,commande,boutique,action}'
    when 'order.modified' then '{client,commande,boutique,action}'
    when 'order.status' then '{client,commande,boutique,action}'
    when 'order.cancelled' then '{client,commande,boutique,action}'
    when 'payment.received' then '{client,commande,paiement,boutique,action}'
    when 'payment.voided' then '{client,commande,paiement,boutique,action}'
    when 'payment.proof' then '{client,commande,paiement,boutique}'
    when 'cash.handover' then '{caisse,boutique,action}'
    when 'customer.new' then '{client,boutique}'
    when 'review.new' then '{client,avis,boutique}'
    when 'return.request' then '{client,commande,retour,boutique}'
    when 'promo.used' then '{client,commande,promo,boutique}'
    when 'loyalty.used' then '{client,commande,fidelite,boutique}'
    when 'loyalty.adjusted' then '{client,fidelite,boutique,action}'
    when 'stock.low' then '{stock,boutique}'
    else '{boutique,action}' end::text[];
$$;

create or replace function private.admin_email_default(p_event text, out subject text, out body text)
language sql
immutable
set search_path = ''
as $$
  select '{{boutique.nom}} · ' || s, b from (values
    ('order.new', 'Nouvelle commande {{commande.numero}} · {{commande.total}}',
     E'Une nouvelle commande vient d''être passée dans l''application.\n\n**Client :** {{client.nom_complet}} · {{client.whatsapp}}\n\n{{commande.articles}}\n\n**Remise :** {{commande.mode}} — {{commande.adresse}}\n**Total :** {{commande.total}}\n**Étape :** {{commande.etape}}'),
    ('order.staff', 'Commande saisie {{commande.numero}} · {{commande.total}}',
     E'Commande saisie par **{{action.auteur}}** ({{commande.canal}}).\n\n**Client :** {{client.nom_complet}} · {{client.whatsapp}}\n\n{{commande.articles}}\n\n**Remise :** {{commande.mode}} — {{commande.adresse}}\n**Total :** {{commande.total}} · déjà payé {{commande.paye}}\n**Étape :** {{commande.etape}}'),
    ('order.modified', 'Commande modifiée {{commande.numero}}',
     E'La commande **{{commande.numero}}** a été modifiée par {{action.auteur}}.\n{{action.motif}}\n\n{{commande.articles}}\n\n**Nouveau total :** {{commande.total}} · reste à payer {{commande.reste_a_payer}}'),
    ('order.status', '{{commande.numero}} : {{commande.etape}}',
     E'La commande **{{commande.numero}}** passe de « {{commande.etape_precedente}} » à « {{commande.etape}} » (par {{action.auteur}}).\n\n**Client :** {{client.nom_complet}} · {{client.whatsapp}}\n**Total :** {{commande.total}} · reste à payer {{commande.reste_a_payer}}'),
    ('order.cancelled', 'Commande annulée {{commande.numero}}',
     E'La commande **{{commande.numero}}** a été annulée par {{action.auteur}}.\n**Motif :** {{action.motif}}\n\n**Client :** {{client.nom_complet}} · {{client.whatsapp}}\n\n{{commande.articles}}\n\n**Total :** {{commande.total}} · déjà payé {{commande.paye}}'),
    ('payment.received', 'Paiement {{paiement.montant}} · {{commande.numero}}',
     E'Paiement de **{{paiement.montant}}** en {{paiement.moyen}} enregistré par {{action.auteur}} (reçu {{paiement.recu}}, référence {{paiement.reference}}).\n\n**Commande :** {{commande.numero}} · {{client.nom_complet}}\n**Total :** {{commande.total}} · payé {{commande.paye}} · reste {{commande.reste_a_payer}}'),
    ('payment.voided', 'Paiement annulé · {{commande.numero}}',
     E'Le paiement de **{{paiement.montant}}** ({{paiement.moyen}}, reçu {{paiement.recu}}) a été annulé par {{action.auteur}}.\n**Motif :** {{paiement.motif_annulation}}\n\n**Commande :** {{commande.numero}} · reste à payer {{commande.reste_a_payer}}'),
    ('payment.proof', 'Capture de paiement à vérifier · {{commande.numero}}',
     E'{{client.nom_complet}} a envoyé une capture de paiement de **{{paiement.montant}}** ({{paiement.moyen}}). Elle attend une vérification.\n\n**Commande :** {{commande.numero}} · total {{commande.total}}'),
    ('cash.handover', 'Remise d''espèces · {{caisse.montant}}',
     E'**{{caisse.membre}}** a remis **{{caisse.montant}}** à {{action.auteur}}.\nNote : {{caisse.note}}\nEspèces encore détenues : {{caisse.reste_detenu}}'),
    ('customer.new', 'Nouveau client · {{client.nom_complet}}',
     E'Un client vient de créer son compte.\n\n- **Nom :** {{client.nom_complet}}\n- **WhatsApp :** {{client.whatsapp}}\n- **E-mail :** {{client.email}}'),
    ('review.new', 'Nouvel avis {{avis.note}}/5 · {{avis.article}}',
     E'{{client.nom_complet}} a donné **{{avis.note}}/5** à « {{avis.article}} ».\n\n« {{avis.commentaire}} »'),
    ('return.request', 'Demande de retour · {{commande.numero}}',
     E'{{client.nom_complet}} demande un retour.\n\n- **Motif :** {{retour.motif}}\n- **Souhait :** {{retour.souhait}}\n- **Précisions :** {{retour.precisions}}\n\n{{commande.articles}}'),
    ('promo.used', 'Code {{promo.code}} utilisé · {{commande.numero}}',
     E'Remise de **{{promo.remise}}** avec le code **{{promo.code}}** sur la commande {{commande.numero}} de {{client.nom_complet}}.\n**Total :** {{commande.total}}'),
    ('loyalty.used', 'Récompense utilisée · {{commande.numero}}',
     E'{{client.nom_complet}} a utilisé **{{fidelite.points}} points** : **{{fidelite.remise}}** de réduction sur « {{fidelite.article}} » (commande {{commande.numero}}).\n**Total :** {{commande.total}} · solde restant {{fidelite.solde}} points'),
    ('loyalty.adjusted', 'Ajustement de points · {{client.nom_complet}}',
     E'**{{action.auteur}}** a ajusté les points de {{client.nom_complet}} : **{{fidelite.points}}**.\n**Motif :** {{fidelite.motif}}\n**Nouveau solde :** {{fidelite.solde}} points'),
    ('stock.low', 'Stock bas : {{stock.article}}',
     E'« **{{stock.article}}** » : {{stock.disponible}} disponible(s) (en stock {{stock.en_stock}}, réservé {{stock.reserve}}, seuil {{stock.seuil}}).'),
    ('test', 'E-mail de test',
     E'Ceci est un e-mail de test demandé par **{{action.auteur}}** le {{action.date}}.\nLes e-mails à l''administrateur fonctionnent.')
  ) v(e, s, b) where e = p_event;
$$;

-- Le contexte client donne le solde ; le contexte commande les points utilisés.
create or replace function private.ctx_client(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'nom', p.last_name, 'prenom', p.first_name, 'nom_complet', nullif(private.person_name(p.id), ''),
    'whatsapp', p.whatsapp_e164,
    'email', case when coalesce(u.is_anonymous, false) then null else u.email end,
    'ville', (select a.city from public.addresses a where a.user_id = p.id order by a.is_default desc, a.created_at desc limit 1),
    'nb_commandes', (select count(*) from public.orders o where o.owner_id = p.id and o.status <> 'cancelled')::text,
    'depense_totale', private.fcfa_text((select coalesce(sum(pa.amount_fcfa), 0) from public.payments pa
                                         join public.orders o on o.id = pa.order_id where o.owner_id = p.id and pa.voided_at is null)::integer),
    'type', case when not coalesce(u.is_anonymous, false) then 'Compte'
                 when u.raw_app_meta_data ->> 'provider' = 'boutique' then 'Fiche boutique' else 'Invité' end,
    'points', private.loyalty_balance(p.id)::text)
  from public.profiles p left join auth.users u on u.id = p.id
  where p.id = p_user;
$$;

alter function private.ctx_order(uuid) rename to ctx_order_me2;
create or replace function private.ctx_order(p_order_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select c || jsonb_build_object('commande', (c -> 'commande')
                || jsonb_build_object('points_utilises', (select nullif(loyalty_points_used, 0)::text
                                                          from public.orders where id = p_order_id)))
  from (select private.ctx_order_me2(p_order_id) as c) x;
$$;
revoke all on function private.ctx_order(uuid) from public, anon, authenticated;
revoke all on function private.ctx_order_me2(uuid) from public, anon, authenticated;

create or replace function private.mail_on_loyalty()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_fid jsonb := jsonb_build_object('points', case when new.points > 0 then '+' else '' end || new.points,
                                    'solde', private.loyalty_balance(new.user_id)::text, 'motif', new.reason);
begin
  if new.kind = 'used' then
    perform private.admin_email_send('loyalty.used', private.ctx_order(new.order_id)
      || jsonb_build_object('fidelite', v_fid || jsonb_build_object(
           'points', (-new.points)::text,
           'remise', private.fcfa_text((select loyalty_discount_fcfa from public.orders where id = new.order_id)),
           'article', substring(new.label from '\(([^)]*)\)$'))));
  elsif new.kind = 'adjusted' then
    perform private.admin_email_send('loyalty.adjusted', jsonb_build_object(
      'client', private.ctx_client(new.user_id), 'fidelite', v_fid,
      'action', private.ctx_action(new.reason)
        || jsonb_build_object('auteur', coalesce(nullif(private.person_name(new.created_by), ''), 'l''équipe')),
      'commande', jsonb_build_object('lien', (select rtrim(value #>> '{}', '/') || '/clients/' || new.user_id
                                              from public.app_settings where key = 'admin_email.console_url'))));
  end if;
  return null;
end;
$$;
revoke all on function private.mail_on_loyalty() from public, anon, authenticated;
create constraint trigger loyalty_ledger_admin_email after insert on public.loyalty_ledger
  deferrable initially deferred for each row execute function private.mail_on_loyalty();

-- Exemple de l'aperçu des modèles : ajoute la famille Fidélité.
alter function private.ctx_sample(text) rename to ctx_sample_me2;
create or replace function private.ctx_sample(p_event text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select private.ctx_sample_me2(p_event) || jsonb_build_object('fidelite', jsonb_build_object(
    'points', '320', 'remise', private.fcfa_text(3200), 'article', 'T-shirt Ouaga Vibes', 'solde', '0',
    'motif', 'Geste commercial : retard de livraison'));
$$;
revoke all on function private.ctx_sample(text) from public, anon, authenticated;
revoke all on function private.ctx_sample_me2(text) from public, anon, authenticated;

-- Journal des opérations (C7) : noms des nouvelles tables.
create or replace function private.audit_entity_label(p_entity text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_entity
    when 'public.orders' then 'Commandes'
    when 'public.payments' then 'Paiements'
    when 'public.payment_proofs' then 'Captures de paiement'
    when 'public.cash_handovers' then 'Remises de caisse'
    when 'public.products' then 'Articles'
    when 'public.product_variants' then 'Couleurs et tailles'
    when 'public.product_media' then 'Photos'
    when 'public.product_stock' then 'Stock'
    when 'public.stock_levels' then 'Stock'
    when 'public.categories' then 'Catégories'
    when 'public.promotions' then 'Promotions'
    when 'public.promo_codes' then 'Codes promo'
    when 'public.announcements' then 'Annonces'
    when 'public.home_banners' then 'Bannières'
    when 'public.size_guides' then 'Guides des tailles'
    when 'public.product_reviews' then 'Avis'
    when 'public.return_requests' then 'Retours'
    when 'public.change_requests' then 'Demandes de modification'
    when 'public.app_settings' then 'Paramètres'
    when 'public.notification_templates' then 'Modèles de notification'
    when 'public.profiles' then 'Comptes'
    when 'public.user_roles' then 'Rôles des membres'
    when 'public.roles' then 'Rôles'
    when 'public.role_permissions' then 'Permissions des rôles'
    when 'public.loyalty_ledger' then 'Points de fidélité'
    when 'public.admin_email_templates' then 'Modèles d''e-mails'
    else replace(p_entity, 'public.', '')
  end;
$$;
