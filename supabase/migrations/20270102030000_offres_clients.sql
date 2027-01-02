-- Lot 11 (idées validées par Toussaint le 02/01/2027 à 03:35 et 03:38) : bon de bienvenue, parrainage, points de visite,
-- panier oublié, ventes de saison. Ce qui coûte de l'argent est livré coupé ; la console règle les montants.

------------------------------------------------------------------------------------------------------------------------
-- 1. Réglages
------------------------------------------------------------------------------------------------------------------------
insert into private.setting_specs (key, kind, is_public, label) values
  ('offers.welcome', 'json', false, 'Bon de bienvenue'), ('offers.referral', 'json', false, 'Parrainage'),
  ('offers.visits', 'json', false, 'Points de visite'), ('offers.cart', 'json', false, 'Panier oublié')
on conflict (key) do nothing;

create or replace function private.check_offer_setting() returns trigger language plpgsql set search_path to '' as $$
declare v jsonb := new.value; r record; o jsonb := jsonb_build_object('on', coalesce((v ->> 'on')::boolean, false)); n integer;
begin
  for r in select * from (values
      ('offers.welcome', 'amount', 100, 100000, 'montant du bon'), ('offers.welcome', 'min', 0, 1000000, 'achat minimum'), ('offers.welcome', 'days', 1, 90, 'durée en jours'),
      ('offers.referral', 'referrer', 0, 100000, 'bon du parrain'), ('offers.referral', 'referred', 0, 100000, 'bon du filleul'), ('offers.referral', 'min', 0, 1000000, 'achat minimum'),
      ('offers.referral', 'days', 1, 365, 'durée en jours'), ('offers.referral', 'monthly', 1, 100, 'parrainages récompensés par mois'),
      ('offers.visits', 'points', 1, 100, 'points par visite'), ('offers.visits', 'monthly', 1, 3100, 'points par mois'),
      ('offers.cart', 'hours', 2, 168, 'délai en heures')) x (key, field, lo, hi, label) where x.key = new.key loop
    if coalesce(v ->> r.field, '') !~ '^\d{1,7}$' or (v ->> r.field)::integer not between r.lo and r.hi then
      raise exception 'Offres aux clients, % : de % à %.', r.label, r.lo, r.hi using errcode = '22023';
    end if;
    o := o || jsonb_build_object(r.field, (v ->> r.field)::integer);
  end loop;
  -- Un bon ne rend jamais un achat gratuit.
  if o ? 'min' then
    n := greatest((o ->> 'amount')::integer, (o ->> 'referrer')::integer, (o ->> 'referred')::integer);
    if (o ->> 'min')::integer < 2 * n then
      raise exception 'L''achat minimum doit valoir au moins deux fois le bon (% FCFA ici).', 2 * n using errcode = '22023';
    end if;
  end if;
  if new.key = 'offers.referral' and (o ->> 'on')::boolean and (o ->> 'referrer')::integer + (o ->> 'referred')::integer = 0 then
    raise exception 'Parrainage : donnez un bon au parrain ou au filleul.' using errcode = '22023';
  end if;
  if (o ->> 'referrer')::integer between 1 and 99 or (o ->> 'referred')::integer between 1 and 99 then
    raise exception 'Parrainage : un bon vaut 100 FCFA au moins, ou 0.' using errcode = '22023';
  end if;
  new.value := o;
  return new;
exception when invalid_text_representation then raise exception 'Réglage invalide.' using errcode = '22023';
end $$;
revoke all on function private.check_offer_setting() from public;
create trigger app_settings_offers before insert or update on public.app_settings for each row when (new.key like 'offers.%') execute function private.check_offer_setting();
insert into public.app_settings (key, value, is_public) values
  ('offers.welcome', '{"on": false, "amount": 1000, "min": 10000, "days": 7}', false),
  ('offers.referral', '{"on": false, "referrer": 1000, "referred": 1000, "min": 10000, "days": 30, "monthly": 10}', false),
  ('offers.visits', '{"on": false, "points": 1, "monthly": 30}', false),
  ('offers.cart', '{"on": true, "hours": 24}', false)
on conflict (key) do nothing;

create or replace function private.offer(p_name text) returns jsonb language sql stable security definer set search_path to '' as $$
  select value from public.app_settings where key = 'offers.' || p_name $$;
