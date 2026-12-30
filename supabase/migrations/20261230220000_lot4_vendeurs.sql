-- Lot 4 (maquettes L4-1 à L4-23 validées le 30/12/2026) : vendeurs. Mon argent et détail d'un mouvement, pause, horaires,
-- préparation, stock bas, remerciement, notifications au choix, compte de retrait, promotions, codes, avis, clients,
-- partage, aide et modèles de bannières.

-- 1. Colonnes et réglages -----------------------------------------------------------------------------------------
alter table public.shops
  add column if not exists slug text,
  add column if not exists paused_until timestamptz,
  add column if not exists pause_message text check (char_length(pause_message) <= 160),
  add column if not exists opening jsonb check (jsonb_typeof(opening) = 'object'),
  add column if not exists closed_days jsonb not null default '[]' check (jsonb_typeof(closed_days) = 'array'),
  add column if not exists prep_days smallint not null default 0 check (prep_days between 0 and 15),
  add column if not exists banner_design jsonb check (jsonb_typeof(banner_design) = 'object');
grant select (slug, paused_until, pause_message, opening, closed_days) on public.shops to anon, authenticated;

alter table public.shop_private
  add column if not exists low_stock_threshold integer check (low_stock_threshold between 0 and 1000),
  add column if not exists thanks_enabled boolean not null default false,
  add column if not exists thanks_message text check (char_length(thanks_message) <= 200),
  add column if not exists muted text[] not null default '{}';
alter table public.shop_payout_accounts add column if not exists is_default boolean not null default false;
create unique index if not exists shop_payout_accounts_default_idx on public.shop_payout_accounts (shop_id) where is_default;

alter table public.promo_codes add column if not exists shop_id uuid references public.shops (id) on delete cascade;
create index if not exists promo_codes_shop_idx on public.promo_codes (shop_id) where shop_id is not null;
alter table public.promotions add column if not exists shop_id uuid references public.shops (id) on delete cascade;
create index if not exists promotions_shop_idx on public.promotions (shop_id) where shop_id is not null;
-- Part de la remise payée par le vendeur (code de sa boutique) : déduite de ses ventes, jamais de BurkiBuy.
alter table public.orders add column if not exists seller_discount_fcfa integer not null default 0 check (seller_discount_fcfa >= 0);

alter table public.home_banners add column if not exists design jsonb check (jsonb_typeof(design) = 'object');
alter table public.home_banners drop constraint if exists home_banners_link_kind_check;
alter table public.home_banners add constraint home_banners_link_kind_check
  check (link_kind in ('none', 'category', 'product', 'promo', 'newest', 'shop', 'shops'));
alter table public.home_banners drop constraint if exists home_banners_check1;
alter table public.home_banners add constraint home_banners_check1
  check (link_kind not in ('category', 'product', 'shop') or link_value is not null);

alter table public.announcements drop constraint if exists announcements_audience_check;
alter table public.announcements add constraint announcements_audience_check check (audience in ('all', 'loyal', 'favorites', 'sellers'));

