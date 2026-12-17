-- Lot F2 (maquettes F2 validées le 17/12/2026 : « Vas-y », décision D76) : réglages figés rendus modifiables.
-- 1. Nouveaux réglages (console › Paramètres) : retours (délai, conditions, activés), envoi des captures,
--    garanties de l'accueil, textes de la fiche, tailles et teintes proposées, seuils clients (fidèle, à relancer),
--    seuils du rapport, identité de la boutique (reçus). Les délais de livraison, messages rapides, FAQ et paiement
--    mobile existaient déjà : ils reçoivent leurs écrans (Web et Android).
-- 2. Les règles serveur lisent ces réglages : délai de retour, captures, fidélité, relance, en-tête des reçus.

insert into private.setting_specs (key, kind, is_public, label) values
  ('returns.enabled', 'boolean', true, 'Retours acceptés'),
  ('returns.window_days', 'integer', true, 'Délai de retour (jours après la réception)'),
  ('returns.conditions', 'text', true, 'Conditions de retour montrées au client'),
  ('payments.proofs_enabled', 'boolean', true, 'Envoi des captures de paiement'),
  ('home.guarantees', 'json', true, 'Garanties de l''accueil'),
  ('product.reassurance', 'json', true, 'Textes rassurants de la fiche article'),
  ('catalog.sizes', 'string_list', true, 'Tailles proposées'),
  ('catalog.color_palette', 'string_list', true, 'Teintes proposées'),
  ('customers.loyal_min_orders', 'integer', true, 'Client fidèle à partir de (commandes)'),
  ('customers.relaunch_days', 'integer', true, 'Client à relancer après (jours sans commande)'),
  ('stats.growth_threshold', 'integer', true, 'Article en forte hausse à partir de (%)'),
  ('stats.cancel_threshold', 'integer', true, 'Annulations à surveiller à partir de (%)'),
  ('shop.identity', 'json', true, 'Identité de la boutique')
on conflict (key) do nothing;

-- Valeurs de départ : celles qui étaient écrites dans le code. RCCM, IFU et adresse : vides (non fournis, D38).
insert into public.app_settings (key, value, is_public) values
  ('returns.enabled', 'true', true),
  ('returns.window_days', '7', true),
  ('returns.conditions', to_jsonb('Article non porté, non lavé, avec ses étiquettes.'::text), true),
  ('payments.proofs_enabled', 'true', true),
  ('home.guarantees', '[{"icon": "cash", "text": "Paiement à la livraison", "enabled": true},
                        {"icon": "return", "text": "Retour sous {jours_retour} jours", "enabled": true},
                        {"icon": "truck", "text": "Livré en 24 à 48 h", "enabled": true}]', true),
  ('product.reassurance', '[{"title": "Paiement à la réception ou par Orange Money / Moov Money",
                             "subtitle": "Espèces à la livraison, ou paiement mobile avec capture de la transaction"},
                            {"title": "Retour ou échange sous {jours_retour} jours",
                             "subtitle": "Article non porté, avec étiquettes · voir les conditions"},
                            {"title": "Achat protégé",
                             "subtitle": "Article défectueux ou non conforme : échangé ou remboursé"}]', true),
  ('catalog.sizes', '["S", "M", "L", "XL", "XXL", "XXXL", "XXXXL"]', true),
  ('catalog.color_palette', '["#111827", "#FFFFFF", "#6B7280", "#DC2626", "#F97316", "#FACC15", "#16A34A", "#0EA5E9",
                              "#1D4ED8", "#7C3AED", "#DB2777", "#92400E"]', true),
  ('customers.loyal_min_orders', '2', true),
  ('customers.relaunch_days', '60', true),
  ('stats.growth_threshold', '10', true),
  ('stats.cancel_threshold', '10', true),
  ('shop.identity', '{"name": "MON MOOD.", "address": null, "city": null, "phone": null, "rccm": null, "ifu": null,
                      "receipt_footer": null, "show_whatsapp": true}', true)
on conflict (key) do nothing;

-- Réglage entier (valeur par défaut si absent ou invalide).
create or replace function private.setting_int(p_key text, p_default integer)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::integer end
                   from public.app_settings where key = p_key), p_default);
