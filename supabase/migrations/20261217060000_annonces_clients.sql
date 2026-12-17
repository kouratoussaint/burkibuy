-- Lot C5 (17/12/2026) : annonces aux clients (nouvelle collection, promotion…) envoyées comme notifications de la
-- catégorie « Promotions » : le client qui a coupé les promotions dans ses préférences ne les reçoit pas.
-- Publics : tous les clients, les clients fidèles (réglage customers.loyal_min_orders), ceux qui ont mis un article
-- en favori. Nombre d'annonces par semaine limité (réglage announcements.weekly_max, 2 par défaut).
-- Envoi : permission notifications.manage (gérant, super administrateur).

insert into private.setting_specs (key, kind, is_public, label) values
  ('announcements.weekly_max', 'integer', false, 'Annonces aux clients par semaine (au plus)')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values ('announcements.weekly_max', '2', false)
on conflict (key) do nothing;

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('promo.announcement', 'promotions', 'client', '{{titre}}', '{{message}}', '{{message}}',
   'Client : annonce de la boutique (lot C5)')
on conflict (code) do nothing;

create table public.announcements (
  id          uuid primary key default gen_random_uuid(),
  title       text not null check (char_length(btrim(title)) between 3 and 60),
  message     text not null check (char_length(btrim(message)) between 5 and 300),
  audience    text not null check (audience in ('all', 'loyal', 'favorites')),
  product_id  uuid references public.products (id) on delete set null,
  recipients  integer not null default 0,
  sent_by     uuid references auth.users (id) on delete set null,
  sent_at     timestamptz not null default clock_timestamp()
);
comment on table public.announcements is 'Annonces envoyées aux clients (lot C5), historique.';
alter table public.announcements enable row level security;
create policy "annonces: lecture équipe" on public.announcements for select to authenticated
  using (private.has_permission('notifications.manage'));
create trigger announcements_audit after insert or update or delete on public.announcements
  for each row execute function private.audit_row();

-- Destinataires : clients actifs (sans rôle d'équipe, comptes invités exclus) du public choisi.
create or replace function private.announcement_recipients(p_audience text, p_product_id uuid)
returns table (user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.status = 'active' and not coalesce(u.is_anonymous, false)
    and not exists (select 1 from public.user_roles r where r.user_id = p.id)
    and case p_audience
          when 'all' then true
          when 'loyal' then (select count(*) from public.orders o where o.owner_id = p.id and o.status <> 'cancelled')
                            >= private.setting_int('customers.loyal_min_orders', 2)
          when 'favorites' then exists (select 1 from public.favorites f where f.user_id = p.id and f.product_id = p_product_id)
          else false
        end;
$$;
revoke all on function private.announcement_recipients(text, uuid) from public, anon, authenticated;

-- Aperçu : nombre de destinataires et annonces encore possibles cette semaine.
create or replace function public.announcement_preview(p_audience text, p_product_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('notifications.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'recipients', (select count(*) from private.announcement_recipients(p_audience, p_product_id)),
    'weekly_max', private.setting_int('announcements.weekly_max', 2),
    'sent_this_week', (select count(*) from public.announcements where sent_at > now() - interval '7 days'));
end;
$$;
revoke all on function public.announcement_preview(text, uuid) from public, anon;
grant execute on function public.announcement_preview(text, uuid) to authenticated;

create or replace function public.send_announcement(p_title text, p_message text, p_audience text,
                                                    p_product_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_max integer := private.setting_int('announcements.weekly_max', 2);
  v_sent integer;
  v_id uuid;
  v_count integer := 0;
  v_user uuid;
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
  if p_audience not in ('all', 'loyal', 'favorites') then
    raise exception 'Public inconnu.' using errcode = '22023';
  end if;
  if p_audience = 'favorites' and p_product_id is null then
    raise exception 'Choisissez l''article mis en favori.' using errcode = '22023';
  end if;
  -- Une annonce à la fois (le compteur de la semaine ne peut pas être dépassé par deux envois simultanés).
  perform pg_advisory_xact_lock(hashtextextended('announcements', 0));
  select count(*) into v_sent from public.announcements where sent_at > now() - interval '7 days';
  if v_sent >= v_max then
    raise exception 'Limite atteinte : % annonce(s) sur 7 jours (réglable dans Paramètres).', v_max using errcode = '22023';
  end if;
  insert into public.announcements (title, message, audience, product_id, sent_by)
  values (btrim(p_title), btrim(p_message), p_audience, p_product_id, auth.uid())
  returning id into v_id;
  for v_user in select user_id from private.announcement_recipients(p_audience, p_product_id) loop
    perform private.notify(v_user, 'promo.announcement',
      jsonb_build_object('titre', btrim(p_title), 'message', btrim(p_message)),
      jsonb_strip_nulls(jsonb_build_object('announcement_id', v_id,
        'route', case when p_product_id is not null then '/boutique/produit/' || p_product_id end,
        'product_id', p_product_id)));
    v_count := v_count + 1;
  end loop;
  update public.announcements set recipients = v_count where id = v_id;
  return jsonb_build_object('id', v_id, 'recipients', v_count);
end;
$$;
revoke all on function public.send_announcement(text, text, text, uuid) from public, anon;
grant execute on function public.send_announcement(text, text, text, uuid) to authenticated;

create or replace function public.list_announcements()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('notifications.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'title', a.title, 'message', a.message, 'audience', a.audience, 'product', p.name,
      'recipients', a.recipients, 'sent_by', private.person_name(a.sent_by), 'sent_at', a.sent_at)
    order by a.sent_at desc), '[]')
    from (select * from public.announcements order by sent_at desc limit 50) a
    left join public.products p on p.id = a.product_id);
end;
$$;
revoke all on function public.list_announcements() from public, anon;
grant execute on function public.list_announcements() to authenticated;