create or replace function private.offer_on(p_name text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((private.offer(p_name) ->> 'on')::boolean, false) $$;
revoke all on function private.offer(text), private.offer_on(text) from public;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('promo.voucher', 'promotions', 'client', '{{montant}} offerts', '{{raison}} Valable jusqu''au {{date}}, dès {{minimum}} d''achat.', '{{raison}} Valable jusqu''au {{date}}.', 'Client : un bon d''achat vient d''arriver'),
  ('promo.voucher_end', 'promotions', 'client', 'Votre bon de {{montant}} se termine demain', 'Utilisez-le avant le {{date}}, dès {{minimum}} d''achat.', 'Utilisez-le avant le {{date}}.', 'Client : son bon se termine bientôt'),
  ('promo.cart', 'promotions', 'client', 'Votre panier vous attend', '{{message}}', '{{message}}', 'Client : panier oublié, une seule fois'),
  ('shop.season', 'account', 'client', '{{nom}} : ajoutez vos articles', 'Du {{debut}} au {{fin}}. Mettez vos articles en promotion : ils seront dans la page de la vente.', 'Du {{debut}} au {{fin}}. Mettez vos articles en promotion.', 'Vendeur : une vente de saison se prépare')
on conflict (code) do nothing;
do $$ begin
  execute replace(pg_get_functiondef('private.shop_notice_choice(uuid, text)'::regprocedure), $q$when 'shop.tip' then 'tip'$q$, $q$when 'shop.tip' then 'tip' when 'shop.season' then 'tip'$q$);
end $$;

------------------------------------------------------------------------------------------------------------------------
-- 2. Bons personnels : des codes promo de BurkiBuy qui n'appartiennent qu'à une personne
------------------------------------------------------------------------------------------------------------------------
alter table public.promo_codes
  add column if not exists user_id uuid references auth.users (id) on delete set null,
  add column if not exists origin text check (origin in ('welcome', 'referrer', 'referred')),
  add column if not exists reminded_at timestamptz;
create index if not exists promo_codes_user_idx on public.promo_codes (user_id) where user_id is not null;
create unique index if not exists promo_codes_welcome_once on public.promo_codes (user_id) where origin = 'welcome';
-- Les bons distribués tout seuls n'encombrent pas le journal.
drop trigger if exists promo_codes_audit on public.promo_codes;
create trigger promo_codes_audit after insert or update on public.promo_codes for each row when (new.origin is null) execute function private.audit_row();
create trigger promo_codes_audit_delete after delete on public.promo_codes for each row when (old.origin is null) execute function private.audit_row();

do $$ begin
  execute replace(pg_get_functiondef('private.promo_discount(text, integer, uuid)'::regprocedure), $q$  if c.starts_at is not null and c.starts_at > now() then$q$,
$q$  if c.origin is not null and c.user_id is distinct from p_user then
    raise exception 'Ce bon appartient à une autre personne.' using errcode = '22023';
  end if;
  if c.origin = 'welcome' and exists (select 1 from public.orders o where o.owner_id = p_user and o.status <> 'cancelled') then
    raise exception 'Ce bon vaut pour votre première commande seulement.' using errcode = '22023';
  end if;
  if c.starts_at is not null and c.starts_at > now() then$q$);
  execute replace(pg_get_functiondef('public.admin_list_promo_codes()'::regprocedure), 'where c.shop_id is null)', 'where c.shop_id is null and c.origin is null)');
end $$;

create or replace function private.offer_day(p timestamptz) returns text language sql stable set search_path to '' as $$
  select to_char(p at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY') $$;
revoke all on function private.offer_day(timestamptz) from public;

create or replace function private.grant_voucher(p_user uuid, p_origin text, p_amount integer, p_min integer, p_days integer, p_reason text) returns void
  language plpgsql security definer set search_path to '' as $$
declare v_end timestamptz := ((private.faso_day() + p_days + 1)::timestamp at time zone 'Africa/Ouagadougou') - interval '1 minute';
begin
  if p_amount <= 0 then return; end if;
  insert into public.promo_codes (code, kind, value, min_order_fcfa, max_uses, once_per_customer, ends_at, active, user_id, origin)
  values ('BV' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10)), 'amount', p_amount, p_min, 1, true, v_end, true, p_user, p_origin);
  perform private.notify(p_user, 'promo.voucher', jsonb_build_object('montant', private.price_text(p_amount), 'raison', p_reason, 'date', private.offer_day(v_end), 'minimum', private.price_text(p_min)),
    jsonb_build_object('route', '/profil/offres'));
exception when unique_violation then null;
end $$;
revoke all on function private.grant_voucher(uuid, text, integer, integer, integer, text) from public;