create table if not exists public.shop_reopen_alerts (
  shop_id uuid not null references public.shops (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (shop_id, user_id)
);
create table if not exists public.shop_link_visits (
  shop_id uuid not null references public.shops (id) on delete cascade,
  visitor uuid not null,
  day date not null default current_date,
  user_id uuid references auth.users (id) on delete set null,
  at timestamptz not null default now(),
  primary key (shop_id, visitor, day)
);
create index if not exists shop_link_visits_user_idx on public.shop_link_visits (user_id) where user_id is not null;
create index if not exists shop_link_visits_visitor_idx on public.shop_link_visits (visitor);
alter table public.shop_reopen_alerts enable row level security;
alter table public.shop_link_visits enable row level security;
revoke all on public.shop_reopen_alerts, public.shop_link_visits from public, anon, authenticated;

insert into private.setting_specs (key, kind, is_public, label) values
  ('marketplace.seller_promos', 'boolean', true, 'Promotions des vendeurs sur plusieurs articles'),
  ('marketplace.seller_codes', 'boolean', true, 'Codes de réduction des vendeurs'),
  ('marketplace.pause_enabled', 'boolean', true, 'Pause d''une boutique'),
  ('marketplace.pause_max_days', 'integer', true, 'Pause la plus longue (jours)'),
  ('marketplace.thanks_enabled', 'boolean', true, 'Message de remerciement des vendeurs'),
  ('help.sellers', 'json', true, 'Aide aux vendeurs')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('marketplace.seller_promos', 'true', true), ('marketplace.seller_codes', 'true', true), ('marketplace.pause_enabled', 'true', true),
  ('marketplace.pause_max_days', '60', true), ('marketplace.thanks_enabled', 'true', true),
  ('help.sellers', jsonb_build_array(
    jsonb_build_object('kind', 'guide', 'q', 'Réussir ses photos', 'a', 'Placez l''article près d''une fenêtre, sur un fond clair et uni. Montrez-le en entier, puis de près. Ajoutez une photo de chaque couleur. N''écrivez ni numéro ni prix sur l''image.'),
    jsonb_build_object('kind', 'guide', 'q', 'Fixer un bon prix', 'a', 'Partez de votre prix d''achat, ajoutez la commission de BurkiBuy et votre gain. Comparez avec les articles du même type. Une promotion courte, avec une date de fin, attire plus qu''un prix bas toute l''année.'),
    jsonb_build_object('kind', 'guide', 'q', 'Préparer et remettre un colis', 'a', 'Vérifiez l''article, la taille et la couleur. Emballez-le pour qu''il ne s''abîme pas. Écrivez le numéro de la commande sur le paquet, puis passez la commande à l''étape suivante dans l''application.'),
    jsonb_build_object('kind', 'faq', 'q', 'Quand mon argent est-il disponible ?', 'a', 'Dès que le client confirme la réception, ou à la fin du délai de retour.'),
    jsonb_build_object('kind', 'faq', 'q', 'Comment retirer mon argent ?', 'a', 'Dans Mon argent, touchez « Faire une demande de retrait », choisissez Orange Money ou Moov Money, puis le montant.'),
    jsonb_build_object('kind', 'faq', 'q', 'Que faire si un client ne répond pas ?', 'a', 'Appelez-le depuis la commande, à deux moments différents. S''il reste injoignable, écrivez à BurkiBuy avec le numéro de la commande.'),
    jsonb_build_object('kind', 'faq', 'q', 'Pourquoi un article a été retiré ?', 'a', 'Le motif est écrit sur l''article, dans Mes articles, filtre « Retirés ». Corrigez ce qui est demandé ou écrivez à BurkiBuy.')), true)
on conflict (key) do nothing;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('order.thanks', 'orders', 'client', 'Un mot de {{boutique}}', '{{message}}', '{{message}}', 'Client : remerciement de la boutique après la livraison'),
  ('shop.low_stock', 'account', 'client', 'Stock bas', '{{article}} : il en reste {{reste}}.', '{{article}} : il en reste {{reste}}.', 'Vendeur : un article passe sous son seuil'),
  ('shop.review_new', 'account', 'client', 'Nouvel avis, {{note}} sur 5', '{{article}}, par {{client}}.', '{{article}} : {{note}} sur 5.', 'Vendeur : un client laisse un avis'),
  ('shop.tip', 'account', 'client', '{{titre}}', '{{message}}', '{{message}}', 'Vendeur : annonce de BurkiBuy aux vendeurs'),
  ('client.shop_reopened', 'account', 'client', '{{boutique}} est de retour', 'La boutique {{boutique}} est rouverte : vous pouvez commander.', '{{boutique}} est rouverte.', 'Client : la boutique qu''il attendait est rouverte')
on conflict (code) do nothing;

-- 2. Lien court de la boutique --------------------------------------------------------------------------------------
create or replace function private.shop_slug(p_name text, p_id uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare
  v_base text := left(trim(both '-' from regexp_replace(private.fold_text(p_name), '[^a-z0-9]+', '-', 'g')), 40);
  v_slug text;
  n integer := 1;
begin
  v_base := trim(both '-' from v_base);
  if char_length(v_base) < 2 then v_base := 'boutique'; end if;
  v_slug := v_base;
  -- Adresses du site : jamais données à une boutique.
  while v_slug in ('app', 'boutique', 'boutiques', 'categorie', 'categories', 'produit', 'produits', 'article', 'articles', 'recherche', 'panier', 'commande', 'commandes',
                   'accueil-boutique', 'argent', 'avis', 'badge', 'badges', 'banniere', 'captures', 'catalogue', 'cgu', 'chiffres-boutiques', 'clients', 'codes', 'commandes-et-stock', 'compte-de-retrait', 'conditions-vendeurs', 'console', 'depenses', 'desabonnement', 'donnees-test', 'fournisseurs', 'guides-tailles', 'horaires', 'journal', 'livraisons', 'paiements', 'parametres', 'partager', 'promotions', 'rayon', 'rayons', 'reglages', 'retours', 'retrait', 'retraits', 'signalements', 'statistiques', 'stock', 'suppression-compte', 'tableau-de-bord', 'textes-juridiques', 'utilisateurs', 'valider', 'vendeurs', 'versement', 'versements', 'compte', 'connexion', 'inscription', 'aide', 'marques', 'marque', 'promo', 'promos', 'nouveautes', 'ma-boutique', 'mentions-legales', 'conditions', 'confidentialite',
                   'suivi', 'contact', 'admin', 'api', 'assets', 'legal', 'juridique', 'favoris', 'accueil', 'supprimer-compte', 'notifications', 'invitation', 'recu', 'index', 'sitemap', 'robots')
        or exists (select 1 from public.shops where slug = v_slug and id is distinct from p_id) loop
    n := n + 1;
    v_slug := v_base || '-' || n;
  end loop;
  return v_slug;
end;
$$;
create or replace function private.shop_slug_default() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- Donné une fois : un changement de nom ne casse ni les liens partagés ni les affiches imprimées.
  if new.slug is null then new.slug := private.shop_slug(new.name, new.id); end if;
  return new;
end;
$$;
drop trigger if exists shops_slug_default on public.shops;
create trigger shops_slug_default before insert on public.shops for each row execute function private.shop_slug_default();
do $$
declare s record;
begin
  for s in select id, name from public.shops where slug is null order by created_at loop
    update public.shops set slug = private.shop_slug(s.name, s.id) where id = s.id;
  end loop;
end;
$$;
alter table public.shops alter column slug set not null;
create unique index if not exists shops_slug_idx on public.shops (slug);

create or replace function public.shop_by_slug(p_slug text) returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.shops where slug = lower(btrim(p_slug)) and status = 'open';
$$;
create or replace function public.visit_shop_link(p_slug text, p_visitor uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_shop uuid := public.shop_by_slug(p_slug);
begin
  if v_shop is null or p_visitor is null
     or (select count(*) from public.shop_link_visits where shop_id = v_shop and day = current_date) >= 5000 then return; end if;
  insert into public.shop_link_visits (shop_id, visitor, user_id) values (v_shop, p_visitor, auth.uid())
  on conflict (shop_id, visitor, day) do update set user_id = coalesce(public.shop_link_visits.user_id, excluded.user_id);
end;
$$;
-- Au moment de commander : relie les visites du lien à la personne, pour compter les commandes venues du lien.
create or replace function public.claim_shop_visits(p_visitor uuid) returns void
language sql security definer set search_path = '' as $$
  update public.shop_link_visits set user_id = auth.uid()
  where visitor = p_visitor and user_id is null and auth.uid() is not null and at > now() - interval '7 days';
$$;

-- 3. Pause et horaires ----------------------------------------------------------------------------------------------
create or replace function private.shop_paused(p_shop_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select paused_until > now() from public.shops where id = p_shop_id), false);
$$;

/* Heure limite après p_hours heures d'ouverture : le délai s'arrête à la fermeture et repart à l'ouverture. */
create or replace function private.shop_deadline(p_shop_id uuid, p_from timestamptz, p_hours integer) returns timestamptz
language plpgsql stable security definer set search_path = '' as $$
declare
  v_open jsonb;
  v_closed jsonb;
  v_left interval := make_interval(hours => p_hours);
  v_local timestamp := p_from at time zone 'Africa/Ouagadougou';
  v_day date;
  v_hours jsonb;
  v_start timestamp;
  v_stop timestamp;
begin
  if p_from is null then return null; end if;
  select opening, closed_days into v_open, v_closed from public.shops where id = p_shop_id;
  if v_open is null then return p_from + v_left; end if;
  for i in 0..60 loop
    v_day := v_local::date + i;
    v_hours := v_open -> extract(isodow from v_day)::text;
    continue when v_hours is null or jsonb_typeof(v_hours) <> 'array'
      or exists (select 1 from jsonb_array_elements(coalesce(v_closed, '[]')) c where c ->> 'date' = v_day::text);
    v_start := greatest(v_day + (v_hours ->> 0)::time, v_local);
    v_stop := v_day + (v_hours ->> 1)::time;
    continue when v_stop <= v_start;
    if v_stop - v_start >= v_left then
      return (v_start + v_left) at time zone 'Africa/Ouagadougou';
    end if;
    v_left := v_left - (v_stop - v_start);
  end loop;
  return p_from + make_interval(hours => p_hours);
end;
$$;

create or replace function private.order_is_late(o public.orders) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(o.status = 'received' and not private.is_platform_shop(o.shop_id)
             and private.shop_deadline(o.shop_id, o.released_at, private.order_late_hours()) < now(), false)
$$;
create or replace function private.delivery_lead_hours(p_city text, p_shop_id uuid) returns integer
language sql stable security definer set search_path = '' as $$
  -- Le temps de préparation de la boutique s'ajoute au délai de livraison.
  select case when lower(btrim(coalesce(p_city, ''))) = lower(btrim(coalesce(
                     (select s.city from public.shops s where s.id = coalesce(p_shop_id, '00000000-0000-4000-8000-000000000001')), '')))
              then private.delivery_lead_hours(p_city)
              else private.delivery_lead_hours(null) end
         + 24 * coalesce((select s.prep_days from public.shops s where s.id = p_shop_id), 0);
$$;

/* Texte écrit par un vendeur et montré aux clients : ni numéro, ni lien, ni mot interdit. */
create or replace function private.check_seller_text(p_text text, p_label text, p_max integer) returns text
language plpgsql stable security definer set search_path = '' as $$
declare
  v_text text := nullif(btrim(regexp_replace(coalesce(p_text, ''), '[ \t]+', ' ', 'g')), '');
  v_word text;
begin
  if v_text is null then return null; end if;
  if char_length(v_text) > p_max then
    raise exception '% : % caractères au plus.', p_label, p_max using errcode = '22023';
  end if;
  if v_text ~ '(\d[ .\-/]?){8,}' or v_text ~* '(https?:|www\.|wa\.me|\.(com|bf|net|org)\M)' then
    raise exception '% : sans numéro de téléphone ni lien.', p_label using errcode = '22023';
  end if;
  v_word := private.blocked_word_in(v_text);
  if v_word is not null then
    raise exception '% : le mot « % » n''est pas accepté.', p_label, v_word using errcode = '22023';
  end if;
  return v_text;
end;
$$;

create or replace function private.need_my_shop() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid := private.my_shop_id();
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  perform private.require_shop(v_shop);
  return v_shop;
end;
$$;

create or replace function private.shop_reopened(p_shop_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_name text;
  a record;
begin
  update public.shops set paused_until = null, pause_message = null where id = p_shop_id returning name into v_name;
  for a in delete from public.shop_reopen_alerts where shop_id = p_shop_id returning user_id loop
    perform private.notify(a.user_id, 'client.shop_reopened', jsonb_build_object('boutique', v_name),
      jsonb_build_object('route', '/boutique/' || p_shop_id, 'shop_id', p_shop_id));
  end loop;
end;
$$;
create or replace function private.watch_shop_pauses() returns void
language plpgsql security definer set search_path = '' as $$
declare s record;
begin
  for s in select id from public.shops where paused_until <= now() for update skip locked loop
    perform private.shop_reopened(s.id);
  end loop;
end;
$$;

/* p_until vide : la boutique rouvre tout de suite. */
create or replace function public.set_shop_pause(p_until timestamptz, p_message text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_shop uuid := private.need_my_shop();
  v_max integer := greatest(private.setting_int('marketplace.pause_max_days', 60), 1);
begin
  if p_until is null then
    perform private.shop_reopened(v_shop);
  else
    if not private.setting_on('marketplace.pause_enabled') then
      raise exception 'La pause n''est pas proposée pour le moment.' using errcode = '22023';
    end if;
    if p_until <= now() or p_until > now() + make_interval(days => v_max) then
      raise exception 'Choisissez une date de retour dans les % jours.', v_max using errcode = '22023';
    end if;
    update public.shops set paused_until = p_until, pause_message = private.check_seller_text(p_message, 'Message', 160) where id = v_shop;
  end if;
  return public.my_shop();
end;
$$;
create or replace function public.alert_shop_reopening(p_shop_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if not private.shop_paused(p_shop_id) then
    raise exception 'Cette boutique est ouverte.' using errcode = '22023';
  end if;
  insert into public.shop_reopen_alerts (shop_id, user_id) values (p_shop_id, auth.uid()) on conflict do nothing;
end;
$$;

-- 4. Réglages du vendeur --------------------------------------------------------------------------------------------
create or replace function private.check_opening(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  k text;
  v jsonb;
begin
  if p is null or p = 'null'::jsonb then return null; end if;
  if jsonb_typeof(p) <> 'object' then raise exception 'Horaires invalides.' using errcode = '22023'; end if;
  for k, v in select * from jsonb_each(p) loop
    if k !~ '^[1-7]$' then raise exception 'Horaires invalides.' using errcode = '22023'; end if;
    continue when v = 'null'::jsonb;
    if jsonb_typeof(v) <> 'array' or jsonb_array_length(v) <> 2 or v ->> 0 !~ '^([01]\d|2[0-3]):[0-5]\d$' or v ->> 1 !~ '^([01]\d|2[0-3]):[0-5]\d$' then
      raise exception 'Horaires invalides.' using errcode = '22023';
    end if;
    if v ->> 1 <= v ->> 0 then
      raise exception 'L''heure de fermeture doit suivre l''heure d''ouverture.' using errcode = '22023';
    end if;
  end loop;
  if not exists (select 1 from jsonb_each(p) e where e.value <> 'null'::jsonb) then
    raise exception 'Ouvrez au moins un jour, ou mettez la boutique en pause.' using errcode = '22023';
  end if;
  return p;
end;
$$;

create or replace function public.update_shop_options(p_changes jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_shop uuid := private.need_my_shop();
  v_days jsonb;
  v_n integer;
  v_text text;
begin
  if p_changes is null or jsonb_typeof(p_changes) <> 'object'
     or exists (select 1 from jsonb_object_keys(p_changes) k
                where k not in ('opening', 'closed_days', 'prep_days', 'low_stock_threshold', 'thanks_enabled', 'thanks_message', 'muted')) then
    raise exception 'Modification inconnue.' using errcode = '22023';
  end if;
  if p_changes ? 'opening' then
    update public.shops set opening = private.check_opening(p_changes -> 'opening') where id = v_shop;
  end if;
  if p_changes ? 'closed_days' then
    if jsonb_typeof(p_changes -> 'closed_days') <> 'array' or jsonb_array_length(p_changes -> 'closed_days') > 60
       or exists (select 1 from jsonb_array_elements(p_changes -> 'closed_days') d where coalesce(d ->> 'date', '') !~ '^\d{4}-\d\d-\d\d$') then
      raise exception 'Jours fermés invalides.' using errcode = '22023';
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('date', x.d, 'label', x.label) order by x.d), '[]') into v_days
    from (select distinct on (d ->> 'date') (d ->> 'date')::date as d, private.check_seller_text(d ->> 'label', 'Jour fermé', 40) as label
          from jsonb_array_elements(p_changes -> 'closed_days') d where (d ->> 'date')::date >= current_date) x;
    update public.shops set closed_days = v_days where id = v_shop;
  end if;
  if p_changes ? 'prep_days' then
    v_n := (p_changes ->> 'prep_days')::integer;
    if v_n is null or v_n not between 0 and 15 then
      raise exception 'Préparation : 0 à 15 jours.' using errcode = '22023';
    end if;
    update public.shops set prep_days = v_n where id = v_shop;
  end if;
  if p_changes ? 'low_stock_threshold' then
    v_n := (p_changes ->> 'low_stock_threshold')::integer;
    if v_n is null or v_n not between 0 and 1000 then
      raise exception 'Seuil : 0 à 1 000.' using errcode = '22023';
    end if;
    update public.shop_private set low_stock_threshold = v_n where shop_id = v_shop;
    update public.product_stock k set reorder_threshold = v_n from public.products p
    where p.id = k.product_id and p.shop_id = v_shop and k.reorder_threshold is distinct from v_n;
  end if;
  if p_changes ? 'thanks_message' then
    update public.shop_private set thanks_message = private.check_seller_text(p_changes ->> 'thanks_message', 'Message', 200) where shop_id = v_shop;
  end if;
  if p_changes ? 'thanks_enabled' then
    if coalesce((p_changes ->> 'thanks_enabled')::boolean, false) then
      select thanks_message into v_text from public.shop_private where shop_id = v_shop;
      if v_text is null then raise exception 'Écrivez votre message de remerciement.' using errcode = '22023'; end if;
    end if;
    update public.shop_private set thanks_enabled = coalesce((p_changes ->> 'thanks_enabled')::boolean, false) where shop_id = v_shop;
  end if;
  if p_changes ? 'muted' then
    if jsonb_typeof(p_changes -> 'muted') <> 'array' or exists (select 1 from jsonb_array_elements_text(p_changes -> 'muted') m
         where m not in ('order', 'reminder', 'received', 'return', 'review', 'low_stock', 'tip')) then
      raise exception 'Notification inconnue.' using errcode = '22023';
    end if;
    update public.shop_private set muted = array(select distinct m from jsonb_array_elements_text(p_changes -> 'muted') m order by m) where shop_id = v_shop;
  end if;
  return public.my_shop_options();
end;
$$;

create or replace function public.save_shop_payout_account(p_method public.payment_method, p_phone text, p_holder text, p_default boolean default true) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_shop uuid := private.need_my_shop();
  v_holder text := btrim(regexp_replace(coalesce(p_holder, ''), '\s+', ' ', 'g'));
begin
  if p_method is null or p_method not in ('orange_money', 'moov_money') then
    raise exception 'Choisissez Orange Money ou Moov Money.' using errcode = '22023';
  end if;
  if coalesce(p_phone, '') !~ '^\+226[0-9]{8}$' then
    raise exception 'Numéro invalide : 8 chiffres attendus.' using errcode = '22023';
  end if;
  if char_length(v_holder) not between 2 and 80 then
    raise exception 'Indiquez le nom du compte mobile money.' using errcode = '22023';
  end if;
  if p_default then
    update public.shop_payout_accounts set is_default = false where shop_id = v_shop and is_default and method <> p_method;
  end if;
  insert into public.shop_payout_accounts (shop_id, method, phone, holder, is_default)
  values (v_shop, p_method, p_phone, v_holder, coalesce(p_default, false))
  on conflict (shop_id, method) do update set phone = excluded.phone, holder = excluded.holder,
    is_default = excluded.is_default or public.shop_payout_accounts.is_default, updated_at = now();
  return public.my_shop_options();
end;
$$;

create or replace function private.stock_default_threshold() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.reorder_threshold = 0 then
    new.reorder_threshold := coalesce((select v.low_stock_threshold from public.products p join public.shop_private v on v.shop_id = p.shop_id
                                       where p.id = new.product_id), 0);
  end if;
  return new;
end;
$$;
drop trigger if exists product_stock_default_threshold on public.product_stock;
create trigger product_stock_default_threshold before insert on public.product_stock for each row execute function private.stock_default_threshold();

create or replace function private.on_shop_low_stock() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  if new.on_hand - new.reserved <= new.reorder_threshold and old.on_hand - old.reserved > new.reorder_threshold and new.reorder_threshold = old.reorder_threshold then
    select p.name, s.owner_id into r from public.products p join public.shops s on s.id = p.shop_id
    where p.id = new.product_id and p.status = 'published' and not s.is_platform and s.status = 'open';
    if r.owner_id is not null then
      perform private.notify(r.owner_id, 'shop.low_stock', jsonb_build_object('article', r.name, 'reste', greatest(new.on_hand - new.reserved, 0)::text),
        jsonb_build_object('route', '/ma-boutique/articles', 'product_id', new.product_id));
    end if;
  end if;
  return null;
end;
$$;
drop trigger if exists product_stock_shop_low on public.product_stock;
create trigger product_stock_shop_low after update of on_hand, reserved on public.product_stock for each row execute function private.on_shop_low_stock();

create or replace function private.on_shop_review() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  select p.name, s.owner_id into r from public.products p join public.shops s on s.id = p.shop_id where p.id = new.product_id and not s.is_platform;
  if r.owner_id is not null and new.status = 'visible' then
    perform private.notify(r.owner_id, 'shop.review_new', jsonb_build_object('article', r.name, 'note', new.rating::text,
      'client', private.review_author(new.user_id, new.anonymous)), jsonb_build_object('route', '/ma-boutique/avis', 'review_id', new.id));
  end if;
  return null;
end;
$$;
drop trigger if exists product_reviews_shop_notice on public.product_reviews;
create trigger product_reviews_shop_notice after insert on public.product_reviews for each row execute function private.on_shop_review();

create or replace function private.on_order_thanks() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  if new.to_status not in ('delivered', 'collected') or new.from_status is not distinct from new.to_status or not private.setting_on('marketplace.thanks_enabled') then
    return null;
  end if;
  select o.id, o.owner_id, s.name, v.thanks_message into r from public.orders o join public.shops s on s.id = o.shop_id
    join public.shop_private v on v.shop_id = s.id where o.id = new.order_id and v.thanks_enabled and v.thanks_message is not null;
  if r.owner_id is not null and not exists (select 1 from public.notifications n where n.user_id = r.owner_id and n.template_code = 'order.thanks' and n.data ->> 'order_id' = r.id::text) then
    perform private.notify(r.owner_id, 'order.thanks', jsonb_build_object('boutique', r.name, 'message', r.thanks_message),
      jsonb_build_object('route', '/commandes/' || r.id, 'order_id', r.id));
  end if;
  return null;
end;
$$;
drop trigger if exists order_events_thanks on public.order_events;
create trigger order_events_thanks after insert on public.order_events for each row execute function private.on_order_thanks();

/* Choix du vendeur pour chaque message : 'send', 'quiet' (dans la liste, sans alerte sur le téléphone) ou 'none'. */
create or replace function private.shop_notice_choice(p_user uuid, p_code text) returns text
language sql stable security definer set search_path = '' as $$
  select case when k.key is null or not coalesce((select k.key = any (v.muted) from public.shops s join public.shop_private v on v.shop_id = s.id
                                                  where s.owner_id = p_user and s.status <> 'closed'), false) then 'send'
              when k.key in ('review', 'low_stock', 'tip') then 'none' else 'quiet' end
  from (select case p_code when 'shop.order_received' then 'order' when 'shop.order_reminder' then 'reminder' when 'shop.order_confirmed' then 'received'
                 when 'shop.return_new' then 'return' when 'shop.return_reminder' then 'return' when 'shop.review_new' then 'review'
                 when 'shop.low_stock' then 'low_stock' when 'shop.tip' then 'tip' end as key) k;
$$;

-- 5. Promotions et codes d'une boutique -----------------------------------------------------------------------------
create or replace function private.apply_promotion(p public.promotions) returns integer
language plpgsql security definer set search_path = '' as $$
declare v_n integer;
begin
  update public.products x set promo_price_fcfa = private.promo_price(x.price_fcfa, p.kind, p.value), promo_starts_at = p.starts_at, promo_ends_at = p.ends_at
   where x.id = any (p.product_ids) and private.promo_price(x.price_fcfa, p.kind, p.value) between 1 and x.price_fcfa - 1;
  get diagnostics v_n = row_count;
  update public.product_variants v
     set promo_price_fcfa = case when private.promo_price(v.price_fcfa, p.kind, p.value) between 1 and v.price_fcfa - 1 then private.promo_price(v.price_fcfa, p.kind, p.value) end
   where v.product_id = any (p.product_ids) and v.price_fcfa is not null;
  return v_n;
end;
$$;
create or replace function private.end_promotion(p public.promotions) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p.ended_at is not null then return; end if;
  update public.promotions set ended_at = now() where id = p.id;
  update public.products set promo_price_fcfa = null, promo_starts_at = null, promo_ends_at = null
   where id = any (p.product_ids) and promo_price_fcfa is not distinct from private.promo_price(price_fcfa, p.kind, p.value);
  update public.product_variants set promo_price_fcfa = null
   where product_id = any (p.product_ids) and price_fcfa is not null and promo_price_fcfa is not distinct from private.promo_price(price_fcfa, p.kind, p.value);
end;
$$;
create or replace function private.promotion_state(p public.promotions) returns text
language sql stable set search_path = '' as $$
  select case when p.ended_at is not null or p.ends_at <= now() then 'ended' when p.starts_at > now() then 'scheduled' else 'active' end;
$$;

create or replace function public.my_shop_promotions() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid := private.need_my_shop();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'value', p.value, 'starts_at', coalesce(p.starts_at, p.created_at), 'ends_at', p.ends_at,
      'state', private.promotion_state(p), 'products', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'thumb', private.product_thumb(x.id)) order by x.name), '[]')
                                                         from public.products x where x.id = any (p.product_ids)))
      order by private.promotion_state(p) = 'ended', p.created_at desc), '[]')
    from (select * from public.promotions where shop_id = v_shop order by created_at desc limit 100) p);
