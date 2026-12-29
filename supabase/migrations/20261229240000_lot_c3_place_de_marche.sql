-- =============================================================================
-- Lot C3 de l'audit des consoles : place de marché (maquettes C3 validées le 29/12/2026 à 20:19).
--  * Fiche d'une boutique : chiffres de la période, ruptures de stock (stock à 0), relevés mensuels, historique,
--    propriétaire montré même sans nom (admin_shop_sheet).
--  * Relevé mensuel du vendeur (shop_statement), à télécharger ; notification le 1er du mois.
--  * Rappels « J'ai bien reçu » au client : 24 h puis 48 h après la remise, réglables.
--  * Catégorie obligatoire pour publier ; les articles déjà en ligne sans catégorie le restent, la catégorie est
--    demandée à leur prochaine modification.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Réglages et modèles de notification
-- -----------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values
  ('orders.receipt_reminder', 'boolean', false, 'Rappeler au client de confirmer la réception'),
  ('orders.receipt_remind_hours', 'integer', false, 'Premier rappel « J''ai bien reçu » après (heures)'),
  ('orders.receipt_remind_again_hours', 'integer', false, 'Second rappel « J''ai bien reçu » après (heures, 0 : aucun)')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('orders.receipt_reminder', 'true', false),
  ('orders.receipt_remind_hours', '24', false),
  ('orders.receipt_remind_again_hours', '48', false)
on conflict (key) do nothing;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('order.receipt_reminder', 'orders', 'client', 'Avez-vous bien reçu votre commande ?',
   'La commande {{numero}}, remise par {{boutique}}, attend votre confirmation. Appuyez sur « J''ai bien reçu » ; un problème : demandez un retour.',
   'Avez-vous bien reçu la commande {{numero}} ?', 'Client : rappel « J''ai bien reçu » après la remise (lot C3)'),
  ('shop.statement_ready', 'account', 'client', 'Votre relevé de {{mois}} est prêt',
   'Ventes, commission, retraits et sommes dues de {{mois}} : à télécharger dans Mon argent.',
   'Votre relevé de {{mois}} est prêt.', 'Vendeur : relevé mensuel prêt, le 1er du mois (lot C3)')
on conflict (code) do nothing;

alter table public.orders
  add column receipt_reminders smallint not null default 0,
  add column receipt_reminded_at timestamptz;
comment on column public.orders.receipt_reminders is 'Rappels « J''ai bien reçu » envoyés au client (lot C3).';

-- Relevés déjà annoncés au vendeur : une notification par boutique et par mois.
create table private.statement_notices (
  shop_id    uuid not null references public.shops (id) on delete cascade,
  month      date not null,
  created_at timestamptz not null default now(),
  primary key (shop_id, month)
);

-- -----------------------------------------------------------------------------
-- 2. Catégorie obligatoire pour publier
-- -----------------------------------------------------------------------------
-- Au moment de la publication (création publiée ou passage à « En ligne »), pour une action d'une personne (vendeur
-- ou équipe) ; les reprises et les jeux d'essai passent. Une boutique rouverte remet ses articles en ligne sans
-- condition. Un article déjà en ligne sans catégorie reste en ligne : les éditeurs demandent la catégorie à sa
-- prochaine modification.
create or replace function private.require_category_to_publish()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status <> 'published' or new.category_id is not null or (select auth.uid()) is null then
    return new;
  end if;
  if tg_op = 'UPDATE' and (old.status = 'published' or (old.hidden_by_shop and not new.hidden_by_shop)) then
    return new;
  end if;
  raise exception 'Choisissez une catégorie pour publier cet article.' using errcode = '22023';
end;
$$;
create trigger products_require_category before insert or update of status on public.products
  for each row execute function private.require_category_to_publish();