-- Bienvenue : un compte complet qui n'a jamais commandé, une fois par personne et par numéro.
create or replace function private.welcome_voucher(p_user uuid) returns void language plpgsql security definer set search_path to '' as $$
declare c jsonb := private.offer('welcome'); v_phone text;
begin
  if not private.offer_on('welcome') then return; end if;
  select p.whatsapp_e164 into v_phone from public.profiles p where p.id = p_user and p.status = 'active';
  if v_phone is null or exists (select 1 from public.user_roles where user_id = p_user) or exists (select 1 from public.shops where owner_id = p_user)
     or exists (select 1 from public.promo_codes where user_id = p_user and origin = 'welcome')
     or exists (select 1 from public.orders o where (o.owner_id = p_user or o.contact_phone = v_phone) and o.status <> 'cancelled')
     or exists (select 1 from public.promo_codes k join public.profiles q on q.id = k.user_id where k.origin = 'welcome' and q.whatsapp_e164 = v_phone) then return; end if;
  perform private.grant_voucher(p_user, 'welcome', (c ->> 'amount')::integer, (c ->> 'min')::integer, (c ->> 'days')::integer, 'Bienvenue ! Un bon pour votre première commande.');
end $$;
revoke all on function private.welcome_voucher(uuid) from public;

------------------------------------------------------------------------------------------------------------------------
-- 3. Parrainage
------------------------------------------------------------------------------------------------------------------------
create table private.referral_codes (
  user_id uuid primary key references auth.users (id) on delete cascade,
  code text not null unique
);
create table private.referrals (
  referred_id uuid primary key references auth.users (id) on delete cascade,
  referrer_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  rewarded_at timestamptz,
  check (referred_id <> referrer_id)
);
create index referrals_referrer_idx on private.referrals (referrer_id);

create or replace function private.referral_code(p_user uuid) returns text language plpgsql security definer set search_path to '' as $$
declare v text; v_base text;
begin
  select code into v from private.referral_codes where user_id = p_user;
  if v is not null then return v; end if;
  select left(regexp_replace(upper(private.fold_text(coalesce(p.first_name, ''))), '[^A-Z]', '', 'g'), 8) into v_base from public.profiles p where p.id = p_user;
  v_base := coalesce(nullif(v_base, ''), 'AMI');
  for i in 1 .. 20 loop
    insert into private.referral_codes (user_id, code) values (p_user, v_base || (1000 + floor(random() * 9000))::integer) on conflict do nothing;
    select code into v from private.referral_codes where user_id = p_user;
    exit when v is not null;
  end loop;
  return v;
