-- =============================================================================
-- Corrections du 19/12/2026 (13:20), réponses du 19/12 : points du premier avis « Retirés » si l'avis est retiré ou
-- masqué ; toutes les commandes comptent dès maintenant ; captures et heure sur Android et Web.
--   1. Fidélité : le premier avis publié sur une commande rapporte des points (2 par défaut, réglable dans la console,
--      Paramètres › Fidélité). Un autre avis sur la même commande ne rapporte rien. Si l'avis récompensé est retiré
--      ou masqué, ses points sont repris ; un avis remis en ligne, ou un nouvel avis, peut alors les rapporter.
--   2. Console : toutes les captures de paiement (pas seulement celles à vérifier), avec la commande et le client.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Fidélité : premier avis d'une commande
-- -----------------------------------------------------------------------------
alter table public.loyalty_ledger drop constraint loyalty_ledger_kind_check;
alter table public.loyalty_ledger add constraint loyalty_ledger_kind_check
  check (kind in ('earned', 'used', 'refunded', 'expired', 'removed', 'adjusted', 'review', 'review_removed'));
alter table public.loyalty_ledger add column review_id uuid references public.product_reviews (id) on delete set null;
create index loyalty_ledger_review_idx on public.loyalty_ledger (review_id) where review_id is not null;
comment on column public.loyalty_ledger.review_id is 'Avis récompensé (premier avis d''une commande) ou dont les points sont repris.';

-- Les avis publiés avant aujourd'hui ne rapportent rien (« toutes les commandes comptent, dès maintenant »).
insert into public.app_settings (key, value, is_public) values ('loyalty.review_opened_at', to_jsonb(now()), false)
on conflict (key) do nothing;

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
  -- Premier avis d'une commande (19/12/2026) : valeurs par défaut pour les enregistrements qui ne les envoient pas.
  c := jsonb_build_object('review_on', true, 'review_points', 2) || c;
  foreach k in array array['enabled', 'amount_on', 'orders_on', 'with_promo', 'review_on'] loop
    if jsonb_typeof(c -> k) <> 'boolean' then
      raise exception 'Fidélité : « % » doit être oui ou non.', k using errcode = '22023';
    end if;
  end loop;
  foreach k in array array['amount_points', 'amount_per', 'amount_min', 'order_points', 'bonus_points', 'bonus_every',
                           'point_value', 'max_pct', 'min_points', 'expiry_months', 'notice_days', 'review_points'] loop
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
    'with_promo', c -> 'with_promo', 'review_on', c -> 'review_on', 'review_points', c -> 'review_points');
  return new;
end;
$$;
-- Réglages en place : « premier avis » activé, 2 points (le contrôle ci-dessus ajoute les deux clés).
update public.app_settings set value = value where key = 'loyalty.config';

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description)
values ('loyalty.review', 'promotions', 'client', 'Merci pour votre avis : +{{points}} points',
        'Votre premier avis sur la commande {{numero}} vous rapporte {{points}} points. Solde : {{solde}} points.',
        'Merci pour votre avis : +{{points}} points.',
        'Client : points du premier avis sur une commande (fidélité, 19/12/2026)')
on conflict (code) do nothing;

-- Points encore acquis grâce à un avis (crédit moins reprise).
create or replace function private.loyalty_review_net(p_review uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(points), 0)::integer from public.loyalty_ledger
  where review_id = p_review and kind in ('review', 'review_removed');
$$;
revoke all on function private.loyalty_review_net(uuid) from public, anon, authenticated;