-- Publication en lot : un article sans catégorie est laissé de côté, comme un article sans prix.
CREATE OR REPLACE FUNCTION public.admin_bulk_products(p_ids uuid[], p_action text, p_category_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_done integer := 0;
  v_skipped text[] := '{}';
  r public.products;
  v_new uuid;
  v_slug text;
  v_n integer;
begin
  if not private.has_permission('catalog.manage') and not exists (select private.my_shop_ids()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_ids is null or cardinality(p_ids) = 0 then
    raise exception 'Sélectionnez au moins un article.' using errcode = '22023';
  end if;
  if cardinality(p_ids) > 200 then
    raise exception 'Au plus 200 articles à la fois.' using errcode = '22023';
  end if;
  if exists (select 1 from public.products p where p.id = any(p_ids) and not private.can_edit_product(p.id)) then
    raise exception 'Un article choisi n''est pas à vous.' using errcode = '42501';
  end if;
  if p_action not in ('publish', 'draft', 'archive', 'category', 'duplicate') then
    raise exception 'Action inconnue.' using errcode = '22023';
  end if;
  if p_action = 'category' and p_category_id is not null
     and not exists (select 1 from public.categories where id = p_category_id) then
    raise exception 'Catégorie introuvable.' using errcode = 'P0002';
  end if;

  for r in select * from public.products where id = any(p_ids) order by name for update loop
    case p_action
      when 'publish' then
        if r.withdrawn_at is not null then
          v_skipped := v_skipped || r.name;
        elsif r.category_id is null then
          -- Lot C3 : pas de publication sans catégorie.
          v_skipped := v_skipped || r.name;
        elsif r.price_fcfa is null and not exists (select 1 from public.product_variants v
                                                where v.product_id = r.id and v.price_fcfa is not null) then
          v_skipped := v_skipped || r.name;
        elsif r.status <> 'published' then
          update public.products set status = 'published' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'draft' then
        if r.status <> 'draft' then
          update public.products set status = 'draft' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'archive' then
        if r.status <> 'archived' then
          update public.products set status = 'archived' where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'category' then
        if r.category_id is distinct from p_category_id then
          update public.products set category_id = p_category_id where id = r.id;
          v_done := v_done + 1;
        end if;
      when 'duplicate' then
        -- Un article retiré par BurkiBuy ne se recopie pas.
        if r.withdrawn_at is not null then
          v_skipped := v_skipped || r.name;
          continue;
        end if;
        v_n := 1;
        loop
          v_slug := left(r.slug, 70) || '-copie' || case when v_n > 1 then '-' || v_n else '' end;
          exit when not exists (select 1 from public.products where slug = v_slug);
          v_n := v_n + 1;
        end loop;
        insert into public.products (category_id, slug, name, description, product_kind, position, status, price_fcfa,
                                     promo_price_fcfa, promo_starts_at, promo_ends_at, is_test, shop_id)
        values (r.category_id, v_slug, left('Copie de ' || r.name, 120), r.description, r.product_kind, r.position,
                'draft', r.price_fcfa, r.promo_price_fcfa, r.promo_starts_at, r.promo_ends_at, r.is_test, r.shop_id)
        returning id into v_new;
        insert into public.product_variants (product_id, sku, size, color_name, color_hex, material, availability,
                                             position, price_fcfa, promo_price_fcfa)
        select v_new, v.sku || '-C' || upper(substr(replace(v_new::text, '-', ''), 1, 6)), v.size, v.color_name,
               v.color_hex, v.material, v.availability, v.position, v.price_fcfa, v.promo_price_fcfa
        from public.product_variants v
        where v.product_id = r.id and v.archived_at is null;
        v_done := v_done + 1;
    end case;
  end loop;
  return jsonb_build_object('done', v_done, 'skipped', to_jsonb(v_skipped));
end;
$function$;

-- -----------------------------------------------------------------------------
-- 3. Relevé mensuel
-- -----------------------------------------------------------------------------
-- Les chiffres viennent du grand livre des boutiques (comme Mon argent) : une vente compte le mois où elle est
-- inscrite (partie livrée et payée).
create or replace function private.shop_statement(p_shop_id uuid, p_month date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with b as (
    select date_trunc('month', p_month)::date as m_from,
           (date_trunc('month', p_month) + interval '1 month')::date as m_to
  ), l as (
    select l.* from public.shop_ledger l, b
    where l.shop_id = p_shop_id and l.created_at >= b.m_from and l.created_at < b.m_to
  ), bal as (
    select coalesce(sum(l.amount_fcfa), 0)::bigint as balance
    from public.shop_ledger l, b where l.shop_id = p_shop_id and l.created_at < b.m_to
  )
  select jsonb_build_object(
    'month', (select m_from from b),
    'to', (select m_to - 1 from b),
    'issued_on', (select m_to from b),
    'complete', (select m_to <= current_date from b),
    'shop', (select jsonb_build_object('name', s.name, 'city', s.city, 'district', s.district,
                      'owner', nullif(concat_ws(' ', p.last_name, p.first_name), ''),
                      'phone', coalesce(v.whatsapp_e164, p.whatsapp_e164))
             from public.shops s join public.shop_private v on v.shop_id = s.id
             left join public.profiles p on p.id = s.owner_id where s.id = p_shop_id),
    'totals', jsonb_build_object(
      'orders', (select count(distinct order_id) from l where kind = 'order'),
      'sales_fcfa', (select coalesce(sum(sales_fcfa), 0) from l),
      'delivery_fcfa', (select coalesce(sum(delivery_fcfa), 0) from l),
      'commission_fcfa', (select coalesce(sum(commission_fcfa), 0) from l),
      'cash_fcfa', (select coalesce(sum(cash_fcfa), 0) from l),
      'returns_fcfa', (select coalesce(sum(amount_fcfa), 0) from l where kind = 'return'),
      'payouts_fcfa', (select coalesce(-sum(amount_fcfa), 0) from l where kind in ('payout', 'payout_back')),
      'settlements_fcfa', (select coalesce(sum(amount_fcfa), 0) from l where kind = 'settlement'),
      'corrections_fcfa', (select coalesce(sum(amount_fcfa), 0) from l where kind = 'correction')),
    'balance_fcfa', (select balance from bal),
    'available_fcfa', (select greatest(balance, 0) from bal),
    'debt_fcfa', (select greatest(-balance, 0) from bal),
    'orders', (select coalesce(jsonb_agg(jsonb_build_object('number', o.number, 'date', x.created_at, 'sales_fcfa', x.sales,
                                                            'commission_fcfa', x.commission, 'delivery_fcfa', x.delivery,
                                                            'methods', x.methods) order by x.created_at), '[]')
               from (select l.order_id, min(l.created_at) as created_at, sum(l.sales_fcfa) as sales,
                            sum(l.commission_fcfa) as commission, sum(l.delivery_fcfa) as delivery,
                            (select coalesce(jsonb_agg(distinct pm.method), '[]') from public.payments pm
                             where pm.order_id = l.order_id and pm.voided_at is null) as methods
                     from l where l.kind = 'order' group by l.order_id) x
               join public.orders o on o.id = x.order_id),
    'payouts', (select coalesce(jsonb_agg(jsonb_build_object('number', p.number, 'date', p.decided_at, 'method', p.method,
                                                             'amount_fcfa', p.amount_fcfa) order by p.decided_at), '[]')
                from public.shop_payouts p, b
                where p.shop_id = p_shop_id and p.status = 'paid' and p.decided_at >= b.m_from and p.decided_at < b.m_to)
  )
$$;

-- Mois d'une boutique, du plus récent au plus ancien (24 au plus) : ventes et relevé prêt ou en cours.
create or replace function private.shop_statement_months(p_shop_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', m::date,
           'complete', (m + interval '1 month')::date <= current_date,
           'sales_fcfa', (select coalesce(sum(l.sales_fcfa), 0) from public.shop_ledger l
                          where l.shop_id = p_shop_id and l.created_at >= m and l.created_at < m + interval '1 month'))
         order by m desc), '[]')
  from public.shops s,
       generate_series(date_trunc('month', least(s.created_at, coalesce((select min(l.created_at) from public.shop_ledger l
                                                                         where l.shop_id = s.id), s.created_at))),
                       date_trunc('month', now()), interval '1 month') m
  where s.id = p_shop_id and m > date_trunc('month', now()) - interval '24 months'
$$;

-- Relevé d'un mois : le vendeur pour sa boutique (p_shop_id vide), l'équipe avec « Voir les boutiques ».
create or replace function public.shop_statement(p_shop_id uuid default null, p_month date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_shop uuid := coalesce(p_shop_id, private.my_shop_id());
begin
  if v_shop is null then
    raise exception 'Boutique introuvable.' using errcode = 'P0002';
  end if;
  if v_shop is distinct from private.my_shop_id() then
    perform private.require_permission('shops.read');
  end if;
  if p_month is null or date_trunc('month', p_month) > date_trunc('month', now())
     or not exists (select 1 from public.shops where id = v_shop) then
    raise exception 'Mois introuvable.' using errcode = '22023';
  end if;
  return private.shop_statement(v_shop, p_month);
end;
$$;

create or replace function public.my_shop_statements()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_shop uuid := private.my_shop_id();
begin
  if (select auth.uid()) is null or v_shop is null then
    raise exception 'Boutique introuvable.' using errcode = 'P0002';
  end if;
  return private.shop_statement_months(v_shop);
end;
$$;

-- -----------------------------------------------------------------------------
-- 4. Fiche d'une boutique (console)
-- -----------------------------------------------------------------------------
create or replace function public.admin_shop_sheet(p_shop_id uuid, p_period text default '30d')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_from timestamptz;
  v_to timestamptz := 'infinity';
  s public.shops;
begin
  perform private.require_permission('shops.read');
  select * into s from public.shops where id = p_shop_id;
  if not found then
    raise exception 'Boutique introuvable.' using errcode = 'P0002';
  end if;
  case p_period
    when '30d' then v_from := now() - interval '30 days';
    when 'month' then v_from := date_trunc('month', now());
    when 'last_month' then v_from := date_trunc('month', now()) - interval '1 month'; v_to := date_trunc('month', now());
    when 'year' then v_from := date_trunc('year', now());
    else raise exception 'Période inconnue.' using errcode = '22023';
  end case;
  return jsonb_build_object(
    'period', p_period,
    'owner', (select jsonb_build_object(
                'name', nullif(concat_ws(' ', p.last_name, p.first_name), ''),
                'email', coalesce(p.contact_email, u.email),
                'phone', coalesce(v.whatsapp_e164, p.whatsapp_e164),
                'incomplete', nullif(btrim(concat_ws(' ', p.last_name, p.first_name)), '') is null)
              from public.shop_private v
              left join public.profiles p on p.id = s.owner_id
              left join auth.users u on u.id = s.owner_id
              where v.shop_id = s.id and s.owner_id is not null),
    'figures', (select jsonb_build_object(
                  'sales_fcfa', coalesce(sum(l.sales_fcfa), 0),
                  'orders', count(distinct l.order_id) filter (where l.kind = 'order'),
                  'commission_fcfa', coalesce(sum(l.commission_fcfa), 0))
                from public.shop_ledger l
                where l.shop_id = s.id and l.created_at >= v_from and l.created_at < v_to)
               || (select jsonb_build_object('orders_total', count(*), 'cancelled', count(*) filter (where o.status = 'cancelled'))
                   from public.orders o where o.shop_id = s.id and o.created_at >= v_from and o.created_at < v_to)
               || (select jsonb_build_object('returns', count(*)) from public.return_requests r
                   join public.orders o on o.id = r.order_id
                   where o.shop_id = s.id and r.created_at >= v_from and r.created_at < v_to)
               || (select jsonb_build_object('rating', round(avg(r.rating)::numeric, 1), 'reviews', count(*))
                   from public.product_reviews r join public.products p on p.id = r.product_id
                   where p.shop_id = s.id and r.status = 'visible'),
    -- Rupture : article en ligne dont le stock disponible est à 0 (décision du 29/12/2026).
    'stockouts', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name), '[]')
                  from public.products p join public.product_stock st on st.product_id = p.id
                  where p.shop_id = s.id and p.status = 'published' and p.withdrawn_at is null
                    and st.on_hand - st.reserved <= 0),
    'statements', private.shop_statement_months(s.id),
    'history', private.shop_history(s.id, 100)
  );
