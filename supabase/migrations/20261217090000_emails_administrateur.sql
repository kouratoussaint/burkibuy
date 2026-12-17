-- E-mails à l'administrateur (17/12/2026, demande : « les notifications à l'administrateur par mail pour toute
-- action liée aux clients, aux commandes, etc. » ; réponses : Brevo, adresses choisies en console, toutes les actions
-- avec choix en console).
-- Chaque action est mise dans une file (private.admin_email_outbox) au moment où la transaction se termine ;
-- la fonction serveur admin-mailer la vide par l'API Brevo (secret BREVO_API_KEY). Sans adresse ou sans clé :
-- rien ne part, l'application fonctionne comme avant.

-- -----------------------------------------------------------------------------
-- 1. Réglages (Paramètres › E-mails à l'administrateur, permission settings.manage)
-- -----------------------------------------------------------------------------
insert into public.app_settings (key, value, is_public) values
  ('admin_email.recipients', '[]'::jsonb, false),
  ('admin_email.sender', 'null'::jsonb, false),
  ('admin_email.events', '{}'::jsonb, false),
  ('admin_email.sender_url', 'null'::jsonb, false),
  ('admin_email.console_url', 'null'::jsonb, false)
on conflict (key) do nothing;

-- Catalogue des actions : code, libellé, groupe. Un code absent des réglages est envoyé (tout coché par défaut).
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
    ('stock.low', 'Stock bas ou épuisé', 'Stock');
$$;
revoke all on function private.admin_email_catalog() from public, anon;

create or replace function private.fcfa_text(p integer)
returns text
language sql
immutable
set search_path = ''
as $$
  select replace(to_char(coalesce(p, 0), 'FM999,999,999,990'), ',', ' ') || ' FCFA';
$$;
revoke all on function private.fcfa_text(integer) from public, anon;

create table private.admin_email_outbox (
  id          bigint generated always as identity primary key,
  event       text not null,
  subject     text not null,
  body        text not null,
  link        text,
  status      text not null default 'pending' check (status in ('pending', 'sent', 'failed', 'skipped')),
  attempts    integer not null default 0,
  last_error  text,
  created_at  timestamptz not null default now(),
  sent_at     timestamptz
);
create index admin_email_outbox_pending_idx on private.admin_email_outbox (created_at) where status = 'pending';
revoke all on private.admin_email_outbox from public, anon, authenticated;

-- Met un e-mail en file si l'action est cochée et qu'au moins une adresse est réglée.
create or replace function private.admin_email(p_event text, p_subject text, p_body text, p_link text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_events jsonb := coalesce((select value from public.app_settings where key = 'admin_email.events'), '{}');
  v_recipients jsonb := coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]');
  v_base text := (select value #>> '{}' from public.app_settings where key = 'admin_email.console_url');
begin
  if jsonb_typeof(v_recipients) <> 'array' or jsonb_array_length(v_recipients) = 0 then
    return;
  end if;
  if p_event <> 'test' and coalesce((v_events ->> p_event)::boolean, true) = false then
    return;
  end if;
  insert into private.admin_email_outbox (event, subject, body, link)
  values (p_event, left('MON MOOD. · ' || p_subject, 200), left(p_body, 4000),
          case when p_link is not null and v_base is not null then rtrim(v_base, '/') || '/' || p_link end);
end;
$$;
revoke all on function private.admin_email(text, text, text, text) from public, anon, authenticated;

create or replace function private.order_status_label(p public.order_status)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p
    when 'received' then 'Reçue' when 'technical_check' then 'Contrôle technique' when 'human_review' then 'Revue humaine'
    when 'correction_requested' then 'Correction demandée' when 'approved' then 'Confirmée'
    when 'production_preparation' then 'En préparation' when 'in_production' then 'En production'
    when 'quality_control' then 'Contrôle qualité' when 'ready' then 'Prête' when 'ready_for_pickup' then 'Prête au retrait'
    when 'out_for_delivery' then 'En livraison' when 'delivered' then 'Livrée' when 'collected' then 'Retirée'
    when 'delivery_failed' then 'Livraison échouée' when 'returned' then 'Retournée' when 'closed' then 'Clôturée'
    when 'cancelled' then 'Annulée' end;
$$;
revoke all on function private.order_status_label(public.order_status) from public, anon;

-- Résumé d'une commande pour un e-mail (état au moment de l'envoi en file).
create or replace function private.order_summary(p_order_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select concat_ws(E'\n',
    'Commande : ' || o.number,
    'Client : ' || coalesce(nullif(private.person_name(o.owner_id), ''), 'sans nom') || coalesce(' · ' || o.contact_phone, ''),
    'Articles : ' || coalesce((select string_agg(i.product_name || coalesce(' (' || (
                         select string_agg(concat_ws(' · ', l.color_name, l.size) || ' × ' || l.quantity, ', ')
                         from public.order_item_lines l where l.order_item_id = i.id) || ')', ''), ' ; ' order by i.position)
                       from public.order_items i where i.order_id = o.id), '—'),
    case when o.fulfillment = 'delivery' then 'Livraison : ' || coalesce(o.address ->> 'city', '') || coalesce(', ' || (o.address ->> 'district'), '')
         else 'Retrait à la boutique' end,
    case when o.discount_fcfa > 0 then 'Remise : ' || private.fcfa_text(o.discount_fcfa) || coalesce(' (code ' || o.promo_code || ')', '') end,
    'Total : ' || private.fcfa_text(o.total_fcfa),
    'Étape : ' || private.order_status_label(o.status))
  from public.orders o where o.id = p_order_id;
$$;
revoke all on function private.order_summary(uuid) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 2. Actions surveillées (déclencheurs en fin de transaction : l'e-mail montre l'état final)
-- -----------------------------------------------------------------------------
create or replace function private.mail_on_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
begin
  select * into o from public.orders where id = new.id;
  if not found then
    return null;
  end if;
  if tg_op = 'INSERT' then
    if o.channel = 'app' then
      perform private.admin_email('order.new', 'Nouvelle commande ' || o.number || ' · ' || private.fcfa_text(o.total_fcfa),
        'Une nouvelle commande vient d''être passée dans l''application.' || E'\n\n' || private.order_summary(o.id),
        'commandes/' || o.id);
    else
      perform private.admin_email('order.staff', 'Commande saisie ' || o.number || ' · ' || private.fcfa_text(o.total_fcfa),
        'Commande saisie par ' || coalesce(private.person_name(o.created_by), 'un membre de l''équipe') || ' ('
          || case o.channel when 'whatsapp' then 'WhatsApp' when 'phone' then 'téléphone' else 'en boutique' end || ').'
          || E'\n\n' || private.order_summary(o.id),
        'commandes/' || o.id);
    end if;
  elsif new.status is distinct from old.status then
    -- Une commande créée et confirmée dans la même opération n'envoie que son e-mail de création.
    if o.created_at = now() then
      return null;
    end if;
    if new.status = 'cancelled' then
      perform private.admin_email('order.cancelled', 'Commande annulée ' || o.number,
        'La commande ' || o.number || ' a été annulée par ' || coalesce(private.person_name(auth.uid()), 'le système') || '.'
          || E'\n\n' || private.order_summary(o.id),
        'commandes/' || o.id);
    else
      perform private.admin_email('order.status', o.number || ' : ' || private.order_status_label(new.status),
        'La commande ' || o.number || ' passe de « ' || private.order_status_label(old.status) || ' » à « '
          || private.order_status_label(new.status) || ' »' || coalesce(' (par ' || private.person_name(auth.uid()) || ')', '') || '.'
          || E'\n\n' || private.order_summary(o.id),
        'commandes/' || o.id);
    end if;
  end if;
  return null;
end;
$$;
revoke all on function private.mail_on_order() from public, anon, authenticated;
create constraint trigger orders_admin_email_insert after insert on public.orders
  deferrable initially deferred for each row execute function private.mail_on_order();
create constraint trigger orders_admin_email_status after update of status on public.orders
  deferrable initially deferred for each row execute function private.mail_on_order();

create or replace function private.mail_on_order_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.from_status is not distinct from new.to_status and new.comment like 'Commande modifiée%' then
    perform private.admin_email('order.modified',
      'Commande modifiée ' || (select number from public.orders where id = new.order_id),
      new.comment || coalesce(' — par ' || private.person_name(new.actor_id), '') || E'\n\n' || private.order_summary(new.order_id),
      'commandes/' || new.order_id);
  end if;
  return null;
end;
$$;
revoke all on function private.mail_on_order_event() from public, anon, authenticated;
create constraint trigger order_events_admin_email after insert on public.order_events
  deferrable initially deferred for each row execute function private.mail_on_order_event();

create or replace function private.mail_on_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_number text := (select number from public.orders where id = new.order_id);
  v_method text := case new.method::text when 'cash' then 'espèces' when 'orange_money' then 'Orange Money'
                                         when 'moov_money' then 'Moov Money' when 'mobile_money' then 'mobile money' else 'autre moyen' end;
begin
  if tg_op = 'INSERT' then
    perform private.admin_email('payment.received', 'Paiement ' || private.fcfa_text(new.amount_fcfa) || ' · ' || v_number,
      'Paiement de ' || private.fcfa_text(new.amount_fcfa) || ' en ' || v_method || ' enregistré par '
        || coalesce(private.person_name(new.received_by), 'l''équipe') || coalesce(' (référence ' || new.reference || ')', '') || '.'
        || E'\n\n' || private.order_summary(new.order_id),
      'commandes/' || new.order_id);
  elsif old.voided_at is null and new.voided_at is not null then
    perform private.admin_email('payment.voided', 'Paiement annulé · ' || v_number,
      'Le paiement de ' || private.fcfa_text(new.amount_fcfa) || ' (' || v_method || ') a été annulé'
        || coalesce(' par ' || private.person_name(auth.uid()), '') || '.' || E'\n\n' || private.order_summary(new.order_id),
      'commandes/' || new.order_id);
  end if;
  return null;
end;
$$;
revoke all on function private.mail_on_payment() from public, anon, authenticated;
create constraint trigger payments_admin_email_insert after insert on public.payments
  deferrable initially deferred for each row execute function private.mail_on_payment();
create constraint trigger payments_admin_email_void after update of voided_at on public.payments
  deferrable initially deferred for each row execute function private.mail_on_payment();

create or replace function private.mail_on_simple()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  case tg_table_name
    when 'payment_proofs' then
      perform private.admin_email('payment.proof',
        'Capture de paiement à vérifier · ' || (select number from public.orders where id = new.order_id),
        'Un client a envoyé une capture de paiement' || coalesce(' de ' || private.fcfa_text(new.amount_fcfa), '')
          || '. Elle attend une vérification.' || E'\n\n' || private.order_summary(new.order_id),
        'paiements');
    when 'return_requests' then
      perform private.admin_email('return.request',
        'Demande de retour · ' || (select number from public.orders where id = new.order_id),
        'Motif : ' || new.reason || E'\nSouhait : ' || new.wish || coalesce(E'\nPrécisions : ' || new.description, '')
          || E'\n\n' || private.order_summary(new.order_id),
        'retours');
    when 'product_reviews' then
      perform private.admin_email('review.new',
        'Nouvel avis ' || new.rating || '/5 · ' || (select name from public.products where id = new.product_id),
        coalesce(private.person_name(new.user_id), 'Un client') || ' a donné ' || new.rating || '/5 à « '
          || (select name from public.products where id = new.product_id) || ' ».' || coalesce(E'\n\n« ' || new.comment || ' »', ''),
        'avis');
    when 'promo_code_uses' then
      perform private.admin_email('promo.used',
        'Code ' || (select code from public.promo_codes where id = new.code_id) || ' utilisé · '
          || (select number from public.orders where id = new.order_id),
        'Remise de ' || private.fcfa_text(new.discount_fcfa) || ' avec le code '
          || (select code from public.promo_codes where id = new.code_id) || '.' || E'\n\n' || private.order_summary(new.order_id),
        'commandes/' || new.order_id);
    when 'cash_handovers' then
      perform private.admin_email('cash.handover',
        'Remise d''espèces · ' || private.fcfa_text(new.amount_fcfa),
        coalesce(private.person_name(new.from_user), 'Un membre') || ' a remis ' || private.fcfa_text(new.amount_fcfa)
          || ' à ' || coalesce(private.person_name(new.received_by), 'la boutique') || '.' || coalesce(E'\nNote : ' || new.note, '')
          || E'\nEspèces encore détenues : ' || private.fcfa_text(private.cash_held(new.from_user)) || '.',
        'paiements?onglet=caisse');
  end case;
  return null;
end;
$$;
revoke all on function private.mail_on_simple() from public, anon, authenticated;
create constraint trigger payment_proofs_admin_email after insert on public.payment_proofs
  deferrable initially deferred for each row execute function private.mail_on_simple();
create constraint trigger return_requests_admin_email after insert on public.return_requests
  deferrable initially deferred for each row execute function private.mail_on_simple();
create constraint trigger product_reviews_admin_email after insert on public.product_reviews
  deferrable initially deferred for each row execute function private.mail_on_simple();
create constraint trigger promo_code_uses_admin_email after insert on public.promo_code_uses
  deferrable initially deferred for each row execute function private.mail_on_simple();
create constraint trigger cash_handovers_admin_email after insert on public.cash_handovers
  deferrable initially deferred for each row execute function private.mail_on_simple();

-- Stock : quand le disponible passe sous le seuil d'alerte (ou à zéro).
create or replace function private.mail_on_stock()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before integer := old.on_hand - old.reserved;
  v_after integer := new.on_hand - new.reserved;
begin
  if v_after <= new.reorder_threshold and v_before > old.reorder_threshold then
    perform private.admin_email('stock.low',
      case when v_after <= 0 then 'Épuisé : ' else 'Stock bas : ' end || (select name from public.products where id = new.product_id),
      '« ' || (select name from public.products where id = new.product_id) || ' » : ' || greatest(v_after, 0)
        || ' disponible(s) (en stock ' || new.on_hand || ', réservé ' || new.reserved || ', seuil ' || new.reorder_threshold || ').',
      'stock');
  end if;
  return null;
end;
$$;
revoke all on function private.mail_on_stock() from public, anon, authenticated;
create trigger product_stock_admin_email after update on public.product_stock
  for each row execute function private.mail_on_stock();

-- Nouveau client : mêmes moments que la notification « Nouveau client » (D70).
create or replace function private.mail_new_customer(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.admin_email('customer.new', 'Nouveau client · ' || coalesce(nullif(private.person_name(p_user), ''), 'sans nom'),
    'Un client vient de créer son compte.' || E'\n\nNom : ' || coalesce(nullif(private.person_name(p_user), ''), '—')
      || E'\nWhatsApp : ' || coalesce((select whatsapp_e164 from public.profiles where id = p_user), '—')
      || E'\nE-mail : ' || coalesce((select email from auth.users where id = p_user), '—'),
    'clients');
end;
$$;
revoke all on function private.mail_new_customer(uuid) from public, anon, authenticated;

create or replace function private.on_new_customer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team uuid;
begin
  if coalesce((select u.is_anonymous from auth.users u where u.id = new.id), false) then
    return null;
  end if;
  for v_team in select private.users_with_permission('customers.read') loop
    perform private.notify(v_team, 'team.customer.created', '{}', '{}');
  end loop;
  perform private.mail_new_customer(new.id);
  return null;
end;
$$;

create or replace function private.on_guest_upgraded()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team uuid;
begin
  if old.is_anonymous and not new.is_anonymous then
    for v_team in select private.users_with_permission('customers.read') loop
      perform private.notify(v_team, 'team.customer.created', '{}', '{}');
    end loop;
    perform private.mail_new_customer(new.id);
  end if;
  return null;
end;
$$;

-- -----------------------------------------------------------------------------
-- 3. Expéditeur (fonction serveur admin-mailer, rôle service uniquement)
-- -----------------------------------------------------------------------------
create or replace function public.admin_email_claim(p_limit integer default 50)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  with picked as (
    update private.admin_email_outbox o set attempts = o.attempts + 1
    where o.id in (select id from private.admin_email_outbox where status = 'pending' and attempts < 5
                   order by created_at limit greatest(1, least(p_limit, 200)) for update skip locked)
    returning o.id, o.subject, o.body, o.link
  )
  select jsonb_build_object(
    'sender', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender'),
    'recipients', coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]'),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'subject', subject, 'body', body, 'link', link)) from picked), '[]'));
$$;
revoke all on function public.admin_email_claim(integer) from public, anon, authenticated;
grant execute on function public.admin_email_claim(integer) to service_role;

create or replace function public.admin_email_done(p_results jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  for r in select * from jsonb_to_recordset(p_results) as x(id bigint, status text, error text) loop
    update private.admin_email_outbox
       set status = case when r.status in ('sent', 'skipped') then r.status when attempts >= 5 then 'failed' else 'pending' end,
           last_error = left(r.error, 500),
           sent_at = case when r.status = 'sent' then now() end
     where id = r.id;
  end loop;
end;
$$;
revoke all on function public.admin_email_done(jsonb) from public, anon, authenticated;
grant execute on function public.admin_email_done(jsonb) to service_role;

create or replace function private.wake_admin_mailer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text := (select value #>> '{}' from public.app_settings where key = 'admin_email.sender_url');
begin
  if v_url is not null and exists (select 1 from pg_extension where extname = 'pg_net') then
    begin
      execute 'select net.http_post(url := $1, body := ''{}''::jsonb)' using v_url;
    exception when others then
      null;
    end;
  end if;
  return null;
end;
$$;
revoke all on function private.wake_admin_mailer() from public, anon, authenticated;
create trigger admin_email_outbox_wake after insert on private.admin_email_outbox
  for each statement execute function private.wake_admin_mailer();

-- -----------------------------------------------------------------------------
-- 4. Console : réglages, état des envois, e-mail de test
-- -----------------------------------------------------------------------------
create or replace function public.admin_email_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_events jsonb := coalesce((select value from public.app_settings where key = 'admin_email.events'), '{}');
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'recipients', coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]'),
    'sender', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender'),
    'configured', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender_url') is not null,
    'events', (select jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label, 'group', c.grp,
                                                   'enabled', coalesce((v_events ->> c.code)::boolean, true)))
               from private.admin_email_catalog() c),
    'sent_7d', (select count(*) from private.admin_email_outbox where status = 'sent' and sent_at > now() - interval '7 days'),
    'pending', (select count(*) from private.admin_email_outbox where status = 'pending'),
    'failed_7d', (select count(*) from private.admin_email_outbox where status = 'failed' and created_at > now() - interval '7 days'),
    'last_sent_at', (select max(sent_at) from private.admin_email_outbox where status = 'sent'),
    'last_error', (select last_error from private.admin_email_outbox where last_error is not null order by id desc limit 1));
end;
$$;
revoke all on function public.admin_email_settings() from public, anon;
grant execute on function public.admin_email_settings() to authenticated;

create or replace function public.admin_email_save(p_config jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_recipients jsonb := coalesce(p_config -> 'recipients', '[]');
  v_sender text := nullif(lower(btrim(p_config ->> 'sender')), '');
  v_events jsonb := coalesce(p_config -> 'events', '{}');
  v_clean jsonb;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if jsonb_typeof(v_recipients) <> 'array' or jsonb_array_length(v_recipients) > 10 then
    raise exception 'Adresses : 10 au plus.' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(distinct lower(btrim(x #>> '{}'))), '[]') into v_clean
  from jsonb_array_elements(v_recipients) x where btrim(x #>> '{}') <> '';
  if exists (select 1 from jsonb_array_elements_text(v_clean) e where e !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$') then
    raise exception 'Adresse e-mail invalide : %.',
      (select e from jsonb_array_elements_text(v_clean) e where e !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' limit 1)
      using errcode = '22023';
  end if;
  if v_sender is not null and v_sender !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' then
    raise exception 'Adresse d''expédition invalide.' using errcode = '22023';
  end if;
  if jsonb_typeof(v_events) <> 'object'
     or exists (select 1 from jsonb_each(v_events) e where e.key not in (select code from private.admin_email_catalog())
                                                       or jsonb_typeof(e.value) <> 'boolean') then
    raise exception 'Actions inconnues.' using errcode = '22023';
  end if;
  update public.app_settings set value = v_clean where key = 'admin_email.recipients';
  update public.app_settings set value = coalesce(to_jsonb(v_sender), 'null'::jsonb) where key = 'admin_email.sender';
  update public.app_settings set value = v_events where key = 'admin_email.events';
end;
$$;
revoke all on function public.admin_email_save(jsonb) from public, anon;
grant execute on function public.admin_email_save(jsonb) to authenticated;

create or replace function public.admin_email_test()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if jsonb_array_length(coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]')) = 0 then
    raise exception 'Ajoutez au moins une adresse et enregistrez.' using errcode = '22023';
  end if;
  perform private.admin_email('test', 'E-mail de test',
    'Ceci est un e-mail de test demandé par ' || coalesce(private.person_name(auth.uid()), 'la console')
      || '. Les e-mails à l''administrateur fonctionnent.', '');
end;
$$;
revoke all on function public.admin_email_test() from public, anon;
grant execute on function public.admin_email_test() to authenticated;
