-- Lot 5 (maquettes L5-1 à L5-22 validées le 30/12/2026, sauf L5-12) : livraison offerte, commande minimum, heures de
-- service, commission par catégorie, bandeau, maintenance, alertes de l'équipe, préférences du client et sexe facultatif.

-- 1. Colonnes -----------------------------------------------------------------------------------------------------
alter table public.profiles add column if not exists gender text check (gender in ('female', 'male'));
grant update (gender) on public.profiles to authenticated;

-- Préférences fines : clés coupées par la personne (client ou équipe).
alter table public.notification_preferences add column if not exists muted text[] not null default '{}';
-- « Promotions » couvrait aussi les favoris et les points : le choix déjà fait est gardé.
update public.notification_preferences set muted = case when promotions then '{}'::text[] else array['favorites', 'points'] end || case when orders then '{}'::text[] else array['payments'] end
where muted = '{}' and (not promotions or not orders);

-- Livraison offerte : le client ne paie rien, le livreur garde ses frais, payés par BurkiBuy ou par la boutique.
alter table public.orders
  add column if not exists delivery_offered_fcfa integer not null default 0 check (delivery_offered_fcfa >= 0),
  add column if not exists delivery_offered_by text check (delivery_offered_by in ('platform', 'shop'));
-- Commission article par article ; celle de la commande est leur moyenne, d'où plus de décimales.
alter table public.orders alter column commission_rate type numeric(10, 7);
alter table public.order_items add column if not exists commission_rate numeric(5, 2) check (commission_rate between 0 and 100);

create table if not exists private.category_commissions (
  category_id uuid primary key references public.categories (id) on delete cascade,
  rate numeric(5, 2) not null check (rate between 0 and 100),
  updated_at timestamptz not null default now()
);
create table if not exists private.team_digests (day date primary key, sent_at timestamptz not null default now(), recipients integer not null default 0);

-- 2. Réglages -----------------------------------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values
  ('delivery.free_enabled', 'boolean', true, 'Livraison offerte'),
  ('delivery.free_min', 'money', true, 'Livraison offerte dès (F)'),
  ('delivery.free_cities', 'string_list', true, 'Villes de la livraison offerte'),
  ('delivery.free_payer', 'text', false, 'Qui paie la livraison offerte'),
  ('delivery.service_hours', 'json', true, 'Heures de service'),
  ('delivery.holidays', 'json', true, 'Jours fériés'),
  ('orders.min_shop_amount', 'money', true, 'Commande minimum par boutique (F)'),
  ('app.notice', 'json', true, 'Bandeau d''information'),
  ('app.maintenance', 'json', true, 'Mode maintenance'),
  ('team.alerts', 'json', false, 'Alertes de l''équipe'),
  ('team.digest_enabled', 'boolean', false, 'Résumé du soir'),
  ('team.digest_hour', 'integer', false, 'Heure du résumé du soir')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('delivery.free_enabled', 'false', true), ('delivery.free_min', '25000', true), ('delivery.free_cities', '[]', true),
  ('delivery.free_payer', '"platform"', false), ('delivery.service_hours', '{}', true), ('delivery.holidays', '[]', true),
  ('orders.min_shop_amount', '0', true),
  ('app.notice', '{"on": false, "text": "", "color": "yellow", "link": "none"}', true),
  ('app.maintenance', '{"on": false, "message": "BurkiBuy s''améliore. Nous revenons très vite."}', true),
  ('team.alerts', '{"order_new": ["super_admin", "manager"], "order_late": ["super_admin", "manager"], "delivery": ["super_admin", "manager", "livraison"],
    "return": ["super_admin", "manager"], "proof": ["super_admin", "manager", "caissier"], "payout": ["super_admin", "caissier"],
    "payout_late": ["super_admin", "caissier"], "shop_check": ["super_admin", "manager"], "report": ["super_admin", "manager"],
    "review_low": ["super_admin", "manager"], "stock_out": ["super_admin", "manager"]}', false),
  ('team.digest_enabled', 'true', false), ('team.digest_hour', '19', false)
on conflict (key) do nothing;

-- Contenu des réglages composés : vérifié ici, quel que soit l'écran qui les enregistre.
create or replace function private.check_lot5_setting() returns trigger language plpgsql security definer set search_path to '' as $$
declare
  v jsonb := new.value;
  e record;
  v_from timestamptz;
  v_to timestamptz;
begin
  case new.key
    when 'delivery.free_payer' then
      if v not in ('"platform"', '"shop"') then raise exception 'Choisissez qui paie le livreur : BurkiBuy ou la boutique.' using errcode = '22023'; end if;
    when 'team.digest_hour' then
      if (v #>> '{}')::integer > 23 then raise exception 'Heure du résumé : de 0 à 23.' using errcode = '22023'; end if;
    when 'delivery.service_hours' then
      if jsonb_typeof(v) <> 'object' then raise exception 'Heures de service invalides.' using errcode = '22023'; end if;
      for e in select * from jsonb_each(v) loop
        if e.key !~ '^[1-7]$' or jsonb_typeof(e.value) <> 'array' or jsonb_array_length(e.value) <> 2
           or (e.value ->> 0) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or (e.value ->> 1) !~ '^(([01][0-9]|2[0-3]):[0-5][0-9]|24:00)$'
           or (e.value ->> 0) >= (e.value ->> 1) then
          raise exception 'Heures de service : l''heure de fin doit suivre l''heure de début.' using errcode = '22023';
        end if;
      end loop;
    when 'delivery.holidays' then
      if jsonb_typeof(v) <> 'array' or jsonb_array_length(v) > 100 then raise exception 'Jours fériés invalides.' using errcode = '22023'; end if;
      for e in select value from jsonb_array_elements(v) loop
        if coalesce(e.value ->> 'date', '') !~ '^\d{4}-\d{2}-\d{2}$' or char_length(coalesce(e.value ->> 'name', '')) > 60 then
          raise exception 'Jour férié : indiquez une date.' using errcode = '22023';
        end if;
        perform (e.value ->> 'date')::date;
      end loop;
    when 'app.notice' then
      if jsonb_typeof(v) <> 'object' or char_length(coalesce(v ->> 'text', '')) > 160 then
        raise exception 'Bandeau : 160 caractères au plus.' using errcode = '22023';
      end if;
      if coalesce((v ->> 'on')::boolean, false) and btrim(coalesce(v ->> 'text', '')) = '' then
        raise exception 'Écrivez le texte du bandeau.' using errcode = '22023';
      end if;
      if coalesce(v ->> 'color', 'yellow') not in ('yellow', 'green', 'red', 'blue', 'peach', 'white') or coalesce(v ->> 'link', 'none') not in ('none', 'promo', 'newest', 'shops', 'help') then
        raise exception 'Bandeau invalide.' using errcode = '22023';
      end if;
      v_from := (v ->> 'from')::timestamptz; v_to := (v ->> 'to')::timestamptz;
      if v_to <= v_from then raise exception 'Bandeau : la fin doit suivre le début.' using errcode = '22023'; end if;
    when 'app.maintenance' then
      if jsonb_typeof(v) <> 'object' or char_length(coalesce(v ->> 'message', '')) > 300 then
        raise exception 'Message de maintenance : 300 caractères au plus.' using errcode = '22023';
      end if;
      perform (v ->> 'on')::boolean, (v ->> 'until')::timestamptz;
    when 'team.alerts' then
      if jsonb_typeof(v) <> 'object' then raise exception 'Alertes invalides.' using errcode = '22023'; end if;
      for e in select * from jsonb_each(v) loop
        if not exists (select 1 from private.team_alerts() a where a.key = e.key) or jsonb_typeof(e.value) <> 'array'
           or exists (select 1 from jsonb_array_elements_text(e.value) r where r not in ('super_admin', 'manager', 'caissier', 'livraison')) then
          raise exception 'Alerte ou rôle inconnu.' using errcode = '22023';
        end if;
      end loop;
    else null;
  end case;
  return new;
exception when invalid_text_representation or datetime_field_overflow or invalid_datetime_format then
  raise exception 'Date ou valeur invalide.' using errcode = '22023';
end $$;
drop trigger if exists app_settings_lot5 on public.app_settings;
create trigger app_settings_lot5 before insert or update on public.app_settings for each row
  when (new.key in ('delivery.free_payer', 'team.digest_hour', 'delivery.service_hours', 'delivery.holidays', 'app.notice', 'app.maintenance', 'team.alerts'))
  execute function private.check_lot5_setting();

-- 3. Livraison offerte, heures de service --------------------------------------------------------------------------
create or replace function private.delivery_is_free(p_city text, p_amount integer) returns boolean
language sql stable security definer set search_path to '' as $$
  select private.setting_on('delivery.free_enabled') and p_amount >= private.setting_int('delivery.free_min', 25000)
     and coalesce((select jsonb_array_length(s.value) = 0
                       or exists (select 1 from jsonb_array_elements_text(s.value) c where lower(btrim(c)) = lower(btrim(coalesce(p_city, ''))))
                   from public.app_settings s where s.key = 'delivery.free_cities'), true);
$$;

-- Même calcul que l'heure limite d'une boutique, sur les heures de livraison de BurkiBuy. Sans heures : délai simple.
create or replace function private.service_deadline(p_from timestamptz, p_hours integer) returns timestamptz
language plpgsql stable security definer set search_path to '' as $$
declare
  v_open jsonb := (select value from public.app_settings where key = 'delivery.service_hours');
  v_off jsonb := coalesce((select value from public.app_settings where key = 'delivery.holidays'), '[]');
  v_left interval := make_interval(hours => p_hours);
  v_local timestamp := p_from at time zone 'Africa/Ouagadougou';
  v_day date;
  v_hours jsonb;
  v_start timestamp;
  v_stop timestamp;
begin
  if p_from is null then return null; end if;
  if v_open is null or v_open = '{}' then return p_from + v_left; end if;
  for i in 0..90 loop
    v_day := v_local::date + i;
    v_hours := v_open -> extract(isodow from v_day)::text;
    continue when v_hours is null or exists (select 1 from jsonb_array_elements(v_off) c where c ->> 'date' = v_day::text);
    v_start := greatest(v_day + (v_hours ->> 0)::time, v_local);
    v_stop := v_day + (v_hours ->> 1)::time;
    continue when v_stop <= v_start;
    if v_stop - v_start >= v_left then return (v_start + v_left) at time zone 'Africa/Ouagadougou'; end if;
    v_left := v_left - (v_stop - v_start);
  end loop;
  return p_from + make_interval(hours => p_hours);
end $$;

-- Livraison prévue : préparation de la boutique (jours entiers), puis délai de la ville en heures de service.
create or replace function private.delivery_eta(p_city text, p_shop_id uuid, p_from timestamptz) returns timestamptz
language sql stable security definer set search_path to '' as $$
  select private.service_deadline(p_from + make_interval(days => d.days), private.delivery_lead_hours(p_city, p_shop_id) - 24 * d.days)
  from (select coalesce((select s.prep_days from public.shops s where s.id = p_shop_id), 0)::integer as days) d;
$$;
-- Heures d'ici la livraison : ce que montrent les cartes et les fiches.
create or replace function private.hours_until(p_at timestamptz) returns integer
language sql stable set search_path to '' as $$ select greatest(ceil(extract(epoch from (p_at - now())) / 3600), 0)::integer $$;

-- 4. Commission par catégorie --------------------------------------------------------------------------------------
create or replace function private.item_commission_rate(p_shop_id uuid, p_product_id uuid) returns numeric
language sql stable security definer set search_path to '' as $$
  -- Taux de la boutique, sinon de la catégorie (la plus proche de l'article), sinon taux général.
  select case when s.is_platform then 0 else coalesce(v.commission_rate,
    (select c.rate from unnest(private.category_path((select p.category_id from public.products p where p.id = p_product_id))) with ordinality x(id, n)
       join private.category_commissions c on c.category_id = x.id order by n limit 1),
    (select m.commission_rate from private.marketplace m)) end
  from public.shops s join public.shop_private v on v.shop_id = s.id where s.id = p_shop_id;
$$;

-- Taux moyen d'une commande, sur tous ses articles ou sur ceux que le client garde.
create or replace function private.order_rate(p_order_id uuid, p_kept boolean) returns numeric
language sql stable security definer set search_path to '' as $$
  select coalesce((
    select sum(i.total_fcfa * coalesce(i.commission_rate, o.commission_rate, 0)) / nullif(sum(i.total_fcfa), 0)
    from public.order_items i where i.order_id = o.id
      and not (p_kept and exists (select 1 from public.return_requests r where r.order_item_id = i.id and r.refund_counted))), o.commission_rate, 0)
  from public.orders o where o.id = p_order_id;
$$;

create or replace function private.sync_order_rate() returns trigger language plpgsql security definer set search_path to '' as $$
declare v_id uuid := coalesce(new.order_id, old.order_id); v_rate numeric;
begin
  -- place_order_parts calcule déjà le taux moyen : pas de mise à jour ligne par ligne.
  if current_setting('burkibuy.rate_set', true) = 'on' then return null; end if;
  if exists (select 1 from public.order_items where order_id = v_id and commission_rate is not null) then
    v_rate := round(private.order_rate(v_id, false), 7);
    update public.orders set commission_rate = v_rate where id = v_id and commission_rate is distinct from v_rate;
  end if;
  return null;
end $$;
drop trigger if exists order_items_rate on public.order_items;
create trigger order_items_rate after insert on public.order_items for each row execute function private.sync_order_rate();

create or replace function private.category_rates() returns jsonb
language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'rate', r.rate) order by c.position, c.name), '[]')
  from private.category_commissions r join public.categories c on c.id = r.category_id;
$$;

create or replace function public.admin_category_commissions() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
begin
  if not (private.has_permission('shops.commission') or private.has_permission('settings.manage')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'general_rate', (select commission_rate from private.marketplace), 'can_edit', private.has_permission('shops.commission'),
    'own_shops', (select count(*) from public.shop_private v join public.shops s on s.id = v.shop_id where v.commission_rate is not null and not s.is_platform),
    'categories', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'slug', c.slug, 'image_path', c.image_path, 'rate', r.rate,
        'products', (select count(*) from public.products p where p.status = 'published' and c.id = any (private.category_path(p.category_id)))) order by c.position, c.name), '[]')
      from public.categories c left join private.category_commissions r on r.category_id = c.id where c.parent_id is null and c.status = 'published'));
end $$;