end;
$$;

-- Historique d'une boutique, du plus récent au plus ancien : ouverture, état, badge, commission, qui livre,
-- paiement à la livraison, blocage, retraits envoyés, règlements vérifiés.
create or replace function private.shop_history(p_shop_id uuid, p_limit integer)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(to_jsonb(h) order by h.at desc), '[]') from (
    select * from (
      select s.created_at as at, 'opened'::text as kind, null::jsonb as data, s.owner_id as actor
      from public.shops s where s.id = p_shop_id
      union all
      select a.created_at, case a.action when 'update' then 'status' else a.action end,
             case a.action when 'update' then jsonb_build_object('from', a.before ->> 'status', 'to', a.after ->> 'status')
                           else a.after end,
             a.actor_id
      from private.audit_logs a
      where a.entity = 'public.shops' and a.entity_id = p_shop_id::text
        and (a.action in ('commission', 'cod', 'carrier', 'debt_blocked', 'debt_reopened', 'badge_approved',
                          'badge_rejected', 'badge_request')
             or (a.action = 'update' and a.before ->> 'status' is distinct from a.after ->> 'status'))
      union all
      select p.decided_at, 'payout_paid', jsonb_build_object('amount_fcfa', p.amount_fcfa, 'number', p.number), p.decided_by
      from public.shop_payouts p where p.shop_id = p_shop_id and p.status = 'paid'
      union all
      select t.decided_at, 'settlement', jsonb_build_object('amount_fcfa', t.amount_fcfa), t.decided_by
      from public.shop_settlements t where t.shop_id = p_shop_id and t.status = 'accepted'
    ) e
    order by e.at desc
    limit greatest(coalesce(p_limit, 50), 1)
  ) x
  cross join lateral (
    select x.at, x.kind, x.data, nullif(concat_ws(' ', pr.last_name, pr.first_name), '') as by
    from (select 1) one left join public.profiles pr on pr.id = x.actor
  ) h
