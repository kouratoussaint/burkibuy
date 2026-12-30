-- Rappel « J'ai bien reçu » (B92, signalé le 30/12/2026) : la confirmation n'était notée que sur l'écran ouvert ; les boutons
-- revenaient à l'actualisation. La notification devient « Réception confirmée » dès que la commande est confirmée, d'où que
-- vienne la confirmation (notification, suivi de commande, site). Sans nouvel APK : l'application affiche les boutons d'après
-- le modèle « order.receipt_reminder ».
insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('order.receipt_confirmed', 'orders', 'client', 'Réception confirmée',
   'Vous avez confirmé avoir bien reçu la commande {{numero}}. Merci !',
   'Réception de la commande {{numero}} confirmée.', 'Client : remplace le rappel « J''ai bien reçu » une fois la réception confirmée (B92)')
on conflict (code) do nothing;

create or replace function private.settle_receipt_reminders(p_order_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.orders;
  t public.notification_templates;
  v_vars jsonb;
  v_n integer;
begin
  select * into o from public.orders where id = p_order_id and received_confirmed_at is not null;
  select * into t from public.notification_templates where code = 'order.receipt_confirmed';
  if o.id is null or t.code is null then
    return 0;
  end if;
  v_vars := jsonb_build_object('numero', o.number);
  update public.notifications n
     set template_code = t.code, title = private.render_template(t.title_tpl, v_vars), body = private.render_template(t.body_tpl, v_vars),
         push_body = private.render_template(t.push_body_tpl, v_vars), read_at = coalesce(n.read_at, now())
   where n.user_id = o.owner_id and n.template_code = 'order.receipt_reminder' and n.data ->> 'order_id' = o.id::text;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;
revoke all on function private.settle_receipt_reminders(uuid) from public, anon, authenticated;

create or replace function private.orders_receipt_confirmed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.settle_receipt_reminders(new.id);
  return null;
end;
$$;
revoke all on function private.orders_receipt_confirmed() from public, anon, authenticated;

create trigger orders_receipt_confirmed after update of received_confirmed_at on public.orders
  for each row when (old.received_confirmed_at is null and new.received_confirmed_at is not null)
  execute function private.orders_receipt_confirmed();

-- Rattrapage : rappels des commandes déjà confirmées.
do $$
declare
  v_fixed integer;
  v_left text;
begin
  select coalesce(sum(private.settle_receipt_reminders(o.id)), 0) into v_fixed from public.orders o where o.received_confirmed_at is not null;
  select string_agg(distinct o.number, ', ') into v_left
  from public.notifications n join public.orders o on o.id::text = n.data ->> 'order_id' where n.template_code = 'order.receipt_reminder';
  raise notice 'B92 : % rappel(s) corrigé(s) ; commandes encore à confirmer : %', v_fixed, coalesce(v_left, 'aucune');
end;
$$;
