-- Correctifs du 17/12/2026 (17:13) : « les motifs partent en double, les mails aussi ».
-- Cause : les files d'envoi (notifications push, e-mails à l'administrateur, e-mails aux clients) gardaient une
-- ligne « en attente » pendant son envoi. Une action qui met plusieurs envois en file réveille plusieurs fois
-- l'expéditeur ; deux réveils simultanés prenaient alors la même ligne et l'envoyaient deux fois (la push porte le
-- message de la boutique « MM-… : motif »). Désormais une ligne prise est réservée 10 minutes (claimed_at) : un
-- autre réveil ne la reprend pas ; elle n'est reprise qu'après un échec signalé ou une réservation expirée.

alter table public.notification_outbox add column if not exists claimed_at timestamptz;
alter table private.admin_email_outbox add column if not exists claimed_at timestamptz;
alter table private.client_email_outbox add column if not exists claimed_at timestamptz;

create or replace function public.push_claim(p_limit integer default 100)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  with picked as (
    update public.notification_outbox o set attempts = o.attempts + 1, claimed_at = now()
    where o.id in (select id from public.notification_outbox
                   where channel = 'push' and status = 'pending' and attempts < 5
                     and (claimed_at is null or claimed_at < now() - interval '10 minutes')
                   order by created_at limit greatest(1, least(p_limit, 500))
                   for update skip locked)
    returning o.id, o.notification_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', p.id, 'title', n.title, 'body', n.push_body, 'data', n.data,
    'tokens', (select coalesce(jsonb_agg(t.token), '[]') from public.device_tokens t where t.user_id = n.user_id))), '[]')
  from picked p join public.notifications n on n.id = p.notification_id;
$$;

create or replace function public.admin_email_claim(p_limit integer default 50)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  with picked as (
    update private.admin_email_outbox o set attempts = o.attempts + 1, claimed_at = now()
    where o.id in (select id from private.admin_email_outbox where status = 'pending' and attempts < 5
                     and (claimed_at is null or claimed_at < now() - interval '10 minutes')
                   order by created_at limit greatest(1, least(p_limit, 200)) for update skip locked)
    returning o.id, o.event, o.subject, o.body, o.link, o.articles, o.footer, o.show_button
  )
  select jsonb_build_object(
    'sender', (select value #>> '{}' from public.app_settings where key = 'admin_email.sender'),
    'recipients', coalesce((select value from public.app_settings where key = 'admin_email.recipients'), '[]'),
    'logo', (select rtrim(value #>> '{}', '/') || '/email/logo.png' from public.app_settings where key = 'admin_email.console_url'),
    'shop', private.ctx_shop() ->> 'nom',
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'event', event, 'subject', subject, 'body', body,
                                                          'link', case when show_button then link end,
                                                          'articles', articles, 'footer', footer)) from picked), '[]'));
$$;

create or replace function public.client_email_claim(p_category text, p_limit integer default 50)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
$$;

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
       set claimed_at = null,
           status = case when r.status in ('sent', 'skipped') then r.status
                         when attempts >= 5 then 'failed' else 'pending' end,
           last_error = left(r.error, 500),
           sent_at = case when r.status = 'sent' then now() end
     where id = r.id and channel = 'push';
    delete from public.device_tokens
     where token in (select jsonb_array_elements_text(coalesce(r.dead_tokens, '[]')));
  end loop;
end;
$$;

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
       set claimed_at = null,
           status = case when r.status in ('sent', 'skipped') then r.status when attempts >= 5 then 'failed' else 'pending' end,
           last_error = left(r.error, 500),
           sent_at = case when r.status = 'sent' then now() end
     where id = r.id;
  end loop;
end;
$$;

create or replace function public.client_email_done(p_results jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  for r in select * from jsonb_to_recordset(p_results) as x(id bigint, status text, error text) loop
    update private.client_email_outbox
       set claimed_at = null,
           status = case when r.status in ('sent', 'skipped') then r.status when attempts >= 5 then 'failed' else 'pending' end,
           reason = left(r.error, 500),
           sent_at = case when r.status = 'sent' then now() end
     where id = r.id;
  end loop;
end;
$$;


-- -----------------------------------------------------------------------------
-- Tableau de bord : commandes pas encore encaissées (demande du 17/12/2026, 17:13)
-- Même définition que « reste à encaisser » : commandes non annulées dont le payé est inférieur au total.
-- Les commandes déjà remises (livrées, retirées) d'abord, puis les plus anciennes.
-- -----------------------------------------------------------------------------
create or replace function public.admin_unpaid_orders(p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.has_permission('stats.finance') or private.has_permission('payments.record')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (
    with u as (
      select o.id, o.number, o.owner_id, o.status, o.created_at, o.total_fcfa, o.fulfillment,
             private.order_paid(o.id) as paid,
             o.status in ('delivered', 'collected', 'closed') as handed_over
      from public.orders o
      where o.status <> 'cancelled'
    ), d as (
      select *, total_fcfa - paid as balance from u where paid < total_fcfa
    )
    select jsonb_build_object(
      'count', (select count(*) from d),
      'total_fcfa', (select coalesce(sum(balance), 0) from d),
      'handed_over_count', (select count(*) from d where handed_over),
      'handed_over_fcfa', (select coalesce(sum(balance), 0) from d where handed_over),
      'items', coalesce((select jsonb_agg(jsonb_build_object(
          'id', x.id, 'number', x.number,
          'customer', coalesce(nullif(private.person_name(x.owner_id), ''), 'Client sans nom'),
          'status', x.status, 'created_at', x.created_at, 'fulfillment', x.fulfillment,
          'total_fcfa', x.total_fcfa, 'paid_fcfa', x.paid, 'balance_fcfa', x.balance, 'handed_over', x.handed_over)
          order by x.handed_over desc, x.created_at)
        from (select * from d order by handed_over desc, created_at
              limit least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]')
    )
  );
end;
$$;
revoke all on function public.admin_unpaid_orders(integer) from public, anon;
grant execute on function public.admin_unpaid_orders(integer) to authenticated;