end;
$$;
create or replace function public.create_shop_promotion(p_kind text, p_value integer, p_product_ids uuid[], p_starts_at timestamptz default null, p_ends_at timestamptz default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_shop uuid := private.need_my_shop();
  v_ids uuid[];
  v_promo public.promotions;
  v_n integer;
begin
  if not private.setting_on('marketplace.seller_promos') then
    raise exception 'Les promotions groupées ne sont pas proposées pour le moment.' using errcode = '22023';
  end if;
  if p_kind is null or p_kind not in ('percent', 'amount') or p_value is null or p_value <= 0 or (p_kind = 'percent' and p_value > 90) then
    raise exception 'Réduction invalide : pourcentage de 1 à 90, ou montant positif.' using errcode = '22023';
  end if;
  if p_ends_at is null then
    raise exception 'Indiquez la fin de la promotion.' using errcode = '22023';
  end if;
  if p_ends_at <= greatest(coalesce(p_starts_at, now()), now()) then
    raise exception 'La fin de la promotion doit suivre son début.' using errcode = '22023';
  end if;
  select coalesce(array_agg(p.id), '{}') into v_ids from public.products p
  where p.id = any (coalesce(p_product_ids, '{}')) and p.shop_id = v_shop and p.status <> 'archived' and p.price_fcfa is not null and p.withdrawn_at is null
    and private.promo_price(p.price_fcfa, p_kind, p_value) between 1 and p.price_fcfa - 1;
  if cardinality(v_ids) = 0 then
    raise exception 'Choisissez au moins un article dont le prix reste au-dessus de la réduction.' using errcode = '22023';
  end if;
  insert into public.promotions (shop_id, name, kind, value, product_ids, starts_at, ends_at, created_by)
  values (v_shop, 'Promotion ' || case when p_kind = 'percent' then '-' || p_value || ' %' else '-' || private.fcfa(p_value) end, p_kind, p_value, v_ids, p_starts_at, p_ends_at, auth.uid())
  returning * into v_promo;
  v_n := private.apply_promotion(v_promo);
  return jsonb_build_object('id', v_promo.id, 'products', v_n, 'skipped', cardinality(coalesce(p_product_ids, '{}')) - v_n);
end;
$$;
create or replace function public.end_shop_promotion(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_shop uuid := private.need_my_shop();
  v_promo public.promotions;
begin
  select * into v_promo from public.promotions where id = p_id and shop_id = v_shop for update;
  if not found then raise exception 'Promotion introuvable.' using errcode = 'P0002'; end if;
  perform private.end_promotion(v_promo);
end;
$$;

create or replace function public.my_shop_codes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid := private.need_my_shop();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'code', c.code, 'kind', c.kind, 'value', c.value, 'min_order_fcfa', c.min_order_fcfa, 'max_uses', c.max_uses,
      'once_per_customer', c.once_per_customer, 'starts_at', c.starts_at, 'ends_at', c.ends_at, 'active', c.active,
      'state', case when c.ends_at <= now() then 'ended' when c.max_uses is not null and u.n >= c.max_uses then 'used' when not c.active then 'off'
                    when c.starts_at > now() then 'scheduled' else 'active' end,
      'uses', u.n, 'discount_fcfa', u.total) order by coalesce(c.ends_at <= now(), false), c.created_at desc), '[]')
    from public.promo_codes c
    cross join lateral (select count(*) as n, coalesce(sum(x.discount_fcfa), 0) as total from public.promo_code_uses x join public.orders o on o.id = x.order_id
                        where x.code_id = c.id and private.order_group_alive(o.group_id)) u
    where c.shop_id = v_shop);