$$;
revoke all on function private.setting_int(text, integer) from public, anon, authenticated;

-- En-tête des reçus : identité de la boutique ; un champ vide est absent (rien n'est inventé).
create or replace function private.shop_identity()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with i as (select coalesce((select value from public.app_settings where key = 'shop.identity'), '{}'::jsonb) as v)
  select jsonb_strip_nulls(jsonb_build_object(
    'name', coalesce(nullif(btrim(v ->> 'name'), ''), 'MON MOOD.'),
    'address', nullif(btrim(v ->> 'address'), ''),
    'city', nullif(btrim(v ->> 'city'), ''),
    'phone', nullif(btrim(v ->> 'phone'), ''),
    'rccm', nullif(btrim(v ->> 'rccm'), ''),
    'ifu', nullif(btrim(v ->> 'ifu'), ''),
    'footer', nullif(btrim(v ->> 'receipt_footer'), ''),
    'whatsapp', case when coalesce((v ->> 'show_whatsapp')::boolean, true)
                     then (select nullif(value #>> '{}', '') from public.app_settings where key = 'support.whatsapp_e164') end))
  from i;
$$;
revoke all on function private.shop_identity() from public, anon, authenticated;

-- private.stats_summary : reprise de 20261216210000_statistiques.sql
create or replace function private.stats_summary(p_from date, p_to date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with o as (
    select x.* from public.orders x where private.local_day(x.created_at) between p_from and p_to
  ), ok as (
    select * from o where status not in ('cancelled')
  ), firsts as (
    select owner_id, min(created_at) as first_at from public.orders
    where status <> 'cancelled' and owner_id is not null group by owner_id
  ), active as (
    select distinct owner_id from ok where owner_id is not null
  ), counts as (
    select owner_id, count(*) as n from public.orders
    where status <> 'cancelled' and owner_id is not null and private.local_day(created_at) <= p_to group by owner_id
  ), handed as (
    select e.order_id, min(e.created_at) as at from public.order_events e
    where e.to_status in ('delivered', 'collected') group by e.order_id
  ), confirmed as (
    select e.order_id, min(e.created_at) as at from public.order_events e where e.to_status = 'approved' group by e.order_id
  )
  select jsonb_build_object(
    'orders', (select count(*) from o),
    'cancelled', (select count(*) from o where status = 'cancelled'),
    'ordered_fcfa', (select coalesce(sum(total_fcfa), 0) from ok),
    'cashed_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                    where p.voided_at is null and private.local_day(p.received_at) between p_from and p_to),
    'items_sold', (select coalesce(sum(i.quantity), 0) from public.order_items i join ok on ok.id = i.order_id),
    'active_customers', (select count(*) from active),
    'new_customers', (select count(*) from firsts f
                      where private.local_day(f.first_at) between p_from and p_to),
    'returning_customers', (select count(*) from active a join counts c using (owner_id) where c.n >= private.setting_int('customers.loyal_min_orders', 2)),
    'guest_customers', (select count(*) from active a join auth.users u on u.id = a.owner_id where u.is_anonymous),
    'confirm_minutes', (select round(avg(extract(epoch from (c.at - ok.created_at)) / 60))
                        from ok join confirmed c on c.order_id = ok.id),
    'handover_days', (select round((avg(extract(epoch from (h.at - x.created_at)) / 86400))::numeric, 1)
                      from handed h join public.orders x on x.id = h.order_id
                      where private.local_day(h.at) between p_from and p_to),
    'proofs_reviewed', (select count(*) from public.payment_proofs pp
                        where pp.reviewed_at is not null and private.local_day(pp.reviewed_at) between p_from and p_to),
    'proofs_fast', (select count(*) from public.payment_proofs pp
                    where pp.reviewed_at is not null and private.local_day(pp.reviewed_at) between p_from and p_to
                      and pp.reviewed_at - pp.created_at <= interval '1 hour'),
    'returns', (select count(*) from public.return_requests r where private.local_day(r.created_at) between p_from and p_to),
    'reviews', (select count(*) from public.product_reviews v
                where v.status = 'visible' and private.local_day(v.created_at) between p_from and p_to),
    'reviewers', (select count(distinct v.user_id) from public.product_reviews v
                  where v.status = 'visible' and private.local_day(v.created_at) between p_from and p_to),
    'rating', (select round(avg(v.rating)::numeric, 1) from public.product_reviews v
               where v.status = 'visible' and private.local_day(v.created_at) between p_from and p_to)
  )
$$;

-- public.admin_stats : reprise de 20261216230000_stock_global.sql
create or replace function public.admin_stats(p_from date default null, p_to date default null, p_group text default 'day')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_today date := private.local_day(now());
  v_to date := coalesce(p_to, v_today);
  v_from date := coalesce(p_from, coalesce(p_to, v_today) - 6);
  v_len integer;
  v_prev_from date;
  v_prev_to date;
  v_finance boolean := private.has_permission('stats.finance');
  v_people boolean := private.has_permission('customers.read');
  v_cur jsonb;
  v_prev jsonb;
  v_result jsonb;
begin
  if not (private.has_permission('stats.read') or private.has_permission('orders.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_from > v_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if v_to - v_from > 366 then
    raise exception 'Choisissez une période d''un an au plus.' using errcode = '22023';
  end if;
  if p_group not in ('day', 'week', 'month') then
    raise exception 'Regroupement inconnu.' using errcode = '22023';
  end if;
  v_len := v_to - v_from + 1;
  v_prev_to := v_from - 1;
  v_prev_from := v_from - v_len;
  v_cur := private.stats_summary(v_from, v_to);
  v_prev := private.stats_summary(v_prev_from, v_prev_to);

  with ok as (
    select o.* from public.orders o
    where o.status <> 'cancelled' and private.local_day(o.created_at) between v_from and v_to
  ), ok_prev as (
    select o.* from public.orders o
    where o.status <> 'cancelled' and private.local_day(o.created_at) between v_prev_from and v_prev_to
  ), buckets as (
    select (case p_group when 'day' then d::date
                         when 'week' then date_trunc('week', d)::date
                         else date_trunc('month', d)::date end) as b
    from generate_series(v_from, v_to, interval '1 day') d
    group by 1
  ), series as (
    select b.b,
      (select count(*) from ok where (case p_group when 'day' then private.local_day(ok.created_at)
                                                     when 'week' then date_trunc('week', private.local_day(ok.created_at))::date
                                                     else date_trunc('month', private.local_day(ok.created_at))::date end) = b.b) as orders,
      (select coalesce(sum(ok.total_fcfa), 0) from ok where (case p_group when 'day' then private.local_day(ok.created_at)
                                                     when 'week' then date_trunc('week', private.local_day(ok.created_at))::date
                                                     else date_trunc('month', private.local_day(ok.created_at))::date end) = b.b) as ordered,
      (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
       where p.voided_at is null and private.local_day(p.received_at) between v_from and v_to
         and (case p_group when 'day' then private.local_day(p.received_at)
                           when 'week' then date_trunc('week', private.local_day(p.received_at))::date
                           else date_trunc('month', private.local_day(p.received_at))::date end) = b.b) as cashed
    from buckets b
  ), items as (
    select i.product_id, coalesce(i.product_name, i.title) as name, c.name as category, i.quantity, i.total_fcfa
    from public.order_items i join ok on ok.id = i.order_id
    left join public.products pr on pr.id = i.product_id
    left join public.categories c on c.id = pr.category_id
  ), items_prev as (
    select i.product_id, i.quantity from public.order_items i join ok_prev on ok_prev.id = i.order_id
  ), open_orders as (
    select o.id, o.number, o.owner_id, o.status, o.total_fcfa - coalesce((select sum(p.amount_fcfa) from public.payments p
                                                    where p.order_id = o.id and p.voided_at is null), 0) as balance
    from public.orders o where o.status not in ('cancelled', 'returned', 'closed')
  ), last_orders as (
    select owner_id, max(created_at) as last_at, count(*) as n from public.orders
    where status <> 'cancelled' and owner_id is not null group by owner_id
  ), gaps as (
    select extract(epoch from (created_at - lag(created_at) over (partition by owner_id order by created_at))) / 86400 as gap
    from public.orders where status <> 'cancelled' and owner_id is not null and private.local_day(created_at) <= v_to
  ), firsts as (
    select owner_id, min(created_at) as first_at from public.orders
    where status <> 'cancelled' and owner_id is not null group by owner_id
  )
  select jsonb_build_object(
    'from', v_from, 'to', v_to, 'prev_from', v_prev_from, 'prev_to', v_prev_to, 'group', p_group,
    'can_finance', v_finance, 'can_people', v_people,
    'stock_alerts', case when private.has_permission('stock.read') then (
      select jsonb_build_object('count', count(*), 'out', count(*) filter (where available <= 0))
      from (select coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) as available, coalesce(s.reorder_threshold, 0) as threshold
            from public.products p left join public.product_stock s on s.product_id = p.id
            where p.status <> 'archived') a
      where available <= threshold) end,
    'current', v_cur, 'previous', v_prev,
    'series', (select coalesce(jsonb_agg(jsonb_build_object('at', s.b, 'orders', s.orders,
                 'ordered_fcfa', case when v_finance then s.ordered end, 'cashed_fcfa', case when v_finance then s.cashed end)
                 order by s.b), '[]') from series s),
    'by_method', case when v_finance then (select coalesce(jsonb_object_agg(m, total), '{}') from (
                   select p.method::text as m, sum(p.amount_fcfa) as total from public.payments p
                   where p.voided_at is null and private.local_day(p.received_at) between v_from and v_to group by 1) x) end,
    'outstanding_fcfa', case when v_finance then (select coalesce(sum(balance), 0) from open_orders where balance > 0) end,
    'handed_over_unpaid_fcfa', case when v_finance then (select coalesce(sum(balance), 0) from open_orders
                                                         where balance > 0 and status in ('delivered', 'collected')) end,
    'by_category', (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'quantity', q,
                      'amount_fcfa', case when v_finance then a end) order by a desc), '[]')
                    from (select coalesce(category, 'Sans catégorie') as name, sum(quantity) as q, sum(total_fcfa) as a
                          from items group by 1) x),
    'top_products', (select coalesce(jsonb_agg(jsonb_build_object('product_id', product_id, 'name', name, 'quantity', q,
                       'amount_fcfa', case when v_finance then a end,
                       'previous_quantity', (select coalesce(sum(ip.quantity), 0) from items_prev ip where ip.product_id = x.product_id))
                       order by q desc, a desc), '[]')
                     from (select product_id, min(name) as name, sum(quantity) as q, sum(total_fcfa) as a
                           from items group by product_id order by 3 desc, 4 desc limit 10) x),
    'fulfillment', jsonb_build_object('delivery', (select count(*) from ok where fulfillment = 'delivery'),
                                      'pickup', (select count(*) from ok where fulfillment = 'pickup')),
    'districts', (select coalesce(jsonb_agg(jsonb_build_object('name', d, 'orders', n) order by n desc), '[]')
                  from (select coalesce(nullif(address ->> 'district', ''), address ->> 'city') as d, count(*) as n
                        from ok where fulfillment = 'delivery' and address is not null group by 1
                        having coalesce(nullif(address ->> 'district', ''), address ->> 'city') is not null
                        order by 2 desc limit 6) x),
    'heatmap', (select coalesce(jsonb_agg(jsonb_build_object('dow', dow, 'slot', slot, 'orders', n)), '[]')
                from (select extract(isodow from o.created_at at time zone 'Africa/Ouagadougou')::int as dow,
                             (extract(hour from o.created_at at time zone 'Africa/Ouagadougou')::int / 3) as slot, count(*) as n
                      from ok o group by 1, 2) x),
    'cancel_reason', (select e.comment from public.order_events e
                      where e.to_status = 'cancelled' and nullif(trim(e.comment), '') is not null
                        and private.local_day(e.created_at) between v_from and v_to
                      group by e.comment order by count(*) desc, max(e.created_at) desc limit 1),
    'new_by_week', (select coalesce(jsonb_agg(jsonb_build_object('week', w, 'customers',
                      (select count(*) from firsts f where date_trunc('week', private.local_day(f.first_at))::date = w)) order by w), '[]')
                    from (select date_trunc('week', v_to - 7 * g)::date as w from generate_series(0, 7) g) x),
    'habits', jsonb_build_object(
      'days_between_orders', (select round(avg(gap)::numeric, 0) from gaps where gap is not null),
      'orders_per_customer', (select round((count(*)::numeric / nullif(count(distinct owner_id), 0)), 1) from ok where owner_id is not null),
      'basket_new_fcfa', case when v_finance then (select round(avg(ok.total_fcfa)) from ok join firsts f on f.owner_id = ok.owner_id
                                                   where private.local_day(f.first_at) between v_from and v_to) end,
      'basket_returning_fcfa', case when v_finance then (select round(avg(ok.total_fcfa)) from ok join firsts f on f.owner_id = ok.owner_id
                                                         where private.local_day(f.first_at) < v_from) end),
    'top_customers', case when v_people then (select coalesce(jsonb_agg(jsonb_build_object('id', owner_id, 'name', private.person_name(owner_id),
                       'orders', n, 'amount_fcfa', case when v_finance then a end) order by a desc), '[]')
                     from (select owner_id, count(*) as n, sum(total_fcfa) as a from ok where owner_id is not null
                           group by owner_id order by 3 desc limit 5) x) end,
    'to_relaunch', case when v_people then (select coalesce(jsonb_agg(jsonb_build_object('id', l.owner_id, 'name', private.person_name(l.owner_id),
                       'orders', l.n, 'days', v_today - private.local_day(l.last_at),
                       'whatsapp', coalesce(pf.whatsapp_e164,
                         (select o.contact_phone from public.orders o where o.owner_id = l.owner_id order by o.created_at desc limit 1)))
                       order by l.last_at desc), '[]')
                     from (select * from last_orders where private.local_day(last_at) < v_today - private.setting_int('customers.relaunch_days', 60) order by last_at desc limit 10) l
                     left join public.profiles pf on pf.id = l.owner_id) end,
    'dues', case when v_people and v_finance then (select coalesce(jsonb_agg(jsonb_build_object('order_id', id, 'number', number,
                  'name', private.person_name(owner_id), 'status', status, 'balance_fcfa', balance) order by balance desc), '[]')
                from (select * from open_orders where balance > 0 order by balance desc limit 10) x) end
  ) into v_result;
  return v_result;
end;
$$;

-- private.customer_insights : reprise de 20261216140000_ecrans_v4.sql
create or replace function private.customer_insights(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with o as (select * from public.orders where owner_id = p_user_id and status <> 'cancelled')
  select jsonb_build_object(
    'avg_basket_fcfa', (select round(avg(total_fcfa))::integer from o),
    'preferred_payment', (select p.method::text from public.payments p join o on o.id = p.order_id
                          where p.voided_at is null group by p.method order by count(*) desc, max(p.received_at) desc limit 1),
    'sizes', (select coalesce(jsonb_agg(s order by n desc, s), '[]') from (
                select l.size as s, sum(l.quantity) as n from public.order_item_lines l
                join public.order_items i on i.id = l.order_item_id join o on o.id = i.order_id
                where l.size is not null group by l.size order by n desc limit 4) x),
    'top_category', (select c.name from public.order_items i join o on o.id = i.order_id
                     join public.products p on p.id = i.product_id join public.categories c on c.id = p.category_id
                     group by c.name order by sum(i.quantity) desc limit 1),
    'loyal', (select count(*) >= private.setting_int('customers.loyal_min_orders', 2) from o)
  );
$$;

-- public.customer_kpis : reprise de 20261216150000_commande_sans_compte.sql
create or replace function public.customer_kpis()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (
    select jsonb_build_object(
      'total', count(*),
      'new_7d', count(*) filter (where p.created_at >= now() - interval '7 days'),
      'loyal', count(*) filter (where (select count(*) from public.orders o
                                       where o.owner_id = p.id and o.status <> 'cancelled') >= private.setting_int('customers.loyal_min_orders', 2)))
    from public.profiles p
    where not exists (select 1 from public.user_roles ur where ur.user_id = p.id)
      and private.visible_person(p.id)
  );
end;
$$;

-- public.create_return_request : reprise de 20261216080000_compte_v2.sql
create or replace function public.create_return_request(p_order_item_id uuid, p_reason text, p_wish text,
                                                        p_description text default null, p_photo_path text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_received timestamptz;
  v_id uuid;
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
  if coalesce(v_received, v_order.updated_at) < now() - make_interval(days => private.setting_int('returns.window_days', 7)) then
    raise exception 'Le délai de % jours après la réception est dépassé. Contactez la boutique.',
      private.setting_int('returns.window_days', 7) using errcode = '22023';
  end if;
  if exists (select 1 from public.return_requests where order_item_id = p_order_item_id and status in ('pending', 'accepted')) then
    raise exception 'Une demande est déjà en cours pour cet article.' using errcode = '22023';
  end if;
  if p_photo_path is not null and split_part(p_photo_path, '/', 1) <> v_order.id::text then
    raise exception 'Photo invalide.' using errcode = '22023';
  end if;
  insert into public.return_requests (order_id, order_item_id, reason, wish, description, photo_path)
  values (v_order.id, p_order_item_id, p_reason, p_wish, nullif(btrim(p_description), ''), p_photo_path)
  returning id into v_id;
  for u in select private.users_with_permission('orders.manage') loop
    perform private.notify(u, 'team.return_request',
      jsonb_build_object('numero', v_order.number, 'motif', case p_reason when 'defective' then 'article défectueux'
        when 'not_conforming' then 'article non conforme' else 'taille qui ne convient pas' end),
      jsonb_build_object('route', '/admin/retours'));
  end loop;
  return v_id;
end;
$$;

-- public.submit_payment_proof : reprise de 20261216060000_paiement_capture.sql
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
  if not coalesce((select value = 'true'::jsonb from public.app_settings where key = 'payments.proofs_enabled'), true) then
    raise exception 'L''envoi de captures n''est pas proposé par la boutique.' using errcode = '22023';
  end if;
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

-- public.get_receipt : reprise de 20261216180000_recu_pdf.sql
create or replace function public.get_receipt(p_payment_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_pay public.payments;
  v_order public.orders;
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  select * into v_pay from public.payments where id = p_payment_id;
  if not found then
    raise exception 'Reçu introuvable.' using errcode = 'P0002';
  end if;
  select * into v_order from public.orders where id = v_pay.order_id;
  if v_order.owner_id is distinct from auth.uid()
     and not (private.has_permission('orders.read') or private.has_permission('payments.record')
              or private.has_permission('payments.void')) then
    raise exception 'Reçu introuvable.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'shop', private.shop_identity(),
    'receipt_number', v_pay.receipt_number,
    'received_at', v_pay.received_at,
    'amount_fcfa', v_pay.amount_fcfa,
    'method', v_pay.method,
    'reference', v_pay.reference,
    'voided', v_pay.voided_at is not null,
    'void_reason', v_pay.void_reason,
    'received_by', (select private.person_name(v_pay.received_by)),
    'order', jsonb_build_object(
      'number', v_order.number,
      'created_at', v_order.created_at,
      'fulfillment', v_order.fulfillment,
      'items_total_fcfa', v_order.items_total_fcfa,
      'delivery_fee_fcfa', v_order.delivery_fee_fcfa,
      'total_fcfa', v_order.total_fcfa,
      'customer', coalesce(private.person_name(v_order.owner_id), 'Client'),
      'phone', v_order.contact_phone,
      'items', (select coalesce(jsonb_agg(jsonb_build_object('title', i.title, 'quantity', i.quantity,
                                                             'total_fcfa', i.total_fcfa) order by i.position), '[]')
                from public.order_items i where i.order_id = v_order.id)),
    -- Payé et reste à la date du reçu (encaissements non annulés reçus jusqu'à lui) et aujourd'hui.
    'paid_at_receipt_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                             where p.order_id = v_order.id and p.voided_at is null and p.received_at <= v_pay.received_at),
    'paid_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                  where p.order_id = v_order.id and p.voided_at is null)
  );
end;
$$;
