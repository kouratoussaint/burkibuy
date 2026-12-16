-- =============================================================================
-- Jalon 10 · Lot 10.2 — Suivi de commande v2 et notifications
-- 1. Réglages génériques de la boutique (déclarés dans private.setting_specs), dont les délais de livraison
--    par ville (16/12/2026 : 24 h à Bobo-Dioulasso, 48 h ailleurs).
-- 2. get_order enrichi : livreur (prénom et téléphone, seulement « En livraison », Q1), arrivée estimée,
--    vignette de chaque article.
-- 3. « Racheter » : remet au panier les articles encore disponibles d'une commande.
-- 4. Préférences de notification par utilisateur (catégories, push, WhatsApp), respectées à l'envoi.
-- 5. Expéditeur push : la file (notification_outbox) est vidée par la fonction serveur push-sender
--    (Firebase Cloud Messaging), appelée dès qu'une notification push est mise en file.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Réglages génériques
-- -----------------------------------------------------------------------------
create table private.setting_specs (
  key         text primary key,
  kind        text not null check (kind in ('boolean', 'text', 'long_text', 'e164', 'money', 'hours',
                                            'city_money', 'city_hours', 'string_list', 'json')),
  is_public   boolean not null default false,
  label       text not null
);

insert into private.setting_specs (key, kind, is_public, label) values
  ('delivery.lead_hours', 'city_hours', true, 'Délai de livraison par ville (heures)'),
  ('delivery.default_lead_hours', 'hours', true, 'Délai de livraison des autres villes (heures)');

insert into public.app_settings (key, value, is_public) values
  ('delivery.lead_hours', '{"Bobo-Dioulasso": 24}'::jsonb, true),
  ('delivery.default_lead_hours', '48'::jsonb, true)
on conflict (key) do nothing;

