-- =============================================================================
-- Jalon 6 · Lot 6.6 — Notifications (in-app ; push, WhatsApp, SMS, e-mail préparés)
-- Chaque événement de commande visible du client produit une notification in-app, rédigée à partir
-- d'un modèle modifiable (notifications.manage). Les autres canaux (M10 : « tout ») passent par une
-- file d'envoi (notification_outbox) que traitera un expéditeur côté serveur dès que chaque
-- fournisseur est configuré : Firebase (push, T5), fournisseur WhatsApp, SMS, e-mail. Tant qu'un
-- canal est désactivé (par défaut), rien n'est mis en file pour lui.
-- Écran verrouillé (Lot 08 §13) : le texte push est neutre (aucune donnée personnelle).
-- M11 : numéro WhatsApp de l'atelier pour le bouton « Contacter ».
-- =============================================================================

create type public.notification_channel as enum ('push', 'whatsapp', 'sms', 'email');
create type public.notification_category as enum ('orders', 'system');

insert into public.app_settings (key, value, is_public) values
  ('notifications.channels', '{"push": false, "whatsapp": false, "sms": false, "email": false}'::jsonb, false),
  ('support.whatsapp_e164', '"+22667402044"'::jsonb, true)
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- Modèles de messages ({{numero}}, {{total}} remplacés à l'envoi)
-- -----------------------------------------------------------------------------
create table public.notification_templates (
  code          text primary key check (code ~ '^[a-z_.]+$'),
  category      public.notification_category not null,
  audience      text not null check (audience in ('client', 'team')),
  title_tpl     text not null check (char_length(title_tpl) between 1 and 120),
  body_tpl      text not null check (char_length(body_tpl) between 1 and 500),
  -- Texte de l'écran verrouillé (push) : sans donnée personnelle.
  push_body_tpl text not null check (char_length(push_body_tpl) between 1 and 200),
  active        boolean not null default true,
  description   text not null,
  updated_at    timestamptz not null default now(),
  updated_by    uuid references auth.users (id) on delete set null
);
create trigger notification_templates_updated_at before update on public.notification_templates
  for each row execute function private.set_updated_at();
create trigger audit_notification_templates after update on public.notification_templates
  for each row execute function private.audit_row();

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('order.received', 'orders', 'client', 'Commande reçue',
   'Votre commande {{numero}} a bien été reçue. L''atelier va vérifier votre création.',
   'Votre commande a bien été reçue.', 'Client : commande passée'),
  ('order.checking', 'orders', 'client', 'Vérification en cours',
   'Votre commande {{numero}} est en cours de vérification par l''atelier.',
   'Votre commande est en cours de vérification.', 'Client : contrôle technique ou revue humaine'),
  ('order.correction_requested', 'orders', 'client', 'Correction demandée',
   'La commande {{numero}} nécessite une correction de votre création.',
   'Une correction est demandée sur votre commande.', 'Client : correction demandée par l''atelier'),
  ('order.approved', 'orders', 'client', 'Commande validée',
   'La commande {{numero}} a été validée.', 'Votre commande a été validée.', 'Client : revue approuvée'),
  ('order.in_production', 'orders', 'client', 'Mise en production',
   'La commande {{numero}} est en production.', 'Votre commande est en production.',
   'Client : préparation, fabrication ou contrôle qualité'),
  ('order.ready', 'orders', 'client', 'Commande prête',
   'La commande {{numero}} est prête.', 'Votre commande est prête.', 'Client : fabrication terminée'),
  ('order.ready_for_pickup', 'orders', 'client', 'Prête au retrait',
   'La commande {{numero}} vous attend à l''atelier.', 'Votre commande vous attend à l''atelier.',
   'Client : prête au retrait'),
  ('order.out_for_delivery', 'orders', 'client', 'En livraison',
   'La commande {{numero}} est en cours de livraison.', 'Votre commande est en cours de livraison.',
   'Client : partie en livraison'),
  ('order.delivered', 'orders', 'client', 'Commande livrée',
   'La commande {{numero}} a été livrée.', 'Votre commande a été livrée.', 'Client : livrée'),
  ('order.collected', 'orders', 'client', 'Commande retirée',
   'La commande {{numero}} a été retirée.', 'Votre commande a été retirée.', 'Client : retirée à l''atelier'),
  ('order.delivery_failed', 'orders', 'client', 'Livraison à reprogrammer',
   'La livraison de la commande {{numero}} doit être reprogrammée.', 'Une livraison doit être reprogrammée.',
   'Client : livraison échouée ou retour'),
  ('order.cancelled', 'orders', 'client', 'Commande annulée',
   'La commande {{numero}} a été annulée.', 'Une commande a été annulée.', 'Client : commande annulée'),
  ('team.order.received', 'orders', 'team', 'Nouvelle commande',
   'La commande {{numero}} vient d''être passée ({{total}}).', 'Nouvelle commande à vérifier.',
   'Équipe (commandes) : commande passée'),
  ('team.order.cancelled', 'orders', 'team', 'Commande annulée',
   'La commande {{numero}} a été annulée par le client.', 'Une commande a été annulée.',
   'Équipe (commandes) : annulation par le client'),
  ('team.change_request', 'orders', 'team', 'Demande de modification',
   'Le client demande une modification sur la commande {{numero}}.', 'Nouvelle demande de modification.',
   'Équipe (commandes) : demande de modification'),
  ('team.customer.created', 'system', 'team', 'Nouveau client',
   'Un nouveau client vient de créer un compte.', 'Un nouveau client a créé un compte.',
   'Équipe (clients) : inscription');

alter table public.notification_templates enable row level security;
create policy "modèles: lecture et gestion notifications.manage" on public.notification_templates for select
  to authenticated using ((select private.has_permission('notifications.manage')));
create policy "modèles: modification notifications.manage" on public.notification_templates for update
  to authenticated using ((select private.has_permission('notifications.manage')))
  with check ((select private.has_permission('notifications.manage')));
revoke all on public.notification_templates from anon, authenticated;
grant select on public.notification_templates to authenticated;
grant update (title_tpl, body_tpl, push_body_tpl, active) on public.notification_templates to authenticated;

create or replace function private.stamp_template_editor()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_by := auth.uid();
  return new;
end;
$$;
create trigger notification_templates_editor before update on public.notification_templates
  for each row execute function private.stamp_template_editor();

-- -----------------------------------------------------------------------------
-- Notifications, file d'envoi des autres canaux, jetons d'appareil (push)
-- -----------------------------------------------------------------------------
create table public.notifications (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references auth.users (id) on delete cascade,
  template_code text references public.notification_templates (code) on delete set null,
  category      public.notification_category not null,
  title         text not null,
  body          text not null,
  push_body     text not null,
  -- Lien profond (ex. {"route": "/commandes/<id>"}).
  data          jsonb not null default '{}' check (jsonb_typeof(data) = 'object'),
  read_at       timestamptz,
  created_at    timestamptz not null default clock_timestamp()
);
create index notifications_user_idx on public.notifications (user_id, created_at desc);

create table public.notification_outbox (
  id              bigint generated always as identity primary key,
  notification_id uuid not null references public.notifications (id) on delete cascade,
  channel         public.notification_channel not null,
  status          text not null default 'pending' check (status in ('pending', 'sent', 'failed', 'skipped')),
  attempts        integer not null default 0,
  last_error      text,
  created_at      timestamptz not null default now(),
  sent_at         timestamptz,
  unique (notification_id, channel)
);
create index notification_outbox_pending_idx on public.notification_outbox (created_at) where status = 'pending';

create table public.device_tokens (
  token        text primary key check (char_length(token) between 20 and 4096),
  user_id      uuid not null references auth.users (id) on delete cascade,
  platform     text not null check (platform in ('android', 'web')),
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);
create index device_tokens_user_idx on public.device_tokens (user_id);

alter table public.notifications enable row level security;
alter table public.notification_outbox enable row level security;
alter table public.device_tokens enable row level security;
create policy "notifications: les siennes" on public.notifications for select to authenticated
  using (user_id = (select auth.uid()));
create policy "file d'envoi: suivi notifications.manage" on public.notification_outbox for select to authenticated
  using ((select private.has_permission('notifications.manage')));
create policy "jetons: les siens" on public.device_tokens for select to authenticated
  using (user_id = (select auth.uid()));
revoke all on public.notifications, public.notification_outbox, public.device_tokens from anon, authenticated;
grant select on public.notifications, public.notification_outbox, public.device_tokens to authenticated;

-- Mises à jour en direct de la cloche (Supabase Realtime), si la publication existe.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.notifications;
  end if;
end;
$$;

-- -----------------------------------------------------------------------------
-- Envoi
-- -----------------------------------------------------------------------------
create or replace function private.render_template(p_tpl text, p_vars jsonb)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_key text;
  v_out text := p_tpl;
begin
  for v_key in select jsonb_object_keys(p_vars) loop
    v_out := replace(v_out, '{{' || v_key || '}}', coalesce(p_vars ->> v_key, ''));
  end loop;
  return v_out;
end;
$$;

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
begin
  select * into v_tpl from public.notification_templates where code = p_code and active;
  if not found or p_user is null then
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
  where enabled = 'true'::jsonb and c in ('push', 'whatsapp', 'sms', 'email');
end;
$$;

-- Membres actifs de l'équipe ayant une permission (destinataires des alertes).
create or replace function private.users_with_permission(p_code text)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select distinct ur.user_id
  from public.user_roles ur
  join public.role_permissions rp on rp.role_id = ur.role_id
  join public.profiles p on p.id = ur.user_id
  where rp.permission_code = p_code and p.status = 'active';
$$;

create or replace function private.order_template(p_status public.order_status)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_status
    when 'received' then 'order.received'
    when 'technical_check' then 'order.checking'
    when 'human_review' then 'order.checking'
    when 'correction_requested' then 'order.correction_requested'
    when 'approved' then 'order.approved'
    when 'production_preparation' then 'order.in_production'
    when 'in_production' then 'order.in_production'
    when 'quality_control' then 'order.in_production'
    when 'ready' then 'order.ready'
    when 'ready_for_pickup' then 'order.ready_for_pickup'
    when 'out_for_delivery' then 'order.out_for_delivery'
    when 'delivered' then 'order.delivered'
    when 'collected' then 'order.collected'
    when 'delivery_failed' then 'order.delivery_failed'
    when 'returned' then 'order.delivery_failed'
    when 'cancelled' then 'order.cancelled'
  end;
$$;

-- Événement de commande : le client est prévenu à chaque changement d'étape qu'il voit ;
-- l'équipe (orders.manage) à la commande, à l'annulation par le client et aux demandes.
create or replace function private.on_order_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
  v_vars jsonb;
  v_data jsonb;
  v_team uuid;
  v_prev_template text;
begin
  select * into v_order from public.orders where id = new.order_id;
  v_vars := jsonb_build_object('numero', v_order.number,
                               'total', replace(to_char(v_order.total_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA');
  v_data := jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id);

  if new.client_visible and new.from_status is distinct from new.to_status then
    -- Pas de doublon quand deux statuts internes partagent le même message (ex. contrôle → revue).
    v_prev_template := case when new.from_status is null then null else private.order_template(new.from_status) end;
    if private.order_template(new.to_status) is distinct from v_prev_template then
      perform private.notify(v_order.owner_id, private.order_template(new.to_status), v_vars, v_data);
    end if;
  end if;

  for v_team in select private.users_with_permission('orders.manage') loop
    continue when v_team = new.actor_id;
    if new.to_status = 'received' and new.from_status is null then
      perform private.notify(v_team, 'team.order.received', v_vars, v_data);
    elsif new.to_status = 'cancelled' and new.actor_id = v_order.owner_id then
      perform private.notify(v_team, 'team.order.cancelled', v_vars, v_data);
    elsif new.from_status = new.to_status and new.comment = 'Demande de modification envoyée' then
      perform private.notify(v_team, 'team.change_request', v_vars, v_data);
    end if;
  end loop;
  return null;
end;
$$;
create trigger order_events_notify after insert on public.order_events
  for each row execute function private.on_order_event();

create or replace function private.on_new_customer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team uuid;
begin
  for v_team in select private.users_with_permission('customers.read') loop
    perform private.notify(v_team, 'team.customer.created', '{}', '{}');
  end loop;
  return null;
end;
$$;
create trigger profiles_notify_team after insert on public.profiles
  for each row execute function private.on_new_customer();

revoke all on function private.render_template(text, jsonb) from public;
revoke all on function private.notify(uuid, text, jsonb, jsonb) from public;
revoke all on function private.users_with_permission(text) from public;
revoke all on function private.order_template(public.order_status) from public;

-- -----------------------------------------------------------------------------
-- RPC client
-- -----------------------------------------------------------------------------
-- Marque comme lues les notifications données (toutes si p_ids est null).
create or replace function public.mark_notifications_read(p_ids uuid[] default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  update public.notifications set read_at = now()
  where user_id = auth.uid() and read_at is null and (p_ids is null or id = any (p_ids));
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke all on function public.mark_notifications_read(uuid[]) from public, anon;
grant execute on function public.mark_notifications_read(uuid[]) to authenticated;

create or replace function public.register_device_token(p_token text, p_platform text default 'android')
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  insert into public.device_tokens (token, user_id, platform) values (p_token, auth.uid(), p_platform)
  on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, last_seen_at = now();
end;
$$;
revoke all on function public.register_device_token(text, text) from public, anon;
grant execute on function public.register_device_token(text, text) to authenticated;

create or replace function public.unregister_device_token(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.device_tokens where token = p_token and user_id = auth.uid();
$$;
revoke all on function public.unregister_device_token(text) from public, anon;
grant execute on function public.unregister_device_token(text) to authenticated;

-- Canaux activés (notifications.manage) ; un canal ne s'active utilement qu'avec son fournisseur.
create or replace function public.set_notification_channels(p_channels jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_clean jsonb;
begin
  if not private.has_permission('notifications.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if jsonb_typeof(p_channels) <> 'object'
     or exists (select 1 from jsonb_each(p_channels) e(k, v)
                where k not in ('push', 'whatsapp', 'sms', 'email') or jsonb_typeof(v) <> 'boolean') then
    raise exception 'Canaux invalides.' using errcode = '22023';
  end if;
  select jsonb_build_object(
    'push', coalesce((p_channels ->> 'push')::boolean, false),
    'whatsapp', coalesce((p_channels ->> 'whatsapp')::boolean, false),
    'sms', coalesce((p_channels ->> 'sms')::boolean, false),
    'email', coalesce((p_channels ->> 'email')::boolean, false)) into v_clean;
  update public.app_settings set value = v_clean where key = 'notifications.channels';
  return v_clean;
end;
$$;
revoke all on function public.set_notification_channels(jsonb) from public, anon;
grant execute on function public.set_notification_channels(jsonb) to authenticated;

create or replace function public.get_notification_channels()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when private.has_permission('notifications.manage')
              then (select value from public.app_settings where key = 'notifications.channels') end;
$$;
revoke all on function public.get_notification_channels() from public, anon;
grant execute on function public.get_notification_channels() to authenticated;