end;
$$;
create or replace function public.save_shop_code(p_code jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_shop uuid := private.need_my_shop();
  v_id uuid := nullif(p_code ->> 'id', '')::uuid;
  v_code text := upper(btrim(coalesce(p_code ->> 'code', '')));
  v_kind text := p_code ->> 'kind';
  v_value integer := (p_code ->> 'value')::integer;
  v_min integer := coalesce((p_code ->> 'min_order_fcfa')::integer, 0);
  v_max integer := nullif((p_code ->> 'max_uses')::integer, 0);
begin
  if not private.setting_on('marketplace.seller_codes') then
    raise exception 'Les codes de réduction ne sont pas proposés pour le moment.' using errcode = '22023';
  end if;
  if v_code !~ '^[A-Z0-9_-]{4,20}$' then
    raise exception 'Code : 4 à 20 lettres, chiffres ou tirets, sans espace.' using errcode = '22023';
  end if;
  if v_kind is null or v_kind not in ('percent', 'amount') or v_value is null or v_value <= 0 or (v_kind = 'percent' and v_value > 90) then
    raise exception 'Réduction invalide : pourcentage de 1 à 90, ou montant positif.' using errcode = '22023';
  end if;
  if v_min < 0 or v_max < 1 then
    raise exception 'Montant ou nombre d''utilisations invalide.' using errcode = '22023';
  end if;
  if v_kind = 'amount' and v_min <= v_value then
    raise exception 'L''achat minimum doit dépasser la réduction.' using errcode = '22023';
  end if;
  if (p_code ->> 'ends_at') is not null and (p_code ->> 'ends_at')::timestamptz <= greatest(coalesce((p_code ->> 'starts_at')::timestamptz, now()), now())
     and coalesce((p_code ->> 'active')::boolean, true) then
    raise exception 'La fin du code doit être à venir.' using errcode = '22023';
  end if;
  if exists (select 1 from public.promo_codes c where c.code = v_code and c.id is distinct from v_id) then
    raise exception 'Le code % est déjà pris : essayez-en un autre.', v_code using errcode = '22023';
  end if;
  if v_id is null then
    if (select count(*) from public.promo_codes where shop_id = v_shop) >= 100 then
      raise exception '100 codes au plus par boutique.' using errcode = '22023';
    end if;
    insert into public.promo_codes (shop_id, code, kind, value, min_order_fcfa, max_uses, once_per_customer, starts_at, ends_at, active, created_by)
    values (v_shop, v_code, v_kind, v_value, v_min, v_max, coalesce((p_code ->> 'once_per_customer')::boolean, true), (p_code ->> 'starts_at')::timestamptz,
            (p_code ->> 'ends_at')::timestamptz, coalesce((p_code ->> 'active')::boolean, true), auth.uid()) returning id into v_id;
  else
    update public.promo_codes set code = v_code, kind = v_kind, value = v_value, min_order_fcfa = v_min, max_uses = v_max,
           once_per_customer = coalesce((p_code ->> 'once_per_customer')::boolean, true), starts_at = (p_code ->> 'starts_at')::timestamptz,
           ends_at = (p_code ->> 'ends_at')::timestamptz, active = coalesce((p_code ->> 'active')::boolean, true)
     where id = v_id and shop_id = v_shop;
    if not found then raise exception 'Code introuvable.' using errcode = 'P0002'; end if;
  end if;
  return v_id;
end;
$$;

/* Remise d'un code sur un panier. p_items : [{shop_id, total, regular}] (regular : sans la promotion en cours).
   Code de BurkiBuy : sur tout le panier, comme avant. Code d'une boutique : sur ses articles seulement, sans cumul avec une
   promotion, le client garde la réduction la plus forte. */
create or replace function private.cart_discount(p_code text, p_items jsonb, p_user uuid)
returns table (code_id uuid, code text, discount integer, shop_id uuid)
language plpgsql stable security definer set search_path = '' as $$
declare
  c public.promo_codes;
  v_all integer := coalesce((select sum((i ->> 'total')::integer) from jsonb_array_elements(p_items) i), 0);
  v_mine integer;
  v_plain integer;
  v_saved integer;
  v_discount integer;
  v_shop text;
begin
  select * into c from public.promo_codes pc where pc.code = upper(btrim(p_code));
  if not found or c.shop_id is null then
    return query select d.code_id, d.code, d.discount, null::uuid from private.promo_discount(p_code, v_all, p_user) d;
    return;
  end if;
  if not private.setting_on('marketplace.seller_codes') then
    raise exception 'Ce code promo n''existe pas.' using errcode = '22023';
  end if;
  select coalesce(sum((i ->> 'total')::integer), 0), coalesce(sum((i ->> 'total')::integer) filter (where (i ->> 'regular')::integer <= (i ->> 'total')::integer), 0),
         coalesce(sum(greatest((i ->> 'regular')::integer - (i ->> 'total')::integer, 0)), 0)
  into v_mine, v_plain, v_saved from jsonb_array_elements(p_items) i where (i ->> 'shop_id')::uuid = c.shop_id;
  select name into v_shop from public.shops where id = c.shop_id;
  if v_mine = 0 then
    raise exception 'Ce code vaut seulement pour les articles de « % ».', v_shop using errcode = '22023';
  end if;
  -- Dates, minimum et utilisations : mêmes règles que les codes de BurkiBuy, sur les articles de la boutique.
  perform private.promo_discount(p_code, v_mine, p_user);
  if c.kind = 'percent' then
    select coalesce(sum(greatest((i ->> 'total')::integer
             - (greatest((i ->> 'regular')::integer, (i ->> 'total')::integer) - floor(greatest((i ->> 'regular')::integer, (i ->> 'total')::integer) * c.value / 100.0)::integer), 0)), 0)
    into v_discount from jsonb_array_elements(p_items) i where (i ->> 'shop_id')::uuid = c.shop_id;
  else
    v_discount := greatest(least(c.value, v_plain), least(c.value, v_mine + v_saved) - v_saved, 0);
  end if;
  if v_discount <= 0 then
    raise exception 'Vos articles de « % » sont déjà en promotion : elle est plus forte que ce code.', v_shop using errcode = '22023';
  end if;
  return query select c.id, c.code, v_discount, c.shop_id;
end;
$$;

create or replace function private.orders_seller_discount() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.seller_discount_fcfa := least(new.seller_discount_fcfa, greatest(new.discount_fcfa, 0));
  return new;
end;
$$;
drop trigger if exists orders_seller_discount on public.orders;
create trigger orders_seller_discount before update of discount_fcfa on public.orders for each row execute function private.orders_seller_discount();

-- 6. Avis, clients, partage -----------------------------------------------------------------------------------------
create or replace function public.my_shop_reviews(p_filter text default 'all', p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid := private.need_my_shop();
begin
  if p_filter is null or p_filter not in ('all', 'unanswered', 'low', 'photos') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return (
    with r as (
      select x.*, p.name as product, p.slug, private.review_public_photos(x.id) as photos
      from public.product_reviews x join public.products p on p.id = x.product_id where p.shop_id = v_shop and x.status = 'visible')
    select jsonb_build_object(
      'rating', (select round(avg(rating), 1) from r), 'can_reply', private.setting_on('marketplace.review_replies'),
      'counts', (select jsonb_build_object('all', count(*), 'unanswered', count(*) filter (where reply is null), 'low', count(*) filter (where rating <= 2),
                   'photos', count(*) filter (where coalesce(jsonb_array_length(to_jsonb(photos)), 0) > 0)) from r),
      'items', (select coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'rating', z.rating, 'comment', z.comment, 'created_at', z.created_at, 'reply', z.reply, 'replied_at', z.replied_at,
                    'reply_from', z.reply_from, 'author', private.review_author(z.user_id, z.anonymous), 'product_id', z.product_id, 'product', z.product,
                    'thumb', private.product_thumb(z.product_id), 'photos', z.photos) order by z.created_at desc), '[]')
                from (select * from r where case p_filter when 'unanswered' then reply is null when 'low' then rating <= 2
                                              when 'photos' then coalesce(jsonb_array_length(to_jsonb(photos)), 0) > 0 else true end
                      order by created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) z)));
end;
$$;

/* Clients de la boutique : prénom et initiale, ville, achats. Jamais de numéro ni d'adresse. */
create or replace function public.my_shop_customers(p_search text default null, p_sort text default 'amount', p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_shop uuid := private.need_my_shop();
  v_search text := nullif(private.fold_text(p_search), '');
  v_loyal integer := greatest(private.setting_int('customers.loyal_min_orders', 2), 1);
begin
  if p_sort is null or p_sort not in ('amount', 'recent', 'orders') then
    raise exception 'Tri inconnu.' using errcode = '22023';
  end if;
  return (
    with c as (
      select o.owner_id, count(*)::integer as orders, sum(o.items_total_fcfa - o.discount_fcfa)::integer as spent, max(o.created_at) as last_at,
             (array_agg(o.address ->> 'city' order by o.created_at desc) filter (where o.address ->> 'city' is not null))[1] as city,
             coalesce(nullif(private.review_author(o.owner_id), 'Client BurkiBuy'), 'Client') as name
      from public.orders o where o.shop_id = v_shop and o.owner_id is not null and o.status <> 'cancelled' and o.released_at is not null group by o.owner_id)
    select jsonb_build_object('total', count(*), 'returning', count(*) filter (where orders > 1),
      'basket_fcfa', coalesce(round(sum(spent)::numeric / nullif(sum(orders), 0)), 0)::integer,
      'items', (select coalesce(jsonb_agg(jsonb_build_object('name', z.name, 'city', z.city, 'orders', z.orders, 'spent_fcfa', z.spent, 'last_at', z.last_at, 'loyal', z.orders >= v_loyal) order by z.rn), '[]')
                from (select c.*, row_number() over (order by case p_sort when 'amount' then c.spent when 'orders' then c.orders end desc nulls last, c.last_at desc, c.owner_id) as rn
                      from c where v_search is null or strpos(private.fold_text(concat_ws(' ', c.name, c.city)), v_search) > 0
                      order by rn limit least(greatest(coalesce(p_limit, 50), 1), 500) offset greatest(coalesce(p_offset, 0), 0)) z))
    from c);
end;
$$;

create or replace function public.my_shop_share() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid := private.need_my_shop();
begin
  return jsonb_build_object('slug', (select slug from public.shops where id = v_shop),
    'week', (select count(*) from public.shop_link_visits where shop_id = v_shop and at > now() - interval '7 days'),
    'month', (select count(*) from public.shop_link_visits where shop_id = v_shop and at > now() - interval '30 days'),
    'orders', (select count(*) from public.orders o where o.shop_id = v_shop and o.status <> 'cancelled' and o.created_at > now() - interval '30 days'
               and exists (select 1 from public.shop_link_visits v where v.shop_id = v_shop and v.user_id = o.owner_id and o.created_at between v.at and v.at + interval '7 days')));
end;
$$;

-- 7. Modèles de bannières ---------------------------------------------------------------------------------------------
/* design : {template, title, text, button, color, occasion, percent, ends_at, product_ids, shop_id, image_path, link}. */
create or replace function private.check_banner_design(p jsonb, p_shop uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_t text := p ->> 'template';
  v_ids uuid[];
  v_out jsonb;
begin
  if p is null or jsonb_typeof(p) <> 'object' or v_t is null or v_t not in ('promo', 'new', 'star', 'holiday', 'delivery', 'shop', 'category', 'notice')
     or (p_shop is not null and v_t not in ('promo', 'new', 'star', 'holiday', 'notice')) then
    raise exception 'Modèle de bannière inconnu.' using errcode = '22023';
  end if;
  if coalesce(p ->> 'color', 'green') not in ('yellow', 'green', 'red', 'blue', 'sand', 'white', 'mint', 'ink') then
    raise exception 'Couleur inconnue.' using errcode = '22023';
  end if;
  if coalesce(p ->> 'occasion', 'year_end') not in ('year_end', 'tabaski', 'ramadan', 'women', 'school') then
    raise exception 'Fête inconnue.' using errcode = '22023';
  end if;
  if char_length(coalesce(p ->> 'title', '')) > 40 or char_length(coalesce(p ->> 'text', '')) > 60 or char_length(coalesce(p ->> 'button', '')) > 20 then
    raise exception 'Texte trop long : titre 40, texte 60, bouton 20 caractères.' using errcode = '22023';
  end if;
  if p_shop is not null then
    perform private.check_seller_text(p ->> 'title', 'Titre', 40), private.check_seller_text(p ->> 'text', 'Texte', 60), private.check_seller_text(p ->> 'button', 'Bouton', 20);
  end if;
  begin
    v_ids := array(select x::uuid from jsonb_array_elements_text(coalesce(p -> 'product_ids', '[]')) x);
    perform (p ->> 'ends_at')::timestamptz, (p ->> 'shop_id')::uuid;
  exception when others then
    raise exception 'Bannière invalide.' using errcode = '22023';
  end;
  if cardinality(v_ids) > 3 or exists (select 1 from unnest(v_ids) i where not exists (select 1 from public.products x where x.id = i and (p_shop is null or x.shop_id = p_shop))) then
    raise exception 'Choisissez trois articles au plus, parmi ceux de la boutique.' using errcode = '22023';
  end if;
  if v_t = 'promo' and ((p ->> 'percent') is null or (p ->> 'percent') !~ '^\d{1,2}$' or (p ->> 'percent')::integer not between 1 and 90) then
    raise exception 'Réduction : de 1 à 90 %%.' using errcode = '22023';
  end if;
  if v_t = 'star' and cardinality(v_ids) <> 1 then
    raise exception 'Choisissez l''article vedette.' using errcode = '22023';
  end if;
  if v_t in ('holiday', 'delivery', 'category', 'notice') and nullif(btrim(p ->> 'title'), '') is null then
    raise exception 'Écrivez le titre de la bannière.' using errcode = '22023';
  end if;
  if v_t = 'shop' and not exists (select 1 from public.shops where id = (p ->> 'shop_id')::uuid and status = 'open') then
    raise exception 'Choisissez la boutique du moment.' using errcode = '22023';
  end if;
  if (p ->> 'link') is not null and p ->> 'link' not in ('none', 'promo', 'newest', 'product') then
    raise exception 'Page à ouvrir inconnue.' using errcode = '22023';
  end if;
  v_out := jsonb_strip_nulls(jsonb_build_object('template', v_t, 'title', nullif(btrim(p ->> 'title'), ''), 'text', nullif(btrim(p ->> 'text'), ''), 'button', nullif(btrim(p ->> 'button'), ''),
    'color', coalesce(p ->> 'color', 'green'), 'occasion', case when v_t = 'holiday' then coalesce(p ->> 'occasion', 'year_end') end,
    'percent', case when v_t = 'promo' then (p ->> 'percent')::integer end, 'ends_at', p ->> 'ends_at', 'product_ids', to_jsonb(v_ids),
    'shop_id', case when v_t = 'shop' then p ->> 'shop_id' end, 'link', p ->> 'link'));
  return v_out;
end;
$$;

/* Bannière prête à dessiner : le modèle, avec le nom, le prix et la photo des articles. Vide si elle est finie. */
create or replace function private.banner_view(p jsonb, p_shop uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_t text := p ->> 'template';
  v_shop uuid := coalesce(p_shop, (p ->> 'shop_id')::uuid);
  v_ids uuid[] := array(select x::uuid from jsonb_array_elements_text(coalesce(p -> 'product_ids', '[]')) x);
  v_products jsonb;
begin
  if p is null or (p ->> 'ends_at')::timestamptz <= now() then return null; end if;
  if cardinality(v_ids) = 0 and v_t in ('new', 'shop') then
    v_ids := array(select x.id from public.products x join public.shops s on s.id = x.shop_id and s.status = 'open'
                   where x.status = 'published' and (v_shop is null or x.shop_id = v_shop) and private.product_thumb(x.id) is not null
                   order by x.published_at desc nulls last, x.id limit 3);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'slug', x.slug, 'name', x.name, 'thumb', private.product_thumb(x.id), 'price', pr.current_price, 'regular', pr.regular) order by u.o), '[]')
  into v_products from unnest(v_ids) with ordinality u (id, o) join public.products x on x.id = u.id and private.product_is_public(x.id)
    cross join lateral (select p2.* from public.product_variants w cross join lateral private.variant_price(w.id, now()) p2
                        where w.product_id = x.id and w.archived_at is null and p2.current_price is not null order by (w.availability = 'available') desc, p2.current_price limit 1) pr;
  if v_t = 'star' and v_products = '[]'::jsonb then return null; end if;
  return p || jsonb_build_object('products', v_products, 'shop', case when v_t = 'shop' then (
    select jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'logo_path', s.logo_path,
      'rating', (select round(avg(r.rating), 1) from public.product_reviews r join public.products x on x.id = r.product_id where x.shop_id = s.id and r.status = 'visible'),
      'reviews', (select count(*) from public.product_reviews r join public.products x on x.id = r.product_id where x.shop_id = s.id and r.status = 'visible'))
    from public.shops s where s.id = v_shop and s.status = 'open') end);