end $$;
-- Un nouveau client : aucune commande, compte de moins de 30 jours, pas encore parrainé.
create or replace function private.can_be_referred(p_user uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select private.offer_on('referral') and exists (select 1 from auth.users u where u.id = p_user and not coalesce(u.is_anonymous, false) and u.created_at > now() - interval '30 days')
    and not exists (select 1 from public.orders o where o.owner_id = p_user and o.status <> 'cancelled')
    and not exists (select 1 from public.user_roles r where r.user_id = p_user) and not exists (select 1 from private.referrals f where f.referred_id = p_user) $$;
revoke all on function private.referral_code(uuid), private.can_be_referred(uuid) from public;

create or replace function public.use_referral_code(p_code text) returns boolean language plpgsql security definer set search_path to '' as $$
declare v_uid uuid := auth.uid(); v_from uuid; v_phone text;
begin
  if v_uid is null or private.is_guest() then raise exception 'Connectez-vous pour utiliser un code de parrainage.' using errcode = '42501'; end if;
  if not private.offer_on('referral') then raise exception 'Le parrainage n''est pas ouvert pour le moment.' using errcode = '22023'; end if;
  if not private.can_be_referred(v_uid) then raise exception 'Le parrainage vaut pour un nouveau compte, avant la première commande.' using errcode = '22023'; end if;
  -- Essais limités, comme les codes promo.
  if (select count(*) from private.promo_checks where user_id = v_uid and at > now() - interval '1 hour') >= 10 then
    raise exception 'Trop d''essais. Réessayez dans une heure.' using errcode = '22023';
  end if;
  insert into private.promo_checks (user_id, code) values (v_uid, left(upper(btrim(coalesce(p_code, ''))), 20));
  select c.user_id into v_from from private.referral_codes c join public.profiles p on p.id = c.user_id and p.status = 'active' where c.code = upper(btrim(p_code));
  -- Code inconnu : faux, sans erreur, pour que l'essai reste compté.
  if v_from is null then return false; end if;
  if v_from = v_uid then raise exception 'C''est votre propre code : donnez-le à un proche.' using errcode = '22023'; end if;
  select whatsapp_e164 into v_phone from public.profiles where id = v_uid;
  if v_phone is not null and exists (select 1 from public.profiles where id = v_from and whatsapp_e164 = v_phone) then
    raise exception 'Ce code appartient à un compte qui a le même numéro que vous.' using errcode = '22023';
  end if;
  insert into private.referrals (referred_id, referrer_id) values (v_uid, v_from) on conflict do nothing;
  return true;
end $$;

-- Première commande livrée et délai de retour passé : les deux bons partent.
create or replace function private.reward_referrals() returns integer language plpgsql security definer set search_path to '' as $$
declare c jsonb := private.offer('referral'); r record; n integer := 0;
begin
  if not private.offer_on('referral') then return 0; end if;
  for r in select f.*, a.whatsapp_e164 as from_phone from private.referrals f join public.profiles a on a.id = f.referrer_id and a.status = 'active'
           where f.rewarded_at is null and exists (
             select 1 from public.orders o left join public.shops s on s.id = o.shop_id
             where o.owner_id = f.referred_id and o.status in ('delivered', 'collected', 'closed') and o.items_total_fcfa >= (c ->> 'min')::integer
               and o.contact_phone is distinct from a.whatsapp_e164
               and not exists (select 1 from public.return_requests q where q.order_id = o.id)
               and (select max(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status in ('delivered', 'collected'))
                   < now() - make_interval(days => greatest(private.setting_int('returns.window_days', 7), coalesce(s.return_days, 0))))
           order by f.created_at for update of f loop
    continue when (select count(*) from private.referrals x where x.referrer_id = r.referrer_id and x.rewarded_at > now() - interval '30 days') >= (c ->> 'monthly')::integer;
    update private.referrals set rewarded_at = now() where referred_id = r.referred_id;
    perform private.grant_voucher(r.referrer_id, 'referrer', (c ->> 'referrer')::integer, (c ->> 'min')::integer, (c ->> 'days')::integer, 'Merci pour votre parrainage.');
    perform private.grant_voucher(r.referred_id, 'referred', (c ->> 'referred')::integer, (c ->> 'min')::integer, (c ->> 'days')::integer, 'Merci pour votre première commande.');
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function private.reward_referrals() from public;

------------------------------------------------------------------------------------------------------------------------
-- 4. Points de visite (fidélité ouverte), une fois par jour dans l'application
------------------------------------------------------------------------------------------------------------------------
alter table public.loyalty_ledger drop constraint loyalty_ledger_kind_check;
alter table public.loyalty_ledger add constraint loyalty_ledger_kind_check check (kind = any (array['earned', 'used', 'refunded', 'expired', 'removed', 'adjusted', 'review', 'review_removed', 'visit']));
create unique index loyalty_ledger_visit_once on public.loyalty_ledger (user_id, ((created_at at time zone 'UTC')::date)) where kind = 'visit';
do $$ begin
  execute replace(pg_get_functiondef('private.loyalty_period(timestamptz, timestamptz)'::regprocedure), $q$where kind in ('earned', 'review')), 0)$q$, $q$where kind in ('earned', 'review', 'visit')), 0)$q$);
  execute replace(pg_get_functiondef('private.loyalty_period(timestamptz, timestamptz)'::regprocedure), $q$'from_reviews',$q$, $q$'from_visits', coalesce(sum(points) filter (where kind = 'visit'), 0), 'from_reviews',$q$);
end $$;
create or replace function private.visits_open() returns boolean language sql stable security definer set search_path to '' as $$
  select private.offer_on('visits') and coalesce((private.loyalty_cfg() ->> 'enabled')::boolean, false) $$;
revoke all on function private.visits_open() from public;

-- Points gagnés à cette visite ; 0 : déjà comptée aujourd'hui, mois plein ou offre coupée.
create or replace function public.daily_visit() returns integer language plpgsql security definer set search_path to '' as $$
declare v_uid uuid := auth.uid(); c jsonb := private.offer('visits'); v_months integer := coalesce((private.loyalty_cfg() ->> 'expiry_months')::integer, 0); n integer; v_month integer;
begin
  if v_uid is null or private.is_guest() or not private.visits_open() or exists (select 1 from public.user_roles where user_id = v_uid) then return 0; end if;
  select coalesce(sum(points), 0) into v_month from public.loyalty_ledger where user_id = v_uid and kind = 'visit' and created_at >= date_trunc('month', now() at time zone 'UTC') at time zone 'UTC';
  n := least((c ->> 'points')::integer, (c ->> 'monthly')::integer - v_month);
  if n <= 0 then return 0; end if;
  insert into public.loyalty_ledger (user_id, kind, points, label, expires_at)
  values (v_uid, 'visit', n, 'Visite du jour', case when v_months > 0 then now() + make_interval(months => v_months) end) on conflict do nothing;
  return case when found then n else 0 end;
