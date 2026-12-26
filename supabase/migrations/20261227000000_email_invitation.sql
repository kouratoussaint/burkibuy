-- =============================================================================
-- E-mail d'invitation dans l'équipe (lot suivant validé le 26/12/2026 à 23:28).
-- Inviter ou renvoyer met en file un e-mail à la personne invitée : objet fixe, texte du réglage
-- team.invitation_message (le même que pour WhatsApp). Réglable : team.invitation_email (oui par défaut).
-- Compté dans le quota du jour avec les e-mails de commande, envoyé en premier. Annuler retire l'e-mail pas encore parti.
-- =============================================================================
insert into private.setting_specs (key, kind, is_public, label) values
  ('team.invitation_email', 'boolean', false, 'Envoyer l''invitation par e-mail')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values ('team.invitation_email', 'true', false)
on conflict (key) do nothing;

create or replace function private.team_invitation_email(p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  i public.team_invitations;
begin
  select * into i from public.team_invitations where email = p_email;
  -- Un seul e-mail en attente par adresse : celui d'un renvoi remplace le précédent.
  update private.client_email_outbox set status = 'skipped', reason = 'Remplacé par un nouvel envoi'
   where event = 'team.invitation' and status = 'pending' and test_to ->> 0 = p_email;
  if i.id is null or not private.setting_on('team.invitation_email') then
    return;
  end if;
  insert into private.client_email_outbox (event, category, test_to, recipient, subject, vars)
  values ('team.invitation', 'orders', jsonb_build_array(p_email), p_email, 'BurkiBuy vous invite dans son équipe',
          jsonb_build_object(
            'subject', 'BurkiBuy vous invite dans son équipe',
            'body', private.team_invitation_message(p_email, i.role_codes,
                      i.created_at + make_interval(days => greatest(private.setting_int('team.invitation_days', 7), 1)))));
end;
$$;
revoke all on function private.team_invitation_email(text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.invite_team_member(p_email text, p_role_codes text[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_user uuid;
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(v_email) > 200 then
    raise exception 'Adresse e-mail invalide.' using errcode = '22023';
  end if;
  if coalesce(cardinality(p_role_codes), 0) = 0 then
    raise exception 'Choisissez au moins un rôle.' using errcode = '22023';
  end if;
  if not private.can_grant_roles(auth.uid(), p_role_codes) then
    raise exception 'Vous ne pouvez donner que des rôles actifs dont vous avez tous les droits.' using errcode = '42501';
  end if;
  select u.id into v_user from auth.users u where lower(u.email) = v_email and u.email_confirmed_at is not null;
  if exists (select 1 from public.user_roles where user_id = v_user) then
    raise exception 'Cette personne fait déjà partie de l''équipe : modifiez ses rôles.' using errcode = '22023';
  end if;
  insert into public.team_invitations (email, role_codes, invited_by) values (v_email, p_role_codes, auth.uid())
  on conflict (email) do update set role_codes = excluded.role_codes, invited_by = excluded.invited_by, created_at = now();
  insert into private.audit_logs (actor_id, action, entity, after)
  values (auth.uid(), 'invite', 'public.user_roles', jsonb_build_object('roles', p_role_codes));
  perform private.notify(v_user, 'team.invitation', '{}', '{}');
  perform private.team_invitation_email(v_email);
end;
$function$;

create or replace function public.cancel_team_invitation(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text;
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;
  delete from public.team_invitations where id = p_id returning email into v_email;
  if v_email is not null then
    update private.client_email_outbox set status = 'skipped', reason = 'Invitation annulée'
     where event = 'team.invitation' and status = 'pending' and test_to ->> 0 = v_email;
  end if;
end;
$$;

CREATE OR REPLACE FUNCTION public.admin_team_invitations()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_days interval := make_interval(days => greatest(private.setting_int('team.invitation_days', 7), 1));
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
            'id', i.id, 'email', i.email, 'roles', i.role_codes, 'created_at', i.created_at,
            'expires_at', i.created_at + v_days,
            'expired', not private.team_invitation_valid(i.created_at),
            'invited_by', private.person_name(i.invited_by),
            'message', private.team_invitation_message(i.email, i.role_codes, i.created_at + v_days),
            'email_status', (select o.status from private.client_email_outbox o
                       where o.event = 'team.invitation' and o.test_to ->> 0 = i.email and o.created_at >= i.created_at
                       order by o.created_at desc limit 1))
            order by i.created_at desc), '[]')
          from public.team_invitations i);
end;
$function$;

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
  v_app text := (select nullif(value #>> '{}', '') from public.app_settings where key = 'share.app_url');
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
    'sender', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender'),
    'reply_to', (select nullif(value #>> '{}', '') from public.app_settings where key = 'client_email.reply_to'),
    'logo', case when v_console is not null then v_console || '/email/logo.png' end,
    'receipt_logo', case when v_console is not null then v_console || '/email/logo-recu.png' end,
    'shop', private.ctx_shop() ->> 'nom',
    'items', v_items);
end;
$function$;