$$;

-- -----------------------------------------------------------------------------
-- 5. Tâches : rappels « J'ai bien reçu », relevés prêts le 1er du mois
-- -----------------------------------------------------------------------------
create or replace function private.order_handed_at(p_order_id uuid)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select min(e.created_at) from public.order_events e
  where e.order_id = p_order_id and e.to_status in ('delivered', 'collected') and e.from_status is distinct from e.to_status
$$;

create or replace function private.send_receipt_reminders()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_first integer := greatest(private.setting_int('orders.receipt_remind_hours', 24), 1);
  v_again integer := greatest(private.setting_int('orders.receipt_remind_again_hours', 48), 0);
  v_sent integer := 0;
  r record;
begin
  if coalesce((select value from public.app_settings where key = 'orders.receipt_reminder'), 'true'::jsonb) <> 'true'::jsonb then
    return 0;
  end if;
  for r in
    select o.id, o.number, o.owner_id, o.receipt_reminders, h.handed_at, s.name as shop
    from public.orders o
    join public.shops s on s.id = o.shop_id
    cross join lateral (select private.order_handed_at(o.id) as handed_at) h
    where o.status in ('delivered', 'collected', 'closed') and o.received_confirmed_at is null and o.owner_id is not null
      and h.handed_at is not null
      and ((o.receipt_reminders = 0 and h.handed_at <= now() - make_interval(hours => v_first)
            -- Pas de rappel pour une remise ancienne (mise en service, tâche arrêtée) : un jour de marge.
            and h.handed_at > now() - make_interval(hours => v_first + 24))
        or (o.receipt_reminders = 1 and v_again > v_first and h.handed_at <= now() - make_interval(hours => v_again)
            and h.handed_at > now() - make_interval(hours => v_again + 24)))
    for update of o skip locked
  loop
    update public.orders set receipt_reminders = receipt_reminders + 1, receipt_reminded_at = now() where id = r.id;
    perform private.notify(r.owner_id, 'order.receipt_reminder', jsonb_build_object('numero', r.number, 'boutique', r.shop),
      jsonb_build_object('route', '/commandes/' || r.id, 'order_id', r.id), null);
    v_sent := v_sent + 1;
  end loop;
  return v_sent;