end $$;

------------------------------------------------------------------------------------------------------------------------
-- 5. Panier oublié : un seul rappel par panier, jamais le même jour qu'un autre message
------------------------------------------------------------------------------------------------------------------------
create table private.cart_reminders (
  user_id uuid primary key references auth.users (id) on delete cascade,
  sent_at timestamptz not null default now(),
  total integer not null default 1
);
create or replace function private.remind_carts() returns integer language plpgsql security definer set search_path to '' as $$
declare c jsonb := private.offer('cart'); v_day date := private.faso_day(); v_hour integer := extract(hour from now() at time zone 'Africa/Ouagadougou'); r record; i private.site_item; n integer := 0; v_ids uuid[];
begin
  if not private.offer_on('cart') or v_hour not between 8 and 20 then return 0; end if;
  if exists (select 1 from public.announcements a where a.audience <> 'sellers' and private.faso_day(coalesce(a.sent_at, a.scheduled_at)) = v_day) then return 0; end if;
  for r in select k.owner_id, max(k.updated_at) as last, array_agg(k.product_id order by k.updated_at desc) as ids
           from public.cart_items k join private.announcement_recipients('all', null) a on a.user_id = k.owner_id
           group by k.owner_id
           having max(k.updated_at) between now() - interval '7 days' and now() - make_interval(hours => (c ->> 'hours')::integer) loop
    continue when exists (select 1 from private.cart_reminders x where x.user_id = r.owner_id and (x.sent_at > r.last or x.sent_at > now() - interval '7 days'))
      or exists (select 1 from private.daily_deliveries d where d.user_id = r.owner_id and private.faso_day(d.sent_at) = v_day)
      or exists (select 1 from public.orders o where o.owner_id = r.owner_id and o.created_at > r.last);
    select array_agg(x.id) into v_ids from private.site_items(null, r.ids) x where x.in_stock;
    continue when v_ids is null;
    select x.* into i from private.site_items(null, v_ids) x order by x.price < x.regular desc, array_position(r.ids, x.id) limit 1;
    perform private.notify(r.owner_id, 'promo.cart', jsonb_build_object('message', left(i.name, 70) || case when i.price < i.regular then ' est en promo à ' || private.price_text(i.price) else ' est toujours disponible' end
      || case cardinality(v_ids) when 1 then '.' when 2 then ', avec un autre article.' else ', avec ' || (cardinality(v_ids) - 1) || ' autres articles.' end),
      jsonb_strip_nulls(jsonb_build_object('route', '/panier', 'image', private.product_thumb(i.id))));
    insert into private.cart_reminders (user_id) values (r.owner_id) on conflict (user_id) do update set sent_at = now(), total = private.cart_reminders.total + 1;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function private.remind_carts() from public;

-- Bon pas encore utilisé : un rappel la veille de sa fin.
create or replace function private.remind_vouchers() returns void language plpgsql security definer set search_path to '' as $$
declare r public.promo_codes;
begin
  if extract(hour from now() at time zone 'Africa/Ouagadougou') not between 8 and 20 then return; end if;
  for r in select * from public.promo_codes k where k.origin is not null and k.user_id is not null and k.reminded_at is null and k.active and k.created_at < now() - interval '24 hours'
           and k.ends_at between now() and now() + interval '36 hours' and not exists (select 1 from public.promo_code_uses u where u.code_id = k.id) for update loop
    update public.promo_codes set reminded_at = now() where id = r.id;
    perform private.notify(r.user_id, 'promo.voucher_end', jsonb_build_object('montant', private.price_text(r.value), 'date', private.offer_day(r.ends_at), 'minimum', private.price_text(r.min_order_fcfa)),
      jsonb_build_object('route', '/profil/offres'));
  end loop;
end $$;
revoke all on function private.remind_vouchers() from public;

do $$ begin
  -- Le rendez-vous du jour saute la personne déjà prévenue pour son panier.
  execute replace(pg_get_functiondef('private.send_daily()'::regprocedure), $q$           where exists (select 1 from public.device_tokens t where t.user_id = r.user_id)$q$,
    $q$           where exists (select 1 from public.device_tokens t where t.user_id = r.user_id)
             and not exists (select 1 from private.cart_reminders k where k.user_id = r.user_id and private.faso_day(k.sent_at) = v_day)$q$);
  execute replace(pg_get_functiondef('private.watch_marketplace()'::regprocedure), 'perform private.send_daily();', E'perform private.send_daily();\n  perform private.remind_carts();\n  perform private.remind_vouchers();\n  perform private.reward_referrals();');
  execute replace(pg_get_functiondef('private.audit_setting_label(text)'::regprocedure), $q$when 'daily.rdv' then$q$,
    $q$when 'offers.welcome' then 'Bon de bienvenue' when 'offers.referral' then 'Parrainage' when 'offers.visits' then 'Points de visite' when 'offers.cart' then 'Panier oublié' when 'daily.rdv' then$q$);
  execute replace(pg_get_functiondef('private.audit_entity_label(text)'::regprocedure), $q$when 'public.promo_codes' then$q$, $q$when 'public.season_sales' then 'Ventes de saison' when 'public.promo_codes' then$q$);