create or replace function private.validate_setting(p_kind text, p_label text, p_value jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  c record;
  v jsonb := p_value;
begin
  if jsonb_typeof(v) = 'string' and p_kind in ('text', 'long_text', 'e164') then
    v := to_jsonb(btrim(v #>> '{}'));
    if v #>> '{}' = '' then v := 'null'; end if;
  end if;
  case p_kind
    when 'boolean' then
      if jsonb_typeof(v) <> 'boolean' then raise exception '% : oui ou non.', p_label using errcode = '22023'; end if;
    when 'text' then
      if jsonb_typeof(v) not in ('string', 'null') or char_length(coalesce(v #>> '{}', '')) > 200 then
        raise exception '% : 200 caractères au plus.', p_label using errcode = '22023';
      end if;
    when 'long_text' then
      if jsonb_typeof(v) not in ('string', 'null') or char_length(coalesce(v #>> '{}', '')) > 5000 then
        raise exception '% : 5 000 caractères au plus.', p_label using errcode = '22023';
      end if;
    when 'e164' then
      if jsonb_typeof(v) not in ('string', 'null')
         or (jsonb_typeof(v) = 'string' and (v #>> '{}') !~ '^\+[1-9][0-9]{7,14}$') then
        raise exception '% : numéro au format international, ex. +22670000000.', p_label using errcode = '22023';
      end if;
    when 'money', 'hours' then
      if jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric < 0 or (v #>> '{}')::numeric > 1000000
         or (v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric) then
        raise exception '% : un nombre entier positif.', p_label using errcode = '22023';
      end if;
    when 'city_money', 'city_hours' then
      if jsonb_typeof(v) <> 'object' then raise exception '% : valeurs par ville attendues.', p_label using errcode = '22023'; end if;
      for c in select * from jsonb_each(v) loop
        if btrim(c.key) = '' or jsonb_typeof(c.value) <> 'number' or (c.value #>> '{}')::numeric < 0
           or (c.value #>> '{}')::numeric > 1000000 or (c.value #>> '{}')::numeric <> trunc((c.value #>> '{}')::numeric) then
          raise exception '% : « % » doit être un nombre entier positif.', p_label, c.key using errcode = '22023';
        end if;
      end loop;
    when 'string_list' then
      if jsonb_typeof(v) <> 'array' or exists (select 1 from jsonb_array_elements(v) x
                                                where jsonb_typeof(x) <> 'string' or char_length(x #>> '{}') > 200) then
        raise exception '% : liste de textes (200 caractères au plus chacun).', p_label using errcode = '22023';
      end if;
    when 'json' then
      if jsonb_typeof(v) not in ('object', 'array') or octet_length(v::text) > 50000 then
        raise exception '% : contenu invalide.', p_label using errcode = '22023';
      end if;
  end case;
  return v;
end;
$$;
revoke all on function private.validate_setting(text, text, jsonb) from public, anon;

-- Les fonctions d'administration des réglages existantes deviennent le cœur ; les nouvelles enveloppent
-- celles-ci et traitent les réglages déclarés dans private.setting_specs.
alter function public.admin_get_settings() rename to admin_get_settings_core;
alter function public.admin_get_settings_core() set schema private;
alter function public.admin_update_settings(jsonb) rename to admin_update_settings_core;
alter function public.admin_update_settings_core(jsonb) set schema private;
revoke all on function private.admin_get_settings_core() from public, anon, authenticated;
revoke all on function private.admin_update_settings_core(jsonb) from public, anon, authenticated;

create or replace function public.admin_get_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return coalesce(private.admin_get_settings_core(), '{}'::jsonb)
         || coalesce((select jsonb_object_agg(s.key, coalesce(a.value, 'null'::jsonb))
                      from private.setting_specs s left join public.app_settings a on a.key = s.key), '{}'::jsonb);
end;
$$;
revoke all on function public.admin_get_settings() from public, anon;
grant execute on function public.admin_get_settings() to authenticated;

create or replace function public.admin_update_settings(p_values jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  e record;
  s private.setting_specs;
  v_core jsonb := '{}';
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_values is null or jsonb_typeof(p_values) <> 'object' then
    raise exception 'Paramètres invalides.' using errcode = '22023';
  end if;
  for e in select * from jsonb_each(p_values) loop
    select * into s from private.setting_specs where key = e.key;
    if found then
      insert into public.app_settings (key, value, is_public)
      values (e.key, private.validate_setting(s.kind, s.label, e.value), s.is_public)
      on conflict (key) do update set value = excluded.value, is_public = excluded.is_public, updated_by = auth.uid();
    else
      v_core := v_core || jsonb_build_object(e.key, e.value);
    end if;
  end loop;
  if v_core <> '{}'::jsonb then
    perform private.admin_update_settings_core(v_core);
  end if;
end;
$$;
revoke all on function public.admin_update_settings(jsonb) from public, anon;
grant execute on function public.admin_update_settings(jsonb) to authenticated;

-- Délai de livraison d'une ville, en heures (réglage par ville, sinon délai par défaut, sinon 48).
create or replace function private.delivery_lead_hours(p_city text)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select (s.value ->> e.key)::integer
       from public.app_settings s, jsonb_each(s.value) e
      where s.key = 'delivery.lead_hours' and jsonb_typeof(s.value) = 'object'
        and lower(e.key) = lower(btrim(coalesce(p_city, '')))
      limit 1),
    (select (value #>> '{}')::integer from public.app_settings where key = 'delivery.default_lead_hours'),
    48);
$$;
revoke all on function private.delivery_lead_hours(text) from public, anon;

-- -----------------------------------------------------------------------------
-- 2. get_order enrichi
-- -----------------------------------------------------------------------------
alter function public.get_order(uuid) rename to get_order_core;
alter function public.get_order_core(uuid) set schema private;
revoke all on function private.get_order_core(uuid) from public, anon, authenticated;

-- Première photo d'un article (vignette).
create or replace function private.product_thumb(p_product uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select m.path from public.product_media m
  where m.product_id = p_product and m.kind = 'photo'
  order by (m.variant_id is not null), m.position, m.created_at
  limit 1;
$$;
revoke all on function private.product_thumb(uuid) from public, anon;

create or replace function public.get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
  -- Contrôle d'accès (propriétaire ou équipe) dans le cœur.
  v := private.get_order_core(p_order_id);
  select * into o from public.orders where id = p_order_id;
  -- Q1 : prénom et téléphone du livreur, seulement pendant la livraison.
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
      v_eta := coalesce(v_received, o.created_at)
               + make_interval(hours => private.delivery_lead_hours(o.address ->> 'city'));
    end if;
  end if;
  return v || jsonb_build_object(
    'courier', v_courier,
    'estimated_delivery_at', v_eta,
    'lead_hours', case when o.fulfillment = 'delivery' then private.delivery_lead_hours(o.address ->> 'city') end,
    'thumbs', (select coalesce(jsonb_object_agg(i.id, private.product_thumb(i.product_id)), '{}')
               from public.order_items i where i.order_id = o.id and i.product_id is not null)
  );
end;
$$;
revoke all on function public.get_order(uuid) from public, anon;
grant execute on function public.get_order(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 3. Racheter
-- -----------------------------------------------------------------------------
create or replace function public.reorder(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  i record;
  v_lines jsonb;
  v_added integer := 0;
  v_skipped integer := 0;
begin
  if not exists (select 1 from public.orders where id = p_order_id and owner_id = v_uid) then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  for i in select it.id, it.product_id from public.order_items it
           where it.order_id = p_order_id and it.product_id is not null and it.creation_version_id is null
           order by it.position loop
    select coalesce(jsonb_agg(jsonb_build_object('variant_id', v.id, 'quantity', l.quantity)), '[]') into v_lines
    from public.order_item_lines l
    join public.product_variants v on v.product_id = i.product_id and v.archived_at is null
      and v.availability = 'available'
      and coalesce(v.size, '') = coalesce(l.size, '') and coalesce(v.color_name, '') = coalesce(l.color_name, '')
    where l.order_item_id = i.id;
    if jsonb_array_length(v_lines) = 0 or not private.product_is_public(i.product_id) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    begin
      perform public.add_to_cart(i.product_id, v_lines);
      v_added := v_added + 1;
    exception when others then
      v_skipped := v_skipped + 1;
    end;
  end loop;
  return jsonb_build_object('added', v_added, 'skipped', v_skipped);
end;
$$;
revoke all on function public.reorder(uuid) from public, anon;
grant execute on function public.reorder(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Préférences de notification
-- -----------------------------------------------------------------------------
create table public.notification_preferences (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  orders     boolean not null default true,
  promotions boolean not null default true,
  account    boolean not null default true,
  push       boolean not null default true,
  whatsapp   boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.notification_preferences enable row level security;
create policy notification_preferences_own on public.notification_preferences
  for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.notification_preferences from anon;

create or replace function public.get_my_notification_preferences()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select jsonb_build_object('orders', p.orders, 'promotions', p.promotions, 'account', p.account,
                               'push', p.push, 'whatsapp', p.whatsapp)
     from public.notification_preferences p where p.user_id = auth.uid()),
    '{"orders": true, "promotions": true, "account": true, "push": true, "whatsapp": false}'::jsonb);
$$;
revoke all on function public.get_my_notification_preferences() from public, anon;
grant execute on function public.get_my_notification_preferences() to authenticated;

create or replace function public.set_my_notification_preferences(p_prefs jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  k text;
begin
  if v_uid is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  if p_prefs is null or jsonb_typeof(p_prefs) <> 'object' then
    raise exception 'Préférences invalides.' using errcode = '22023';
  end if;
  for k in select jsonb_object_keys(p_prefs) loop
    if k not in ('orders', 'promotions', 'account', 'push', 'whatsapp') or jsonb_typeof(p_prefs -> k) <> 'boolean' then
      raise exception 'Préférence inconnue : %.', k using errcode = '22023';
    end if;
  end loop;
  -- Les notifications de commande restent dans l'application (suivi) : seule leur copie sur le téléphone
  -- (push) se coupe.
  insert into public.notification_preferences (user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.notification_preferences set
    orders = coalesce((p_prefs ->> 'orders')::boolean, orders),
    promotions = coalesce((p_prefs ->> 'promotions')::boolean, promotions),
    account = coalesce((p_prefs ->> 'account')::boolean, account),
    push = coalesce((p_prefs ->> 'push')::boolean, push),
    whatsapp = coalesce((p_prefs ->> 'whatsapp')::boolean, whatsapp),
    updated_at = now()
  where user_id = v_uid;
  return public.get_my_notification_preferences();
end;
$$;
revoke all on function public.set_my_notification_preferences(jsonb) from public, anon;
grant execute on function public.set_my_notification_preferences(jsonb) to authenticated;

-- Envoi : canaux activés par la boutique, filtrés par les préférences du destinataire. Une catégorie coupée
-- (promotions, compte) n'est pas créée ; pour les commandes, seule la copie push est coupée.
create or replace function private.notify(p_user uuid, p_code text, p_vars jsonb, p_data jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tpl public.notification_templates;
  v_id uuid;
  v_channels jsonb;
  v_prefs public.notification_preferences;
begin
  select * into v_tpl from public.notification_templates where code = p_code and active;
  if not found or p_user is null then
    return;
  end if;
  select * into v_prefs from public.notification_preferences where user_id = p_user;
  if found and ((v_tpl.category::text = 'promotions' and not v_prefs.promotions)
                or (v_tpl.category::text = 'account' and not v_prefs.account)) then
    return;
  end if;
  insert into public.notifications (user_id, template_code, category, title, body, push_body, data)
  values (p_user, p_code, v_tpl.category, private.render_template(v_tpl.title_tpl, p_vars),
          private.render_template(v_tpl.body_tpl, p_vars), private.render_template(v_tpl.push_body_tpl, p_vars),
          coalesce(p_data, '{}'))
  returning id into v_id;
  select value into v_channels from public.app_settings where key = 'notifications.channels';
  insert into public.notification_outbox (notification_id, channel)
  select v_id, c::public.notification_channel
  from jsonb_each(coalesce(v_channels, '{}')) as e(c, enabled)
  where enabled = 'true'::jsonb and c in ('push', 'whatsapp', 'sms', 'email')
    and (c <> 'push' or coalesce(v_prefs.push, true))
    and (c <> 'push' or v_tpl.category::text <> 'orders' or coalesce(v_prefs.orders, true))
    and (c <> 'whatsapp' or coalesce(v_prefs.whatsapp, false));
end;
$$;

-- -----------------------------------------------------------------------------
-- 5. Expéditeur push
-- -----------------------------------------------------------------------------
-- Adresse de la fonction serveur push-sender (réglée à l'activation, non publique).
insert into public.app_settings (key, value, is_public) values ('push.sender_url', 'null'::jsonb, false)
on conflict (key) do nothing;

-- Notifications push en attente, avec les jetons des téléphones du destinataire (serveur uniquement).
create or replace function public.push_claim(p_limit integer default 100)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  with picked as (
    update public.notification_outbox o set attempts = o.attempts + 1
    where o.id in (select id from public.notification_outbox
                   where channel = 'push' and status = 'pending' and attempts < 5
                   order by created_at limit greatest(1, least(p_limit, 500))
                   for update skip locked)
    returning o.id, o.notification_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', p.id, 'title', n.title, 'body', n.push_body, 'data', n.data,
    'tokens', (select coalesce(jsonb_agg(t.token), '[]') from public.device_tokens t where t.user_id = n.user_id))), '[]')
  from picked p join public.notifications n on n.id = p.notification_id;
$$;
revoke all on function public.push_claim(integer) from public, anon, authenticated;
grant execute on function public.push_claim(integer) to service_role;

-- Résultat d'envoi : envoyé, échec (nouvel essai jusqu'à 5) ou sans téléphone ; jetons périmés retirés.
create or replace function public.push_done(p_results jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  for r in select * from jsonb_to_recordset(p_results) as x(id bigint, status text, error text, dead_tokens jsonb) loop
    update public.notification_outbox
       set status = case when r.status in ('sent', 'skipped') then r.status
                         when attempts >= 5 then 'failed' else 'pending' end,
           last_error = left(r.error, 500),
           sent_at = case when r.status = 'sent' then now() end
     where id = r.id and channel = 'push';
    delete from public.device_tokens
     where token in (select jsonb_array_elements_text(coalesce(r.dead_tokens, '[]')));
  end loop;
end;
$$;
revoke all on function public.push_done(jsonb) from public, anon, authenticated;
grant execute on function public.push_done(jsonb) to service_role;

-- Réveil de l'expéditeur à chaque mise en file push (pg_net, si l'extension et l'adresse sont présentes).
create or replace function private.wake_push_sender()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text := (select value #>> '{}' from public.app_settings where key = 'push.sender_url');
begin
  if v_url is not null and exists (select 1 from pg_extension where extname = 'pg_net') then
    begin
      execute 'select net.http_post(url := $1, body := ''{}''::jsonb)' using v_url;
    exception when others then
      null; -- l'envoi sera repris au prochain réveil
    end;
  end if;
  return null;
end;
$$;
revoke all on function private.wake_push_sender() from public, anon;
create trigger notification_outbox_wake_push after insert on public.notification_outbox
  for each statement execute function private.wake_push_sender();