end;
$$;

create or replace function private.send_statement_notices(p_today date default current_date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_month date := (date_trunc('month', p_today) - interval '1 month')::date;
  v_label text := (array['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre',
                          'novembre', 'décembre'])[extract(month from v_month)::int] || ' ' || extract(year from v_month)::int;
  v_sent integer := 0;
  r record;
begin
  -- Les trois premiers jours du mois seulement : une tâche arrêtée n'envoie pas un vieux relevé.
  if extract(day from p_today) > 3 then
    return 0;
  end if;
  for r in
    with due as (
      select s.id, s.owner_id from public.shops s
      where not s.is_platform and s.owner_id is not null and s.status <> 'closed'
        and exists (select 1 from public.shop_ledger l where l.shop_id = s.id
                    and l.created_at >= v_month and l.created_at < v_month + interval '1 month')
    ), ins as (
      insert into private.statement_notices (shop_id, month)
      select id, v_month from due on conflict do nothing returning shop_id
    )
    select d.owner_id from ins join due d on d.id = ins.shop_id
  loop
    perform private.notify(r.owner_id, 'shop.statement_ready', jsonb_build_object('mois', v_label),
      jsonb_build_object('route', '/ma-boutique/argent'), null);
    v_sent := v_sent + 1;
  end loop;
  return v_sent;
end;
$$;

create or replace function private.watch_marketplace()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.send_receipt_reminders();
  perform private.send_statement_notices();
end;
$$;

-- -----------------------------------------------------------------------------
-- 6. Droits
-- -----------------------------------------------------------------------------
revoke all on table private.statement_notices from public, anon, authenticated;
do $$
declare
  f record;
begin
  for f in (select p.oid::regprocedure::text as sig, n.nspname as ns from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where (n.nspname = 'private' and p.proname in ('require_category_to_publish', 'shop_statement', 'shop_statement_months',
                                                           'shop_history', 'order_handed_at', 'send_receipt_reminders',
                                                           'send_statement_notices', 'watch_marketplace'))
               or (n.nspname = 'public' and p.proname in ('shop_statement', 'my_shop_statements', 'admin_shop_sheet'))) loop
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
    perform cron.schedule('burkibuy-place-de-marche', '*/10 * * * *', 'select private.watch_marketplace()');
  end if;
exception when others then
  raise warning 'Rappels et relevés non programmés : %', sqlerrm;
end;
$$;
