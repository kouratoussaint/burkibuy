-- =============================================================================
-- Bouton des e-mails aux clients (B73, réponse du 27/12/2026 à 06:05)
--
-- Le bouton menait à la page Play Store (share.app_url), où BurkiBuy n'est pas encore publié. Il a maintenant son lien et
-- son texte, réglables dans la console : par défaut le lien de l'APK et « Télécharger l'application ». Lien vide : celui
-- de share.app_url. Les e-mails aux clients restent coupés (client_email.enabled), reçu PDF joint (inchangé).
-- =============================================================================

insert into public.app_settings (key, value, is_public) values
  ('client_email.button_url', to_jsonb('https://github.com/kouratoussaint/burkibuy/releases/download/apk-staging/BURKIBUY-staging.apk'::text), false),
  ('client_email.button_label', to_jsonb('Télécharger l’application'::text), false)
on conflict (key) do nothing;

create or replace function private.client_email_button_url()
returns text
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce((select nullif(btrim(value #>> '{}'), '') from public.app_settings where key = 'client_email.button_url'),
                  (select nullif(value #>> '{}', '') from public.app_settings where key = 'share.app_url'));
$$;

create or replace function private.client_email_button_label()
returns text
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce((select nullif(btrim(value #>> '{}'), '') from public.app_settings where key = 'client_email.button_label'),
                  'Ouvrir l’application');
$$;
revoke all on function private.client_email_button_url() from public;
revoke all on function private.client_email_button_label() from public;


CREATE OR REPLACE FUNCTION public.client_email_claim(p_category text, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  r private.client_email_outbox;
  v_items jsonb := '[]';
  a record;
  v_prefs public.notification_preferences;
  v_ctx jsonb;
  v_mail jsonb;
  v_to jsonb;
  v_app text := private.client_email_button_url();
  v_console text := (select rtrim(value #>> '{}', '/') from public.app_settings where key = 'admin_email.console_url');
  v_attach boolean := coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.attach_receipt'), true);
  v_token text;
begin
  for r in select * from private.client_email_outbox
           where status = 'pending' and category = p_category and attempts < 5
             and (claimed_at is null or claimed_at < now() - interval '10 minutes')
           order by created_at, id limit greatest(1, least(p_limit, 200)) for update skip locked loop
    -- Invitation dans l'équipe : texte déjà prêt (réglage team.invitation_message), adresse de la personne invitée.
    if r.event = 'team.invitation' then
      update private.client_email_outbox set attempts = attempts + 1, claimed_at = now(), recipient = r.test_to ->> 0,
             subject = r.vars ->> 'subject'
       where id = r.id;
      v_items := v_items || jsonb_build_array(jsonb_build_object(
        'id', r.id, 'event', r.event, 'to', r.test_to, 'subject', r.vars ->> 'subject', 'body', r.vars ->> 'body',
        'footer', null, 'articles', null, 'link', null, 'unsubscribe', null, 'receipt', null,
        'notice', 'Vous recevez cet e-mail parce que BurkiBuy vous a invité dans son équipe.'));
      continue;
    end if;
    if r.test_to is not null then
      v_to := r.test_to;
    else
      select * into a from private.client_email_address(r.user_id);
      if a.email is null then
        update private.client_email_outbox set status = 'skipped', reason = 'Pas d''adresse e-mail' where id = r.id;
        continue;
      end if;
      select * into v_prefs from public.notification_preferences where user_id = r.user_id;
      if (r.category = 'orders' and not coalesce(v_prefs.email_orders, true))
         or (r.category = 'promotions' and not coalesce(v_prefs.email_promotions, false)) then
        update private.client_email_outbox
           set status = 'skipped', recipient = a.email,
               reason = case r.category when 'orders' then 'E-mails de commande coupés par le client'
                                        else 'Promotions coupées par le client' end
         where id = r.id;
        continue;
      end if;
      v_to := jsonb_build_array(a.email);
    end if;
    v_ctx := private.client_email_ctx(r);
    v_mail := private.client_email_render(r.event, v_ctx);
    if r.category = 'promotions' and r.user_id is not null and v_console is not null then
      insert into private.email_tokens (user_id) values (r.user_id) on conflict (user_id) do nothing;
      select token into v_token from private.email_tokens where user_id = r.user_id;
    else
      v_token := null;
    end if;
    update private.client_email_outbox set attempts = attempts + 1, claimed_at = now(), recipient = v_to ->> 0, subject = v_mail ->> 'subject'
     where id = r.id;
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'id', r.id, 'event', r.event, 'to', v_to,
      'subject', v_mail ->> 'subject', 'body', v_mail ->> 'body', 'footer', v_mail ->> 'footer',
      'articles', v_ctx -> 'articles',
      'link', case when (v_mail ->> 'show_button')::boolean then v_app end,
      'notice', case when r.test_to is not null then 'E-mail d''essai envoyé à l''équipe.'
                     when r.category = 'orders' then 'Vous recevez cet e-mail parce que vous avez passé une commande.'
                     else 'Vous recevez cet e-mail parce que vous avez accepté les e-mails Promotions.' end,
      'unsubscribe', case when v_token is not null then v_console || '/desabonnement?t=' || v_token end,
      'receipt', case when r.event = 'payment.received' and v_attach and r.vars ? 'recu'
                      then private.client_email_receipt(r.vars ->> 'recu') end));
  end loop;
  return jsonb_build_object(
    'button', private.client_email_button_label(),
    'sender', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender'),
    'reply_to', (select nullif(value #>> '{}', '') from public.app_settings where key = 'client_email.reply_to'),
    'logo', case when v_console is not null then v_console || '/email/logo.png' end,
    'receipt_logo', case when v_console is not null then v_console || '/email/logo-recu.png' end,
    'shop', private.ctx_shop() ->> 'nom',
    'items', v_items);
end;
$function$;

CREATE OR REPLACE FUNCTION public.client_email_preview(p_event text, p_subject text, p_body text, p_footer text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ctx jsonb;
  v_mail jsonb;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  v_ctx := private.client_email_sample(p_event);
  v_mail := private.client_email_render(p_event, v_ctx, coalesce(p_subject, ''), coalesce(p_body, ''), p_footer);
  return v_mail || jsonb_build_object(
    'articles', v_ctx -> 'articles',
    'link', private.client_email_button_url(),
    'button', private.client_email_button_label(),
    'notice', case when (select grp from private.client_email_catalog() where code = p_event) = 'promotions'
                   then 'Vous recevez cet e-mail parce que vous avez accepté les e-mails Promotions.'
                   else 'Vous recevez cet e-mail parce que vous avez passé une commande.' end,
    'unsubscribe', (select grp from private.client_email_catalog() where code = p_event) = 'promotions',
    'values', (select jsonb_object_agg(g.tag, coalesce(nullif(v_ctx -> split_part(g.tag, '.', 1) ->> split_part(g.tag, '.', 2), ''), '—'))
               from private.client_email_tags() g where g.family = any(private.client_email_families(p_event))));
end;
$function$;

CREATE OR REPLACE FUNCTION public.client_email_settings()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_events jsonb := coalesce((select value from public.app_settings where key = 'client_email.events'), '{}');
  v_usage jsonb := private.mail_usage_today();
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'enabled', coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.enabled'), false),
    'sender', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender'),
    'reply_to', (select nullif(value #>> '{}', '') from public.app_settings where key = 'client_email.reply_to'),
    'button_url', (select nullif(value #>> '{}', '') from public.app_settings where key = 'client_email.button_url'),
    'button_label', private.client_email_button_label(),
    'attach_receipt', coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.attach_receipt'), true),
    'daily_limit', (v_usage ->> 'limit')::integer,
    'usage', v_usage,
    'account_smtp', coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'client_email.account_smtp'), false),
    'configured', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender_url') is not null,
    'events', (select jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label, 'group', c.grp,
                                                   'enabled', coalesce((v_events ->> c.code)::boolean, true)) order by n)
               from private.client_email_catalog() with ordinality c(code, label, grp, n)),
    'pending', (select count(*) from private.client_email_outbox where status = 'pending'),
    'failed_7d', (select count(*) from private.client_email_outbox where status = 'failed' and created_at > now() - interval '7 days'),
    'last_error', (select reason from private.client_email_outbox where status in ('failed', 'pending') and reason is not null
                   order by id desc limit 1));
end;
$function$;

CREATE OR REPLACE FUNCTION public.client_email_save(p_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_reply text := nullif(lower(btrim(coalesce(p_config ->> 'reply_to', ''))), '');
  v_events jsonb := coalesce(p_config -> 'events', '{}');
  v_limit integer := coalesce((p_config ->> 'daily_limit')::integer, 300);
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_reply is not null and v_reply !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' then
    raise exception 'Adresse « Répondre à » invalide.' using errcode = '22023';
  end if;
  if v_limit not between 1 and 100000 then
    raise exception 'E-mails par jour : entre 1 et 100 000.' using errcode = '22023';
  end if;
  if jsonb_typeof(v_events) <> 'object'
     or exists (select 1 from jsonb_each(v_events) e where e.key not in (select code from private.client_email_catalog())
                                                       or jsonb_typeof(e.value) <> 'boolean') then
    raise exception 'E-mails inconnus.' using errcode = '22023';
  end if;
  if jsonb_typeof(coalesce(p_config -> 'enabled', 'false')) <> 'boolean'
     or jsonb_typeof(coalesce(p_config -> 'attach_receipt', 'true')) <> 'boolean' then
    raise exception 'Réglages invalides.' using errcode = '22023';
  end if;
  -- Bouton des e-mails (B73) : envoyé par la console et l'application à jour, sinon inchangé.
  if p_config ? 'button_url' then
    if nullif(btrim(coalesce(p_config ->> 'button_url', '')), '') is not null
       and (btrim(p_config ->> 'button_url') !~ '^https://[^\s]+$' or char_length(btrim(p_config ->> 'button_url')) > 300) then
      raise exception 'Lien du bouton : adresse https:// de 300 caractères au plus.' using errcode = '22023';
    end if;
    update public.app_settings set value = coalesce(to_jsonb(nullif(btrim(p_config ->> 'button_url'), '')), 'null'::jsonb)
     where key = 'client_email.button_url';
  end if;
  if p_config ? 'button_label' then
    if char_length(btrim(coalesce(p_config ->> 'button_label', ''))) not between 1 and 40 then
      raise exception 'Texte du bouton : 1 à 40 caractères.' using errcode = '22023';
    end if;
    update public.app_settings set value = to_jsonb(btrim(p_config ->> 'button_label')) where key = 'client_email.button_label';
  end if;
  update public.app_settings set value = coalesce(p_config -> 'enabled', 'false') where key = 'client_email.enabled';
  update public.app_settings set value = coalesce(to_jsonb(v_reply), 'null'::jsonb) where key = 'client_email.reply_to';
  update public.app_settings set value = coalesce(p_config -> 'attach_receipt', 'true') where key = 'client_email.attach_receipt';
  update public.app_settings set value = to_jsonb(v_limit) where key = 'email.daily_limit';
  update public.app_settings set value = v_events where key = 'client_email.events';
end;
$function$;