end;
$$;
/* Colonne calculée de home_banners, lue par l'application et le site. */
create or replace function public.design_view(b public.home_banners) returns jsonb
language sql stable security definer set search_path = '' as $$ select private.banner_view(b.design, null) $$;

create or replace function private.home_banner_checked() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.design is not null then new.design := private.check_banner_design(new.design, null); end if;
  return new;
end;
$$;
drop trigger if exists home_banners_design on public.home_banners;
create trigger home_banners_design before insert or update of design on public.home_banners for each row execute function private.home_banner_checked();

/* Aperçu en direct pendant la modification (équipe et vendeurs) ; p_mine : bannière de ma boutique. */
create or replace function public.banner_preview(p_design jsonb, p_mine boolean default false) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid := case when p_mine then private.need_my_shop() end;
begin
  if not p_mine and not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return private.banner_view((p_design - 'ends_at'), v_shop) || jsonb_strip_nulls(jsonb_build_object('ends_at', p_design ->> 'ends_at'));
end;
$$;
/* p_design vide : la bannière du modèle est retirée ; l'image du vendeur, s'il en a une, revient. */
create or replace function public.save_shop_banner(p_design jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_shop uuid := private.need_my_shop();
begin
  if p_design is not null then
    if not private.setting_on('marketplace.banners_enabled') then
      raise exception 'Les bannières ne sont pas proposées pour le moment.' using errcode = '22023';
    end if;
    if not private.shop_banner_allowed((select verified_at from public.shops where id = v_shop)) then
      raise exception 'Les bannières sont réservées aux boutiques vérifiées. Demandez la vérification de votre boutique.' using errcode = '22023';
    end if;
    if (p_design ->> 'ends_at')::timestamptz <= now() then
      raise exception 'La fin de la bannière doit être à venir.' using errcode = '22023';
    end if;
  end if;
  update public.shops set banner_design = case when p_design is not null then private.check_banner_design(p_design, v_shop) end where id = v_shop;
  return public.my_shop();
end;
$$;

-- 8. Tableau des options et détail d'un mouvement ----------------------------------------------------------------------
create or replace function public.my_shop_options() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_shop uuid := private.need_my_shop();
begin
  return (select jsonb_build_object('slug', s.slug, 'paused_until', case when s.paused_until > now() then s.paused_until end, 'pause_message', s.pause_message,
    'opening', s.opening, 'closed_days', (select coalesce(jsonb_agg(d order by d ->> 'date'), '[]') from jsonb_array_elements(s.closed_days) d where (d ->> 'date')::date >= current_date),
    'prep_days', s.prep_days, 'low_stock_threshold', coalesce(v.low_stock_threshold, 0), 'thanks_enabled', v.thanks_enabled, 'thanks_message', v.thanks_message, 'muted', to_jsonb(v.muted),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('method', a.method, 'phone', a.phone, 'holder', a.holder, 'is_default', a.is_default) order by a.is_default desc, a.updated_at desc), '[]')
                 from public.shop_payout_accounts a where a.shop_id = s.id),
    'banner_design', s.banner_design, 'banner_view', private.banner_view(s.banner_design, s.id),
    'promotions', (select jsonb_build_object('count', count(distinct x), 'ends_at', max(p.ends_at)) from public.promotions p cross join lateral unnest(p.product_ids) x
                   where p.shop_id = s.id and private.promotion_state(p) = 'active'),
    'codes', (select count(*) from public.promo_codes c where c.shop_id = s.id and c.active and coalesce(c.ends_at > now(), true) and coalesce(c.starts_at <= now(), true)),
    'unanswered', (select count(*) from public.product_reviews r join public.products p on p.id = r.product_id where p.shop_id = s.id and r.status = 'visible' and r.reply is null),
    'customers', (select count(distinct o.owner_id) from public.orders o where o.shop_id = s.id and o.status <> 'cancelled' and o.released_at is not null),
    'returning', (select count(*) from (select 1 from public.orders o where o.shop_id = s.id and o.owner_id is not null and o.status <> 'cancelled' and o.released_at is not null group by o.owner_id having count(*) > 1) z),
    'enabled', jsonb_build_object('promos', private.setting_on('marketplace.seller_promos'), 'codes', private.setting_on('marketplace.seller_codes'),
      'pause', private.setting_on('marketplace.pause_enabled'), 'thanks', private.setting_on('marketplace.thanks_enabled'), 'banner', private.shop_banner_allowed(s.verified_at)),
    'pause_max_days', greatest(private.setting_int('marketplace.pause_max_days', 60), 1))
  from public.shops s join public.shop_private v on v.shop_id = s.id where s.id = v_shop);
end;
$$;

