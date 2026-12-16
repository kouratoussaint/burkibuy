-- Message au client au changement d'étape (maquettes v5 validées le 16/12/2026) et captures dans la fiche
-- commande.

-- 1. Notification : un message de l'équipe complète le texte de l'étape et remplace le texte de la push.
drop function if exists private.notify(uuid, text, jsonb, jsonb);
create function private.notify(p_user uuid, p_code text, p_vars jsonb, p_data jsonb, p_note text default null)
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
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_push text;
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
    and (c <> 'push' or coalesce(v_prefs.push, true))
    and (c <> 'push' or v_tpl.category::text <> 'orders' or coalesce(v_prefs.orders, true))
    and (c <> 'whatsapp' or coalesce(v_prefs.whatsapp, false));
end;
$$;
revoke all on function private.notify(uuid, text, jsonb, jsonb, text) from public, anon, authenticated;

-- 2. Changement d'étape : le message de l'équipe (commentaire de l'événement) part avec la notification.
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
  v_note text;
begin
  select * into v_order from public.orders where id = new.order_id;
  v_vars := jsonb_build_object('numero', v_order.number,
                               'total', replace(to_char(v_order.total_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA');
  v_data := jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id);
  -- Message de l'équipe seulement (pas celui du client, ni un texte automatique de l'application).
  v_note := case when new.actor_id is distinct from v_order.owner_id then new.comment end;

  if new.client_visible and new.from_status is distinct from new.to_status then
    -- Pas de doublon quand deux statuts internes partagent le même message (ex. contrôle → revue), sauf message.
    v_prev_template := case when new.from_status is null then null else private.order_template(new.from_status) end;
    if private.order_template(new.to_status) is distinct from v_prev_template or v_note is not null then
      perform private.notify(v_order.owner_id, private.order_template(new.to_status), v_vars, v_data, v_note);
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

-- 3. Messages rapides de la console (modifiables dans Paramètres).
insert into private.setting_specs (key, kind, is_public, label) values
  ('orders.quick_messages', 'string_list', false, 'Messages rapides au client (changement d''étape)')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values ('orders.quick_messages', '[
  "Votre article part en impression, il sera prêt demain matin.",
  "Couleur et taille vérifiées, tout est conforme.",
  "Petit retard du fournisseur, nous vous tenons informé.",
  "Le livreur vous appelle 30 minutes avant son passage.",
  "Votre commande vous attend à la boutique."
]'::jsonb, false)
on conflict (key) do nothing;

-- 4. Suivi : messages de l'équipe par étape (prénom de la personne, heure) ; dernier message dans la liste.
create or replace function private.step_messages(p_order public.orders)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'to_status', e.to_status, 'message', e.comment, 'at', e.created_at,
           'author', nullif(trim(p.first_name), '')) order by e.created_at), '[]')
  from public.order_events e left join public.profiles p on p.id = e.actor_id
  where e.order_id = p_order.id and e.client_visible and e.comment is not null
    and e.actor_id is distinct from p_order.owner_id and e.from_status is distinct from e.to_status
$$;
revoke all on function private.step_messages(public.orders) from public, anon, authenticated;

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
  v := private.get_order_core(p_order_id);
  select * into o from public.orders where id = p_order_id;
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
               from public.order_items i where i.order_id = o.id and i.product_id is not null),
    'step_messages', private.step_messages(o)
  );
end;
$$;
revoke all on function public.get_order(uuid) from public, anon;
grant execute on function public.get_order(uuid) to authenticated;

create or replace function public.my_orders(p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, o.created_at, o.is_sample_pricing,
           o.address ->> 'city' as city,
           (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
           private.order_paid(o.id) as paid_fcfa,
           exists (select 1 from public.payment_proofs pf where pf.order_id = o.id and pf.status = 'pending') as proof_pending,
           not exists (select 1 from public.order_items i where i.order_id = o.id
                       and not exists (select 1 from public.product_reviews r where r.order_item_id = i.id)) as reviewed,
           (select coalesce(jsonb_agg(t.path), '[]') from (
              select private.product_thumb(i.product_id) as path from public.order_items i
              where i.order_id = o.id order by i.position limit 3) t where t.path is not null) as thumbs,
           (select e.comment from public.order_events e
            where e.order_id = o.id and e.to_status = o.status and e.client_visible and e.comment is not null
              and e.actor_id is distinct from o.owner_id
            order by e.created_at desc limit 1) as last_message
    from public.orders o
    where o.owner_id = auth.uid()
    order by o.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 100)) x);
end;
$$;

-- 5. Fiche commande de l'équipe : captures de paiement de la commande (image, montant déclaré, état) et messages
--    rapides. Lecture des captures : payments.record (comme l'écran « Captures »).
create or replace function public.admin_get_order(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_order public.orders;
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_order from public.orders where id = p_order_id;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return public.get_order(p_order_id) || jsonb_build_object(
    'customer', (select jsonb_build_object('id', p.id, 'name', nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''),
                                           'whatsapp', p.whatsapp_e164, 'email', u.email)
                 from public.profiles p join auth.users u on u.id = p.id where p.id = v_order.owner_id),
    'notes', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'created_at', n.created_at,
                'author', nullif(trim(concat_ws(' ', a.first_name, a.last_name)), '')) order by n.created_at), '[]')
              from public.order_notes n left join public.profiles a on a.id = n.author_id
              where n.order_id = p_order_id),
    'transitions', private.available_transitions(v_order),
    'can_decide_changes', private.has_permission('orders.manage'),
    'delivery', case when v_order.fulfillment = 'delivery' then jsonb_build_object(
      'courier_id', v_order.courier_id,
      'courier_name', private.person_name(v_order.courier_id),
      'date', v_order.delivery_date,
      'can_assign', private.has_permission('orders.manage'),
      'couriers', (select coalesce(jsonb_agg(jsonb_build_object('id', c, 'name', private.person_name(c))
                                             order by private.person_name(c)), '[]')
                   from private.users_with_permission('deliveries.manage') c)) end,
    'proofs', case when private.has_permission('payments.record') then
      (select coalesce(jsonb_agg(jsonb_build_object(
                'id', pf.id, 'method', pf.method, 'amount_fcfa', pf.amount_fcfa, 'image_path', pf.image_path,
                'status', pf.status, 'reject_reason', pf.reject_reason, 'created_at', pf.created_at,
                'reviewed_at', pf.reviewed_at, 'reviewer', private.person_name(pf.reviewed_by))
              order by pf.created_at desc), '[]')
       from public.payment_proofs pf where pf.order_id = p_order_id) end,
    'can_review_proofs', private.has_permission('payments.record'),
    'quick_messages', (select value from public.app_settings where key = 'orders.quick_messages'),
    'updated_at', v_order.updated_at
  );
end;
$$;
revoke all on function public.admin_get_order(uuid) from public, anon;
grant execute on function public.admin_get_order(uuid) to authenticated;