end $$;

-- Tout ce qu'une personne a : bons, parrainage, points de visite.
create or replace function public.my_offers() returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_uid uuid := auth.uid(); c jsonb := private.offer('referral'); v jsonb := private.offer('visits'); v_open boolean;
begin
  if v_uid is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  if private.is_guest() then return '{"vouchers": [], "referral": null, "visits": null}'; end if;
  perform private.welcome_voucher(v_uid);
  v_open := private.offer_on('referral') and not exists (select 1 from public.user_roles where user_id = v_uid);
  return jsonb_build_object(
    'vouchers', (select coalesce(jsonb_agg(jsonb_build_object('code', k.code, 'amount', k.value, 'min', k.min_order_fcfa, 'ends_at', k.ends_at, 'origin', k.origin) order by k.ends_at), '[]')
                 from public.promo_codes k where k.user_id = v_uid and k.origin is not null and k.active and k.ends_at > now()
                   and not exists (select 1 from public.promo_code_uses u join public.orders o on o.id = u.order_id where u.code_id = k.id and private.order_group_alive(o.group_id))
                   and (k.origin <> 'welcome' or not exists (select 1 from public.orders o where o.owner_id = v_uid and o.status <> 'cancelled'))),
    'referral', case when v_open then jsonb_build_object('code', private.referral_code(v_uid), 'referrer', c -> 'referrer', 'referred', c -> 'referred', 'min', c -> 'min', 'days', c -> 'days',
                  'joined', (select count(*) from private.referrals f where f.referrer_id = v_uid), 'rewarded', (select count(*) from private.referrals f where f.referrer_id = v_uid and f.rewarded_at is not null),
                  'can_enter', private.can_be_referred(v_uid), 'entered', exists (select 1 from private.referrals f where f.referred_id = v_uid)) end,
    'visits', case when private.visits_open() then jsonb_build_object('points', v -> 'points', 'monthly', v -> 'monthly',
                  'month', (select coalesce(sum(points), 0) from public.loyalty_ledger where user_id = v_uid and kind = 'visit' and created_at >= date_trunc('month', now() at time zone 'UTC') at time zone 'UTC')) end);
end $$;

create or replace function public.admin_offers_results(p_days integer default 30) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_from timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 365));
begin
  if not private.has_permission('settings.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  return jsonb_build_object(
    'vouchers', (select jsonb_object_agg(x.origin, (select jsonb_build_object('given', count(*), 'used', count(u.id), 'cost_fcfa', coalesce(sum(u.discount_fcfa), 0), 'sales_fcfa', coalesce(sum(u.sales), 0))
                   from public.promo_codes k left join lateral (select pu.id, pu.discount_fcfa, (select sum(g.items_total_fcfa) from public.orders g where g.group_id = o.group_id) as sales
                     from public.promo_code_uses pu join public.orders o on o.id = pu.order_id where pu.code_id = k.id and private.order_group_alive(o.group_id) limit 1) u on true
                   where k.origin = x.origin and k.created_at >= v_from)) from (values ('welcome'), ('referrer'), ('referred')) x (origin)),
    'joined', (select count(*) from private.referrals where created_at >= v_from), 'rewarded', (select count(*) from private.referrals where rewarded_at >= v_from),
    'visit_points', (select coalesce(sum(points), 0) from public.loyalty_ledger where kind = 'visit' and created_at >= v_from),
    'visitors', (select count(distinct user_id) from public.loyalty_ledger where kind = 'visit' and created_at >= v_from),
    'carts', (select count(*) from private.cart_reminders where sent_at >= v_from),
    'cart_orders', (select count(*) from private.cart_reminders k where k.sent_at >= v_from and exists (
                     select 1 from public.orders o where o.owner_id = k.user_id and o.status <> 'cancelled' and o.created_at between k.sent_at and k.sent_at + interval '48 hours')),
    'loyalty', coalesce((private.loyalty_cfg() ->> 'enabled')::boolean, false));