-- Crédite ou reprend les points d'un avis selon son état (en ligne ou masqué).
create or replace function private.loyalty_review_sync(p_review uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.product_reviews;
  o public.orders;
  v_cfg jsonb := private.loyalty_cfg();
  v_points integer := coalesce((v_cfg ->> 'review_points')::integer, 0);
  v_months integer := coalesce((v_cfg ->> 'expiry_months')::integer, 0);
  v_net integer;
  v_opened timestamptz := coalesce((select (value #>> '{}')::timestamptz from public.app_settings
                                    where key = 'loyalty.review_opened_at'), now());
begin
  select * into r from public.product_reviews where id = p_review;
  if not found then
    return;
  end if;
  select o2.* into o from public.orders o2 join public.order_items i on i.order_id = o2.id where i.id = r.order_item_id;
  if not found or o.owner_id is distinct from r.user_id then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtext('loyalty:' || r.user_id));
  v_net := private.loyalty_review_net(r.id);
  if r.status = 'hidden' then
    if v_net > 0 then
      insert into public.loyalty_ledger (user_id, kind, points, order_id, review_id, label)
      values (r.user_id, 'review_removed', -v_net, o.id, r.id, 'Avis masqué : points repris (commande ' || o.number || ')');
    end if;
    return;
  end if;
  -- En ligne : seul le premier avis récompensé d'une commande rapporte (remis en ligne, il retrouve ses points) ;
  -- un autre avis de la même commande ne rapporte rien, même si le premier a été masqué ou retiré.
  if v_net > 0 or v_points <= 0 or not coalesce((v_cfg ->> 'enabled')::boolean, false)
     or not coalesce((v_cfg ->> 'review_on')::boolean, false) or r.created_at < v_opened
     or coalesce((select is_anonymous from auth.users where id = r.user_id), true)
     or exists (select 1 from public.loyalty_ledger
                where order_id = o.id and kind = 'review' and review_id is distinct from r.id) then
    return;
  end if;
  insert into public.loyalty_ledger (user_id, kind, points, order_id, review_id, label, expires_at)
  values (r.user_id, 'review', v_points, o.id, r.id, 'Premier avis sur la commande ' || o.number,
          case when v_months > 0 then now() + make_interval(months => v_months) end);
  perform private.notify(r.user_id, 'loyalty.review',
    jsonb_build_object('numero', o.number, 'points', v_points, 'solde', private.loyalty_balance(r.user_id)),
    jsonb_build_object('route', '/profil/points'));
end;
$$;
revoke all on function private.loyalty_review_sync(uuid) from public, anon, authenticated;

create or replace function private.loyalty_review_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.loyalty_review_sync(new.id);
  return new;
end;
$$;
revoke all on function private.loyalty_review_changed() from public, anon, authenticated;
create trigger product_reviews_loyalty after insert or update of status on public.product_reviews
  for each row execute function private.loyalty_review_changed();

-- Avis retiré par le client : points repris (sauf compte en cours de suppression : ses points disparaissent avec lui).
create or replace function private.loyalty_review_deleted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_net integer;
  v_order uuid;
  v_number text;
begin
  if not exists (select 1 from auth.users where id = old.user_id) then
    return old;
  end if;
  perform pg_advisory_xact_lock(hashtext('loyalty:' || old.user_id));
  v_net := private.loyalty_review_net(old.id);
  if v_net > 0 then
    select o.id, o.number into v_order, v_number from public.orders o join public.order_items i on i.order_id = o.id
    where i.id = old.order_item_id;
    insert into public.loyalty_ledger (user_id, kind, points, order_id, review_id, label)
    values (old.user_id, 'review_removed', -v_net, v_order, old.id,
            'Avis retiré : points repris (commande ' || coalesce(v_number, '') || ')');
  end if;
  return old;
end;
$$;
revoke all on function private.loyalty_review_deleted() from public, anon, authenticated;
create trigger product_reviews_loyalty_deleted before delete on public.product_reviews
  for each row execute function private.loyalty_review_deleted();

-- Statistiques › Fidélité : points des avis comptés dans « gagnés » et « retirés », et leur origine.
create or replace function private.loyalty_period(p_from timestamptz, p_to timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'earned', coalesce(sum(points) filter (where kind in ('earned', 'review')), 0),
    'used', coalesce(-sum(points) filter (where kind = 'used'), 0) - coalesce(sum(points) filter (where kind = 'refunded' and order_id is not null
                                                                          and label like 'Points rendus : commande % modifiée'), 0),
    'expired', coalesce(-sum(points) filter (where kind = 'expired'), 0),
    'removed', coalesce(-sum(points) filter (where kind in ('removed', 'review_removed')), 0),
    'adjusted', coalesce(sum(points) filter (where kind = 'adjusted'), 0),
    'from_amount', coalesce(sum((detail ->> 'amount')::integer) filter (where kind = 'earned'), 0),
    'from_orders', coalesce(sum((detail ->> 'order')::integer) filter (where kind = 'earned'), 0),
    'from_bonus', coalesce(sum((detail ->> 'bonus')::integer) filter (where kind = 'earned'), 0),
    'from_adjust', coalesce(sum(points) filter (where kind = 'adjusted' and points > 0), 0),
    'from_reviews', coalesce(sum(points) filter (where kind = 'review'), 0),
    'discount_fcfa', (select coalesce(sum(o.loyalty_discount_fcfa), 0) from public.orders o
                      where o.status <> 'cancelled' and o.created_at >= p_from and o.created_at < p_to),
    'orders_with_points', (select count(*) from public.orders o
                           where o.status <> 'cancelled' and o.loyalty_points_used > 0 and o.created_at >= p_from and o.created_at < p_to),
    'orders', (select count(*) from public.orders o where o.status <> 'cancelled' and o.created_at >= p_from and o.created_at < p_to))
  from public.loyalty_ledger where created_at >= p_from and created_at < p_to;
$$;
-- -----------------------------------------------------------------------------
-- 2. Console : toutes les captures de paiement
-- -----------------------------------------------------------------------------
-- p_status : null (toutes), pending, validated, rejected. Les plus récentes d'abord.
create or replace function public.admin_payment_proofs(p_status text default null, p_limit integer default 100,
                                                       p_offset integer default 0)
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
      select p.id, p.order_id, o.number, p.method, p.amount_fcfa, p.image_path, p.status, p.reject_reason,
             p.created_at, p.reviewed_at, private.person_name(p.reviewed_by) as reviewed_by,
             pa.receipt_number, pa.amount_fcfa as validated_fcfa,
             o.owner_id as customer_id, coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer,
             greatest(o.total_fcfa - private.order_paid(o.id), 0) as balance_fcfa
      from public.payment_proofs p
      join public.orders o on o.id = p.order_id
      left join public.payments pa on pa.id = p.payment_id
      where p_status is null or p.status = p_status
      order by p.created_at desc
      limit least(greatest(coalesce(p_limit, 100), 1), 300) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$$;
revoke all on function public.admin_payment_proofs(text, integer, integer) from public, anon;
grant execute on function public.admin_payment_proofs(text, integer, integer) to authenticated;