create or replace function public.my_shop_movement(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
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
    'cash_fcfa', l.cash_fcfa, 'commission_rate', o.commission_rate, 'order_id', o.id, 'number', o.number,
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
$$;

-- 9. Fonctions complétées -----------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.compute_quote_core(p_product_id uuid, p_lines jsonb, p_creation_id uuid DEFAULT NULL::uuid, p_creation_version_id uuid DEFAULT NULL::uuid, p_template_version_id uuid DEFAULT NULL::uuid, p_techniques jsonb DEFAULT '{}'::jsonb, p_save boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_set uuid;
  v_doc jsonb;
  v_doc_product uuid;
  v_line jsonb;
  v_lines jsonb := '[]';
  v_seen uuid[] := '{}';
  v_variant uuid;
  v_qty integer;
  v_total_qty integer := 0;
  v_min_qty integer;
  v_zone jsonb;
  v_code text;
  v_zone_id uuid;
  v_zone_name text;
  v_tech text;
  v_techniques jsonb := '{}';
  v_result jsonb;
  v_hours integer;
  v_quote_id uuid;
  v_expires timestamptz;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if num_nonnulls(p_creation_id, p_creation_version_id, p_template_version_id) > 1 then
    raise exception 'Un devis porte sur une seule création ou un seul modèle.' using errcode = '22023';
  end if;
  if coalesce(p_save, false) and p_creation_id is not null then
    raise exception 'Enregistrez une version de la création avant de demander un devis.' using errcode = '22023';
  end if;
  select id into v_set from public.pricing_rule_sets where status = 'active';
  -- La grille n'est nécessaire qu'aux articles personnalisés (création ou modèle) ; un article de la
  -- boutique est vendu à son prix (D20).
  if v_set is null and num_nonnulls(p_creation_id, p_creation_version_id, p_template_version_id) > 0 then
    raise exception 'Les prix ne sont pas encore disponibles : aucune grille tarifaire n''est publiée.'
      using errcode = '55000';
  end if;
  if not private.product_is_public(p_product_id) then
    raise exception 'Produit indisponible.' using errcode = '22023';
  end if;

  if private.shop_paused((select shop_id from public.products where id = p_product_id)) then
    raise exception '%', (select format('« %s » est en pause jusqu''au %s : ses articles ne se commandent pas pour le moment.', s.name,
                                        to_char(s.paused_until at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY "à" HH24:MI'))
                          from public.shops s join public.products p on p.shop_id = s.id where p.id = p_product_id) using errcode = '22023';
  end if;

  -- Quantités par variante (répartition par tailles, M3).
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 50 then
    raise exception 'Indiquez entre 1 et 50 variantes.' using errcode = '22023';
  end if;
  for v_line in select l from jsonb_array_elements(p_lines) l loop
    begin
      v_variant := (v_line ->> 'variant_id')::uuid;
      v_qty := (v_line ->> 'quantity')::integer;
    exception when others then
      raise exception 'Variante ou quantité invalide.' using errcode = '22023';
    end;
    if v_variant is null or v_qty is null or v_qty not between 1 and 100000 then
      raise exception 'Quantité invalide (1 à 100 000 par variante).' using errcode = '22023';
    end if;
    if v_variant = any (v_seen) then
      raise exception 'Une variante apparaît deux fois.' using errcode = '22023';
    end if;
    if not exists (select 1 from public.product_variants
                   where id = v_variant and product_id = p_product_id and archived_at is null
                     and availability = 'available') then
      raise exception 'Variante indisponible pour cet article.' using errcode = '22023';
    end if;
    v_seen := v_seen || v_variant;
    v_total_qty := v_total_qty + v_qty;
    v_lines := v_lines || jsonb_build_object('variant_id', v_variant, 'quantity', v_qty);
  end loop;
  select coalesce((value #>> '{}')::integer, 1) into v_min_qty from public.app_settings where key = 'orders.min_quantity';
  if v_total_qty < coalesce(v_min_qty, 1) then
    raise exception 'Quantité minimale : % article(s).', v_min_qty using errcode = '22023';
  end if;

  -- Document : création de l'utilisateur (dernier état ou version figée) ou modèle publié.
  if p_creation_id is not null then
    select document, product_id into v_doc, v_doc_product from public.creations
    where id = p_creation_id and owner_id = v_uid;
    if not found then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
  elsif p_creation_version_id is not null then
    select v.document, c.product_id into v_doc, v_doc_product
    from public.creation_versions v join public.creations c on c.id = v.creation_id
    where v.id = p_creation_version_id and c.owner_id = v_uid;
    if not found then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
  elsif p_template_version_id is not null then
    select v.document, t.product_id into v_doc, v_doc_product
    from public.template_versions v join public.templates t on t.id = v.template_id
    where v.id = p_template_version_id
      and (private.template_is_public(t.id) or private.has_permission('templates.manage'));
    if not found then
      raise exception 'Modèle introuvable.' using errcode = 'P0002';
    end if;
  end if;
  if v_doc is not null and v_doc_product <> p_product_id then
    raise exception 'La création ne correspond pas à cet article.' using errcode = '22023';
  end if;

  -- Technique de chaque zone imprimée : choisie (M1) si la zone l'accepte, sinon la première.
  for v_zone in select z from jsonb_array_elements(coalesce(v_doc -> 'zones', '[]')) z loop
    continue when not exists (select 1 from jsonb_array_elements(coalesce(v_zone -> 'elements', '[]')) e
                              where coalesce((e ->> 'visible')::boolean, true));
    v_code := v_zone ->> 'zone_code';
    v_zone_id := (v_zone ->> 'zone_id')::uuid;
    select name into v_zone_name from public.personalization_zones where id = v_zone_id;
    if not found then
      raise exception 'La zone « % » n''existe plus : ouvrez la création pour la mettre à jour.', v_code
        using errcode = '22023';
    end if;
    v_tech := p_techniques ->> v_code;
    if v_tech is not null then
      if not exists (select 1 from public.zone_techniques zt join public.techniques t on t.code = zt.technique_code
                     where zt.zone_id = v_zone_id and zt.technique_code = v_tech and t.active) then
        raise exception 'Technique indisponible pour la zone « % ».', v_zone_name using errcode = '22023';
      end if;
    else
      select zt.technique_code into v_tech
      from public.zone_techniques zt join public.techniques t on t.code = zt.technique_code
      where zt.zone_id = v_zone_id and t.active
      order by t.position, t.code
      limit 1;
      if v_tech is null then
        raise exception 'Aucune technique d''impression n''est prévue pour la zone « % ».', v_zone_name
          using errcode = '22023';
      end if;
    end if;
    v_techniques := v_techniques || jsonb_build_object(v_code, v_tech);
  end loop;

  if v_doc is null then
    v_result := private.article_quote(p_product_id, v_lines, now());
  else
    v_result := private.quote_compute(v_set, p_product_id, v_lines, v_doc, v_techniques);
  end if;

  if coalesce(p_save, false) then
    select coalesce((value #>> '{}')::integer, 48) into v_hours
    from public.app_settings where key = 'pricing.quote_validity_hours';
    v_expires := now() + make_interval(hours => greatest(coalesce(v_hours, 48), 1));
    insert into public.price_quotes (owner_id, rule_set_id, product_id, creation_version_id, template_version_id,
                                     input, result, total_fcfa, expires_at)
    values (v_uid, case when v_doc is null then null else v_set end, p_product_id, p_creation_version_id, p_template_version_id,
            jsonb_build_object('lines', v_lines, 'techniques', v_techniques, 'document', v_doc),
            v_result, (v_result ->> 'total_fcfa')::integer, v_expires)
    returning id into v_quote_id;
    v_result := v_result || jsonb_build_object('quote_id', v_quote_id, 'expires_at', v_expires);
  end if;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.check_promo_code(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_ip text := private.client_ip_key();
  v_total integer := 0;
  v_items jsonb := '[]';
  v_check bigint;
  r record;
  v_item record;
  v_quote jsonb;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  -- Essais limités pour qu'on ne devine pas les codes : 10 par heure par compte, 30 par heure par connexion
  -- (sessions invitées multiples).
  if (select count(*) from private.promo_checks where user_id = v_uid and at > now() - interval '1 hour') >= 10
     or (v_ip is not null and (select count(*) from private.promo_checks
                               where ip_key = v_ip and at > now() - interval '1 hour') >= 30) then
    raise exception 'Trop d''essais de code promo. Réessayez dans une heure.' using errcode = '22023';
  end if;
  insert into private.promo_checks (user_id, code, ip_key) values (v_uid, upper(btrim(coalesce(p_code, ''))), v_ip)
  returning id into v_check;
  delete from private.promo_checks where at < now() - interval '7 days';
  for v_item in
    select i.*, p.shop_id, (select jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity))
                 from public.cart_item_lines l where l.cart_item_id = i.id) as lines
    from public.cart_items i join public.products p on p.id = i.product_id where i.owner_id = v_uid
  loop
    begin
      v_quote := private.compute_quote_core(v_item.product_id, coalesce(v_item.lines, '[]'), null,
        v_item.creation_version_id, v_item.template_version_id, v_item.techniques, false);
      v_total := v_total + (v_quote ->> 'total_fcfa')::integer;
      v_items := v_items || jsonb_build_object('shop_id', v_item.shop_id, 'total', (v_quote ->> 'total_fcfa')::integer,
        'regular', (v_quote ->> 'total_fcfa')::integer + coalesce((v_quote ->> 'promo_savings_fcfa')::integer, 0));
    exception when others then
      null;
    end;
  end loop;
  -- Le refus est renvoyé (et non levé) pour que l'essai reste compté.
  begin
    select * into r from private.cart_discount(p_code, v_items, v_uid);
  exception when sqlstate '22023' then
    return jsonb_build_object('error', sqlerrm, 'items_total_fcfa', v_total);
  end;
  update private.promo_checks set ok = true where id = v_check;
  return jsonb_build_object('code', r.code, 'discount_fcfa', r.discount, 'items_total_fcfa', v_total,
    'shop_id', r.shop_id, 'shop', (select name from public.shops where id = r.shop_id));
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
    -- Code d'une boutique : tout sur sa part, à sa charge.
    v_part_discount := case when v_code_shop is not null then case when s.shop_id = v_code_shop then v_discount else 0 end else (v_discount * (v_before + s.total) / greatest(v_items_total, 1) - v_discount * v_before / greatest(v_items_total, 1))::integer end;
    v_before := v_before + s.total;
    insert into public.orders (number, group_id, group_number, part, parts, shop_id, commission_rate, handed_by,
                               owner_id, fulfillment, address, contact_phone, note, items_total_fcfa,
                               delivery_fee_fcfa, discount_fcfa, seller_discount_fcfa, promo_code, total_fcfa, rule_set_id, is_sample_pricing, idempotency_key, pay_first, released_at)
    values (v_base || case when v_parts > 1 then '-' || v_part else '' end, v_group, v_base, v_part, v_parts, s.shop_id,
            private.shop_commission_rate(s.shop_id),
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
    insert into public.promo_code_uses (code_id, order_id, user_id, discount_fcfa) values (v_code_id, coalesce((select id from public.orders where group_id = v_group and shop_id = v_code_shop), v_first), v_uid, v_discount);
  end if;
  delete from public.cart_items where owner_id = v_uid;
  return private.order_group_result(v_group, false);
end;
$function$;

CREATE OR REPLACE FUNCTION private.seller_money(o orders)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- La livraison est pour le livreur : jamais dans l'argent de la boutique (B87).
  select jsonb_build_object('items_fcfa', o.items_total_fcfa - o.seller_discount_fcfa, 'delivery_fcfa', 0, 'commission_rate', o.commission_rate,
    'commission_fcfa', c.fee, 'earnings_fcfa', o.items_total_fcfa - o.seller_discount_fcfa - c.fee)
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
    v_delivery := (v_money ->> 'delivery_fcfa')::integer;
    -- Commission sur les articles gardés par le client, après remise (B7).
    v_commission := case when o.items_total_fcfa > 0
      then round((o.items_total_fcfa - o.discount_fcfa)::numeric * v_sales / o.items_total_fcfa * coalesce(o.commission_rate, 0) / 100)::integer else 0 end;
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
               / o.items_total_fcfa * coalesce(o.commission_rate, 0) / 100)::integer else 0 end as commission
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
      'earnings_fcfa', (select coalesce(sum(sales - commission), 0) from ok),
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
        coalesce((select min(e.created_at) from public.order_events e where e.order_id = o.id and e.to_status = 'approved'), o.created_at)
        + make_interval(hours => private.delivery_lead_hours(o.address ->> 'city', o.shop_id)) end,
    'customer', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client'),
    -- Coordonnées du client : seulement tant qu'elles servent à cette commande (B11).
    'phone', case when o.status <> 'cancelled' then o.contact_phone end,
    'address', case when o.status = 'cancelled' then jsonb_build_object('city', o.address ->> 'city') else o.address - 'label' - 'phone' end,
    'note', o.note, 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'delivery_apart', o.delivery_apart, 'discount_fcfa', o.discount_fcfa, 'delivery_fee_fcfa', o.delivery_fee_fcfa,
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
end;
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
    and (c <> 'push' or v_tpl.category::text <> 'orders' or coalesce(v_prefs.orders, true))
    and (c <> 'whatsapp' or coalesce(v_prefs.whatsapp, false));
  perform private.client_email_enqueue(p_user, p_code, p_vars, p_data, v_note);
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
    'badge', (select jsonb_build_object('status', b.status, 'reason', b.reason, 'created_at', b.created_at)
              from public.shop_badge_requests b where b.shop_id = s.id order by b.created_at desc limit 1))
  from public.shops s
  join public.shop_private v on v.shop_id = s.id
  where s.owner_id = (select auth.uid()) and s.status <> 'closed';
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
                'commission_fcfa', coalesce(sum(commission_fcfa), 0), 'earnings_fcfa', coalesce(sum(sales_fcfa + delivery_fcfa - commission_fcfa), 0))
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

CREATE OR REPLACE FUNCTION private.site_shops(p_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS TABLE(id uuid, card jsonb, sold bigint, reviews bigint, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with i as materialized (select * from private.site_items(null, null, p_ids)),
  g as (
    select i.shop_id, count(*) as n, sum(i.sold) as sold, sum(i.reviews) as reviews,
           round(sum(i.rating * i.reviews) / nullif(sum(i.reviews), 0), 1) as rating, bool_or(i.on_promo) as promo, bool_or(i.pickup) as pickup,
           coalesce(jsonb_agg(distinct i.path[array_upper(i.path, 1)]) filter (where i.path <> '{}'), '[]') as cats
    from i group by i.shop_id
  )
  select s.id, jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'district', s.district, 'logo_path', s.logo_path,
           'verified', s.verified_at is not null, 'products', coalesce(g.n, 0), 'rating', g.rating, 'reviews', coalesce(g.reviews, 0),
           'sold', coalesce(g.sold, 0), 'promo', coalesce(g.promo, false), 'pickup', coalesce(g.pickup, false), 'categories', coalesce(g.cats, '[]'),
           'created_at', s.created_at, 'slug', s.slug, 'paused_until', case when s.paused_until > now() then s.paused_until end,
           'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                        select private.product_thumb(i.id) as path from i where i.shop_id = s.id
                        order by i.recent desc, i.published_at desc limit 3) t where t.path is not null)),
         coalesce(g.sold, 0), coalesce(g.reviews, 0), s.created_at
  from public.shops s left join g on g.shop_id = s.id
  where s.status = 'open' and (p_ids is null or s.id = any (p_ids));
$function$;

CREATE OR REPLACE FUNCTION public.site_shop(p_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select x.card || jsonb_build_object(
    'banner', case when private.shop_banner_allowed(s.verified_at) then s.banner_path end,
    'banner_view', case when private.shop_banner_allowed(s.verified_at) then private.banner_view(s.banner_design, s.id) end,
    'pause_message', case when s.paused_until > now() then s.pause_message end, 'opening', s.opening, 'closed_days', s.closed_days,
    'alerted', exists (select 1 from public.shop_reopen_alerts a where a.shop_id = s.id and a.user_id = auth.uid()),
    'description', s.description, 'is_platform', s.is_platform,
    'return_days', greatest(private.setting_int('returns.window_days', 7), coalesce(s.return_days, 0)),
    'rayons', (select coalesce(jsonb_agg(private.site_category(c.id) || jsonb_build_object('count', c.n, 'parent', c.parent) order by c.n desc), '[]')
               from (select i.category_id as id, count(*) as n, max(pc.slug) as parent
                     from private.site_items(null, null, array[p_id]) i
                     join public.categories cc on cc.id = i.category_id left join public.categories pc on pc.id = cc.parent_id
                     where i.category_id is not null group by i.category_id) c),
    'groups', (select coalesce(jsonb_agg(private.site_category(g.id) || jsonb_build_object('count', g.n) order by g.position, g.name), '[]')
               from (select r.id, r.position, r.name, count(*) as n from private.site_items(null, null, array[p_id]) i
                     join public.categories c on c.id = i.category_id join public.categories r on r.id = coalesce(c.parent_id, c.id)
                     group by r.id) g),
    'avis', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
               select r.id, r.rating, r.comment, r.created_at, r.reply, private.reply_author(r) as reply_by, private.review_author(r.user_id, r.anonymous) as author, private.review_initials(r.user_id) as initials, private.review_avatar(r) as avatar, p.name as product, p.slug
               from public.product_reviews r join public.products p on p.id = r.product_id
               where p.shop_id = p_id and r.status = 'visible' and private.product_is_public(p.id)
               order by r.created_at desc limit 30) r))
  from private.site_shops(array[p_id]) x join public.shops s on s.id = x.id;
$function$;

CREATE OR REPLACE FUNCTION public.site_home(p_city text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with toutes as materialized (select x as item, x.* from private.site_items(p_city) x),
  i as (select * from toutes where toutes.in_stock),
  best as (select i.item, row_number() over (order by i.recent desc, i.id) as rn from i where i.recent > 0),
  flash as (select i.item, i.ends_at, row_number() over (order by i.ends_at nulls last, i.recent desc, i.id) as rn from i where i.on_promo),
  fresh as (select i.item, row_number() over (order by i.published_at desc nulls last, i.id) as rn from i),
  -- Recommandés : bien notés et vendus d'abord, sans dépasser deux articles d'une même boutique.
  reco as (
    select y.item, row_number() over (order by y.score desc, y.published_at desc nulls last, y.id) as rn
    from (select i.item, i.id, i.published_at, i.recent + coalesce(i.rating, 0) * least(i.reviews, 20) as score,
                 row_number() over (partition by i.shop_id order by i.recent + coalesce(i.rating, 0) * least(i.reviews, 20) desc, i.published_at desc nulls last, i.id) as by_shop
          from i) y where y.by_shop <= 2
  ),
  root as (
    select c.id, c.slug, c.name, c.position, count(*) as n, row_number() over (order by count(*) desc, c.position) as rn
    from public.categories c join i on c.id = i.path[array_upper(i.path, 1)] group by c.id
  )
  select jsonb_build_object(
    'banners', (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'title', b.title, 'subtitle', b.subtitle, 'image_path', b.image_path, 'design', private.banner_view(b.design, null),
                       'background', b.background, 'link_kind', b.link_kind,
                       'link_value', case b.link_kind when 'category' then (select c.slug from public.categories c where c.id::text = b.link_value)
                                                      when 'product' then (select p.slug from public.products p where p.id::text = b.link_value)
                                                      when 'shop' then b.link_value end)
                       order by b.position, b.created_at), '[]')
                from public.home_banners b
                where b.active and (b.starts_at is null or b.starts_at <= now()) and (b.ends_at is null or b.ends_at > now()) and (b.design is null or private.banner_view(b.design, null) is not null)),
    'flash', (select coalesce(jsonb_agg(private.site_card(flash.item) order by flash.rn), '[]') from flash where flash.rn <= 12),
    'best', (select coalesce(jsonb_agg(private.site_card(best.item) order by best.rn), '[]') from best where best.rn <= 6),
    'new', (select coalesce(jsonb_agg(private.site_card(fresh.item) order by fresh.rn), '[]') from fresh where fresh.rn <= 6),
    'reco', (select coalesce(jsonb_agg(private.site_card(reco.item) order by reco.rn), '[]') from reco where reco.rn <= 12),
    'blocks', (select coalesce(jsonb_agg(jsonb_build_object('slug', root.slug, 'name', root.name,
                      'items', (select jsonb_agg(private.site_card(z.item) order by z.rn) from (
                                  select i.item, row_number() over (order by i.recent desc, i.published_at desc nulls last, i.id) as rn
                                  from i where root.id = any (i.path)) z where z.rn <= 5)) order by root.rn), '[]')
               from root where root.rn <= least(private.setting_int('site.rayon_blocks', 3), 10)),
    'shops', (select coalesce(jsonb_agg(s.card order by s.sold desc, s.reviews desc, s.created_at), '[]') from (
                select * from private.site_shops(array(select t.shop_id from toutes t group by t.shop_id
                                                       order by sum(t.sold) desc, sum(t.reviews) desc, min(t.published_at) limit 4))) s),
    'trending', (select coalesce(jsonb_agg(t), '[]') from public.trending_searches(12) t),
    'total', (select count(*) from i));
$function$;

CREATE OR REPLACE FUNCTION public.admin_remove_shop_banner(p_shop_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_reason text := nullif(btrim(p_reason), '');
  v_shop public.shops;
begin
  perform private.require_permission('shops.manage');
  if v_reason is null or char_length(v_reason) > 300 then
    raise exception 'Indiquez le motif (300 caractères au plus).' using errcode = '22023';
  end if;
  if v_reason !~ '[.!?]$' then v_reason := v_reason || '.'; end if;
  select * into v_shop from public.shops where id = p_shop_id for update;
  if v_shop.banner_path is null and v_shop.banner_design is null then
    raise exception 'Cette boutique n''a pas de bannière.' using errcode = '22023';
  end if;
  update public.shops set banner_path = null, banner_design = null where id = p_shop_id;
  perform private.log_shop('banner_removed', p_shop_id, jsonb_build_object('reason', v_reason));
  if v_shop.owner_id is not null then
    perform private.notify(v_shop.owner_id, 'shop.banner_removed', jsonb_build_object('boutique', v_shop.name, 'motif', v_reason),
      jsonb_build_object('shop_id', p_shop_id));
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION private.shop_window(p_shop_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'products', (select count(*) from public.products where shop_id = p_shop_id and status <> 'archived'),
      'orders', (select count(*) from public.orders where shop_id = p_shop_id),
      'reviews', (select count(*) from public.product_reviews r join public.products p on p.id = r.product_id where p.shop_id = p_shop_id)),
    'money', (select jsonb_build_object('available_fcfa', b.available, 'pending_fcfa', b.pending, 'debt_fcfa', b.debt) from private.shop_balance(p_shop_id) b)
      || jsonb_build_object(
        'requested_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where shop_id = p_shop_id and status = 'requested'),
        'paid_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where shop_id = p_shop_id and status = 'paid'),
        'moves', (select coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'order_id', x.order_id, 'number', coalesce(o.number, p.number), 'amount_fcfa', x.amount_fcfa, 'at', x.created_at) order by x.id desc), '[]')
                  from (select * from public.shop_ledger where shop_id = p_shop_id order by id desc limit 40) x
                  left join public.orders o on o.id = x.order_id left join public.shop_payouts p on p.id = x.payout_id)),
    'payout', (select jsonb_build_object('id', id, 'number', number, 'amount_fcfa', amount_fcfa, 'due_at', due_at) from public.shop_payouts
               where shop_id = p_shop_id and status = 'requested' order by due_at limit 1),
    'to_confirm', (select jsonb_build_object('count', count(*), 'oldest', min(released_at)) from public.orders
                   where shop_id = p_shop_id and status = 'received' and released_at is not null),
    'top', (select coalesce(jsonb_agg(to_jsonb(t) order by t.sold desc, t.name), '[]') from (
              select p.id, p.name, private.product_thumb(p.id) as thumb, p.price_fcfa, sum(i.quantity)::integer as sold
              from public.order_items i join public.orders o on o.id = i.order_id join public.products p on p.id = i.product_id
              where o.shop_id = p_shop_id and o.status <> 'cancelled' group by p.id order by sum(i.quantity) desc, p.name limit 5) t),
    -- Temps moyen entre l'arrivée d'une commande chez le vendeur et sa confirmation, sur 30 jours.
    'confirm_minutes', (select round(avg(extract(epoch from (c.at - o.released_at)) / 60))::integer from public.orders o
                        join lateral (select min(created_at) as at from public.order_events where order_id = o.id and to_status = 'approved') c on c.at >= o.released_at
                        where o.shop_id = p_shop_id and o.created_at > now() - interval '30 days'),
    'banner_view', (select private.banner_view(s.banner_design, s.id) from public.shops s where s.id = p_shop_id),
    'slug', (select slug from public.shops where id = p_shop_id),
    'paused_until', (select paused_until from public.shops where id = p_shop_id and paused_until > now()),
    'banner_at', (select max(created_at) from private.audit_logs where entity = 'public.shops' and entity_id = p_shop_id::text and action = 'update'
                  and ((after ->> 'banner_path' is not null and before ->> 'banner_path' is distinct from after ->> 'banner_path')
                       or (after ->> 'banner_design' is not null and before ->> 'banner_design' is distinct from after ->> 'banner_design'))));