end $$;

------------------------------------------------------------------------------------------------------------------------
-- 6. Ventes de saison
------------------------------------------------------------------------------------------------------------------------
create table public.season_sales (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 3 and 40),
  message text not null default '' check (char_length(message) <= 120),
  starts_at timestamptz not null,
  ends_at timestamptz not null check (ends_at > starts_at and ends_at <= starts_at + interval '60 days'),
  active boolean not null default false,
  invited_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.season_sales enable row level security;
create policy "ventes de saison: lecture équipe" on public.season_sales for select to authenticated using (private.has_permission('catalog.manage'));
grant select on public.season_sales to authenticated;
create trigger season_sales_audit after insert or update or delete on public.season_sales for each row execute function private.audit_row();
alter table public.promotions add column if not exists season_id uuid references public.season_sales (id) on delete set null;
create index if not exists promotions_season_idx on public.promotions (season_id) where season_id is not null;

-- Prêtes d'avance, toutes coupées : Toussaint vérifie les dates puis ouvre.
insert into public.season_sales (name, message, starts_at, ends_at) values
  ('Spécial Tabaski', 'Tout pour préparer la fête', '2027-05-03 00:00+00', '2027-05-16 23:59+00'),
  ('Fête des mères', 'Des idées pour lui faire plaisir', '2027-05-17 00:00+00', '2027-05-30 23:59+00'),
  ('Rentrée des classes', 'Sacs, fournitures et tenues', '2027-09-13 00:00+00', '2027-10-04 23:59+00'),
  ('Vente de Noël', 'Cadeaux et tenues de fête', '2027-12-10 00:00+00', '2027-12-25 23:59+00');

create or replace function private.season_product_ids(p_season uuid) returns uuid[] language sql stable security definer set search_path to '' as $$
  select coalesce(array_agg(distinct x), '{}') from public.promotions p cross join unnest(p.product_ids) x where p.season_id = p_season and private.promotion_state(p) <> 'ended' $$;
revoke all on function private.season_product_ids(uuid) from public;

-- Vente en cours, pour tout le monde ; les articles seulement si demandés (page de la vente).
create or replace function public.season_now(p_items boolean default false, p_city text default null) returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('id', s.id, 'name', s.name, 'message', s.message, 'ends_at', s.ends_at, 'count', z.n, 'items', case when p_items then z.cards end)
  from public.season_sales s
  cross join lateral (select count(*) as n, coalesce(jsonb_agg(private.site_card(i) order by i.in_stock desc, i.regular - i.price desc), '[]') as cards
                      from private.site_items(p_city, private.season_product_ids(s.id)) i where i.on_promo) z
  where s.active and now() between s.starts_at and s.ends_at and z.n > 0
  order by s.ends_at limit 1;
$$;

create or replace function public.admin_list_seasons() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.has_permission('catalog.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'message', s.message, 'starts_at', s.starts_at, 'ends_at', s.ends_at, 'active', s.active, 'invited_at', s.invited_at,
      'state', case when s.ends_at <= now() then 'ended' when not s.active then 'off' when s.starts_at > now() then 'planned' else 'open' end,
      'products', cardinality(private.season_product_ids(s.id)),
      'shops', (select count(distinct coalesce(p.shop_id::text, 'burkibuy')) from public.promotions p where p.season_id = s.id)) order by s.ends_at <= now(), s.starts_at), '[]') from public.season_sales s);