create or replace function public.admin_set_category_commissions(p_rates jsonb) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare e record; v_rate numeric; v_name text;
begin
  perform private.require_permission('shops.commission');
  if p_rates is null or jsonb_typeof(p_rates) <> 'object' then raise exception 'Taux invalides.' using errcode = '22023'; end if;
  for e in select * from jsonb_each(p_rates) loop
    select name into v_name from public.categories where id::text = e.key and parent_id is null;
    if not found then raise exception 'Catégorie introuvable.' using errcode = 'P0002'; end if;
    if jsonb_typeof(e.value) not in ('number', 'null') then raise exception 'Taux invalide.' using errcode = '22023'; end if;
    v_rate := (e.value #>> '{}')::numeric;
    if v_rate is not null and (v_rate < 0 or v_rate > 100 or v_rate <> round(v_rate, 2)) then
      raise exception 'Le taux doit être compris entre 0 et 100 %%, avec deux décimales au plus.' using errcode = '22023';
    end if;
    if v_rate is null then
      delete from private.category_commissions where category_id = e.key::uuid;
    else
      insert into private.category_commissions (category_id, rate) values (e.key::uuid, v_rate)
      on conflict (category_id) do update set rate = excluded.rate, updated_at = now();
    end if;
    perform private.log_shop('commission', '00000000-0000-4000-8000-000000000001', jsonb_build_object('commission_rate', v_rate, 'categorie', v_name));
  end loop;
  return public.admin_category_commissions();
end $$;

-- 5. Maintenance --------------------------------------------------------------------------------------------------
create or replace function private.in_maintenance() returns boolean
language sql stable security definer set search_path to '' as $$
  select coalesce((select (value ->> 'on')::boolean from public.app_settings where key = 'app.maintenance'), false)
     and not exists (select 1 from public.user_roles r where r.user_id = auth.uid());
$$;
create or replace function public.admin_open_carts() returns integer
language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.has_permission('settings.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  return (select count(distinct owner_id) from public.cart_items);
end $$;

-- 6. Alertes de l'équipe --------------------------------------------------------------------------------------------
-- key, groupe, libellé, permission qui la donnait jusqu'ici (rôles hors tableau), détail.
create or replace function private.team_alerts() returns table (key text, grp text, label text, perm text, pos integer)
language sql immutable set search_path to '' as $$
  values ('order_new', 'Commandes', 'Nouvelle commande de BurkiBuy', 'orders.manage', 1),
         ('order_late', 'Commandes', 'Commande sans confirmation', 'orders.manage', 2),
         ('delivery', 'Commandes', 'Livraison à faire', null, 3),
         ('return', 'Commandes', 'Retour à décider', 'orders.manage', 4),
         ('proof', 'Argent', 'Capture à vérifier', 'payments.record', 5),
         ('payout', 'Argent', 'Retrait demandé', 'shops.payouts', 6),
         ('payout_late', 'Argent', 'Retrait en retard', 'shops.payouts', 7),
         ('shop_check', 'Place de marché', 'Boutique à vérifier', 'shops.verify', 8),
         ('report', 'Place de marché', 'Signalement', 'shops.manage', 9),
         ('review_low', 'Place de marché', 'Avis de 1 ou 2 étoiles', null, 10),
         ('stock_out', 'Place de marché', 'Rupture de stock de BurkiBuy', 'stock.manage', 11);
$$;
create or replace function private.alert_roles(p_key text) returns text[]
language sql stable security definer set search_path to '' as $$
  select coalesce((select array(select jsonb_array_elements_text(s.value -> p_key)) from public.app_settings s where s.key = 'team.alerts' and s.value ? p_key), '{}');
$$;
-- Rôles choisis dans la console ; les autres rôles (préparation, création…) gardent la règle de leurs droits.
create or replace function private.alert_users(p_key text) returns setof uuid
language sql stable security definer set search_path to '' as $$
  select distinct ur.user_id
  from public.user_roles ur join public.roles r on r.id = ur.role_id join public.profiles p on p.id = ur.user_id and p.status = 'active'
  left join public.notification_preferences n on n.user_id = ur.user_id
  where not coalesce(('team.' || p_key) = any (n.muted), false)
    and (r.code = any (private.alert_roles(p_key))
      or (r.code not in ('super_admin', 'manager', 'caissier', 'livraison')
          and exists (select 1 from public.role_permissions rp join private.team_alerts() a on a.key = p_key and a.perm = rp.permission_code where rp.role_id = ur.role_id)));
$$;
create or replace function private.alert_team(p_key text, p_code text, p_vars jsonb, p_data jsonb) returns void
language plpgsql security definer set search_path to '' as $$
declare u uuid;
begin
  for u in select private.alert_users(p_key) loop
    continue when u = auth.uid();
    perform private.notify(u, p_code, p_vars, p_data);
  end loop;
end $$;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('team.badge.requested', 'account', 'team', 'Boutique à vérifier', '{{boutique}} demande la vérification de sa boutique.', '{{boutique}} demande la vérification.', 'Demande de vérification d''une boutique'),
  ('team.shop.reported', 'account', 'team', 'Boutique signalée', '{{boutique}} : {{motif}}.', '{{boutique}} : {{motif}}.', 'Un client signale une boutique'),
  ('team.review.low', 'account', 'team', 'Avis de {{note}} étoile{{s}}', '« {{article}} », {{boutique}}.', '{{boutique}} : {{note}} étoile{{s}} sur « {{article}} ».', 'Avis de 1 ou 2 étoiles'),
  ('team.stock.out', 'account', 'team', 'Rupture de stock', '« {{article}} » n''est plus en stock.', '« {{article}} » n''est plus en stock.', 'Article de BurkiBuy en rupture'),
  ('team.delivery.planned', 'account', 'team', 'Livraison à faire', 'La commande {{numero}} est confiée à {{livreur}}{{date}}.', 'Commande {{numero}} confiée à {{livreur}}.', 'Livraison confiée à un livreur, pour le reste de l''équipe'),
  ('team.digest', 'account', 'team', 'Résumé du {{jour}}', '{{commandes}}. Ventes : {{ventes}}. Encaissé : {{encaisse}}. À faire : {{reste}}.', '{{commandes}}, {{ventes}} de ventes. À faire : {{reste}}.', 'Résumé du soir de l''équipe')
on conflict (code) do nothing;

create or replace function private.on_badge_request_alert() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  perform private.alert_team('shop_check', 'team.badge.requested', jsonb_build_object('boutique', (select name from public.shops where id = new.shop_id)),
    jsonb_build_object('route', '/admin/badges/' || new.id, 'shop_id', new.shop_id));
  return null;
end $$;
drop trigger if exists shop_badge_requests_alert on public.shop_badge_requests;
create trigger shop_badge_requests_alert after insert on public.shop_badge_requests for each row execute function private.on_badge_request_alert();

create or replace function private.on_shop_report_alert() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  perform private.alert_team('report', 'team.shop.reported', jsonb_build_object('boutique', (select name from public.shops where id = new.shop_id),
    'motif', case new.reason when 'forbidden' then 'article interdit' when 'counterfeit' then 'contrefaçon' when 'fraud' then 'arnaque' when 'offensive' then 'contenu choquant' else 'autre motif' end),
    jsonb_build_object('route', '/admin/signalements/' || new.id, 'shop_id', new.shop_id));
  return null;
end $$;
drop trigger if exists shop_reports_alert on public.shop_reports;
create trigger shop_reports_alert after insert on public.shop_reports for each row execute function private.on_shop_report_alert();

create or replace function private.on_low_review_alert() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if new.rating <= 2 and (tg_op = 'INSERT' or old.rating > 2) then
    perform private.alert_team('review_low', 'team.review.low', (select jsonb_build_object('note', new.rating, 's', case when new.rating > 1 then 's' else '' end,
        'article', left(p.name, 80), 'boutique', s.name) from public.products p join public.shops s on s.id = p.shop_id where p.id = new.product_id),
      jsonb_build_object('route', '/admin/avis', 'product_id', new.product_id));
  end if;
  return null;
end $$;
drop trigger if exists product_reviews_low_alert on public.product_reviews;
create trigger product_reviews_low_alert after insert or update of rating on public.product_reviews for each row execute function private.on_low_review_alert();

create or replace function private.on_stock_out_alert() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if new.on_hand - new.reserved <= 0 and old.on_hand - old.reserved > 0
     and exists (select 1 from public.products p where p.id = new.product_id and p.status = 'published' and private.is_platform_shop(p.shop_id)) then
    perform private.alert_team('stock_out', 'team.stock.out', jsonb_build_object('article', (select left(name, 80) from public.products where id = new.product_id)),
      jsonb_build_object('route', '/admin/catalogue?section=stock', 'product_id', new.product_id));
  end if;
  return null;
end $$;
drop trigger if exists product_stock_out_alert on public.product_stock;
create trigger product_stock_out_alert after update on public.product_stock for each row execute function private.on_stock_out_alert();

-- Résumé du soir : une fois par jour, à l'heure choisie, à l'équipe qui lit les statistiques.
create or replace function private.send_team_digest(p_at timestamptz default now()) returns integer
language plpgsql security definer set search_path to '' as $$
declare
  v_day date := private.local_day(p_at);
  v_hour integer := extract(hour from p_at at time zone 'Africa/Ouagadougou');
  s jsonb;
  v_todo integer;
  v_n integer := 0;
  u uuid;
  v_vars jsonb;
begin
  if not private.setting_on('team.digest_enabled') or v_hour < private.setting_int('team.digest_hour', 19) then return 0; end if;
  insert into private.team_digests (day) values (v_day) on conflict do nothing;
  if not found then return 0; end if;
  s := private.stats_summary(v_day, v_day);
  select (select count(*) from public.orders where status in ('received', 'approved', 'production_preparation') and released_at is not null)
       + (select count(*) from public.payment_proofs where status = 'pending') + (select count(*) from public.shop_payouts where status = 'requested') into v_todo;
  v_vars := jsonb_build_object('jour', to_char(v_day, 'DD/MM/YYYY'),
    'commandes', (s ->> 'orders') || ' commande' || case when (s ->> 'orders')::integer > 1 then 's' else '' end,
    'ventes', private.fcfa((s ->> 'ordered_fcfa')::integer), 'encaisse', private.fcfa((s ->> 'cashed_fcfa')::integer), 'reste', v_todo);
  for u in select x from private.users_with_permission('stats.finance') x
           left join public.notification_preferences n on n.user_id = x where not coalesce('team.digest' = any (n.muted), false) loop
    perform private.notify(u, 'team.digest', v_vars, jsonb_build_object('route', '/admin/tableau-de-bord'));
    v_n := v_n + 1;
  end loop;
  update private.team_digests set recipients = v_n where day = v_day;
  return v_n;
end $$;

-- « Mes réglages » d'un membre de l'équipe : page d'ouverture et alertes de son rôle.
create or replace function public.my_team_settings() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare v_uid uuid := auth.uid(); v_codes text[]; v_muted text[];
begin
  select array_agg(r.code) into v_codes from public.user_roles ur join public.roles r on r.id = ur.role_id where ur.user_id = v_uid;
  if v_codes is null then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  v_muted := coalesce((select muted from public.notification_preferences where user_id = v_uid), '{}');
  return jsonb_build_object(
    'opening', coalesce((select preferences ->> 'opening' from public.profiles where id = v_uid), 'client'),
    'roles', (select jsonb_agg(r.name order by r.name) from public.roles r where r.code = any (v_codes)),
    'alerts', (select coalesce(jsonb_agg(jsonb_build_object('key', a.key, 'label', a.label, 'group', a.grp, 'on', not ('team.' || a.key) = any (v_muted)) order by a.pos), '[]')
               from private.team_alerts() a where private.alert_roles(a.key) && v_codes or (not v_codes && array['super_admin', 'manager', 'caissier', 'livraison'] and private.has_permission(a.perm))),
    'digest', case when private.setting_on('team.digest_enabled') and private.has_permission('stats.finance') then
      jsonb_build_object('hour', private.setting_int('team.digest_hour', 19), 'on', not 'team.digest' = any (v_muted)) end);
end $$;
create or replace function public.set_my_team_settings(p_values jsonb) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v_uid uuid := auth.uid(); e record;
begin
  if not exists (select 1 from public.user_roles where user_id = v_uid) then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  if p_values is null or jsonb_typeof(p_values) <> 'object' then raise exception 'Réglages invalides.' using errcode = '22023'; end if;
  insert into public.notification_preferences (user_id) values (v_uid) on conflict (user_id) do nothing;
  for e in select * from jsonb_each(p_values) loop
    if e.key = 'opening' then
      if coalesce(e.value #>> '{}', '') not in ('client', 'team', 'orders', 'deliveries', 'proofs') then raise exception 'Page inconnue.' using errcode = '22023'; end if;
      update public.profiles set preferences = coalesce(preferences, '{}') || jsonb_build_object('opening', e.value) where id = v_uid;
    elsif (e.key = 'digest' or exists (select 1 from private.team_alerts() a where a.key = e.key)) and jsonb_typeof(e.value) = 'boolean' then
      update public.notification_preferences set muted = array_remove(muted, 'team.' || e.key) || case when e.value = 'false' then array['team.' || e.key] else '{}'::text[] end
      where user_id = v_uid;
    else
      raise exception 'Réglage inconnu : %.', e.key using errcode = '22023';
    end if;
  end loop;
  return public.my_team_settings();
end $$;

-- 7. Client : préférences d'achat et notifications au choix ----------------------------------------------------------
create or replace function private.client_notice_key(p_code text) returns text language sql immutable set search_path to '' as $$
  select case when p_code like 'payment.%' or p_code in ('order.payment_received', 'order.payment_reminder', 'order.receipt_reminder', 'order.receipt_confirmed') then 'payments'
              when p_code like 'alert.%' then 'favorites' when p_code = 'client.shop_reopened' then 'reopen' when p_code like 'loyalty.%' then 'points' end;
$$;
create or replace function public.my_shopping_preferences() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare p public.profiles;
begin
  if auth.uid() is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  select * into p from public.profiles where id = auth.uid();
  return jsonb_build_object('payment', coalesce(p.preferences ->> 'payment', 'ask'), 'city', p.preferences ->> 'city', 'gender', p.gender,
    'address_id', (select a.id from public.addresses a where a.user_id = p.id and a.is_default limit 1));
end $$;
create or replace function public.set_my_shopping_preferences(p_payment text default null, p_city text default null) returns jsonb
language plpgsql security definer set search_path to '' as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  if p_payment is not null and p_payment not in ('orange_money', 'moov_money', 'cod', 'ask') then raise exception 'Moyen de paiement inconnu.' using errcode = '22023'; end if;
  if char_length(p_city) > 80 then raise exception 'Ville invalide.' using errcode = '22023'; end if;
  update public.profiles set preferences = coalesce(preferences, '{}')
    || case when p_payment is not null then jsonb_build_object('payment', p_payment) else '{}' end
    || case when p_city is not null then jsonb_build_object('city', nullif(btrim(p_city), '')) else '{}' end
  where id = auth.uid();
  return public.my_shopping_preferences();
end $$;

-- 8. Statistiques par sexe -------------------------------------------------------------------------------------------
-- Un groupe de moins de 5 acheteurs n'est jamais détaillé.
create or replace function private.gender_stats(p_from date, p_to date, p_finance boolean) returns jsonb
language sql stable security definer set search_path to '' as $$
  with ok as (
    select o.id, o.owner_id, o.total_fcfa - o.delivery_fee_fcfa as goods, coalesce(p.gender, 'unknown') as g
    from public.orders o left join public.profiles p on p.id = o.owner_id
    where o.status <> 'cancelled' and o.owner_id is not null and private.local_day(o.created_at) between p_from and p_to
  ), g as (
    select k.g, count(distinct ok.owner_id) as buyers, count(ok.id) as orders, coalesce(round(avg(ok.goods)), 0) as basket,
           coalesce((select sum(m.amount_fcfa) from public.payments m join ok x on x.id = m.order_id where x.g = k.g and m.voided_at is null), 0) as cashed,
           count(distinct ok.owner_id) filter (where (select count(*) from public.orders y where y.owner_id = ok.owner_id and y.status <> 'cancelled'
             and private.local_day(y.created_at) <= p_to) >= private.setting_int('customers.loyal_min_orders', 2)) as back
    from (values ('female'), ('male'), ('unknown')) k(g) left join ok on ok.g = k.g group by k.g
  ), cat as (
    select c.id, c.name, c.position, count(distinct ok.owner_id) filter (where ok.g = 'female') as f, count(distinct ok.owner_id) filter (where ok.g = 'male') as m,
           sum(i.quantity) filter (where ok.g = 'female') as qf, sum(i.quantity) filter (where ok.g = 'male') as qm
    from public.order_items i join ok on ok.id = i.order_id join public.products p on p.id = i.product_id
    join public.categories c on c.id = (private.category_path(p.category_id))[array_upper(private.category_path(p.category_id), 1)]
    where c.parent_id is null group by c.id, c.name, c.position
  )
  select jsonb_build_object('buyers', (select coalesce(sum(buyers), 0) from g), 'min_group', 5,
    'groups', (select jsonb_object_agg(g.g, case when g.buyers between 1 and 4 then jsonb_build_object('buyers', null, 'hidden', true)
      else jsonb_build_object('buyers', g.buyers, 'hidden', false, 'orders', g.orders, 'cashed_fcfa', case when p_finance then g.cashed end,
        'basket_fcfa', case when p_finance then g.basket end, 'back_percent', case when g.buyers > 0 then round(g.back * 100.0 / g.buyers) end) end) from g),
    'categories', (select coalesce(jsonb_agg(jsonb_build_object('name', cat.name, 'female', round(cat.qf * 100.0 / (cat.qf + cat.qm)),
        'male', 100 - round(cat.qf * 100.0 / (cat.qf + cat.qm))) order by cat.qf + cat.qm desc), '[]')
      from cat where cat.f >= 5 and cat.m >= 5));
$$;

revoke all on function private.check_lot5_setting(), private.delivery_is_free(text, integer), private.service_deadline(timestamptz, integer), private.delivery_eta(text, uuid, timestamptz),
  private.hours_until(timestamptz), private.item_commission_rate(uuid, uuid), private.order_rate(uuid, boolean), private.sync_order_rate(), private.category_rates(), private.in_maintenance(),
  private.team_alerts(), private.alert_roles(text), private.alert_users(text), private.alert_team(text, text, jsonb, jsonb), private.on_badge_request_alert(), private.on_shop_report_alert(),
  private.on_low_review_alert(), private.on_stock_out_alert(), private.send_team_digest(timestamptz), private.client_notice_key(text), private.gender_stats(date, date, boolean) from public, anon, authenticated;
revoke all on private.category_commissions, private.team_digests from public, anon, authenticated;
revoke all on function public.admin_category_commissions(), public.admin_set_category_commissions(jsonb), public.admin_open_carts(), public.my_team_settings(), public.set_my_team_settings(jsonb),
  public.my_shopping_preferences(), public.set_my_shopping_preferences(text, text) from public, anon;
grant execute on function public.admin_category_commissions(), public.admin_set_category_commissions(jsonb), public.admin_open_carts(), public.my_team_settings(), public.set_my_team_settings(jsonb),
  public.my_shopping_preferences(), public.set_my_shopping_preferences(text, text) to authenticated;

-- 9. Fonctions complétées -----------------------------------------------------------------------------------------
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
  if private.in_maintenance() then
    raise exception 'BurkiBuy est en maintenance : votre panier est gardé, commandez dès la réouverture.' using errcode = '22023';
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
  v_code_shop uuid;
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
  v_offered integer;
  v_min integer := private.setting_int('orders.min_shop_amount', 0);
  v_payer text := coalesce((select value #>> '{}' from public.app_settings where key = 'delivery.free_payer'), 'platform');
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
    select d.code_id, d.code, d.discount, d.shop_id into v_code_id, v_code, v_discount, v_code_shop
    from private.cart_discount(p_promo_code, (select jsonb_agg(jsonb_build_object('shop_id', e #>> '{item,shop_id}', 'total', (e #>> '{quote,total_fcfa}')::integer,
           'regular', (e #>> '{quote,total_fcfa}')::integer + coalesce((e #>> '{quote,promo_savings_fcfa}')::integer, 0))) from jsonb_array_elements(v_items) e), v_uid) d;
  end if;
  -- Une fois par boutique : commande minimum, remise de la part, puis livraison offerte (après réduction).
  for s in select t.shop_id, t.mode, sh.name, (select sum((e #>> '{quote,total_fcfa}')::integer)::integer from jsonb_array_elements(v_items) e
                                                 where (e #>> '{item,shop_id}')::uuid = t.shop_id) as total
           from private.order_parts_rows(v_shops) t join public.shops sh on sh.id = t.shop_id order by t.rank loop
    if s.total < v_min then
      raise exception '« % » : la commande minimum est de % FCFA, il manque % FCFA.', s.name, v_min, v_min - s.total using errcode = '22023';
    end if;
    v_part_discount := case when v_code_shop is not null then case when s.shop_id = v_code_shop then v_discount else 0 end
                            else (v_discount * (v_before + s.total) / greatest(v_items_total, 1) - v_discount * v_before / greatest(v_items_total, 1))::integer end;
    v_before := v_before + s.total;
    if s.mode = 'delivery' and not private.delivery_is_free(v_address.city, s.total - v_part_discount) then
      v_fees := v_fees + v_fee;
    end if;
  end loop;
  v_before := 0;
  select count(*) into v_parts from private.order_parts_rows(v_shops);
  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_items_total + v_fees - v_discount then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_items_total + v_fees - v_discount using errcode = '22023';
  end if;

  select coalesce(max(value #>> '{}') filter (where key = 'orders.number_prefix'), 'BB-'),
         coalesce(max((value #>> '{}')::integer) filter (where key = 'orders.number_digits'), 6)
  into v_prefix, v_digits
  from public.app_settings where key in ('orders.number_prefix', 'orders.number_digits');
  v_base := v_prefix || lpad(nextval('public.order_number_seq')::text, greatest(v_digits, 1), '0');

  perform set_config('burkibuy.rate_set', 'on', true);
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
    -- Code d'une boutique : tout sur sa part, à sa charge.
    v_part_discount := case when v_code_shop is not null then case when s.shop_id = v_code_shop then v_discount else 0 end else (v_discount * (v_before + s.total) / greatest(v_items_total, 1) - v_discount * v_before / greatest(v_items_total, 1))::integer end;
    v_before := v_before + s.total;
    v_offered := 0;
    if v_mode = 'delivery' and v_part_fee > 0 and private.delivery_is_free(v_address.city, s.total - v_part_discount) then
      v_offered := v_part_fee;
      v_part_fee := 0;
    end if;
    insert into public.orders (number, group_id, group_number, part, parts, shop_id, commission_rate, handed_by,
                               owner_id, fulfillment, address, contact_phone, note, items_total_fcfa,
                               delivery_fee_fcfa, discount_fcfa, seller_discount_fcfa, promo_code, total_fcfa, rule_set_id, is_sample_pricing, idempotency_key, pay_first, released_at,
                               delivery_offered_fcfa, delivery_offered_by)
    values (v_base || case when v_parts > 1 then '-' || v_part else '' end, v_group, v_base, v_part, v_parts, s.shop_id,
            -- Taux moyen des articles de cette boutique.
            (select coalesce(round(sum((e #>> '{quote,total_fcfa}')::integer * private.item_commission_rate(s.shop_id, (e #>> '{item,product_id}')::uuid))
                               / nullif(sum((e #>> '{quote,total_fcfa}')::integer), 0), 7), private.shop_commission_rate(s.shop_id))
               from jsonb_array_elements(v_items) e where (e #>> '{item,shop_id}')::uuid = s.shop_id),
            private.order_handed_by(s.shop_id, case when v_mode = 'delivery' then v_address.city end),
            v_uid, v_mode, case when v_mode = 'delivery' then v_snapshot end,
            case when v_mode = 'delivery' then v_phone else coalesce(v_profile_phone, v_phone) end,
            nullif(trim(p_note), ''), s.total, v_part_fee, v_part_discount, case when v_code_shop is not null then v_part_discount else 0 end, case when v_code_shop is null or s.shop_id = v_code_shop then v_code end,
            s.total + v_part_fee - v_part_discount, v_set.id,
            -- Tarifs fictifs : une ligne chiffrée par la grille d'essai, ou sa livraison.
            coalesce((select bool_or(coalesce((e #>> '{quote,rule_set,is_sample}')::boolean, false))
                      from jsonb_array_elements(v_items) e where (e #>> '{item,shop_id}')::uuid = s.shop_id), false)
              or (v_mode = 'delivery' and coalesce(v_set.is_sample, false)
                  and not private.delivery_fee_in_settings(v_address.city)),
            p_idempotency_key, v_pay_first, case when v_pay_first then null else now() end,
            v_offered, case when v_offered > 0 then case when v_payer = 'shop' and not private.is_platform_shop(s.shop_id) then 'shop' else 'platform' end end)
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
    insert into public.promo_code_uses (code_id, order_id, user_id, discount_fcfa) values (v_code_id, coalesce((select id from public.orders where group_id = v_group and shop_id = v_code_shop), v_first), v_uid, v_discount);
  end if;
  perform set_config('burkibuy.rate_set', 'off', true);
  delete from public.cart_items where owner_id = v_uid;
  return private.order_group_result(v_group, false);
end;
$function$;

CREATE OR REPLACE FUNCTION private.order_item_shop()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
  v_shop uuid;
begin
  select * into v_order from public.orders where id = new.order_id;
  select shop_id into v_shop from public.products where id = new.product_id;
  if v_order.shop_id is null then
    update public.orders set shop_id = v_shop, commission_rate = private.item_commission_rate(v_shop, new.product_id),
      handed_by = private.order_handed_by(v_shop, v_order.address ->> 'city')
    where id = new.order_id;
  elsif v_order.shop_id is distinct from v_shop then
    raise exception 'Une commande concerne un seul vendeur : saisissez une commande par vendeur.' using errcode = '22023';
  end if;
  -- Taux de l'article ; une commande déjà passée garde le sien quand on la modifie.
  new.commission_rate := case when v_order.created_at < now() and v_order.commission_rate is not null then round(v_order.commission_rate, 2)
                              else private.item_commission_rate(v_shop, new.product_id) end;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION private.seller_money(o orders)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- La livraison est pour le livreur : jamais dans l'argent de la boutique (B87).
  select jsonb_build_object('items_fcfa', o.items_total_fcfa - o.seller_discount_fcfa, 'delivery_fcfa', 0, 'commission_rate', round(o.commission_rate, 2),
    'commission_fcfa', c.fee, 'earnings_fcfa', o.items_total_fcfa - o.seller_discount_fcfa - c.fee
                      - case when o.delivery_offered_by = 'shop' then o.delivery_offered_fcfa else 0 end)
    -- Livraison offerte : payée par la boutique, ou remise au vendeur qui livre pour son livreur.
    || case when o.delivery_offered_fcfa > 0 then jsonb_build_object('offered_fcfa', o.delivery_offered_fcfa, 'offered_by', o.delivery_offered_by) else '{}' end
    -- Code de la boutique : ce qu'il a coûté au vendeur.
    || case when o.seller_discount_fcfa > 0 then jsonb_build_object('code_fcfa', o.seller_discount_fcfa) else '{}' end
  from (select round((o.items_total_fcfa - o.discount_fcfa) * coalesce(o.commission_rate, 0) / 100)::integer as fee) c;
$function$;

CREATE OR REPLACE FUNCTION private.sync_order_ledger(p_order_id uuid, p_kind text DEFAULT 'order'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    -- Livraison offerte (lot 5) : la boutique la paie à BurkiBuy, ou BurkiBuy la rend au vendeur qui livre.
    v_delivery := case when o.delivery_offered_by = 'shop' and o.handed_by = 'platform' then -o.delivery_offered_fcfa
                       when o.delivery_offered_by = 'platform' and o.handed_by = 'seller' then o.delivery_offered_fcfa else 0 end;
    -- Commission sur les articles gardés par le client, après remise (B7).
    v_commission := case when o.items_total_fcfa > 0
      then round((o.items_total_fcfa - o.discount_fcfa)::numeric * v_sales / o.items_total_fcfa * case when v_refunded > 0 then private.order_rate(o.id, true) else coalesce(o.commission_rate, 0) end / 100)::integer else 0 end;
    -- Le code de la boutique réduit ce que le vendeur a vendu.
    if o.items_total_fcfa > 0 then
      v_sales := v_sales - round(o.seller_discount_fcfa::numeric * v_sales / o.items_total_fcfa)::integer;
    end if;
    v_kept := case when o.items_total_fcfa > 0 then (o.items_total_fcfa - o.discount_fcfa)::numeric * v_refunded / o.items_total_fcfa else 0 end;
    select coalesce(sum(amount_fcfa), 0) into v_cash from public.payments
    where order_id = o.id and voided_at is null and collected_by = 'seller';
    -- Retour remboursé d'une vente en espèces : le vendeur a l'argent, il le rend lui-même au client.
    v_cash := greatest(v_cash - round(v_kept)::integer, 0);
    -- Anciennes commandes : les espèces reçues comprenaient la livraison, remise au livreur (B87).
    if not o.delivery_apart then
      v_cash := greatest(v_cash - o.delivery_fee_fcfa, 0);
    end if;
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
$function$;

CREATE OR REPLACE FUNCTION public.my_shop_stats(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop uuid := private.my_shop_id();
  v_days integer := p_to - p_from + 1;
  v_prev date := p_from - (p_to - p_from + 1);
  v_step text;
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  if p_from is null or p_to is null or p_to < p_from or v_days > 370 then
    raise exception 'Période invalide.' using errcode = '22023';
  end if;
  v_step := case when v_days <= 10 then 'day' when v_days <= 62 then 'week' else 'month' end;
  return (
    with a as (
      select o.id, o.owner_id, o.status, o.fulfillment, o.address ->> 'city' as city, o.released_at, o.received_confirmed_at,
             private.local_day(o.created_at) as day,
             o.items_total_fcfa - r.refunded - case when o.items_total_fcfa > 0 then round(o.seller_discount_fcfa::numeric * (o.items_total_fcfa - r.refunded) / o.items_total_fcfa)::integer else 0 end as sales,
             case when o.items_total_fcfa > 0 then round((o.items_total_fcfa - o.discount_fcfa)::numeric * (o.items_total_fcfa - r.refunded)
               / o.items_total_fcfa * case when r.refunded > 0 then private.order_rate(o.id, true) else coalesce(o.commission_rate, 0) end / 100)::integer else 0 end as commission,
             case when o.delivery_offered_by = 'shop' then o.delivery_offered_fcfa else 0 end as offered
      from public.orders o
      cross join lateral (select coalesce(sum(i.total_fcfa), 0)::integer as refunded from public.order_items i where i.order_id = o.id
                            and exists (select 1 from public.return_requests q where q.order_item_id = i.id and q.refund_counted)) r
      where o.shop_id = v_shop and o.released_at is not null and private.local_day(o.created_at) between v_prev and p_to
    ), c as (select * from a where day >= p_from), ok as (select * from c where status <> 'cancelled'),
    b as (
      -- Jours, semaines (la dernière prend les jours restants) ou mois.
      select p_from + n as start, p_from + n as stop from generate_series(0, v_days - 1) n where v_step = 'day'
      union all
      select p_from + n * 7, case when n = k.last then p_to else p_from + n * 7 + 6 end
      from (select greatest((v_days + 3) / 7, 1) - 1 as last) k cross join lateral generate_series(0, k.last) n where v_step = 'week'
      union all
      select greatest(g::date, p_from), least((g + interval '1 month')::date - 1, p_to)
      from generate_series(date_trunc('month', p_from::timestamp), p_to::timestamp, interval '1 month') g where v_step = 'month'
    ), it as (
      select i.product_id, coalesce(i.product_name, i.title) as name, i.quantity, i.total_fcfa from public.order_items i join ok on ok.id = i.order_id
    ), p as (
      select p.id, p.name, coalesce(st.on_hand, 0) - coalesce(st.reserved, 0) as free, coalesce(st.reorder_threshold, 0) as threshold
      from public.products p left join public.product_stock st on st.product_id = p.id
      where p.shop_id = v_shop and p.status = 'published' and p.withdrawn_at is null
    ), handed as (select ok.id, ok.received_confirmed_at from ok where status in ('delivered', 'collected', 'closed')),
    cust as (
      select ok.owner_id, bool_or(exists (select 1 from public.orders x where x.shop_id = v_shop and x.owner_id = ok.owner_id and x.id <> ok.id
                                            and x.status <> 'cancelled' and x.released_at is not null)) as back
      from ok where ok.owner_id is not null group by ok.owner_id
    )
    select jsonb_build_object(
      'from', p_from, 'to', p_to, 'step', v_step,
      'sales_fcfa', (select coalesce(sum(sales), 0) from ok),
      'prev_sales_fcfa', (select coalesce(sum(sales), 0) from a where day < p_from and status <> 'cancelled'),
      'earnings_fcfa', (select coalesce(sum(sales - commission - offered), 0) from ok),
      'series', (select coalesce(jsonb_agg(jsonb_build_object('from', b.start, 'to', b.stop,
                   'sales_fcfa', (select coalesce(sum(sales), 0) from ok where ok.day between b.start and b.stop)) order by b.start), '[]') from b),
      'orders', (select count(*) from ok),
      'done', (select count(*) from ok where private.seller_order_tab(status) = 'done'),
      'open', (select count(*) from ok where private.seller_order_tab(status) <> 'done'),
      'cancelled', (select count(*) from c where status = 'cancelled'),
      'cancelled_by_shop', (select count(*) from c where status = 'cancelled' and private.cancelled_by_seller(c.id)),
      'pieces', (select coalesce(sum(quantity), 0) from it),
      'basket_fcfa', (select coalesce(round(avg(sales)), 0)::integer from ok),
      'customers', (select count(*) from cust), 'returning_customers', (select count(*) from cust where back),
      'top', (select coalesce(jsonb_agg(to_jsonb(t) order by t.sales_fcfa desc, t.name), '[]') from (
                select product_id as id, min(name) as name, sum(quantity) as pieces, sum(total_fcfa) as sales_fcfa, private.product_thumb(product_id) as thumb
                from it group by product_id order by sum(total_fcfa) desc, min(name) limit 5) t),
      'confirm_minutes', (select round(avg(m)) from (
                select extract(epoch from (min(e.created_at) - c.released_at)) / 60 as m from c join public.order_events e on e.order_id = c.id
                  and e.from_status = 'received' and e.to_status not in ('received', 'cancelled') and e.created_at >= c.released_at
                group by c.id, c.released_at) z),
      'returns', (select count(distinct q.order_id) from public.return_requests q join ok on ok.id = q.order_id),
      'handed', (select count(*) from handed), 'receipts', (select count(*) from handed where received_confirmed_at is not null),
      'cities', (select coalesce(jsonb_agg(to_jsonb(t) order by t.orders desc, t.city), '[]') from (
                select case when fulfillment = 'pickup' then 'Retrait sur place' else coalesce(city, 'Ville inconnue') end as city, count(*) as orders
                from ok group by 1 order by count(*) desc, 1 limit 5) t),
      'rating', (select round(avg(r.rating)::numeric, 1) from public.product_reviews r join public.products x on x.id = r.product_id where x.shop_id = v_shop and r.status = 'visible'),
      'reviews', (select count(*) from public.product_reviews r join public.products x on x.id = r.product_id where x.shop_id = v_shop and r.status = 'visible'),
      'online', (select count(*) from p), 'out_of_stock', (select count(*) from p where free <= 0),
      'low_stock', (select count(*) from p where free > 0 and free <= threshold),
      'unsold', (select coalesce(jsonb_agg(p.name order by p.name), '[]') from p where not exists (select 1 from it where it.product_id = p.id))));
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
      'courier', (select jsonb_build_object('fcfa', coalesce(sum(d.delivery_fee_fcfa), 0), 'count', count(*) filter (where d.delivery_fee_fcfa > 0)) from public.orders d where d.id in (select order_id from l where kind = 'order')),
      'month', (select jsonb_build_object('from', v_from, 'sales_fcfa', coalesce(sum(sales_fcfa), 0), 'delivery_fcfa', coalesce(sum(delivery_fcfa), 0),
                  'commission_fcfa', coalesce(sum(commission_fcfa), 0), 'earnings_fcfa', coalesce(sum(sales_fcfa + case when order_id in (select d.id from public.orders d where d.delivery_offered_by = 'platform') then 0 else delivery_fcfa end - commission_fcfa), 0)) from l),
      'movements', (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]') from (
        select l.id, l.kind, l.amount_fcfa, l.cash_fcfa, l.commission_fcfa, l.created_at, l.order_id,
               o.number as order_number, p.number as payout_number,
               case when l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() then private.ledger_free_at(l.order_id, l.available_at, l.created_at) end as available_at,
               -- En attente du client : disponible dès qu'il confirme la réception.
               l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() and private.setting_on('payouts.release_on_confirm')
                 and (select o2.received_confirmed_at from public.orders o2 where o2.id = l.order_id) is null as awaiting_client,
               l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r)) as held_by_return
        from l left join public.orders o on o.id = l.order_id left join public.shop_payouts p on p.id = l.payout_id
        where l.amount_fcfa <> 0 or l.kind = 'order' order by l.id desc limit 500) x)));
end;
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
    'courier', (select jsonb_build_object('fcfa', coalesce(sum(d.delivery_fee_fcfa), 0), 'count', count(*) filter (where d.delivery_fee_fcfa > 0)) from public.orders d where d.id in (select order_id from public.shop_ledger where shop_id = v_shop.id and private.local_day(created_at) >= v_month and kind = 'order')),
    'paid_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where shop_id = v_shop.id and status = 'paid'),
    'requested_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where shop_id = v_shop.id and status = 'requested'),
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
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('method', method, 'phone', phone, 'holder', holder, 'is_default', is_default) order by is_default desc, updated_at desc), '[]')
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
                'commission_fcfa', coalesce(sum(commission_fcfa), 0), 'earnings_fcfa', coalesce(sum(sales_fcfa + case when order_id in (select d.id from public.orders d where d.delivery_offered_by = 'platform') then 0 else delivery_fcfa end - commission_fcfa), 0))
              from public.shop_ledger where shop_id = v_shop.id and private.local_day(created_at) >= v_month),
    'movements', (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]') from (
        select l.id, l.kind, l.amount_fcfa, l.cash_fcfa, l.commission_fcfa, l.created_at, l.order_id,
               o.number as order_number, p.number as payout_number, p.method as payout_method, p.status as payout_status,
               (select string_agg(i.product_name, ', ' order by i.position) from public.order_items i where i.order_id = l.order_id) as title,
               case when l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() then private.ledger_free_at(l.order_id, l.available_at, l.created_at) end as available_at,
               -- En attente du client : disponible dès qu'il confirme la réception.
               l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() and private.setting_on('payouts.release_on_confirm')
                 and (select o2.received_confirmed_at from public.orders o2 where o2.id = l.order_id) is null as awaiting_client,
               l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r)) as held_by_return
        from public.shop_ledger l left join public.orders o on o.id = l.order_id left join public.shop_payouts p on p.id = l.payout_id
        where l.shop_id = v_shop.id and (l.amount_fcfa <> 0 or l.kind = 'order') order by l.id desc limit 100) x));
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_shop_movement(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop uuid := private.need_my_shop();
  l public.shop_ledger;
  o public.orders;
  p public.shop_payouts;
  v_free timestamptz;
begin
  select * into l from public.shop_ledger where id = p_id and shop_id = v_shop;
  if not found then raise exception 'Mouvement introuvable.' using errcode = 'P0002'; end if;
  if l.payout_id is not null then
    select * into p from public.shop_payouts where id = l.payout_id;
    return jsonb_build_object('id', l.id, 'kind', l.kind, 'amount_fcfa', l.amount_fcfa, 'created_at', l.created_at,
      'payout', private.payout_json(p) || jsonb_build_object('taken_at', p.taken_at, 'left_fcfa', p.available_fcfa - p.amount_fcfa));
  end if;
  if l.order_id is null then
    return jsonb_build_object('id', l.id, 'kind', l.kind, 'amount_fcfa', l.amount_fcfa, 'created_at', l.created_at);
  end if;
  select * into o from public.orders where id = l.order_id;
  v_free := private.ledger_free_at(l.order_id, l.available_at, l.created_at);
  return jsonb_build_object('id', l.id, 'kind', l.kind, 'amount_fcfa', l.amount_fcfa, 'created_at', l.created_at, 'sales_fcfa', l.sales_fcfa, 'commission_fcfa', l.commission_fcfa,
    'cash_fcfa', l.cash_fcfa, 'commission_rate', round(o.commission_rate, 2), 'delivery_fcfa', l.delivery_fcfa, 'offered_fcfa', o.delivery_offered_fcfa, 'offered_by', o.delivery_offered_by, 'order_id', o.id, 'number', o.number,
    -- Prix des articles avant le code de la boutique, et ce que ce code a coûté au vendeur.
    'code_fcfa', case when l.kind = 'order' then o.seller_discount_fcfa else 0 end, 'code', case when l.kind = 'order' and o.seller_discount_fcfa > 0 then o.promo_code end,
    'delivery_fee_fcfa', o.delivery_fee_fcfa,
    'items', (select coalesce(jsonb_agg(jsonb_build_object('name', i.product_name, 'quantity', i.quantity, 'thumb', private.product_thumb(i.product_id),
                'detail', (select string_agg(distinct concat_ws(', ', nullif(x.size, ''), nullif(x.color_name, '')), ' ; ') from public.order_item_lines x where x.order_item_id = i.id)) order by i.position), '[]')
              from public.order_items i where i.order_id = o.id),
    'methods', (select coalesce(jsonb_agg(distinct pm.method), '[]') from public.payments pm where pm.order_id = o.id and pm.voided_at is null),
    'paid_at', (select max(pm.received_at) from public.payments pm where pm.order_id = o.id and pm.voided_at is null),
    'handed_at', (select max(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status in ('delivered', 'collected')),
    'confirmed_at', o.received_confirmed_at, 'free_at', case when l.amount_fcfa > 0 then v_free end, 'free', l.amount_fcfa <= 0 or v_free <= now(),
    'held_by_return', l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r)),
    'release_on_confirm', private.setting_on('payouts.release_on_confirm'), 'return_days', private.order_return_days(o.id));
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
    'district', s.district, 'logo_path', s.logo_path, 'banner_path', s.banner_path, 'banner_view', private.banner_view(s.banner_design, s.id), 'slug', s.slug,
    'paused_until', case when s.paused_until > now() then s.paused_until end, 'pause_message', s.pause_message, 'opening', s.opening, 'closed_days', s.closed_days,
    'banner_state', case when private.shop_banner_allowed(s.verified_at) then 'on'
                         when private.setting_on('marketplace.banners_enabled') then 'verified_only' else 'off' end, 'pickup_enabled', s.pickup_enabled, 'cod_enabled', s.cod_enabled, 'return_days', s.return_days,
    'return_days_common', private.setting_int('returns.window_days', 7),
    'return_days_max', private.setting_int('marketplace.return_days_max', 90),
    'status', s.status, 'verified', s.verified_at is not null, 'created_at', s.created_at,
    'suspended_reason', case when s.status = 'suspended' then v.suspended_reason end,
    'whatsapp', v.whatsapp_e164, 'debt_blocked', v.debt_blocked_at is not null,
    'commission_rate', private.shop_commission_rate(s.id),
    -- Taux propres à des catégories : seulement si la boutique n'a pas son taux.
    'category_rates', case when v.commission_rate is null and not s.is_platform then private.category_rates() else '[]' end,
    'badge', (select jsonb_build_object('status', b.status, 'reason', b.reason, 'created_at', b.created_at)
              from public.shop_badge_requests b where b.shop_id = s.id order by b.created_at desc limit 1))
  from public.shops s
  join public.shop_private v on v.shop_id = s.id
  where s.owner_id = (select auth.uid()) and s.status <> 'closed';
$function$;

CREATE OR REPLACE FUNCTION public.marketplace_info()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'open_enabled', private.setting_on('marketplace.open_enabled'),
    'badge_enabled', private.setting_on('marketplace.badge_enabled'),
    'pickup_enabled', private.setting_on('marketplace.pickup_enabled'),
    'reports_enabled', private.setting_on('marketplace.reports_enabled'),
    'commission_rate', (select m.commission_rate from private.marketplace m), 'category_rates', private.category_rates(),
    'payout_min_fcfa', greatest(private.setting_int('payouts.min_amount', 5000), 1),
    'payout_delay_hours', greatest(private.setting_int('payouts.delay_hours', 24), 1),
    'review_replies', private.setting_on('marketplace.review_replies'),
    'brand_proposals', private.setting_on('marketplace.brand_proposals'),
    'max_photos', greatest(private.setting_int('marketplace.max_photos', 10), 0));
$function$;

CREATE OR REPLACE FUNCTION private.get_order_c3(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v jsonb;
  o public.orders;
  v_courier jsonb;
  v_eta timestamptz;
  v_received timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  v := private.get_order_core(p_order_id);
  select * into o from public.orders where id = p_order_id;
  if o.status = 'out_for_delivery' and o.courier_id is not null then
    select jsonb_build_object('first_name', p.first_name, 'phone', p.whatsapp_e164) into v_courier
    from public.profiles p where p.id = o.courier_id;
  end if;
  if o.fulfillment = 'delivery' and o.status not in ('delivered', 'closed', 'cancelled', 'collected') then
    if o.delivery_date is not null then
      v_eta := (o.delivery_date + time '18:00') at time zone 'Africa/Ouagadougou';
    else
      select min(e.created_at) into v_received from public.order_events e
      where e.order_id = o.id and e.to_status = 'approved';
      v_eta := private.delivery_eta(o.address ->> 'city', o.shop_id, coalesce(v_received, o.created_at));
    end if;
  end if;
  return v || jsonb_build_object(
    'courier', v_courier,
    'estimated_delivery_at', v_eta,
    'lead_hours', case when o.fulfillment = 'delivery' then private.delivery_lead_hours(o.address ->> 'city', o.shop_id) end,
    'thumbs', (select coalesce(jsonb_object_agg(i.id, private.product_thumb(i.product_id)), '{}')
               from public.order_items i where i.order_id = o.id and i.product_id is not null),
    'step_messages', private.step_messages(o)
  );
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
    'confirm_before', case when o.status = 'received' then private.shop_deadline(o.shop_id, o.released_at, private.order_late_hours()) end,
    'estimated_at', case when o.fulfillment = 'delivery' then
        private.delivery_eta(o.address ->> 'city', o.shop_id, coalesce((select min(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status = 'approved'), o.created_at)) end,
    'customer', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client'),
    -- Coordonnées du client : seulement tant qu'elles servent à cette commande (B11).
    'phone', case when o.status <> 'cancelled' then o.contact_phone end,
    'address', case when o.status = 'cancelled' then jsonb_build_object('city', o.address ->> 'city') else o.address - 'label' - 'phone' end,
    'note', o.note, 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'delivery_apart', o.delivery_apart, 'discount_fcfa', o.discount_fcfa, 'delivery_fee_fcfa', o.delivery_fee_fcfa, 'delivery_offered_fcfa', o.delivery_offered_fcfa, 'delivery_offered_by', o.delivery_offered_by,
    'paid_fcfa', private.order_paid(o.id), 'balance_fcfa', greatest(private.order_due(o.id) - private.order_paid(o.id), 0),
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

CREATE OR REPLACE FUNCTION public.app_home()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'order', (select jsonb_build_object('id', o.id, 'status', o.status, 'fulfillment', o.fulfillment, 'estimated_at', case when o.fulfillment = 'delivery' then
                         private.delivery_eta(o.address ->> 'city', o.shop_id, coalesce((select min(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status = 'approved'), o.created_at)) end,
                       'shop', s.name, 'thumb', (select private.product_thumb(i.product_id) from public.order_items i where i.order_id = o.id order by i.position limit 1))
              from public.orders o left join public.shops s on s.id = o.shop_id
              where o.owner_id = auth.uid() and o.status not in ('delivered', 'collected', 'closed', 'cancelled', 'returned')
              order by (o.status in ('out_for_delivery', 'ready_for_pickup')) desc, o.created_at desc limit 1),
    'again', (select coalesce(jsonb_agg(x.product_id order by x.at desc), '[]') from (
                select i.product_id, max(o.created_at) as at from public.orders o join public.order_items i on i.order_id = o.id
                where o.owner_id = auth.uid() and o.status in ('delivered', 'collected', 'closed') and i.product_id is not null and private.product_is_public(i.product_id)
                group by i.product_id order by at desc limit 12) x))
$function$;

CREATE OR REPLACE FUNCTION private.site_items(p_city text DEFAULT NULL::text, p_ids uuid[] DEFAULT NULL::uuid[], p_shops uuid[] DEFAULT NULL::uuid[])
 RETURNS SETOF private.site_item
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- « materialized » : réglages, boutiques et rayons lus une seule fois, et non une fois par article.
  with cfg as materialized (
    select private.setting_on('orders.limit_qty_to_stock') as by_stock, private.delivery_lead_hours(null) as usual_lead,
           make_interval(days => greatest(private.setting_int('site.flash_days', 7), 1)) as flash,
           private.setting_on('marketplace.pickup_enabled') as pickup,
           private.setting_on('orders.pickup_enabled') as own_pickup
  ),
  shop as materialized (
    select s.*, l.lead, private.hours_until(l.eta) as arrives, (l.eta at time zone 'Africa/Ouagadougou')::date = (now() at time zone 'Africa/Ouagadougou')::date as today
    from public.shops s cross join lateral (select private.delivery_lead_hours(p_city, s.id) as lead, private.delivery_eta(p_city, s.id, now()) as eta) l where s.status = 'open'
  ),
  cat as materialized (select c.id, c.name, private.category_path(c.id) as path from public.categories c where c.status = 'published'),
  sales as (
    select i.product_id, sum(i.quantity)::integer as sold,
           coalesce(sum(i.quantity) filter (where o.created_at >= now() - interval '90 days'), 0)::integer as recent
    from public.order_items i join public.orders o on o.id = i.order_id
    where o.status <> 'cancelled' and i.product_id is not null group by i.product_id
  ),
  notes as (
    select r.product_id, round(avg(r.rating), 1) as rating, count(*)::integer as reviews
    from public.product_reviews r where r.status = 'visible' group by r.product_id
  )
  select p.id, p.slug, p.name,
         ' ' || private.fold_text(concat_ws(' ', p.name, b.name, cat.name, s.name, left(p.description, 2000))),
         ' ' || private.fold_text(concat_ws(' ', p.name, b.name)),
         p.category_id, coalesce(cat.path, '{}'), b.id, b.slug, b.name,
         s.id, s.name, s.city, s.verified_at is not null,
         case when s.is_platform then cfg.own_pickup else s.pickup_enabled and cfg.pickup end,
         p.published_at, p.position,
         v.regular, v.price, v.price < v.regular, v.varies,
         case when v.price < v.regular then p.promo_starts_at end, case when v.price < v.regular then p.promo_ends_at end,
         v.price < v.regular and p.promo_ends_at is not null and p.promo_ends_at <= now() + cfg.flash,
         coalesce(st.n, 0), v.n > 0 and (coalesce(st.n, 0) > 0 or not cfg.by_stock), v.n, v.only_one, v.colors,
         notes.rating, coalesce(notes.reviews, 0), coalesce(sales.sold, 0), coalesce(sales.recent, 0), s.arrives,
         s.today,
         -- Livraison rapide : plus vite que le délai commun (vendeur de la même ville, délai propre à cette ville).
         s.lead < cfg.usual_lead
  from public.products p
  cross join cfg
  join shop s on s.id = p.shop_id
  left join cat on cat.id = p.category_id
  left join public.brands b on b.id = p.brand_id and b.status = 'published'
  left join lateral (select greatest(x.on_hand - x.reserved, 0) as n from public.product_stock x where x.product_id = p.id) st on true
  left join sales on sales.product_id = p.id
  left join notes on notes.product_id = p.id
  join lateral (
    select (array_agg(y.regular order by y.open desc, y.price, y.position))[1] as regular,
           (array_agg(y.price order by y.open desc, y.price, y.position))[1] as price,
           count(distinct y.price) filter (where y.open) > 1 as varies,
           (count(*) filter (where y.open))::integer as n,
           case when count(*) filter (where y.open) = 1 then (array_agg(y.id) filter (where y.open))[1] end as only_one,
           coalesce(array_agg(distinct private.fold_text(y.color_name)) filter (where y.color_name is not null and y.open), '{}') as colors
    from (
      select x.id, x.position, x.color_name, x.open, x.regular,
             case when x.promo < x.regular and (p.promo_starts_at is null or p.promo_starts_at <= now())
                       and (p.promo_ends_at is null or p.promo_ends_at > now()) then x.promo else x.regular end as price
      from (
        select w.id, w.position, w.color_name, w.availability = 'available' as open,
               coalesce(w.price_fcfa, p.price_fcfa) as regular, coalesce(w.promo_price_fcfa, p.promo_price_fcfa) as promo
        from public.product_variants w where w.product_id = p.id and w.archived_at is null
      ) x where x.regular is not null
    ) y
  ) v on v.price is not null
  where p.status = 'published' and (p.category_id is null or cat.id is not null)
    and (p_ids is null or p.id = any (p_ids)) and (p_shops is null or p.shop_id = any (p_shops));
$function$;

CREATE OR REPLACE FUNCTION private.get_order_core(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    'total_fcfa', v_order.total_fcfa, 'due_fcfa', private.order_due(v_order.id), 'delivery_apart', v_order.delivery_apart, 'delivery_offered_fcfa', v_order.delivery_offered_fcfa, 'delivery_offered_by', v_order.delivery_offered_by, 'is_sample_pricing', v_order.is_sample_pricing,
    'created_at', v_order.created_at,
    'delivery_date', v_order.delivery_date,
    'paid_fcfa', private.order_paid(v_order.id),
    'balance_fcfa', greatest(private.order_due(v_order.id) - private.order_paid(v_order.id), 0),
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
                                             'status', r.status, 'hidden_reason', r.hidden_reason, 'anonymous', r.anonymous)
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
$function$;

CREATE OR REPLACE FUNCTION private.order_group_result(p_group_id uuid, p_replayed boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'id', (array_agg(o.id order by o.part))[1], 'number', coalesce(max(o.group_number), max(o.number)),
    'status', (array_agg(o.status order by o.part))[1], 'total_fcfa', sum(o.total_fcfa), 'due_fcfa', sum(private.order_due(o.id)), 'delivery_fcfa', sum(case when o.delivery_apart then o.delivery_fee_fcfa else 0 end), 'delivery_offered_fcfa', sum(o.delivery_offered_fcfa), 'replayed', p_replayed,
    'discount_fcfa', sum(o.discount_fcfa), 'parts', count(*),
    'orders', jsonb_agg(jsonb_build_object('id', o.id, 'number', o.number, 'total_fcfa', private.order_due(o.id), 'pay_first', o.pay_first,
                                             'shop', (select s.name from public.shops s where s.id = o.shop_id)) order by o.part))
  from public.orders o where o.group_id = p_group_id;
$function$;

CREATE OR REPLACE FUNCTION private.courier_deliveries_core(p_all boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_all boolean := coalesce(p_all, false) and private.has_permission('orders.manage');
begin
  if not private.has_permission('deliveries.manage') and not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.sort_date, x.number), '[]') from (
    select o.id, o.number, o.status, o.address, o.contact_phone, o.total_fcfa, o.delivery_fee_fcfa, o.delivery_offered_fcfa, o.delivery_offered_by, o.delivery_apart, private.order_due(o.id) as due_fcfa, o.delivery_date, o.courier_id,
           coalesce(o.delivery_date, '9999-12-31'::date) as sort_date,
           greatest(private.order_due(o.id) - private.order_paid(o.id), 0) as balance_fcfa,
           private.person_name(o.courier_id) as courier_name,
           nullif(trim(concat_ws(' ', p.last_name, p.first_name)), '') as customer_name,
           (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
           private.available_transitions(o) as transitions
    from public.orders o
    left join public.profiles p on p.id = o.owner_id
    where o.fulfillment = 'delivery' and o.handed_by = 'platform'
      and (v_all or o.courier_id = auth.uid())
      and (o.status in ('approved', 'production_preparation', 'ready', 'out_for_delivery', 'delivery_failed', 'returned')
           or (o.status = 'delivered' and o.updated_at >= current_date))
  ) x);
end;
$function$;

CREATE OR REPLACE FUNCTION private.profit_period(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with done as (
    select o.id, o.total_fcfa, o.items_total_fcfa, o.discount_fcfa, o.delivery_fee_fcfa
    from public.orders o
    where o.status in ('delivered', 'collected', 'closed')
      -- Lot C4 : seuls les articles de la boutique BurkiBuy donnent une marge ; les vendeurs, une commission.
      and private.is_platform_shop(o.shop_id)
      and private.order_paid(o.id) >= private.order_due(o.id)
      and (coalesce((select min(e.created_at) from public.order_events e
                     where e.order_id = o.id and e.to_status in ('delivered', 'collected')), o.updated_at)
           at time zone 'Africa/Ouagadougou')::date between p_from and p_to
  ), items as (
    select i.id, i.product_id, d.id as order_id, i.quantity,
           -- part de la remise de la commande répartie au prorata des articles
           case when d.items_total_fcfa > 0
                then i.total_fcfa - round(i.total_fcfa::numeric * d.discount_fcfa / d.items_total_fcfa)::integer
                else i.total_fcfa end as net,
           (select sum(c.quantity * c.unit_cost_fcfa) from public.order_item_costs c where c.order_item_id = i.id) as cost,
           (exists (select 1 from public.order_item_costs c where c.order_item_id = i.id and c.unit_cost_fcfa is null)
            or not exists (select 1 from public.order_item_costs c where c.order_item_id = i.id)) as unknown
    from public.order_items i join done d on d.id = i.order_id
  ), ex as (
    select x.amount_fcfa, c.name from public.expenses x join public.expense_categories c on c.id = x.category_id
    where x.cancelled_at is null and x.spent_on between p_from and p_to
  ), com as (
    -- Commission inscrite au grand livre des boutiques sur la période (retours déduits).
    select coalesce(sum(l.commission_fcfa), 0)::bigint as commission, coalesce(sum(l.sales_fcfa), 0)::bigint as seller_sales
    from public.shop_ledger l
    where l.kind in ('order', 'return') and not private.is_platform_shop(l.shop_id)
      and (l.created_at at time zone 'Africa/Ouagadougou')::date between p_from and p_to
  ), k as (
    select coalesce((select sum(total_fcfa) from done), 0)::bigint as sales,
           (select commission from com) as commission, (select seller_sales from com) as seller_sales,
           coalesce((select sum(delivery_fee_fcfa) from done), 0)::bigint as fees,
           coalesce((select sum(net) from items), 0)::bigint as items_sales,
           coalesce((select sum(net) from items where not unknown), 0)::bigint as known_sales,
           coalesce((select sum(net) from items where unknown), 0)::bigint as unknown_sales,
           coalesce((select sum(quantity) from items where unknown), 0)::bigint as unknown_pieces,
           coalesce((select sum(quantity) from items), 0)::bigint as pieces,
           coalesce((select sum(cost) from items where not unknown), 0)::bigint as cost,
           coalesce((select sum(amount_fcfa) from ex), 0)::bigint as expenses,
           (select count(*) from ex) as expenses_count,
           (select count(*) from done) as orders
  )
  select jsonb_build_object(
    'sales_fcfa', k.sales, 'orders', k.orders, 'delivery_fees_fcfa', k.fees, 'items_sales_fcfa', k.items_sales,
    'known_sales_fcfa', k.known_sales, 'unknown_sales_fcfa', k.unknown_sales, 'unknown_pieces', k.unknown_pieces,
    'pieces', k.pieces, 'cost_fcfa', k.cost, 'gross_margin_fcfa', k.known_sales - k.cost,
    'margin_pct', case when k.known_sales > 0 then round((k.known_sales - k.cost) * 1000.0 / k.known_sales) / 10 end,
    'expenses_fcfa', k.expenses, 'expenses_count', k.expenses_count,
    -- Gain de BurkiBuy : commission + marge de la boutique BurkiBuy − dépenses (frais de livraison non comptés).
    -- Livraisons offertes par BurkiBuy : montré à part, comme les autres frais de livraison (non déduit).
    'offered_fcfa', (select coalesce(sum(o.delivery_offered_fcfa), 0) from public.orders o where o.delivery_offered_by = 'platform' and o.status in ('delivered', 'closed')
                       and exists (select 1 from public.order_events e where e.order_id = o.id and e.to_status = 'delivered' and private.local_day(e.created_at) between p_from and p_to)),
    'commission_fcfa', k.commission, 'seller_sales_fcfa', k.seller_sales,
    'profit_fcfa', k.commission + k.known_sales - k.cost - k.expenses,
    'by_category', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'sales_fcfa', g.sales, 'margin_fcfa', g.margin,
                                                                 'margin_pct', case when g.sales > 0 then round(g.margin * 1000.0 / g.sales) / 10 end)
                                              order by g.margin desc)
                             from (select coalesce(c.name, 'Sans catégorie') as name, sum(i.net) as sales, sum(i.net - i.cost) as margin
                                   from items i join public.products p on p.id = i.product_id
                                   left join public.categories c on c.id = p.category_id
                                   where not i.unknown group by 1) g), '[]'),
    'products', coalesce((select jsonb_agg(jsonb_build_object('id', g.product_id, 'name', g.name, 'thumb', private.product_thumb(g.product_id),
                                                              'pieces', g.pieces, 'sales_fcfa', g.sales,
                                                              'margin_fcfa', case when not g.unknown then g.margin end,
                                                              'margin_pct', case when not g.unknown and g.sales > 0 then round(g.margin * 1000.0 / g.sales) / 10 end,
                                                              'unknown', g.unknown)
                                           order by g.unknown, g.margin desc nulls last)
                          from (select i.product_id, p.name, sum(i.quantity) as pieces, sum(i.net) as sales,
                                       sum(i.net - coalesce(i.cost, 0)) as margin, bool_or(i.unknown) as unknown
                                from items i join public.products p on p.id = i.product_id
                                group by i.product_id, p.name) g), '[]'),
    'unknown_products', coalesce((select jsonb_agg(distinct jsonb_build_object('id', p.id, 'name', p.name))
                                  from items i join public.products p on p.id = i.product_id where i.unknown), '[]'),
    'expenses_by_category', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'amount_fcfa', g.amount) order by g.amount desc)
                                      from (select name, sum(amount_fcfa) as amount from ex group by name) g), '[]')
  )
  from k;
$function$;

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
                            -- Règles montrées dans le panier (lot 5) ; le serveur les vérifie à la commande.
                            'rules', jsonb_build_object('min_shop', private.setting_int('orders.min_shop_amount', 0),
                              'free_min', case when private.setting_on('delivery.free_enabled') and private.setting_on('orders.delivery_enabled') then private.setting_int('delivery.free_min', 25000) end,
                              'free_cities', coalesce((select value from public.app_settings where key = 'delivery.free_cities'), '[]')),
                            'complete', v_complete and jsonb_array_length(v_items) > 0);
end;
$function$;

CREATE OR REPLACE FUNCTION public.site_menu()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with i as materialized (select x.id, x.path, x.brand_id, x.recent, x.published_at from private.site_items() x),
  c as (
    select c.id, c.parent_id, c.slug, c.name, c.image_path, c.description, c.position,
           (select count(*) from i where c.id = any (i.path)) as n,
           -- Sous-rayon sans image : la photo de son article le plus vendu.
           case when c.parent_id is not null and c.image_path is null then
             (select private.product_thumb(i.id) from i where c.id = any (i.path) order by i.recent desc, i.published_at desc limit 1) end as thumb
    from public.categories c where c.status = 'published'
  )
  select jsonb_build_object(
    'categories', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'parent_id', c.parent_id, 'slug', c.slug, 'name', c.name,
                     'image_path', coalesce(c.image_path, c.thumb), 'description', c.description, 'count', c.n) order by c.position, c.name), '[]') from c),
    'brands', (select coalesce(jsonb_agg(jsonb_build_object('slug', b.slug, 'name', b.name, 'logo_path', b.logo_path, 'count', x.n,
                      'categories', x.cats) order by b.position, x.n desc, b.name), '[]')
               from public.brands b
               join lateral (select count(*) as n, coalesce(jsonb_agg(distinct i.path[array_upper(i.path, 1)]) filter (where i.path <> '{}'), '[]') as cats
                             from i where i.brand_id = b.id) x on x.n > 0
               where b.status = 'published'),
    'settings', (select coalesce(jsonb_object_agg(s.key, s.value), '{}') from public.app_settings s
                 where s.is_public and (s.key like 'site.%' or s.key in ('address.cities', 'delivery.lead_hours', 'delivery.default_lead_hours',
                   'orders.delivery_enabled', 'orders.pickup_enabled', 'orders.pickup_place', 'orders.max_qty_per_item', 'returns.window_days',
                   'returns.enabled', 'returns.conditions', 'shop.identity', 'support.whatsapp_e164', 'payments.mobile_money',
                   'payments.proofs_enabled', 'share.app_url', 'help.faq', 'marketplace.reports_enabled', 'marketplace.open_enabled',
                   'product.low_stock_note', 'legal.terms_version', 'app.notice', 'app.maintenance', 'delivery.service_hours', 'delivery.holidays',
                   'delivery.free_enabled', 'delivery.free_min', 'delivery.free_cities', 'orders.min_shop_amount'))),
    'loyalty', coalesce((private.loyalty_cfg() ->> 'enabled')::boolean, false),
    'delivery_from', private.delivery_fee_settings(null));
$function$;

CREATE OR REPLACE FUNCTION private.notify(p_user uuid, p_code text, p_vars jsonb, p_data jsonb, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_tpl public.notification_templates;
  v_id uuid;
  v_channels jsonb;
  v_prefs public.notification_preferences;
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_push text;
  v_choice text := 'send';
  v_key text := private.client_notice_key(p_code);
begin
  select * into v_tpl from public.notification_templates where code = p_code and active;
  if not found or p_user is null then
    return;
  end if;
  select * into v_prefs from public.notification_preferences where user_id = p_user;
  -- Messages d'une boutique : réglés par le vendeur dans Mes notifications (lot 4), pas par « Compte ».
  if p_code like 'shop.%' then
    v_choice := private.shop_notice_choice(p_user, p_code);
    if v_choice = 'none' then return; end if;
  elsif v_key in ('favorites', 'points', 'reopen') then
    -- Choix du client, un par un (lot 5).
    if v_key = any (coalesce(v_prefs.muted, '{}')) then return; end if;
  elsif found and ((v_tpl.category::text = 'promotions' and not v_prefs.promotions)
                or (v_tpl.category::text = 'account' and not v_prefs.account)) then
    return;
  end if;
  v_push := case when v_note is null then private.render_template(v_tpl.push_body_tpl, p_vars)
                 else left(coalesce(p_vars ->> 'numero', '') || ' : ' || v_note, 200) end;
  insert into public.notifications (user_id, template_code, category, title, body, push_body, data)
  values (p_user, p_code, v_tpl.category, private.render_template(v_tpl.title_tpl, p_vars),
          private.render_template(v_tpl.body_tpl, p_vars) || coalesce(E'\n« ' || v_note || ' »', ''), v_push,
          coalesce(p_data, '{}'))
  returning id into v_id;
  select value into v_channels from public.app_settings where key = 'notifications.channels';
  insert into public.notification_outbox (notification_id, channel)
  select v_id, c::public.notification_channel
  from jsonb_each(coalesce(v_channels, '{}')) as e(c, enabled)
  where enabled = 'true'::jsonb and c in ('push', 'whatsapp', 'sms', 'email')
    and (c <> 'push' or (coalesce(v_prefs.push, true) and v_choice = 'send'))
    and (c <> 'push' or v_tpl.category::text <> 'orders' or v_key = 'payments' or coalesce(v_prefs.orders, true))
    and (c <> 'push' or v_key is distinct from 'payments' or not 'payments' = any (coalesce(v_prefs.muted, '{}')))
    and (c <> 'whatsapp' or coalesce(v_prefs.whatsapp, false));
  perform private.client_email_enqueue(p_user, p_code, p_vars, p_data, v_note);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_notification_preferences()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(
    (select jsonb_build_object('orders', p.orders, 'promotions', p.promotions, 'account', p.account,
                               'push', p.push, 'whatsapp', p.whatsapp,
                               'email_orders', p.email_orders, 'email_promotions', p.email_promotions)
     from public.notification_preferences p where p.user_id = auth.uid()),
    '{"orders": true, "promotions": true, "account": true, "push": true, "whatsapp": false,
      "email_orders": true, "email_promotions": false}'::jsonb)
  || (select jsonb_build_object('payments', not 'payments' = any (m), 'favorites', not 'favorites' = any (m), 'reopen', not 'reopen' = any (m), 'points', not 'points' = any (m))
      from (select coalesce((select p.muted from public.notification_preferences p where p.user_id = auth.uid()), '{}') as m) x)
  || (select jsonb_build_object('email', a.email, 'email_source', a.source) from private.client_email_address(auth.uid()) a);
$function$;

CREATE OR REPLACE FUNCTION public.set_my_notification_preferences(p_prefs jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  k text;
begin
  if v_uid is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  if p_prefs is null or jsonb_typeof(p_prefs) <> 'object' then
    raise exception 'Préférences invalides.' using errcode = '22023';
  end if;
  for k in select jsonb_object_keys(p_prefs) loop
    if k not in ('orders', 'promotions', 'account', 'push', 'whatsapp', 'email_orders', 'email_promotions', 'payments', 'favorites', 'reopen', 'points')
       or jsonb_typeof(p_prefs -> k) <> 'boolean' then
      raise exception 'Préférence inconnue : %.', k using errcode = '22023';
    end if;
  end loop;
  insert into public.notification_preferences (user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.notification_preferences set
    orders = coalesce((p_prefs ->> 'orders')::boolean, orders),
    promotions = coalesce((p_prefs ->> 'promotions')::boolean, promotions),
    account = coalesce((p_prefs ->> 'account')::boolean, account),
    push = coalesce((p_prefs ->> 'push')::boolean, push),
    whatsapp = coalesce((p_prefs ->> 'whatsapp')::boolean, whatsapp),
    email_orders = coalesce((p_prefs ->> 'email_orders')::boolean, email_orders),
    email_promotions = coalesce((p_prefs ->> 'email_promotions')::boolean, email_promotions),
    muted = (select coalesce(array_agg(x), '{}') from (
        select unnest(muted) as x except select key from jsonb_each(p_prefs) where key in ('payments', 'favorites', 'reopen', 'points')
        union select key from jsonb_each(p_prefs) where key in ('payments', 'favorites', 'reopen', 'points') and value = 'false') z),
    updated_at = now()
  where user_id = v_uid;
  return public.get_my_notification_preferences();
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
  v_goods jsonb;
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
  v_goods := jsonb_build_object('total', replace(to_char(v_order.total_fcfa - v_order.delivery_fee_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA');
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
        perform private.notify(v_shop.owner_id, 'shop.order_received', v_vars || v_goods || jsonb_build_object('boutique', v_shop.name),
          jsonb_build_object('route', '/ma-boutique/commandes/' || v_order.id, 'order_id', v_order.id));
      elsif new.to_status = 'cancelled' and new.from_status is distinct from 'cancelled' and v_order.released_at is not null then
        perform private.notify(v_shop.owner_id, 'shop.order_cancelled', v_vars || v_goods,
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

  for v_team in select private.alert_users('order_new') loop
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
             and private.shop_deadline(x.shop_id, x.released_at, least(greatest(private.setting_int('orders.seller_remind_hours', 2), 1), private.order_late_hours())) < now()
           order by x.created_at for update skip locked loop
    if o.reminded_at is null then
      perform private.remind_seller(o);
      v_n := v_n + 1;
    end if;
    if o.alerted_at is null and private.order_is_late(o) then
      select name into v_name from public.shops where id = o.shop_id;
      update public.orders set alerted_at = now() where id = o.id;
      for v_team in select private.alert_users('order_late') loop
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
    for v_team in select private.alert_users('payout_late') loop
      perform private.notify(v_team, 'team.payout.late',
        jsonb_build_object('boutique', (select name from public.shops where id = p.shop_id), 'montant', private.fcfa(p.amount_fcfa)),
        jsonb_build_object('route', '/admin/retraits/' || p.id, 'payout_id', p.id));
    end loop;
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$function$;

CREATE OR REPLACE FUNCTION private.return_to_team(p_id uuid, p_why text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v record;
  u uuid;
  v_text text := case p_why when 'no_answer' then 'le vendeur n''a pas répondu' when 'contest' then 'le client conteste le refus' else 'le vendeur signale un problème' end;
begin
  select o.id, o.number, s.name, s.owner_id into v from public.return_requests r join public.orders o on o.id = r.order_id join public.shops s on s.id = o.shop_id where r.id = p_id;
  for u in select private.alert_users('return') loop
    perform private.notify(u, 'team.return_decide', jsonb_build_object('numero', v.number, 'boutique', v.name, 'motif', v_text),
      jsonb_build_object('route', '/admin/retours', 'order_id', v.id, 'return_id', p_id));
  end loop;
  if p_why <> 'problem' then
    perform private.notify(v.owner_id, 'shop.return_escalated', jsonb_build_object('numero', v.number,
      'motif', case p_why when 'no_answer' then 'le délai de réponse est passé' else 'le client n''est pas d''accord avec votre refus' end),
      jsonb_build_object('route', '/ma-boutique/retours/' || p_id, 'order_id', v.id, 'return_id', p_id));
  end if;
end;
$function$;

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
  for u in select private.alert_users('return') loop
    perform private.notify(u, 'team.return_request',
      jsonb_build_object('numero', v_order.number, 'motif', case p_reason when 'defective' then 'article défectueux'
        when 'not_conforming' then 'article non conforme' else 'taille qui ne convient pas' end),
      jsonb_build_object('route', '/admin/retours'));
  end loop;
  return v_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.return_step(p_id uuid, p_step text, p_note text DEFAULT NULL::text, p_restock boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      for u in select private.alert_users('return') loop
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
$function$;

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
    private.order_due(v_order.id) - private.order_paid(p_order_id)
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
  for u in select private.alert_users('proof') loop
    perform private.notify(u, 'team.payment_proof',
      jsonb_build_object('numero', case when p_group then coalesce(v_order.group_number, v_order.number) else v_order.number end, 'montant', p_amount_fcfa || ' FCFA',
                         'moyen', case p_method when 'orange_money' then 'Orange Money' else 'Moov Money' end),
      jsonb_build_object('route', '/admin/captures'));
  end loop;
  return v_id;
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
  for v_team in select private.alert_users('proof') loop
    perform private.notify(v_team, 'team.settlement.received', jsonb_build_object('boutique', v_name, 'montant', private.fcfa(p_amount_fcfa)),
      jsonb_build_object('route', '/admin/retraits', 'shop_id', v_shop));
  end loop;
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
  for v_team in select private.alert_users('payout') loop
    perform private.notify(v_team, 'team.payout.requested', jsonb_build_object('boutique', v_name, 'montant', private.fcfa(p_amount_fcfa)),
      jsonb_build_object('route', '/admin/retraits/' || v_payout.id, 'payout_id', v_payout.id));
  end loop;
  return private.payout_json(v_payout);
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_order_delivery(p_order_id uuid, p_courier_id uuid, p_date date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
  v_manager boolean := private.has_permission('orders.manage');
  v_date text;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or not private.has_permission('orders.read') then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if not v_manager then
    -- Le livreur ne change que la date de ses propres livraisons.
    if not private.has_permission('deliveries.manage') or v_order.courier_id is distinct from auth.uid()
       or p_courier_id is distinct from v_order.courier_id then
      raise exception 'Permission insuffisante.' using errcode = '42501';
    end if;
  end if;
  if v_order.fulfillment <> 'delivery' then
    raise exception 'Cette commande est à retirer à la boutique.' using errcode = '22023';
  end if;
  if v_order.handed_by = 'seller' then
    raise exception 'Le vendeur livre lui-même cette commande.' using errcode = '22023';
  end if;
  if v_order.status in ('delivered', 'collected', 'closed', 'cancelled') then
    raise exception 'Cette commande est déjà terminée.' using errcode = '22023';
  end if;
  if p_courier_id is not null and not exists (
       select 1 from private.users_with_permission('deliveries.manage') u where u = p_courier_id) then
    raise exception 'Choisissez un membre de l''équipe chargé des livraisons.' using errcode = '22023';
  end if;
  if p_date is not null and p_date < current_date then
    raise exception 'La date prévue ne peut pas être passée.' using errcode = '22023';
  end if;
  update public.orders set courier_id = p_courier_id, delivery_date = p_date where id = p_order_id;
  v_date := case when p_date is null then '' else ' le ' || to_char(p_date, 'DD/MM/YYYY') end;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (p_order_id, v_order.status, v_order.status, auth.uid(),
          'Livraison : ' || coalesce(private.person_name(p_courier_id), 'aucun livreur')
            || case when p_date is null then '' else ', prévue le ' || to_char(p_date, 'DD/MM/YYYY') end,
          false);
  if p_courier_id is not null and p_courier_id is distinct from v_order.courier_id then
    -- Le livreur choisi est prévenu, sauf s'il a coupé cette alerte ou si son rôle ne la reçoit plus.
    if not exists (select 1 from public.notification_preferences n where n.user_id = p_courier_id and 'team.delivery' = any (n.muted))
       and ('livraison' = any (private.alert_roles('delivery')) or not exists (select 1 from public.user_roles ur join public.roles r on r.id = ur.role_id
              where ur.user_id = p_courier_id and r.code = 'livraison')) then
      perform private.notify(p_courier_id, 'team.delivery.assigned',
        jsonb_build_object('numero', v_order.number, 'date', v_date),
        jsonb_build_object('route', '/admin/livraisons', 'order_id', v_order.id));
    end if;
    perform private.notify(u, 'team.delivery.planned', jsonb_build_object('numero', v_order.number, 'date', v_date, 'livreur', coalesce(private.person_name(p_courier_id), 'un livreur')),
        jsonb_build_object('route', '/admin/commandes/' || v_order.id, 'order_id', v_order.id))
    from private.alert_users('delivery') u
    where u <> p_courier_id and u is distinct from auth.uid()
      and exists (select 1 from public.user_roles ur join public.roles r on r.id = ur.role_id where ur.user_id = u and r.code <> 'livraison' and r.code = any (private.alert_roles('delivery')));
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION private.watch_marketplace()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform private.send_receipt_reminders();
  perform private.send_statement_notices();
  perform private.send_due_announcements();
  perform private.watch_shop_pauses();
  perform private.send_team_digest();
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_stats(p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date, p_group text DEFAULT 'day'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      (select coalesce(sum((ok.total_fcfa - ok.delivery_fee_fcfa)), 0) from ok where (case p_group when 'day' then private.local_day(ok.created_at)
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
    select o.id, o.number, o.owner_id, o.status, private.order_due(o.id) - coalesce((select sum(p.amount_fcfa) from public.payments p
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
      'basket_new_fcfa', case when v_finance then (select round(avg((ok.total_fcfa - ok.delivery_fee_fcfa))) from ok join firsts f on f.owner_id = ok.owner_id
                                                   where private.local_day(f.first_at) between v_from and v_to) end,
      'basket_returning_fcfa', case when v_finance then (select round(avg((ok.total_fcfa - ok.delivery_fee_fcfa))) from ok join firsts f on f.owner_id = ok.owner_id
                                                         where private.local_day(f.first_at) < v_from) end),
    'top_customers', case when v_people then (select coalesce(jsonb_agg(jsonb_build_object('id', owner_id, 'name', private.person_name(owner_id),
                       'orders', n, 'amount_fcfa', case when v_finance then a end) order by a desc), '[]')
                     from (select owner_id, count(*) as n, sum(total_fcfa - delivery_fee_fcfa) as a from ok where owner_id is not null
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
  return v_result || jsonb_build_object('genders', private.gender_stats(v_from, v_to, v_finance));
end;
$function$;

CREATE OR REPLACE FUNCTION private.admin_get_customer_p2a(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_profile public.profiles;
  v_user auth.users;
  v_staff boolean;
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_profile from public.profiles where id = p_user_id;
  if not found then
    raise exception 'Client introuvable.' using errcode = 'P0002';
  end if;
  select * into v_user from auth.users where id = p_user_id;
  v_staff := exists (select 1 from public.user_roles where user_id = p_user_id);

  return jsonb_build_object(
    'id', v_profile.id,
    'first_name', v_profile.first_name,
    'last_name', v_profile.last_name,
    'name', nullif(trim(concat_ws(' ', v_profile.last_name, v_profile.first_name)), ''),
    'email', v_user.email::text,
    'whatsapp', v_profile.whatsapp_e164, 'gender', v_profile.gender,
    'status', v_profile.status,
    'created_at', v_profile.created_at,
    'last_seen_at', v_user.last_sign_in_at,
    'is_guest', coalesce(v_user.is_anonymous, false),
    'profile_completed', v_profile.profile_completed_at is not null,
    'is_staff', v_staff,
    'stats', private.customer_stats(p_user_id),
    'insights', private.customer_insights(p_user_id),
    'reviews_count', (select count(*) from public.product_reviews where user_id = p_user_id),
    'reviews', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                  select rv.rating, rv.comment, rv.created_at, rv.status, p.name as product_name
                  from public.product_reviews rv join public.products p on p.id = rv.product_id
                  where rv.user_id = p_user_id order by rv.created_at desc limit 5) r),
    'addresses', (select coalesce(jsonb_agg(jsonb_build_object(
                    'id', a.id, 'label', a.label, 'city', a.city, 'district', a.district, 'sector', a.sector,
                    'landmark', a.landmark, 'phone', a.phone, 'is_default', a.is_default)
                    order by a.is_default desc, a.created_at), '[]')
                  from public.addresses a where a.user_id = p_user_id),
    'orders', (select coalesce(jsonb_agg(jsonb_build_object(
                 'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
                 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'created_at', o.created_at,
                 'paid_fcfa', private.order_paid(o.id),
                 'articles', (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id),
                 'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                              select private.product_thumb(i.product_id) as path from public.order_items i
                              where i.order_id = o.id order by i.position limit 3) t where t.path is not null))
                 order by o.created_at desc), '[]')
               from public.orders o where o.owner_id = p_user_id),
    'can_manage', private.has_permission('customers.manage') and p_user_id <> auth.uid()
                  and (not v_staff or private.has_permission('users.manage'))
  );
end;
$function$;

CREATE OR REPLACE FUNCTION private.audit_setting_label(p_key text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select coalesce(case p_key
    when 'delivery.free_enabled' then 'Livraison offerte' when 'delivery.free_min' then 'Livraison offerte dès (F)' when 'delivery.free_cities' then 'Villes de la livraison offerte'
    when 'delivery.free_payer' then 'Qui paie la livraison offerte' when 'delivery.service_hours' then 'Heures de service' when 'delivery.holidays' then 'Jours fériés'
    when 'orders.min_shop_amount' then 'Commande minimum par boutique (F)' when 'app.notice' then 'Bandeau d''information' when 'app.maintenance' then 'Mode maintenance'
    when 'team.alerts' then 'Alertes de l''équipe' when 'team.digest_enabled' then 'Résumé du soir' when 'team.digest_hour' then 'Heure du résumé du soir'
    when 'address.cities' then 'Villes desservies' when 'announcements.weekly_max' then 'Annonces par semaine' when 'app.home_sections' then 'Accueil de l''application'
    when 'catalog.color_palette' then 'Palette de couleurs' when 'catalog.sizes' then 'Tailles proposées' when 'customers.loyal_min_orders' then 'Client fidèle à partir de'
    when 'customers.relaunch_days' then 'Client à relancer après (jours)' when 'delivery.city_carriers' then 'Qui livre, ville par ville' when 'delivery.city_fees' then 'Frais de livraison par ville'
    when 'delivery.default_carrier' then 'Qui livre par défaut' when 'delivery.default_fee' then 'Frais de livraison par défaut' when 'delivery.default_lead_hours' then 'Délai de livraison des autres villes (h)'
    when 'delivery.fee_to_carrier' then 'Frais de livraison au livreur' when 'delivery.lead_hours' then 'Délais de livraison par ville' when 'email.daily_limit' then 'E-mails par jour'
    when 'help.faq' then 'Questions fréquentes' when 'help.sellers' then 'Aide aux vendeurs' when 'marketplace.seller_promos' then 'Promotions des vendeurs' when 'marketplace.seller_codes' then 'Codes des vendeurs'
    when 'marketplace.pause_enabled' then 'Pause d''une boutique' when 'marketplace.pause_max_days' then 'Pause la plus longue (jours)' when 'marketplace.thanks_enabled' then 'Remerciement des vendeurs' when 'home.guarantees' then 'Garanties de l''accueil' when 'legal.terms_version' then 'Version des conditions' when 'loyalty.config' then 'Fidélité'
    when 'marketplace.badge_enabled' then 'Vérification des boutiques' when 'marketplace.banners_enabled' then 'Bannières des boutiques' when 'marketplace.banners_verified_only' then 'Bannières réservées aux boutiques vérifiées'
    when 'marketplace.blocked_words' then 'Mots interdits' when 'marketplace.brand_auto' then 'Marques acceptées sans contrôle' when 'marketplace.brand_pending_max' then 'Marques en attente par boutique'
    when 'marketplace.brand_proposals' then 'Marques proposées par les vendeurs' when 'marketplace.max_photos' then 'Photos par article' when 'marketplace.max_products' then 'Articles par boutique'
    when 'marketplace.open_enabled' then 'Ouverture de boutiques' when 'marketplace.pickup_enabled' then 'Retrait chez le vendeur' when 'marketplace.reports_daily_max' then 'Signalements par jour'
    when 'marketplace.reports_enabled' then 'Signalements' when 'marketplace.return_days_max' then 'Délai de retour maximum (jours)' when 'marketplace.review_replies' then 'Réponses des vendeurs aux avis'
    when 'marketplace.staff_edits_products' then 'L''équipe modifie les articles des vendeurs' when 'marketplace.document_minutes' then 'Ouverture d''une pièce (minutes)' when 'notifications.channels' then 'Canaux de notification'
    when 'orders.change_request_statuses' then 'Demandes de modification' when 'orders.client_cancel_statuses' then 'Annulation par le client' when 'orders.delivery_enabled' then 'Livraison'
    when 'orders.limit_qty_to_stock' then 'Quantité limitée au stock' when 'orders.max_qty_per_item' then 'Quantité maximum par article' when 'orders.min_quantity' then 'Quantité minimum'
    when 'orders.number_digits' then 'Numéro de commande' when 'orders.number_prefix' then 'Numéro de commande' when 'orders.pickup_enabled' then 'Retrait en boutique' when 'orders.pickup_place' then 'Lieu de retrait'
    when 'orders.quick_messages' then 'Messages rapides' when 'orders.receipt_remind_again_hours' then 'Second rappel « J''ai bien reçu » (h)' when 'orders.receipt_remind_hours' then 'Rappel « J''ai bien reçu » (h)'
    when 'orders.receipt_reminder' then 'Rappel « J''ai bien reçu »' when 'orders.seller_alert_hours' then 'Alerte si une boutique ne confirme pas (h)' when 'orders.seller_auto_cancel' then 'Annulation si une boutique ne répond pas'
    when 'orders.seller_remind_hours' then 'Rappel à la boutique (h)' when 'payments.cod_default' then 'Paiement à la livraison des nouvelles boutiques' when 'payments.mobile_money' then 'Comptes mobile money'
    when 'payments.proofs_enabled' then 'Captures de paiement' when 'payouts.debt_block' then 'Blocage pour somme due' when 'payouts.debt_limit' then 'Limite de la somme due (F)' when 'payouts.debt_reopen' then 'Réouverture après règlement'
    when 'payouts.debt_warn_percent' then 'Alerte de la somme due (%)' when 'payouts.delay_hours' then 'Délai des retraits (h)' when 'payouts.identity_required' then 'Pièce exigée pour un retrait'
    when 'payouts.min_amount' then 'Retrait minimum (F)' when 'payouts.release_on_confirm' then 'Argent libéré dès la confirmation' when 'product.image_download' then 'Téléchargement des images'
    when 'product.low_stock_note' then '« Plus que N en stock »' when 'product.reassurance' then 'Textes rassurants' when 'promo.blink' then 'Promo qui clignote' when 'returns.client_pays' then 'Le client paie le retour'
    when 'returns.conditions' then 'Conditions de retour' when 'returns.contest_days' then 'Contestation d''un retour (jours)' when 'returns.enabled' then 'Retours' when 'returns.no_delay' then 'Argent sans délai'
    when 'returns.remind_hours' then 'Rappel d''un retour (h)' when 'returns.seller_hours' then 'Réponse du vendeur à un retour (h)' when 'returns.window_days' then 'Délai de retour (jours)'
    when 'share.app_url' then 'Lien de l''application' when 'share.message' then 'Message de partage' when 'shop.discount_as_amount' then 'Affichage des promotions' when 'shop.identity' then 'Identité de BurkiBuy'
    when 'shop.sales_badge_cards' then '« N vendus » sur les cartes' when 'shop.sales_badge_min' then '« N vendus » à partir de' when 'shop.sales_badge_product' then '« N vendus » sur la fiche'
    when 'site.budget_price' then 'Petit budget (F)' when 'site.empty_types' then 'Catégories vides' when 'site.flash_days' then 'Promo : jours avant la fin' when 'site.hero_banners' then 'Bannières de l''accueil'
    when 'site.page_size' then 'Articles par page' when 'site.rayon_blocks' then 'Blocs de catégories' when 'site.sections' then 'Accueil du site' when 'site.android_app' then 'Lien vers l''application'
    when 'support.whatsapp_e164' then 'WhatsApp de BurkiBuy' when 'team.invitation_days' then 'Validité d''une invitation (jours)' when 'team.invitation_email' then 'E-mail d''invitation' when 'team.invitation_message' then 'Message d''invitation'
  end, case split_part(p_key, '.', 1) when 'admin_email' then 'E-mails à l''administrateur' when 'client_email' then 'E-mails aux clients' when 'stats' then 'Alertes des statistiques'
    when 'orders' then 'Commandes' when 'payments' then 'Paiements' when 'payouts' then 'Retraits' when 'marketplace' then 'Place de marché' when 'site' then 'Site' when 'loyalty' then 'Fidélité'
    when 'delivery' then 'Livraison' when 'returns' then 'Retours' when 'push' then 'Notifications' else 'Réglage' end);
$function$;

CREATE OR REPLACE FUNCTION private.audit_field_label(p_field text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case p_field
    when 'name' then 'nom' when 'title' then 'titre' when 'title_tpl' then 'titre' when 'body_tpl' then 'message' when 'body' then 'texte'
    when 'push_body_tpl' then 'texte de l''écran verrouillé' when 'message' then 'message' when 'description' then 'description'
    when 'price_fcfa' then 'prix' when 'promo_price_fcfa' then 'prix promo' when 'promo_starts_at' then 'début de la promo'
    when 'promo_ends_at' then 'fin de la promo' when 'amount_fcfa' then 'montant' when 'total_fcfa' then 'total'
    when 'items_total_fcfa' then 'total des articles' when 'delivery_fee_fcfa' then 'frais de livraison' when 'discount_fcfa' then 'remise'
    when 'unit_cost_fcfa' then 'prix d''achat' when 'cost_fcfa' then 'coût' when 'min_order_fcfa' then 'commande minimum' when 'on_hand' then 'stock'
    when 'reserved' then 'réservés' when 'reorder_threshold' then 'seuil d''alerte' when 'quantity' then 'quantité' when 'status' then 'état'
    when 'active' then 'actif' when 'position' then 'ordre' when 'choices' then 'choix' when 'features' then 'caractéristiques'
    when 'sku' then 'référence' when 'reference' then 'référence' when 'label' then 'libellé' when 'size' then 'taille' when 'color_name' then 'couleur'
    when 'availability' then 'disponibilité' when 'hidden_by_shop' then 'masqué par la boutique' when 'withdrawn_reason' then 'motif du retrait'
    when 'withdrawn_at' then 'retiré de la vente le' when 'published_at' then 'mis en ligne le' when 'archived_at' then 'archivé le'
    when 'cod_enabled' then 'paiement à la livraison' when 'pickup_enabled' then 'retrait sur place' when 'return_days' then 'délai de retour (jours)'
    when 'city' then 'ville' when 'district' then 'quartier' when 'verified_at' then 'vérifiée le' when 'banner_path' then 'bannière'
    when 'logo_path' then 'logo' when 'image_path' then 'image' when 'avatar_path' then 'photo' when 'photo_path' then 'photo' when 'proof_path' then 'justificatif'
    when 'method' then 'moyen' when 'phone' then 'téléphone' when 'holder' then 'titulaire' when 'contact_phone' then 'téléphone'
    when 'whatsapp_e164' then 'WhatsApp' when 'contact_email' then 'e-mail' when 'first_name' then 'prénom' when 'last_name' then 'nom'
    when 'reason' then 'motif' when 'reject_reason' then 'motif du refus' when 'void_reason' then 'motif de l''annulation' when 'hidden_reason' then 'motif'
    when 'cancel_reason' then 'motif de l''annulation' when 'note' then 'note' when 'staff_note' then 'note de l''équipe' when 'comment' then 'commentaire'
    when 'reply' then 'réponse' when 'rating' then 'note' when 'starts_at' then 'début' when 'ends_at' then 'fin' when 'ended_at' then 'terminée le'
    when 'value' then 'valeur' when 'code' then 'code' when 'kind' then 'type' when 'max_uses' then 'nombre d''utilisations' when 'audience' then 'public'
    when 'recipients' then 'destinataires' when 'scheduled_at' then 'programmée pour' when 'sent_at' then 'envoyée le' when 'delivery_date' then 'date de livraison'
    when 'fulfillment' then 'remise' when 'address' then 'adresse' when 'points' then 'points' when 'subject' then 'objet' when 'show_button' then 'bouton affiché'
    when 'number' then 'numéro' when 'spent_on' then 'date de la dépense' when 'refund_fcfa' then 'remboursement' when 'subtitle' then 'sous-titre'
    when 'decided_at' then 'décidé le' when 'requested_at' then 'demandé le' when 'taken_at' then 'ouvert le' when 'received_at' then 'reçu le'
    when 'voided_at' then 'annulé le' when 'due_at' then 'à envoyer avant' when 'free_shipping' then 'livraison offerte' when 'columns' then 'colonnes'
    when 'rows' then 'lignes' when 'seller_type' then 'type de vendeur' when 'gender' then 'sexe' when 'categorie' then 'catégorie' when 'commission_rate' then 'commission (%)' when 'general_rate' then 'taux général (%)'
    when 'carrier' then 'qui livre' when 'pending' then 'en attente' when 'terms_version' then 'version des conditions'
    when 'terms_accepted_at' then 'conditions acceptées le' when 'profile_completed_at' then 'profil complété le' when 'debt' then 'somme due'
    when 'paused_until' then 'en pause jusqu''au' when 'pause_message' then 'message de pause' when 'opening' then 'horaires' when 'closed_days' then 'jours fermés'
    when 'prep_days' then 'préparation (jours)' when 'banner_design' then 'modèle de bannière' when 'design' then 'modèle de bannière' when 'slug' then 'lien court'
    when 'is_default' then 'compte par défaut' when 'seller_discount_fcfa' then 'remise payée par la boutique'
    when 'category_id' then 'catégorie' when 'brand_id' then 'marque' when 'courier_id' then 'livreur' when 'pay_first' then 'paiement à la commande'
  end;
$function$;

CREATE OR REPLACE FUNCTION private.audit_line(a private.audit_logs)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  r jsonb := coalesce(a.after, a.before, '{}');
  b jsonb := coalesce(a.before, '{}');
  e text := replace(a.entity, 'public.', '');
  v_noun text;
  v_f boolean := false;
  v_tone text;
  v_title text;
  v_name text;
  v_extra text;
  v_rows jsonb := '[]';
  v_short text;
  v_new text := r ->> 'status';
  v_status_changed boolean := a.action = 'update' and b ->> 'status' is distinct from r ->> 'status';
begin
  select x.n, x.f into v_noun, v_f from (values
    ('orders', 'Commande', true), ('payments', 'Paiement', false), ('payment_proofs', 'Capture de paiement', true), ('cash_handovers', 'Remise de caisse', true),
    ('products', 'Article', false), ('product_variants', 'Choix d''un article', false), ('product_media', 'Photo d''un article', true), ('product_stock', 'Stock', false),
    ('product_costs', 'Prix d''achat', false), ('product_size_costs', 'Prix d''achat', false), ('categories', 'Catégorie', true), ('brands', 'Marque', true),
    ('promotions', 'Promotion', true), ('promo_codes', 'Code promo', false), ('announcements', 'Annonce', true), ('home_banners', 'Bannière', true),
    ('size_guides', 'Guide des tailles', false), ('product_reviews', 'Avis', false), ('review_photos', 'Photo d''un avis', true), ('return_requests', 'Retour', false),
    ('change_requests', 'Demande de modification', true), ('app_settings', 'Réglage', false), ('notification_templates', 'Message automatique', false),
    ('admin_email_templates', 'E-mail à l''administrateur', false), ('client_email_templates', 'E-mail au client', false), ('profiles', 'Compte', false),
    ('user_roles', 'Rôle d''un membre', false), ('roles', 'Rôle', false), ('role_permissions', 'Droit d''un rôle', false), ('shops', 'Boutique', true),
    ('shop_documents', 'Pièce d''un vendeur', true), ('shop_payouts', 'Retrait', false), ('shop_settlements', 'Règlement', false), ('shop_payout_accounts', 'Compte de retrait', false),
    ('expenses', 'Dépense', true), ('expense_categories', 'Type de dépense', false), ('stock_receipts', 'Entrée de stock', true), ('suppliers', 'Fournisseur', false),
    ('customer_notes', 'Note sur un client', true), ('loyalty_ledger', 'Points de fidélité', false), ('legal_documents', 'Texte juridique', false), ('pricing_rules', 'Ancien tarif', false),
    ('pricing_rule_sets', 'Ancien tarif', false)) x (k, n, f) where x.k = e;
  v_noun := coalesce(v_noun, 'Élément');
  v_f := coalesce(v_f, false);
  v_tone := case when e in ('payments', 'payment_proofs', 'cash_handovers', 'shop_payouts', 'shop_settlements', 'shop_payout_accounts', 'expenses') then 'money'
                 when e in ('user_roles', 'roles', 'role_permissions', 'shop_documents') then 'access'
                 when a.action = 'insert' then 'create' when a.action = 'delete' then 'delete' else 'update' end;
  v_title := v_noun || case a.action when 'insert' then case when e in ('product_media', 'product_variants', 'review_photos', 'customer_notes', 'suppliers') then ' ajouté' else ' créé' end when 'delete' then ' supprimé' else ' modifié' end || case when v_f then 'e' else '' end;

  -- De quoi il s'agit.
  v_name := case
    when e in ('product_variants', 'product_media', 'product_stock', 'product_costs', 'product_size_costs', 'product_reviews', 'stock_receipts')
      then concat_ws(', ', (select p.name from public.products p where p.id::text = r ->> 'product_id'), nullif(r ->> 'label', ''))
    when e in ('payments', 'payment_proofs', 'return_requests', 'change_requests') then (select o.number from public.orders o where o.id::text = r ->> 'order_id')
    when e in ('shop_payouts', 'shop_settlements', 'shop_payout_accounts')
      then concat_ws(', ', r ->> 'number', (select s.name from public.shops s where s.id::text = r ->> 'shop_id'))
    when e = 'shops' then coalesce((select s.name from public.shops s where s.id::text = a.entity_id), r ->> 'name', case when a.action = 'commission' then 'Toutes les boutiques' end)
    when e = 'shop_documents' then (select s.name from public.shops s where s.id::text = r ->> 'shop_id')
    when e = 'user_roles' then private.person_name((r ->> 'user_id')::uuid)
    when e = 'role_permissions' then (select x.name from public.roles x where x.id::text = r ->> 'role_id')
    when e = 'profiles' then private.person_name(a.entity_id::uuid)
    when e = 'customer_notes' then private.person_name((r ->> 'customer_id')::uuid)
    when e = 'loyalty_ledger' then private.person_name((r ->> 'user_id')::uuid)
    when e = 'app_settings' then private.audit_setting_label(a.entity_id)
    when e = 'notification_templates' then r ->> 'title_tpl'
    when e in ('admin_email_templates', 'client_email_templates') then r ->> 'subject'
    when e = 'expenses' then coalesce(nullif(r ->> 'note', ''), (select c.name from public.expense_categories c where c.id::text = r ->> 'category_id'))
    else coalesce(r ->> 'number', r ->> 'name', r ->> 'title', r ->> 'code') end;
  v_name := nullif(v_name, '');

  -- Champs lisibles (les champs techniques ne sont pas montrés).
  if a.action = 'update' then
    select coalesce(jsonb_agg(jsonb_build_object('label', case when e = 'app_settings' then private.audit_setting_label(a.entity_id) else l end,
             'before', private.audit_value(k, x -> 0), 'after', private.audit_value(k, x -> 1)) order by (k = 'status') desc, k), '[]')
      into v_rows from jsonb_each(private.audit_changes(a.before, a.after)) c (k, x), lateral (select private.audit_field_label(k) as l) f where l is not null;
  else
    select coalesce(jsonb_agg(jsonb_build_object('label', l, 'after', private.audit_value(k, x)) order by k), '[]')
      into v_rows from jsonb_each(r) c (k, x), lateral (select private.audit_field_label(k) as l) f
      where l is not null and x not in ('null'::jsonb, '[]'::jsonb, '{}'::jsonb, '""'::jsonb) and e <> 'app_settings';
  end if;
  select string_agg(case when e = 'app_settings' and z ->> 'before' = z ->> 'after' then 'nouvelle valeur'
                         when e = 'app_settings' then (z ->> 'before') || ', puis ' || (z ->> 'after')
                         when z ->> 'before' = z ->> 'after' then (z ->> 'label') || ' (nouvelle version)'
                         when z ->> 'before' = 'vide' then (z ->> 'label') || ' ' || (z ->> 'after')
                         else (z ->> 'label') || ' ' || (z ->> 'before') || ', puis ' || (z ->> 'after') end, ' ; ' order by o)
    into v_short from jsonb_array_elements(v_rows) with ordinality t (z, o) where o <= 2;

  -- Cas particuliers.
  if e = 'orders' then
    v_title := case when a.action = 'order.modified' then 'Commande modifiée' when v_status_changed then case v_new when 'approved' then 'Commande confirmée' when 'cancelled' then 'Commande annulée'
      when 'delivered' then 'Commande livrée' when 'collected' then 'Commande retirée' when 'closed' then 'Commande terminée' when 'returned' then 'Commande retournée'
      when 'out_for_delivery' then 'Commande en livraison' when 'ready' then 'Commande prête' when 'ready_for_pickup' then 'Commande prête au retrait'
      when 'production_preparation' then 'Commande en préparation' else v_title end else v_title end;
    if v_status_changed and v_new = 'cancelled' then v_tone := 'delete'; end if;
    if v_status_changed or a.action = 'insert' then v_extra := private.audit_value('total_fcfa', r -> 'total_fcfa'); end if;
  elsif e = 'products' and a.action = 'update' and b ->> 'withdrawn_at' is null and r ->> 'withdrawn_at' is not null then
    v_title := 'Article retiré de la vente'; v_tone := 'delete'; v_extra := 'motif : ' || (r ->> 'withdrawn_reason');
  elsif e = 'products' and v_status_changed then
    v_title := case v_new when 'published' then 'Article mis en ligne' when 'archived' then 'Article archivé' else 'Article mis en brouillon' end;
    v_extra := '';
  elsif e = 'products' and a.action = 'insert' then
    v_extra := (select s.name from public.shops s where s.id::text = r ->> 'shop_id');
  elsif e = 'shops' then
    v_title := case
      when a.action = 'commission' then 'Commission réglée' when a.action = 'cod' then 'Paiement à la livraison réglé' when a.action = 'carrier' then 'Livraison d''une boutique réglée'
      when a.action = 'debt_blocked' then 'Boutique bloquée' when a.action = 'debt_reopened' then 'Boutique débloquée' when a.action = 'badge_request' then 'Vérification demandée'
      when a.action = 'badge_approved' then 'Vérification accordée' when a.action = 'badge_rejected' then 'Vérification refusée' when a.action = 'banner_removed' then 'Bannière retirée'
      when v_status_changed then case v_new when 'suspended' then 'Boutique suspendue' when 'closed' then 'Boutique fermée' else 'Boutique rouverte' end
      when a.action = 'insert' then 'Boutique ouverte' else v_title end;
    v_tone := case when a.action in ('debt_blocked', 'banner_removed', 'badge_rejected') or (v_status_changed and v_new in ('suspended', 'closed')) then 'delete'
                   when a.action in ('commission', 'cod') then 'money' when a.action in ('badge_request', 'badge_approved') then 'access' else v_tone end;
    if v_status_changed then
      v_extra := (select 'motif : ' || v.suspended_reason from public.shop_private v where v.shop_id::text = a.entity_id and v_new = 'suspended' and v.suspended_reason is not null);
      v_extra := coalesce(v_extra, '');
    elsif a.action = 'commission' then
      v_extra := coalesce((r ->> 'categorie') || ', ', '') || case when r ? 'general_rate' then 'taux général, ' || replace((r ->> 'general_rate')::numeric::float8::text, '.', ',') || ' %'
                      when r ->> 'commission_rate' is null then 'taux général' else replace((r ->> 'commission_rate')::numeric::float8::text, '.', ',') || ' %' end;
    elsif a.action = 'cod' then v_extra := case when (r ->> 'cod_enabled')::boolean then 'accepté' else 'coupé' end;
    elsif a.action = 'carrier' then v_extra := case r ->> 'carrier' when 'platform' then 'BurkiBuy livre' when 'seller' then 'la boutique livre' else 'règle générale' end;
    elsif a.action in ('banner_removed', 'badge_rejected') then v_extra := 'motif : ' || (r ->> 'reason');
    elsif a.action = 'debt_blocked' then v_extra := private.audit_value('debt', r -> 'debt') || ' dus';
    end if;
  elsif e = 'shop_payouts' then
    v_title := case when a.action = 'insert' then 'Retrait demandé' when v_status_changed then case v_new when 'paid' then 'Retrait envoyé' when 'refused' then 'Retrait refusé' else 'Retrait annulé' end
                    when b ->> 'taken_by' is distinct from r ->> 'taken_by' or b ->> 'taken_at' is distinct from r ->> 'taken_at' then 'Demande de retrait ouverte' else v_title end;
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa');
  elsif e = 'shop_settlements' then
    v_title := case when a.action = 'insert' then 'Règlement reçu d''une boutique' when v_new = 'accepted' then 'Règlement accepté' when v_new = 'rejected' then 'Règlement refusé' else v_title end;
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa');
  elsif e = 'payments' then
    v_title := case when a.action = 'insert' then 'Paiement encaissé' when b ->> 'voided_at' is null and r ->> 'voided_at' is not null then 'Paiement annulé' else v_title end;
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa') || ', ' || private.audit_value('method', r -> 'method');
  elsif e = 'payment_proofs' then
    v_title := case when a.action = 'insert' then 'Capture de paiement envoyée' when v_new = 'validated' then 'Capture validée' when v_new = 'rejected' then 'Capture refusée' else v_title end;
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa') || ', ' || private.audit_value('method', r -> 'method');
  elsif e in ('cash_handovers', 'expenses') then
    v_extra := private.audit_value('amount_fcfa', r -> 'amount_fcfa');
    if e = 'cash_handovers' then v_name := private.person_name((r ->> 'from_user')::uuid); end if;
  elsif e = 'shop_payout_accounts' then v_extra := '';
  elsif e in ('user_roles', 'role_permissions') then
    v_title := case when e = 'user_roles' then case a.action when 'delete' then 'Rôle retiré' else 'Rôle donné' end else case a.action when 'delete' then 'Droit retiré' else 'Droit donné' end end;
    v_extra := case when e = 'user_roles' then (select x.name from public.roles x where x.id::text = r ->> 'role_id')
                    else (select lower(left(x.description, 1)) || substr(x.description, 2) from public.permissions x where x.code = r ->> 'permission_code') end;
  elsif e = 'profiles' and v_status_changed then
    v_title := case v_new when 'active' then 'Compte réactivé' else 'Compte suspendu' end; v_extra := '';
    v_tone := case v_new when 'active' then 'update' else 'delete' end;
  elsif e = 'product_reviews' and a.action = 'update' then
    if v_status_changed then v_title := case v_new when 'hidden' then 'Avis masqué' else 'Avis affiché de nouveau' end; v_extra := coalesce('motif : ' || (r ->> 'hidden_reason'), '');
      if v_new = 'hidden' then v_tone := 'delete'; end if;
    elsif b ->> 'reply' is distinct from r ->> 'reply' then v_title := 'Réponse à un avis'; v_extra := private.audit_value('reply', r -> 'reply'); end if;
  elsif e = 'app_settings' then
    v_title := 'Réglage modifié';
  elsif e = 'announcements' then
    v_title := case when a.action = 'insert' then case when r ->> 'sent_at' is null then 'Annonce programmée' else 'Annonce envoyée' end when b ->> 'sent_at' is null and r ->> 'sent_at' is not null then 'Annonce envoyée' else v_title end;
    v_extra := '';
  elsif e = 'loyalty_ledger' then
    v_title := 'Points de fidélité'; v_extra := case when (r ->> 'points')::integer > 0 then '+' else '' end || (r ->> 'points');
  end if;
  if v_extra is null and a.action = 'update' then v_extra := v_short; end if;
  return jsonb_build_object('tone', v_tone, 'title', v_title, 'detail', concat_ws(case when a.action = 'update' and v_extra = v_short then ' : ' else ', ' end, v_name, nullif(v_extra, '')), 'rows', v_rows);
exception when others then
  -- Une ligne ancienne ou inattendue ne bloque jamais le journal.
  return jsonb_build_object('tone', 'update', 'title', coalesce(v_title, 'Opération'), 'detail', coalesce(v_name, ''), 'rows', '[]'::jsonb);
end;
$function$;

-- 10. Politique de confidentialité (texte validé le 30/12/2026) : ajout au texte en ligne, sans toucher au reste.
with maj as (
  update public.legal_documents set version = '2026-12-31', published_at = now(), published_by = null,
    body = replace(replace(body, $t$- **Adresses** : ville,$t$, $t$- **Sexe** : vous pouvez indiquer votre sexe. C'est facultatif et modifiable à tout moment. Il sert seulement à nos statistiques et n'est jamais montré aux vendeurs.
- **Adresses** : ville,$t$), $t$Les pages web de BurkiBuy n'utilisent que le stockage nécessaire à la connexion.$t$, $t$Les pages web de BurkiBuy n'utilisent que le stockage nécessaire à la connexion. Quand vous ouvrez le lien d'une boutique, un identifiant anonyme gardé sur votre appareil sert à compter les visites.$t$)
  where id = 'confidentialite' and position($t$- **Sexe** :$t$ in body) = 0
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Sexe facultatif et comptage des visites d''un lien de boutique' from maj;