$function$;

CREATE OR REPLACE FUNCTION public.update_shop(p_shop_id uuid, p_changes jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop public.shops;
  v_min integer := private.setting_int('returns.window_days', 7);
  v_max integer := least(greatest(private.setting_int('marketplace.return_days_max', 90), v_min), 365);
  v_days integer;
  v_logo text;
  v_banner text;
begin
  perform private.require_shop(p_shop_id);
  if p_changes is null or jsonb_typeof(p_changes) <> 'object'
     or exists (select 1 from jsonb_object_keys(p_changes) k
                where k not in ('name', 'description', 'city', 'district', 'pickup_enabled', 'return_days', 'logo_path', 'banner_path', 'whatsapp')) then
    raise exception 'Modification inconnue.' using errcode = '22023';
  end if;
  select * into v_shop from public.shops where id = p_shop_id for update;
  if p_changes ? 'name' then
    v_shop.name := private.check_shop_name(p_changes ->> 'name');
    if exists (select 1 from public.shops where lower(name) = lower(v_shop.name) and status <> 'closed' and id <> p_shop_id) then
      raise exception 'Une boutique porte déjà ce nom.' using errcode = '22023';
    end if;
  end if;
  if p_changes ? 'city' then
    if coalesce(btrim(p_changes ->> 'city'), '') = '' then
      raise exception 'Indiquez votre ville.' using errcode = '22023';
    end if;
    v_shop.city := btrim(p_changes ->> 'city');
  end if;
  if p_changes ? 'return_days' then
    v_days := (p_changes ->> 'return_days')::integer;
    if v_days is not null and (v_days < v_min or v_days > v_max) then
      raise exception 'Le délai de retour doit être compris entre % et % jours.', v_min, v_max using errcode = '22023';
    end if;
    v_shop.return_days := v_days;
  end if;
  if coalesce((p_changes ->> 'pickup_enabled')::boolean, false) and not private.setting_on('marketplace.pickup_enabled') then
    raise exception 'Le retrait chez le vendeur n''est pas proposé pour le moment.' using errcode = '22023';
  end if;
  if p_changes ? 'logo_path' then
    v_logo := p_changes ->> 'logo_path';
    if v_logo is not null and (v_logo !~ ('^boutiques/' || p_shop_id::text || '/[A-Za-z0-9._-]+$')
       or not exists (select 1 from storage.objects o where o.bucket_id = 'catalog-public' and o.name = v_logo)) then
      raise exception 'Logo introuvable : envoyez-le de nouveau.' using errcode = '22023';
    end if;
    v_shop.logo_path := v_logo;
  end if;
  if p_changes ? 'banner_path' then
    v_banner := p_changes ->> 'banner_path';
    if v_banner is not null then
      if not private.setting_on('marketplace.banners_enabled') then
        raise exception 'Les bannières ne sont pas proposées pour le moment.' using errcode = '22023';
      end if;
      if not private.shop_banner_allowed(v_shop.verified_at) then
        raise exception 'Les bannières sont réservées aux boutiques vérifiées. Demandez la vérification de votre boutique.' using errcode = '22023';
      end if;
      if v_banner !~ ('^boutiques/' || p_shop_id::text || '/[A-Za-z0-9._-]+$')
         or not exists (select 1 from storage.objects o where o.bucket_id = 'catalog-public' and o.name = v_banner) then
        raise exception 'Bannière introuvable : envoyez-la de nouveau.' using errcode = '22023';
      end if;
    end if;
    v_shop.banner_path := v_banner;
    -- Une image choisie remplace le modèle en cours.
    if v_banner is not null then update public.shops set banner_design = null where id = p_shop_id; end if;
  end if;
  if p_changes ? 'whatsapp' then
    if coalesce(p_changes ->> 'whatsapp', '') !~ '^\+[1-9][0-9]{7,14}$' then
      raise exception 'Numéro WhatsApp invalide.' using errcode = '22023';
    end if;
    update public.shop_private set whatsapp_e164 = p_changes ->> 'whatsapp' where shop_id = p_shop_id;
  end if;
  update public.shops
  set name = v_shop.name,
      city = v_shop.city,
      return_days = v_shop.return_days,
      logo_path = v_shop.logo_path,
      banner_path = v_shop.banner_path,
      description = case when p_changes ? 'description' then nullif(btrim(p_changes ->> 'description'), '') else description end,
      district = case when p_changes ? 'district' then nullif(btrim(p_changes ->> 'district'), '') else district end,
      pickup_enabled = case when p_changes ? 'pickup_enabled' then coalesce((p_changes ->> 'pickup_enabled')::boolean, false)
                            else pickup_enabled end
  where id = p_shop_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_save_promo_code(p_code jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid := nullif(p_code ->> 'id', '')::uuid;
  v_code text := upper(btrim(coalesce(p_code ->> 'code', '')));
  v_kind text := p_code ->> 'kind';
  v_value integer := (p_code ->> 'value')::integer;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_id is not null and exists (select 1 from public.promo_codes where id = v_id and shop_id is not null) then
    raise exception 'Ce code appartient à une boutique.' using errcode = '42501';
  end if;
  if v_code !~ '^[A-Z0-9_-]{3,20}$' then
    raise exception 'Code : 3 à 20 lettres, chiffres, tirets (ex. TABASKI25).' using errcode = '22023';
  end if;
  if v_kind not in ('percent', 'amount') or v_value is null or v_value <= 0 or (v_kind = 'percent' and v_value > 90) then
    raise exception 'Réduction invalide : pourcentage de 1 à 90, ou montant positif.' using errcode = '22023';
  end if;
  if exists (select 1 from public.promo_codes pc where pc.code = v_code and pc.id is distinct from v_id) then
    raise exception 'Le code % existe déjà.', v_code using errcode = '22023';
  end if;
  if (p_code ->> 'ends_at') is not null
     and (p_code ->> 'ends_at')::timestamptz <= coalesce((p_code ->> 'starts_at')::timestamptz, now()) then
    raise exception 'La fin du code doit suivre son début.' using errcode = '22023';
  end if;
  if v_id is null then
    insert into public.promo_codes (code, kind, value, min_order_fcfa, max_uses, once_per_customer, starts_at, ends_at,
                                    active, created_by)
    values (v_code, v_kind, v_value, coalesce((p_code ->> 'min_order_fcfa')::integer, 0),
            nullif((p_code ->> 'max_uses')::integer, 0), coalesce((p_code ->> 'once_per_customer')::boolean, true),
            (p_code ->> 'starts_at')::timestamptz, (p_code ->> 'ends_at')::timestamptz,
            coalesce((p_code ->> 'active')::boolean, true), auth.uid())
    returning id into v_id;
  else
    update public.promo_codes
       set code = v_code, kind = v_kind, value = v_value,
           min_order_fcfa = coalesce((p_code ->> 'min_order_fcfa')::integer, 0),
           max_uses = nullif((p_code ->> 'max_uses')::integer, 0),
           once_per_customer = coalesce((p_code ->> 'once_per_customer')::boolean, true),
           starts_at = (p_code ->> 'starts_at')::timestamptz, ends_at = (p_code ->> 'ends_at')::timestamptz,
           active = coalesce((p_code ->> 'active')::boolean, true)
     where id = v_id;
    if not found then
      raise exception 'Code introuvable.' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_promo_codes()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(to_jsonb(c) || jsonb_build_object(
      'uses', (select count(*) from public.promo_code_uses u join public.orders o on o.id = u.order_id
               where u.code_id = c.id and private.order_group_alive(o.group_id)),
      'discount_total_fcfa', (select coalesce(sum(u.discount_fcfa), 0) from public.promo_code_uses u
                              join public.orders o on o.id = u.order_id where u.code_id = c.id and private.order_group_alive(o.group_id)))
    order by c.created_at desc), '[]') from public.promo_codes c where c.shop_id is null);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_promotions()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'name', p.name, 'kind', p.kind, 'value', p.value, 'starts_at', p.starts_at, 'ends_at', p.ends_at,
      'ended_at', p.ended_at, 'created_at', p.created_at, 'category', c.name,
      'products', (select coalesce(jsonb_agg(x.name order by x.name), '[]') from public.products x where x.id = any(p.product_ids)),
      'state', case when p.ended_at is not null or (p.ends_at is not null and p.ends_at <= now()) then 'ended'
                    when p.starts_at is not null and p.starts_at > now() then 'scheduled' else 'active' end)
    order by p.created_at desc), '[]')
    from public.promotions p left join public.categories c on c.id = p.category_id where p.shop_id is null);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_end_promotion(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_promo public.promotions;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_promo from public.promotions where id = p_id and shop_id is null for update;
  if not found then
    raise exception 'Promotion introuvable.' using errcode = 'P0002';
  end if;
  if v_promo.ended_at is not null then
    return;
  end if;
  update public.promotions set ended_at = now() where id = p_id;
  update public.products set promo_price_fcfa = null, promo_starts_at = null, promo_ends_at = null
   where id = any(v_promo.product_ids)
     and promo_price_fcfa is not distinct from private.promo_price(price_fcfa, v_promo.kind, v_promo.value);
  update public.product_variants set promo_price_fcfa = null
   where product_id = any(v_promo.product_ids) and price_fcfa is not null
     and promo_price_fcfa is not distinct from private.promo_price(price_fcfa, v_promo.kind, v_promo.value);
end;
$function$;

CREATE OR REPLACE FUNCTION private.announcement_recipients(p_audience text, p_product_id uuid)
 RETURNS TABLE(user_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select p.id
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.status = 'active' and not coalesce(u.is_anonymous, false)
    and (p_audience = 'sellers' or not exists (select 1 from public.user_roles r where r.user_id = p.id))
    and case p_audience
          when 'all' then true
          when 'loyal' then (select count(*) from public.orders o where o.owner_id = p.id and o.status <> 'cancelled')
                            >= private.setting_int('customers.loyal_min_orders', 2)
          when 'favorites' then exists (select 1 from public.favorites f where f.user_id = p.id and f.product_id = p_product_id)
          when 'sellers' then exists (select 1 from public.shops s join public.shop_private v on v.shop_id = s.id
                                      where s.owner_id = p.id and s.status = 'open' and not s.is_platform and not 'tip' = any (v.muted))
          else false
        end;
$function$;

CREATE OR REPLACE FUNCTION private.deliver_announcement(p_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  a public.announcements;
  v_user uuid;
  v_count integer := 0;
begin
  update public.announcements set sent_at = now() where id = p_id and sent_at is null returning * into a;
  if not found then return 0; end if;
  for v_user in select user_id from private.announcement_recipients(a.audience, a.product_id) loop
    perform private.notify(v_user, case when a.audience = 'sellers' then 'shop.tip' else 'promo.announcement' end, jsonb_build_object('titre', a.title, 'message', a.message),
      jsonb_strip_nulls(jsonb_build_object('announcement_id', a.id, 'product_id', a.product_id,
        'route', case a.target when 'product' then '/boutique/produit/' || a.product_id when 'promo' then '/decouvrir/promo'
                               when 'new' then '/decouvrir/nouveautes' when 'shops' then '/boutiques' else case when a.audience = 'sellers' then '/ma-boutique' else '/accueil' end end)));
    v_count := v_count + 1;
  end loop;
  update public.announcements set recipients = v_count where id = p_id;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.send_announcement(p_title text, p_message text, p_audience text, p_product_id uuid DEFAULT NULL::uuid, p_target text DEFAULT NULL::text, p_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_max integer := private.setting_int('announcements.weekly_max', 2);
  v_target text := coalesce(p_target, case when p_product_id is null then 'home' else 'product' end);
  v_id uuid;
begin
  if not private.has_permission('notifications.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_title, ''))) not between 3 and 60 then
    raise exception 'Titre : 3 à 60 caractères.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_message, ''))) not between 5 and 300 then
    raise exception 'Message : 5 à 300 caractères.' using errcode = '22023';
  end if;
  if p_audience is null or p_audience not in ('all', 'loyal', 'favorites', 'sellers') then
    raise exception 'Public inconnu.' using errcode = '22023';
  end if;
  if v_target not in ('home', 'promo', 'new', 'shops', 'product') then
    raise exception 'Page à ouvrir inconnue.' using errcode = '22023';
  end if;
  if p_audience = 'favorites' and p_product_id is null then
    raise exception 'Choisissez l''article mis en favori.' using errcode = '22023';
  end if;
  if v_target = 'product' and not exists (select 1 from public.products where id = p_product_id and status = 'published') then
    raise exception 'Choisissez un article en ligne.' using errcode = '22023';
  end if;
  if p_at is not null and (p_at < now() - interval '1 minute' or p_at > now() + interval '90 days') then
    raise exception 'Choisissez une date à venir, dans les 90 jours.' using errcode = '22023';
  end if;
  -- Une annonce à la fois (le compteur de la semaine ne peut pas être dépassé par deux envois simultanés).
  perform pg_advisory_xact_lock(hashtextextended('announcements', 0));
  if private.announcement_week_full(coalesce(p_at, now())) then
    raise exception 'Limite atteinte : % annonce(s) sur 7 jours (réglable dans Paramètres).', v_max using errcode = '22023';
  end if;
  insert into public.announcements (title, message, audience, product_id, sent_by, target, scheduled_at, sent_at)
  values (btrim(p_title), btrim(p_message), p_audience, p_product_id, auth.uid(), v_target, coalesce(p_at, now()), null)
  returning id into v_id;
  if p_at is not null then
    return jsonb_build_object('id', v_id, 'recipients', 0, 'scheduled_at', p_at);
  end if;
  return jsonb_build_object('id', v_id, 'recipients', private.deliver_announcement(v_id));
end;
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
    when 'rows' then 'lignes' when 'seller_type' then 'type de vendeur' when 'commission_rate' then 'commission (%)' when 'general_rate' then 'taux général (%)'
    when 'carrier' then 'qui livre' when 'pending' then 'en attente' when 'terms_version' then 'version des conditions'
    when 'terms_accepted_at' then 'conditions acceptées le' when 'profile_completed_at' then 'profil complété le' when 'debt' then 'somme due'
    when 'paused_until' then 'en pause jusqu''au' when 'pause_message' then 'message de pause' when 'opening' then 'horaires' when 'closed_days' then 'jours fermés'
    when 'prep_days' then 'préparation (jours)' when 'banner_design' then 'modèle de bannière' when 'design' then 'modèle de bannière' when 'slug' then 'lien court'
    when 'is_default' then 'compte par défaut' when 'seller_discount_fcfa' then 'remise payée par la boutique'
    when 'category_id' then 'catégorie' when 'brand_id' then 'marque' when 'courier_id' then 'livreur' when 'pay_first' then 'paiement à la commande'
  end;
$function$;

CREATE OR REPLACE FUNCTION private.audit_setting_label(p_key text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select coalesce(case p_key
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

do $$
declare f record;
begin
  for f in (select p.oid::regprocedure::text as sig, n.nspname as ns, p.proname as name from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where (n.nspname = 'private' and p.proname in ('shop_slug', 'shop_slug_default', 'shop_paused', 'shop_deadline', 'check_seller_text', 'need_my_shop', 'shop_reopened',
                     'watch_shop_pauses', 'check_opening', 'stock_default_threshold', 'on_shop_low_stock', 'on_shop_review', 'on_order_thanks', 'shop_notice_choice', 'apply_promotion',
                     'end_promotion', 'promotion_state', 'cart_discount', 'orders_seller_discount', 'check_banner_design', 'banner_view', 'home_banner_checked'))
               or (n.nspname = 'public' and p.proname in ('shop_by_slug', 'visit_shop_link', 'claim_shop_visits', 'set_shop_pause', 'alert_shop_reopening', 'update_shop_options',
                     'save_shop_payout_account', 'my_shop_promotions', 'create_shop_promotion', 'end_shop_promotion', 'my_shop_codes', 'save_shop_code', 'my_shop_reviews', 'my_shop_customers',
                     'my_shop_share', 'design_view', 'banner_preview', 'save_shop_banner', 'my_shop_options', 'my_shop_movement'))) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.ns = 'public' then
      execute format('grant execute on function %s to authenticated', f.sig);
      if f.name in ('shop_by_slug', 'visit_shop_link', 'design_view') then
        execute format('grant execute on function %s to anon', f.sig);
      end if;
    end if;
  end loop;
end;
$$;