end $$;
create or replace function public.admin_save_season(p_season jsonb) returns uuid language plpgsql security definer set search_path to '' as $$
declare v_id uuid := nullif(p_season ->> 'id', '')::uuid; v_from timestamptz := (p_season ->> 'starts_at')::timestamptz; v_to timestamptz := (p_season ->> 'ends_at')::timestamptz;
begin
  if not private.has_permission('catalog.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_season ->> 'name', ''))) not between 3 and 40 then raise exception 'Donnez un nom à la vente, de 3 à 40 lettres.' using errcode = '22023'; end if;
  if char_length(coalesce(p_season ->> 'message', '')) > 120 then raise exception 'Phrase : 120 lettres au plus.' using errcode = '22023'; end if;
  if v_from is null or v_to is null or v_to <= v_from then raise exception 'La fin de la vente doit suivre son début.' using errcode = '22023'; end if;
  if v_to > v_from + interval '60 days' then raise exception 'Une vente dure 60 jours au plus.' using errcode = '22023'; end if;
  if coalesce((p_season ->> 'active')::boolean, false) and v_to <= now() then raise exception 'Cette vente est déjà passée : changez ses dates.' using errcode = '22023'; end if;
  if v_id is null then
    insert into public.season_sales (name, message, starts_at, ends_at, active) values (btrim(p_season ->> 'name'), btrim(coalesce(p_season ->> 'message', '')), v_from, v_to, coalesce((p_season ->> 'active')::boolean, false)) returning id into v_id;
  else
    update public.season_sales s set name = btrim(p_season ->> 'name'), message = btrim(coalesce(p_season ->> 'message', '')), starts_at = v_from, ends_at = v_to, active = coalesce((p_season ->> 'active')::boolean, false),
      -- Nouvelles dates (l'an prochain) : les vendeurs peuvent être invités de nouveau.
      invited_at = case when s.starts_at = v_from then s.invited_at end where id = v_id;
    if not found then raise exception 'Vente introuvable.' using errcode = 'P0002'; end if;
  end if;
  return v_id;
end $$;
create or replace function public.admin_delete_season(p_id uuid) returns void language plpgsql security definer set search_path to '' as $$
begin
  if not private.has_permission('catalog.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  delete from public.season_sales where id = p_id;
  if not found then raise exception 'Vente introuvable.' using errcode = 'P0002'; end if;
end $$;
create or replace function public.admin_invite_season(p_id uuid) returns integer language plpgsql security definer set search_path to '' as $$
declare s public.season_sales; u uuid; n integer := 0;
begin
  if not private.has_permission('catalog.manage') then raise exception 'Permission insuffisante.' using errcode = '42501'; end if;
  select * into s from public.season_sales where id = p_id for update;
  if not found then raise exception 'Vente introuvable.' using errcode = 'P0002'; end if;
  if not s.active or s.ends_at <= now() then raise exception 'Ouvrez d''abord la vente.' using errcode = '22023'; end if;
  if s.invited_at is not null then raise exception 'Les vendeurs sont déjà invités.' using errcode = '22023'; end if;
  for u in select r.user_id from private.announcement_recipients('sellers', null) r loop
    perform private.notify(u, 'shop.season', jsonb_build_object('nom', s.name, 'debut', private.offer_day(s.starts_at), 'fin', private.offer_day(s.ends_at)), jsonb_build_object('route', '/ma-boutique/promotions'));
    n := n + 1;
  end loop;
  update public.season_sales set invited_at = now() where id = p_id;
  return n;
end $$;

-- Ventes que l'on peut encore rejoindre (vendeur et équipe), puis rattachement d'une promotion.
create or replace function public.seasons_to_join() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not exists (select 1 from private.my_shop_ids()) and not private.has_permission('catalog.manage') then return '[]'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'starts_at', s.starts_at, 'ends_at', s.ends_at) order by s.starts_at), '[]') from public.season_sales s where s.active and s.ends_at > now());
end $$;
create or replace function public.join_season(p_promotion uuid, p_season uuid) returns void language plpgsql security definer set search_path to '' as $$
declare p public.promotions; s public.season_sales;
begin
  select * into p from public.promotions where id = p_promotion for update;
  if not found or not coalesce(case when p.shop_id is null then private.has_permission('catalog.manage') else p.shop_id in (select private.my_shop_ids()) end, false) then raise exception 'Promotion introuvable.' using errcode = 'P0002'; end if;
  select * into s from public.season_sales where id = p_season and active and ends_at > now();
  if not found then raise exception 'Cette vente n''est plus ouverte.' using errcode = '22023'; end if;
  if coalesce(p.starts_at, p.created_at) > s.ends_at or p.ends_at <= s.starts_at then raise exception 'Les dates de la promotion ne tombent pas pendant la vente.' using errcode = '22023'; end if;
  update public.promotions set season_id = p_season where id = p_promotion;
end $$;

------------------------------------------------------------------------------------------------------------------------
-- 7. Droits d'appel
------------------------------------------------------------------------------------------------------------------------
revoke all on function public.use_referral_code(text), public.daily_visit(), public.my_offers(), public.admin_offers_results(integer), public.season_now(boolean, text), public.admin_list_seasons(), public.admin_save_season(jsonb),
  public.admin_delete_season(uuid), public.admin_invite_season(uuid), public.seasons_to_join(), public.join_season(uuid, uuid) from public, anon;
grant execute on function public.season_now(boolean, text) to anon, authenticated;
grant execute on function public.use_referral_code(text), public.daily_visit(), public.my_offers(), public.admin_offers_results(integer), public.admin_list_seasons(), public.admin_save_season(jsonb),
  public.admin_delete_season(uuid), public.admin_invite_season(uuid), public.seasons_to_join(), public.join_season(uuid, uuid) to authenticated;
