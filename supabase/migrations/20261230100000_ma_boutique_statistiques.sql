-- =============================================================================
-- Ma boutique : statistiques, argent sans la livraison (demande du 30/12/2026 à 00:24, maquettes V2, réponses de 00:5x ; B87).
--  * La livraison se paie en espèces au livreur, à la réception : à l'avance, le client ne paie que les articles.
--    orders.delivery_apart ; private.order_due = ce qui est dû à la boutique ou à BurkiBuy (total sans la livraison).
--  * L'argent du vendeur, ses ventes, la commission et les ventes des statistiques ne comptent plus la livraison ;
--    soldes des commandes terminées corrigés par une ligne visible.
--  * my_shop_stats : statistiques du vendeur.
-- =============================================================================
alter table public.orders add column delivery_apart boolean not null default true;
comment on column public.orders.delivery_apart is 'Livraison payée en espèces au livreur, hors du montant dû (B87). Faux : ancienne commande déjà payée livraison comprise.';
-- Déjà payées livraison comprise, ou capture du total en vérification : elles gardent leur total comme montant dû.
update public.orders o set delivery_apart = false where o.delivery_fee_fcfa > 0
  and (private.order_paid(o.id) > o.total_fcfa - o.delivery_fee_fcfa
       or exists (select 1 from public.payment_proofs p join public.orders g on g.id = p.order_id where g.group_id = o.group_id and p.status = 'pending'));

create or replace function private.order_due(p_order_id uuid)
returns integer language sql stable security definer set search_path = '' as $$
  select greatest(total_fcfa - case when delivery_apart then delivery_fee_fcfa else 0 end, 0) from public.orders where id = p_order_id;
$$;
revoke all on function private.order_due(uuid) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION private.admin_create_order_ec(p_customer jsonb, p_items jsonb, p_fulfillment fulfillment_mode, p_address jsonb DEFAULT NULL::jsonb, p_delivery_fee integer DEFAULT NULL::integer, p_note text DEFAULT NULL::text, p_channel text DEFAULT 'whatsapp'::text, p_confirm boolean DEFAULT false, p_payment jsonb DEFAULT NULL::jsonb, p_loyalty jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_result jsonb;
  v_applied jsonb;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  v_result := private.admin_create_order_fi2(p_customer, p_items, p_fulfillment, p_address, p_delivery_fee, p_note,
                                             p_channel, p_confirm, p_payment);
  if p_loyalty is null or jsonb_typeof(p_loyalty) <> 'object' then
    return v_result;
  end if;
  v_applied := private.loyalty_apply((v_result ->> 'id')::uuid, p_loyalty, auth.uid());
  if private.order_paid((v_result ->> 'id')::uuid) > private.order_due((v_result ->> 'id')::uuid) then
    raise exception 'Le montant déjà payé dépasse le total après les points (% FCFA).', v_applied ->> 'total_fcfa'
      using errcode = '22023';
  end if;
  return v_result || jsonb_build_object('total_fcfa', (v_applied ->> 'total_fcfa')::integer,
                                        'loyalty_points_used', (v_applied ->> 'points')::integer);
end;
$function$;

CREATE OR REPLACE FUNCTION private.admin_get_customer_p2a(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_profile public.profiles;
  v_user auth.users;
  v_staff boolean;
begin
  if not private.has_permission('customers.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into v_profile from public.profiles where id = p_user_id;
  if not found then
    raise exception 'Client introuvable.' using errcode = 'P0002';
  end if;
  select * into v_user from auth.users where id = p_user_id;
  v_staff := exists (select 1 from public.user_roles where user_id = p_user_id);

  return jsonb_build_object(
    'id', v_profile.id,
    'first_name', v_profile.first_name,
    'last_name', v_profile.last_name,
    'name', nullif(trim(concat_ws(' ', v_profile.last_name, v_profile.first_name)), ''),
    'email', v_user.email::text,
    'whatsapp', v_profile.whatsapp_e164,
    'status', v_profile.status,
    'created_at', v_profile.created_at,
    'last_seen_at', v_user.last_sign_in_at,
    'is_guest', coalesce(v_user.is_anonymous, false),
    'profile_completed', v_profile.profile_completed_at is not null,
    'is_staff', v_staff,
    'stats', private.customer_stats(p_user_id),
    'insights', private.customer_insights(p_user_id),
    'reviews_count', (select count(*) from public.product_reviews where user_id = p_user_id),
    'reviews', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                  select rv.rating, rv.comment, rv.created_at, rv.status, p.name as product_name
                  from public.product_reviews rv join public.products p on p.id = rv.product_id
                  where rv.user_id = p_user_id order by rv.created_at desc limit 5) r),
    'addresses', (select coalesce(jsonb_agg(jsonb_build_object(
                    'id', a.id, 'label', a.label, 'city', a.city, 'district', a.district, 'sector', a.sector,
                    'landmark', a.landmark, 'phone', a.phone, 'is_default', a.is_default)
                    order by a.is_default desc, a.created_at), '[]')
                  from public.addresses a where a.user_id = p_user_id),
    'orders', (select coalesce(jsonb_agg(jsonb_build_object(
                 'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
                 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'created_at', o.created_at,
                 'paid_fcfa', private.order_paid(o.id),
                 'articles', (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id),
                 'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                              select private.product_thumb(i.product_id) as path from public.order_items i
                              where i.order_id = o.id order by i.position limit 3) t where t.path is not null))
                 order by o.created_at desc), '[]')
               from public.orders o where o.owner_id = p_user_id),
    'can_manage', private.has_permission('customers.manage') and p_user_id <> auth.uid()
                  and (not v_staff or private.has_permission('users.manage'))
  );
end;
$function$;

CREATE OR REPLACE FUNCTION private.courier_deliveries_core(p_all boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_all boolean := coalesce(p_all, false) and private.has_permission('orders.manage');
begin
  if not private.has_permission('deliveries.manage') and not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.sort_date, x.number), '[]') from (
    select o.id, o.number, o.status, o.address, o.contact_phone, o.total_fcfa, o.delivery_fee_fcfa, o.delivery_apart, private.order_due(o.id) as due_fcfa, o.delivery_date, o.courier_id,
           coalesce(o.delivery_date, '9999-12-31'::date) as sort_date,
           greatest(private.order_due(o.id) - private.order_paid(o.id), 0) as balance_fcfa,
           private.person_name(o.courier_id) as courier_name,
           nullif(trim(concat_ws(' ', p.last_name, p.first_name)), '') as customer_name,
           (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
           private.available_transitions(o) as transitions
    from public.orders o
    left join public.profiles p on p.id = o.owner_id
    where o.fulfillment = 'delivery' and o.handed_by = 'platform'
      and (v_all or o.courier_id = auth.uid())
      and (o.status in ('approved', 'production_preparation', 'ready', 'out_for_delivery', 'delivery_failed', 'returned')
           or (o.status = 'delivered' and o.updated_at >= current_date))
  ) x);
end;
$function$;

CREATE OR REPLACE FUNCTION private.ctx_order_me2(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'client', coalesce(private.ctx_client(o.owner_id), '{}') || jsonb_strip_nulls(jsonb_build_object('whatsapp', o.contact_phone)),
    'commande', jsonb_build_object(
      'numero', o.number,
      'date', to_char(o.created_at at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY HH24:MI'),
      'etape', private.order_status_label(o.status),
      'canal', case o.channel when 'app' then 'application' when 'whatsapp' then 'WhatsApp' when 'phone' then 'téléphone' else 'en boutique' end,
      'mode', case when o.fulfillment = 'delivery' then 'Livraison' else 'Retrait à la boutique' end,
      'adresse', case when o.fulfillment = 'delivery'
                      then concat_ws(', ', o.address ->> 'city', o.address ->> 'district', o.address ->> 'landmark') end,
      'nb_articles', (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id)::text,
      'sous_total', private.fcfa_text(o.items_total_fcfa),
      'livraison', private.fcfa_text(o.delivery_fee_fcfa),
      'remise', case when o.discount_fcfa > 0 then private.fcfa_text(o.discount_fcfa) end,
      'code_promo', o.promo_code,
      'total', private.fcfa_text(o.total_fcfa),
      'paye', private.fcfa_text((select coalesce(sum(amount_fcfa), 0) from public.payments where order_id = o.id and voided_at is null)::integer),
      'reste_a_payer', private.fcfa_text(greatest(0, private.order_due(o.id) - (select coalesce(sum(amount_fcfa), 0) from public.payments
                                                                    where order_id = o.id and voided_at is null))::integer),
      'note', o.note,
      'lien', (select rtrim(value #>> '{}', '/') || '/commandes/' || o.id from public.app_settings where key = 'admin_email.console_url'),
      'articles', '[[articles]]'),
    'boutique', private.ctx_shop(),
    'articles', (select coalesce(jsonb_agg(jsonb_build_object(
                   'article', i.product_name,
                   'variante', (select string_agg(concat_ws(' · ', l.color_name, l.size), ', ') from public.order_item_lines l where l.order_item_id = i.id),
                   'quantite', i.quantity, 'prix', private.fcfa_text(i.total_fcfa)) order by i.position), '[]')
                 from public.order_items i where i.order_id = o.id))
  from public.orders o where o.id = p_order_id;
$function$;

CREATE OR REPLACE FUNCTION private.customer_insights(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with o as (select * from public.orders where owner_id = p_user_id and status <> 'cancelled')
  select jsonb_build_object(
    'avg_basket_fcfa', (select round(avg(total_fcfa - delivery_fee_fcfa))::integer from o),
    'preferred_payment', (select p.method::text from public.payments p join o on o.id = p.order_id
                          where p.voided_at is null group by p.method order by count(*) desc, max(p.received_at) desc limit 1),
    'sizes', (select coalesce(jsonb_agg(s order by n desc, s), '[]') from (
                select l.size as s, sum(l.quantity) as n from public.order_item_lines l
                join public.order_items i on i.id = l.order_item_id join o on o.id = i.order_id
                where l.size is not null group by l.size order by n desc limit 4) x),
    'top_category', (select c.name from public.order_items i join o on o.id = i.order_id
                     join public.products p on p.id = i.product_id join public.categories c on c.id = p.category_id
                     group by c.name order by sum(i.quantity) desc limit 1),
    'loyal', (select count(*) >= private.setting_int('customers.loyal_min_orders', 2) from o)
  );
$function$;

CREATE OR REPLACE FUNCTION private.customer_stats(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with o as (
    select o.id, o.status, o.total_fcfa - o.delivery_fee_fcfa as goods, private.order_due(o.id) as due, o.created_at,
           coalesce((select sum(p.amount_fcfa) from public.payments p
                     where p.order_id = o.id and p.voided_at is null), 0)::integer as paid
    from public.orders o where o.owner_id = p_user_id
  )
  select jsonb_build_object(
    'orders_count', count(*),
    'cancelled_count', count(*) filter (where status = 'cancelled'),
    'ordered_fcfa', coalesce(sum(goods) filter (where status <> 'cancelled'), 0),
    'paid_fcfa', coalesce(sum(paid), 0),
    'balance_fcfa', coalesce(sum(greatest(due - paid, 0)) filter (where status <> 'cancelled'), 0),
    'last_order_at', max(created_at))
  from o;
$function$;

CREATE OR REPLACE FUNCTION private.get_order_core(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_staff boolean := private.has_permission('orders.read');
begin
  select * into v_order from public.orders where id = p_order_id;
  if not found or (v_order.owner_id is distinct from v_uid and not v_staff) then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'id', v_order.id, 'number', v_order.number, 'status', v_order.status, 'fulfillment', v_order.fulfillment,
    'address', v_order.address, 'contact_phone', v_order.contact_phone, 'note', v_order.note,
    'items_total_fcfa', v_order.items_total_fcfa, 'delivery_fee_fcfa', v_order.delivery_fee_fcfa,
    'total_fcfa', v_order.total_fcfa, 'due_fcfa', private.order_due(v_order.id), 'delivery_apart', v_order.delivery_apart, 'is_sample_pricing', v_order.is_sample_pricing,
    'created_at', v_order.created_at,
    'delivery_date', v_order.delivery_date,
    'paid_fcfa', private.order_paid(v_order.id),
    'balance_fcfa', greatest(private.order_due(v_order.id) - private.order_paid(v_order.id), 0),
    'payments', (select coalesce(jsonb_agg(jsonb_build_object(
                   'id', p.id, 'receipt_number', p.receipt_number, 'amount_fcfa', p.amount_fcfa, 'method', p.method,
                   'reference', p.reference, 'received_at', p.received_at, 'voided', p.voided_at is not null,
                   'void_reason', p.void_reason, 'received_by', private.person_name(p.received_by))
                 order by p.received_at), '[]')
                 from public.payments p where p.order_id = v_order.id),
    'pickup_place', (select value from public.app_settings where key = 'orders.pickup_place'),
    'can_cancel', v_order.owner_id = v_uid
                  and private.order_status_allowed('orders.client_cancel_statuses', v_order.status),
    'can_request_change', v_order.owner_id = v_uid
                  and private.order_status_allowed('orders.change_request_statuses', v_order.status)
                  and not exists (select 1 from public.change_requests r
                                  where r.order_id = v_order.id and r.status = 'pending'),
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', i.id, 'position', i.position, 'product_name', i.product_name, 'title', i.title,
        'quantity', i.quantity, 'total_fcfa', i.total_fcfa, 'techniques', i.techniques,
        'creation_version_id', i.creation_version_id, 'template_version_id', i.template_version_id,
        'version_no', cv.version_no,
        -- Dernière version enregistrée de la création, si elle diffère (proposable en modification).
        'newer_version_no', case when c.current_version_id is distinct from i.creation_version_id
                                 and c.owner_id = v_uid then nv.version_no end,
        'lines', (select coalesce(jsonb_agg(jsonb_build_object('size', l.size, 'color_name', l.color_name,
                    'quantity', l.quantity) order by l.size), '[]')
                  from public.order_item_lines l where l.order_item_id = i.id),
        'product_id', i.product_id,
        -- Avis du client sur cette ligne (lot 7.3) et possibilité d'en donner un.
        'review', (select jsonb_build_object('id', r.id, 'rating', r.rating, 'comment', r.comment,
                                             'status', r.status, 'hidden_reason', r.hidden_reason)
                   from public.product_reviews r where r.order_item_id = i.id),
        'can_review', v_order.owner_id = v_uid and v_order.status in ('delivered', 'collected', 'closed')
      ) order by i.position), '[]')
      from public.order_items i
      left join public.creation_versions cv on cv.id = i.creation_version_id
      left join public.creations c on c.id = cv.creation_id
      left join public.creation_versions nv on nv.id = c.current_version_id
      where i.order_id = v_order.id),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('to_status', e.to_status, 'comment', e.comment,
        'created_at', e.created_at) order by e.id), '[]')
      from public.order_events e where e.order_id = v_order.id and (e.client_visible or v_staff)),
    'change_requests', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'message', r.message,
        'status', r.status, 'order_item_id', r.order_item_id, 'price_delta_fcfa', r.price_delta_fcfa,
        'proposed_version_no', pv.version_no, 'decision_note', r.decision_note, 'created_at', r.created_at)
        order by r.created_at desc), '[]')
      from public.change_requests r left join public.creation_versions pv on pv.id = r.proposed_creation_version_id
      where r.order_id = v_order.id)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION private.get_receipt_c3(p_payment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_pay public.payments;
  v_order public.orders;
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  select * into v_pay from public.payments where id = p_payment_id;
  if not found then
    raise exception 'Reçu introuvable.' using errcode = 'P0002';
  end if;
  select * into v_order from public.orders where id = v_pay.order_id;
  if v_order.owner_id is distinct from auth.uid()
     and not (private.has_permission('orders.read') or private.has_permission('payments.record')
              or private.has_permission('payments.void')) then
    raise exception 'Reçu introuvable.' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'shop', private.shop_identity(),
    'receipt_number', v_pay.receipt_number,
    'received_at', v_pay.received_at,
    'amount_fcfa', v_pay.amount_fcfa,
    'method', v_pay.method,
    'reference', v_pay.reference,
    'voided', v_pay.voided_at is not null,
    'void_reason', v_pay.void_reason,
    'received_by', (select private.person_name(v_pay.received_by)),
    'order', jsonb_build_object(
      'number', v_order.number,
      'created_at', v_order.created_at,
      'fulfillment', v_order.fulfillment,
      'items_total_fcfa', v_order.items_total_fcfa,
      'delivery_fee_fcfa', v_order.delivery_fee_fcfa,
      'total_fcfa', v_order.total_fcfa, 'due_fcfa', private.order_due(v_order.id), 'delivery_apart', v_order.delivery_apart,
      'customer', coalesce(private.person_name(v_order.owner_id), 'Client'),
      'phone', v_order.contact_phone,
      'items', (select coalesce(jsonb_agg(jsonb_build_object('title', i.title, 'quantity', i.quantity,
                                                             'total_fcfa', i.total_fcfa) order by i.position), '[]')
                from public.order_items i where i.order_id = v_order.id)),
    -- Payé et reste à la date du reçu (encaissements non annulés reçus jusqu'à lui) et aujourd'hui.
    'paid_at_receipt_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                             where p.order_id = v_order.id and p.voided_at is null and p.received_at <= v_pay.received_at),
    'paid_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                  where p.order_id = v_order.id and p.voided_at is null)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION private.loyalty_try_credit(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  o public.orders;
  v_cfg jsonb := private.loyalty_cfg();
  v_calc jsonb;
  v_points integer;
  v_months integer := coalesce((v_cfg ->> 'expiry_months')::integer, 0);
begin
  select * into o from public.orders where id = p_order_id;
  if not found or o.status not in ('delivered', 'collected', 'closed') or not private.loyalty_order_counts(o)
     or private.order_paid(o.id) < private.order_due(o.id)
     or exists (select 1 from public.loyalty_ledger where order_id = o.id and kind = 'earned') then
    return;
  end if;
  perform pg_advisory_xact_lock(hashtext('loyalty:' || o.owner_id));
  v_calc := private.loyalty_points_for(o.items_total_fcfa - o.discount_fcfa,
    (select count(*)::integer from public.loyalty_ledger where user_id = o.owner_id and kind = 'earned') + 1, v_cfg);
  v_points := (v_calc ->> 'total')::integer;
  if v_points <= 0 then
    return;
  end if;
  insert into public.loyalty_ledger (user_id, kind, points, order_id, label, expires_at, detail)
  values (o.owner_id, 'earned', v_points, o.id, 'Commande ' || o.number || ' terminée',
          case when v_months > 0 then now() + make_interval(months => v_months) end, v_calc)
  on conflict do nothing;
  if found then
    perform private.notify(o.owner_id, 'loyalty.earned',
      jsonb_build_object('numero', o.number, 'points', v_points, 'solde', private.loyalty_balance(o.owner_id)),
      jsonb_build_object('route', '/profil/points'));
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION private.on_order_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
  v_vars jsonb;
  v_goods jsonb;
  v_data jsonb;
  v_team uuid;
  v_prev_template text;
  v_note text;
  v_shop public.shops;
  v_paid integer;
begin
  select * into v_order from public.orders where id = new.order_id;
  v_vars := jsonb_build_object('numero', v_order.number,
                               'total', replace(to_char(v_order.total_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA');
  v_goods := jsonb_build_object('total', replace(to_char(v_order.total_fcfa - v_order.delivery_fee_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA');
  v_data := jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id);
  select * into v_shop from public.shops where id = v_order.shop_id;
  -- Message de l'équipe seulement (pas celui du client, ni un texte automatique de l'application).
  v_note := case when new.actor_id is distinct from v_order.owner_id then new.comment end;

  -- Une commande chez plusieurs vendeurs : une seule confirmation de réception, avec le numéro commun.
  if new.from_status is null and v_order.parts > 1 then
    if v_order.part = 1 then
      perform private.notify(v_order.owner_id, private.order_template(new.to_status),
        v_vars || jsonb_build_object('numero', v_order.group_number), v_data, v_note);
    end if;
  elsif new.client_visible and new.from_status is distinct from new.to_status then
    -- Pas de doublon quand deux statuts internes partagent le même message (ex. contrôle → revue), sauf message.
    v_prev_template := case when new.from_status is null then null else private.order_template(new.from_status) end;
    if private.order_template(new.to_status) is distinct from v_prev_template or v_note is not null then
      perform private.notify(v_order.owner_id, private.order_template(new.to_status), v_vars, v_data, v_note);
    end if;
  end if;

  -- Le vendeur est prévenu de ses commandes ; l'équipe l'est pour celles de BurkiBuy, puis en cas de retard.
  if not private.is_platform_shop(v_order.shop_id) then
    if v_shop.owner_id is not null and v_shop.owner_id is distinct from new.actor_id then
      if new.to_status = 'received' and new.from_status is null and v_order.released_at is not null then
        perform private.notify(v_shop.owner_id, 'shop.order_received', v_vars || v_goods || jsonb_build_object('boutique', v_shop.name),
          jsonb_build_object('route', '/ma-boutique/commandes/' || v_order.id, 'order_id', v_order.id));
      elsif new.to_status = 'cancelled' and new.from_status is distinct from 'cancelled' and v_order.released_at is not null then
        perform private.notify(v_shop.owner_id, 'shop.order_cancelled', v_vars || v_goods,
          jsonb_build_object('route', '/ma-boutique/commandes/' || v_order.id, 'order_id', v_order.id));
      end if;
    end if;
  end if;
  if new.to_status = 'cancelled' and new.from_status is distinct from 'cancelled' then
    v_paid := private.order_paid(v_order.id);
    if v_paid > 0 then
      for v_team in select private.users_with_permission('payments.void') loop
        perform private.notify(v_team, 'team.order.refund', v_vars || jsonb_build_object('montant',
          replace(to_char(v_paid, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
          jsonb_build_object('route', '/admin/commandes/' || v_order.id, 'order_id', v_order.id));
      end loop;
    end if;
  end if;

  for v_team in select private.users_with_permission('orders.manage') loop
    continue when v_team = new.actor_id;
    if new.to_status = 'received' and new.from_status is null and private.is_platform_shop(v_order.shop_id) then
      perform private.notify(v_team, 'team.order.received', v_vars, v_data);
    elsif new.to_status = 'cancelled' and new.actor_id = v_order.owner_id then
      perform private.notify(v_team, 'team.order.cancelled', v_vars, v_data);
    elsif new.from_status = new.to_status and new.comment = 'Demande de modification envoyée' then
      perform private.notify(v_team, 'team.change_request', v_vars, v_data);
    end if;
  end loop;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION private.order_close_if_paid(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if v_order.status in ('delivered', 'collected') and private.order_paid(p_order_id) >= private.order_due(v_order.id) then
    update public.orders set status = 'closed' where id = p_order_id;
    insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
    values (p_order_id, v_order.status, 'closed', null, 'Commande remise et payée : terminée', true);
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION private.order_group_balance(p_group_id uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ select coalesce(sum(greatest(private.order_due(o.id) - private.order_paid(o.id), 0)), 0)::integer
      from public.orders o where o.group_id = p_group_id and o.status <> 'cancelled' $function$;

CREATE OR REPLACE FUNCTION private.order_group_result(p_group_id uuid, p_replayed boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'id', (array_agg(o.id order by o.part))[1], 'number', coalesce(max(o.group_number), max(o.number)),
    'status', (array_agg(o.status order by o.part))[1], 'total_fcfa', sum(o.total_fcfa), 'due_fcfa', sum(private.order_due(o.id)), 'delivery_fcfa', sum(case when o.delivery_apart then o.delivery_fee_fcfa else 0 end), 'replayed', p_replayed,
    'discount_fcfa', sum(o.discount_fcfa), 'parts', count(*),
    'orders', jsonb_agg(jsonb_build_object('id', o.id, 'number', o.number, 'total_fcfa', private.order_due(o.id), 'pay_first', o.pay_first,
                                             'shop', (select s.name from public.shops s where s.id = o.shop_id)) order by o.part))
  from public.orders o where o.group_id = p_group_id;
$function$;

CREATE OR REPLACE FUNCTION private.order_peek_json(p_order uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
    'created_at', o.created_at, 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'city', o.address ->> 'city',
    'paid_fcfa', private.order_paid(o.id),
    'pay_method', (select pa.method::text from public.payments pa where pa.order_id = o.id and pa.voided_at is null
                   order by pa.received_at desc limit 1),
    'articles', (select coalesce(sum(q.quantity), 0) from public.order_items q where q.order_id = o.id),
    'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                 select private.product_thumb(q.product_id) as path from public.order_items q
                 where q.order_id = o.id order by q.position limit 3) t where t.path is not null),
    'customer_id', o.owner_id,
    'can_open', private.has_permission('orders.read'))
  from public.orders o where o.id = p_order;
$function$;

CREATE OR REPLACE FUNCTION private.part_proof_pending(o orders)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case when exists (select 1 from public.payment_proofs p where p.order_id = o.id and p.status = 'pending' and not p.group_wide)
              then least((select sum(p.amount_fcfa) from public.payment_proofs p where p.order_id = o.id and p.status = 'pending' and not p.group_wide)::integer,
                         greatest(private.order_due(o.id) - private.order_paid(o.id), 0))
              when exists (select 1 from public.payment_proofs p join public.orders g on g.id = p.order_id
                           where g.group_id = o.group_id and p.status = 'pending' and p.group_wide
                             and (p.part_ids is null or o.id = any (p.part_ids)))
              then greatest(private.order_due(o.id) - private.order_paid(o.id), 0) end;
$function$;

CREATE OR REPLACE FUNCTION private.profit_period(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with done as (
    select o.id, o.total_fcfa, o.items_total_fcfa, o.discount_fcfa, o.delivery_fee_fcfa
    from public.orders o
    where o.status in ('delivered', 'collected', 'closed')
      -- Lot C4 : seuls les articles de la boutique BurkiBuy donnent une marge ; les vendeurs, une commission.
      and private.is_platform_shop(o.shop_id)
      and private.order_paid(o.id) >= private.order_due(o.id)
      and (coalesce((select min(e.created_at) from public.order_events e
                     where e.order_id = o.id and e.to_status in ('delivered', 'collected')), o.updated_at)
           at time zone 'Africa/Ouagadougou')::date between p_from and p_to
  ), items as (
    select i.id, i.product_id, d.id as order_id, i.quantity,
           -- part de la remise de la commande répartie au prorata des articles
           case when d.items_total_fcfa > 0
                then i.total_fcfa - round(i.total_fcfa::numeric * d.discount_fcfa / d.items_total_fcfa)::integer
                else i.total_fcfa end as net,
           (select sum(c.quantity * c.unit_cost_fcfa) from public.order_item_costs c where c.order_item_id = i.id) as cost,
           (exists (select 1 from public.order_item_costs c where c.order_item_id = i.id and c.unit_cost_fcfa is null)
            or not exists (select 1 from public.order_item_costs c where c.order_item_id = i.id)) as unknown
    from public.order_items i join done d on d.id = i.order_id
  ), ex as (
    select x.amount_fcfa, c.name from public.expenses x join public.expense_categories c on c.id = x.category_id
    where x.cancelled_at is null and x.spent_on between p_from and p_to
  ), com as (
    -- Commission inscrite au grand livre des boutiques sur la période (retours déduits).
    select coalesce(sum(l.commission_fcfa), 0)::bigint as commission, coalesce(sum(l.sales_fcfa), 0)::bigint as seller_sales
    from public.shop_ledger l
    where l.kind in ('order', 'return') and not private.is_platform_shop(l.shop_id)
      and (l.created_at at time zone 'Africa/Ouagadougou')::date between p_from and p_to
  ), k as (
    select coalesce((select sum(total_fcfa) from done), 0)::bigint as sales,
           (select commission from com) as commission, (select seller_sales from com) as seller_sales,
           coalesce((select sum(delivery_fee_fcfa) from done), 0)::bigint as fees,
           coalesce((select sum(net) from items), 0)::bigint as items_sales,
           coalesce((select sum(net) from items where not unknown), 0)::bigint as known_sales,
           coalesce((select sum(net) from items where unknown), 0)::bigint as unknown_sales,
           coalesce((select sum(quantity) from items where unknown), 0)::bigint as unknown_pieces,
           coalesce((select sum(quantity) from items), 0)::bigint as pieces,
           coalesce((select sum(cost) from items where not unknown), 0)::bigint as cost,
           coalesce((select sum(amount_fcfa) from ex), 0)::bigint as expenses,
           (select count(*) from ex) as expenses_count,
           (select count(*) from done) as orders
  )
  select jsonb_build_object(
    'sales_fcfa', k.sales, 'orders', k.orders, 'delivery_fees_fcfa', k.fees, 'items_sales_fcfa', k.items_sales,
    'known_sales_fcfa', k.known_sales, 'unknown_sales_fcfa', k.unknown_sales, 'unknown_pieces', k.unknown_pieces,
    'pieces', k.pieces, 'cost_fcfa', k.cost, 'gross_margin_fcfa', k.known_sales - k.cost,
    'margin_pct', case when k.known_sales > 0 then round((k.known_sales - k.cost) * 1000.0 / k.known_sales) / 10 end,
    'expenses_fcfa', k.expenses, 'expenses_count', k.expenses_count,
    -- Gain de BurkiBuy : commission + marge de la boutique BurkiBuy − dépenses (frais de livraison non comptés).
    'commission_fcfa', k.commission, 'seller_sales_fcfa', k.seller_sales,
    'profit_fcfa', k.commission + k.known_sales - k.cost - k.expenses,
    'by_category', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'sales_fcfa', g.sales, 'margin_fcfa', g.margin,
                                                                 'margin_pct', case when g.sales > 0 then round(g.margin * 1000.0 / g.sales) / 10 end)
                                              order by g.margin desc)
                             from (select coalesce(c.name, 'Sans catégorie') as name, sum(i.net) as sales, sum(i.net - i.cost) as margin
                                   from items i join public.products p on p.id = i.product_id
                                   left join public.categories c on c.id = p.category_id
                                   where not i.unknown group by 1) g), '[]'),
    'products', coalesce((select jsonb_agg(jsonb_build_object('id', g.product_id, 'name', g.name, 'thumb', private.product_thumb(g.product_id),
                                                              'pieces', g.pieces, 'sales_fcfa', g.sales,
                                                              'margin_fcfa', case when not g.unknown then g.margin end,
                                                              'margin_pct', case when not g.unknown and g.sales > 0 then round(g.margin * 1000.0 / g.sales) / 10 end,
                                                              'unknown', g.unknown)
                                           order by g.unknown, g.margin desc nulls last)
                          from (select i.product_id, p.name, sum(i.quantity) as pieces, sum(i.net) as sales,
                                       sum(i.net - coalesce(i.cost, 0)) as margin, bool_or(i.unknown) as unknown
                                from items i join public.products p on p.id = i.product_id
                                group by i.product_id, p.name) g), '[]'),
    'unknown_products', coalesce((select jsonb_agg(distinct jsonb_build_object('id', p.id, 'name', p.name))
                                  from items i join public.products p on p.id = i.product_id where i.unknown), '[]'),
    'expenses_by_category', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'amount_fcfa', g.amount) order by g.amount desc)
                                      from (select name, sum(amount_fcfa) as amount from ex group by name) g), '[]')
  )
  from k;
$function$;

CREATE OR REPLACE FUNCTION private.release_paid_part()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  o public.orders;
  v_shop public.shops;
begin
  select * into o from public.orders where id = new.order_id for update;
  if not found or o.released_at is not null or o.status = 'cancelled' or private.order_paid(o.id) < private.order_due(o.id) then
    return null;
  end if;
  update public.orders set released_at = now() where id = o.id;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (o.id, o.status, o.status, null, 'Paiement vérifié : commande envoyée à la boutique', false);
  select * into v_shop from public.shops where id = o.shop_id;
  if not v_shop.is_platform and v_shop.owner_id is not null then
    perform private.notify(v_shop.owner_id, 'shop.order_received', jsonb_build_object('numero', o.number, 'boutique', v_shop.name,
      'total', replace(to_char(o.total_fcfa - o.delivery_fee_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
      jsonb_build_object('route', '/ma-boutique/commandes/' || o.id, 'order_id', o.id));
  end if;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION private.seller_money(o orders)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- La livraison est pour le livreur : jamais dans l'argent de la boutique (B87).
  select jsonb_build_object('items_fcfa', o.items_total_fcfa, 'delivery_fcfa', 0, 'commission_rate', o.commission_rate,
    'commission_fcfa', c.fee, 'earnings_fcfa', o.items_total_fcfa - c.fee)
  from (select round((o.items_total_fcfa - o.discount_fcfa) * coalesce(o.commission_rate, 0) / 100)::integer as fee) c;
$function$;

CREATE OR REPLACE FUNCTION private.shop_statement(p_shop_id uuid, p_month date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with b as (
    select date_trunc('month', p_month)::date as m_from,
           (date_trunc('month', p_month) + interval '1 month')::date as m_to
  ), l as (
    select l.* from public.shop_ledger l, b
    where l.shop_id = p_shop_id and l.created_at >= b.m_from and l.created_at < b.m_to
  ), bal as (
    select coalesce(sum(l.amount_fcfa), 0)::bigint as balance
    from public.shop_ledger l, b where l.shop_id = p_shop_id and l.created_at < b.m_to
  )
  select jsonb_build_object(
    'month', (select m_from from b),
    'to', (select m_to - 1 from b),
    'issued_on', (select m_to from b),
    'complete', (select m_to <= current_date from b),
    'shop', (select jsonb_build_object('name', s.name, 'city', s.city, 'district', s.district,
                      'owner', nullif(concat_ws(' ', p.last_name, p.first_name), ''),
                      'phone', coalesce(v.whatsapp_e164, p.whatsapp_e164))
             from public.shops s join public.shop_private v on v.shop_id = s.id
             left join public.profiles p on p.id = s.owner_id where s.id = p_shop_id),
    'totals', jsonb_build_object(
      'orders', (select count(distinct order_id) from l where kind = 'order'),
      'sales_fcfa', (select coalesce(sum(sales_fcfa), 0) from l where kind = 'order'),
      'delivery_fcfa', (select coalesce(sum(delivery_fcfa), 0) from l where kind = 'order'),
      'commission_fcfa', (select coalesce(sum(commission_fcfa), 0) from l where kind = 'order'),
      'cash_fcfa', (select coalesce(sum(cash_fcfa), 0) from l where kind = 'order'),
      'returns_fcfa', (select coalesce(sum(amount_fcfa), 0) from l where kind = 'return'),
      'payouts_fcfa', (select coalesce(-sum(amount_fcfa), 0) from l where kind in ('payout', 'payout_back')),
      'settlements_fcfa', (select coalesce(sum(amount_fcfa), 0) from l where kind = 'settlement'),
      'corrections_fcfa', (select coalesce(sum(amount_fcfa), 0) from l where kind = 'correction')),
    'balance_fcfa', (select balance from bal),
    'available_fcfa', (select greatest(balance, 0) from bal),
    'debt_fcfa', (select greatest(-balance, 0) from bal),
    'orders', (select coalesce(jsonb_agg(jsonb_build_object('number', o.number, 'date', x.created_at, 'sales_fcfa', x.sales,
                                                            'commission_fcfa', x.commission, 'delivery_fcfa', x.delivery,
                                                            'methods', x.methods) order by x.created_at), '[]')
               from (select l.order_id, min(l.created_at) as created_at, sum(l.sales_fcfa) as sales,
                            sum(l.commission_fcfa) as commission, sum(l.delivery_fcfa) as delivery,
                            (select coalesce(jsonb_agg(distinct pm.method), '[]') from public.payments pm
                             where pm.order_id = l.order_id and pm.voided_at is null) as methods
                     from l where l.kind = 'order' group by l.order_id) x
               join public.orders o on o.id = x.order_id),
    'payouts', (select coalesce(jsonb_agg(jsonb_build_object('number', p.number, 'date', p.decided_at, 'method', p.method,
                                                             'amount_fcfa', p.amount_fcfa) order by p.decided_at), '[]')
                from public.shop_payouts p, b
                where p.shop_id = p_shop_id and p.status = 'paid' and p.decided_at >= b.m_from and p.decided_at < b.m_to)
  )
$function$;

CREATE OR REPLACE FUNCTION private.stats_summary(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with o as (
    select x.* from public.orders x where private.local_day(x.created_at) between p_from and p_to
  ), ok as (
    select * from o where status not in ('cancelled')
  ), firsts as (
    select owner_id, min(created_at) as first_at from public.orders
    where status <> 'cancelled' and owner_id is not null group by owner_id
  ), active as (
    select distinct owner_id from ok where owner_id is not null
  ), counts as (
    select owner_id, count(*) as n from public.orders
    where status <> 'cancelled' and owner_id is not null and private.local_day(created_at) <= p_to group by owner_id
  ), handed as (
    select e.order_id, min(e.created_at) as at from public.order_events e
    where e.to_status in ('delivered', 'collected') group by e.order_id
  ), confirmed as (
    select e.order_id, min(e.created_at) as at from public.order_events e where e.to_status = 'approved' group by e.order_id
  )
  select jsonb_build_object(
    'orders', (select count(*) from o),
    'cancelled', (select count(*) from o where status = 'cancelled'),
    'ordered_fcfa', (select coalesce(sum(total_fcfa - delivery_fee_fcfa), 0) from ok),
    'cashed_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                    where p.voided_at is null and private.local_day(p.received_at) between p_from and p_to),
    'items_sold', (select coalesce(sum(i.quantity), 0) from public.order_items i join ok on ok.id = i.order_id),
    'active_customers', (select count(*) from active),
    'new_customers', (select count(*) from firsts f
                      where private.local_day(f.first_at) between p_from and p_to),
    'returning_customers', (select count(*) from active a join counts c using (owner_id) where c.n >= private.setting_int('customers.loyal_min_orders', 2)),
    'guest_customers', (select count(*) from active a join auth.users u on u.id = a.owner_id where u.is_anonymous),
    'confirm_minutes', (select round(avg(extract(epoch from (c.at - ok.created_at)) / 60))
                        from ok join confirmed c on c.order_id = ok.id),
    'handover_days', (select round((avg(extract(epoch from (h.at - x.created_at)) / 86400))::numeric, 1)
                      from handed h join public.orders x on x.id = h.order_id
                      where private.local_day(h.at) between p_from and p_to),
    'proofs_reviewed', (select count(*) from public.payment_proofs pp
                        where pp.reviewed_at is not null and private.local_day(pp.reviewed_at) between p_from and p_to),
    'proofs_fast', (select count(*) from public.payment_proofs pp
                    where pp.reviewed_at is not null and private.local_day(pp.reviewed_at) between p_from and p_to
                      and pp.reviewed_at - pp.created_at <= interval '1 hour'),
    'returns', (select count(*) from public.return_requests r where private.local_day(r.created_at) between p_from and p_to),
    'reviews', (select count(*) from public.product_reviews v
                where v.status = 'visible' and private.local_day(v.created_at) between p_from and p_to),
    'reviewers', (select count(distinct v.user_id) from public.product_reviews v
                  where v.status = 'visible' and private.local_day(v.created_at) between p_from and p_to),
    'rating', (select round(avg(v.rating)::numeric, 1) from public.product_reviews v
               where v.status = 'visible' and private.local_day(v.created_at) between p_from and p_to)
  )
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

CREATE OR REPLACE FUNCTION public.admin_dashboard(p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_today date := private.local_day(now());
  v_to date := coalesce(p_to, v_today);
  v_from date := coalesce(p_from, coalesce(p_to, v_today) - 6);
  v_finance boolean := private.has_permission('stats.finance');
  v_stock boolean := private.has_permission('stock.read');
  v_result jsonb;
begin
  if not (private.has_permission('stats.read') or private.has_permission('orders.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_from > v_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if v_to - v_from > 365 then
    raise exception 'Choisissez une période d''un an au plus.' using errcode = '22023';
  end if;

  with period_orders as (
    select o.id, o.status, o.total_fcfa - o.delivery_fee_fcfa as total_fcfa, o.owner_id, private.local_day(o.created_at) as day
    from public.orders o
    where private.local_day(o.created_at) between v_from and v_to
  ), period_payments as (
    select p.amount_fcfa, private.local_day(p.received_at) as day
    from public.payments p
    where p.voided_at is null and p.collected_by = 'platform' and private.local_day(p.received_at) between v_from and v_to
  ), day_payments as (
    -- Lot C4 : le graphique par jour compte tout l'encaissé (BurkiBuy et vendeurs), comme les statistiques.
    select p.amount_fcfa, private.local_day(p.received_at) as day
    from public.payments p
    where p.voided_at is null and private.local_day(p.received_at) between v_from and v_to
  ), open_orders as (
    select o.status, greatest(private.order_due(o.id) - private.order_paid(o.id), 0) as balance, o.released_at is not null as released
    from public.orders o
    where o.status <> 'cancelled'
  ), tops as (
    select i.product_id, max(i.product_name) as name, sum(i.quantity)::integer as quantity,
           sum(i.total_fcfa)::integer as amount
    from public.order_items i
    join period_orders po on po.id = i.order_id and po.status <> 'cancelled'
    group by i.product_id
    order by 3 desc, 4 desc, 2
    limit 5
  ), alerts as (
    select l.product_name, null::text as sku, null::text as size, null::text as color_name, l.available, l.threshold
    from private.platform_low_stock() l
  )
  select jsonb_build_object(
    'from', v_from,
    'to', v_to,
    'can_finance', v_finance,
    'can_stock', v_stock,
    'orders', (select jsonb_build_object(
                 'placed', count(*),
                 'cancelled', count(*) filter (where status = 'cancelled'),
                 'handed_over', count(*) filter (where status in ('delivered', 'collected', 'closed')),
                 'by_status', coalesce((select jsonb_object_agg(status, n) from (
                     select status, count(*) as n from period_orders group by status) s), '{}'))
               from period_orders),
    'to_handle', (select jsonb_build_object(
                    'to_confirm', count(*) filter (where status = 'received'),
                    'to_prepare', count(*) filter (where status in ('approved', 'production_preparation')),
                    'ready_for_pickup', count(*) filter (where status = 'ready_for_pickup'),
                    'out_for_delivery', count(*) filter (where status = 'out_for_delivery'),
                    'delivery_failed', count(*) filter (where status = 'delivery_failed'))
                  from public.orders),
    'finance', case when v_finance then jsonb_build_object(
      'ordered_fcfa', (select coalesce(sum(total_fcfa), 0) from period_orders where status <> 'cancelled'),
      'cashed_fcfa', (select coalesce(sum(amount_fcfa), 0) from period_payments),
      'average_basket_fcfa', (select coalesce(round(avg(total_fcfa)), 0) from period_orders where status <> 'cancelled'),
      'outstanding_fcfa', (select coalesce(sum(balance), 0) from open_orders),
      'handed_over_unpaid_fcfa', (select coalesce(sum(balance), 0) from open_orders
                                  where status in ('delivered', 'collected')),
      'cashed_sellers_fcfa', (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
                              where p.voided_at is null and p.collected_by = 'seller' and private.local_day(p.received_at) between v_from and v_to),
      'for_sellers_fcfa', private.for_sellers_fcfa(),
      'to_collect_orders', (select count(*) from open_orders where status in ('delivered', 'collected') and balance > 0),
      'cod_upcoming_fcfa', (select coalesce(sum(balance), 0) from open_orders
                            where status not in ('delivered', 'collected', 'closed', 'returned') and released)) end,
    'days', (select coalesce(jsonb_agg(jsonb_build_object(
               'day', d.day,
               'orders', (select count(*) from period_orders po where po.day = d.day))
               || case when v_finance then jsonb_build_object(
                    'ordered_fcfa', (select coalesce(sum(total_fcfa), 0) from period_orders po
                                     where po.day = d.day and po.status <> 'cancelled'),
                    'cashed_fcfa', (select coalesce(sum(amount_fcfa), 0) from day_payments pp where pp.day = d.day))
                  else '{}'::jsonb end
               order by d.day), '[]')
             from (select generate_series(v_from, v_to, interval '1 day')::date as day) d),
    'top_products', (select coalesce(jsonb_agg(jsonb_build_object('product_id', product_id, 'name', name,
                       'quantity', quantity) || case when v_finance then jsonb_build_object('amount_fcfa', amount)
                                                     else '{}'::jsonb end
                       order by quantity desc, amount desc, name), '[]') from tops),
    'customers', jsonb_build_object(
      'new', (select count(*) from public.profiles p
              where private.local_day(p.created_at) between v_from and v_to
                and not exists (select 1 from public.user_roles ur where ur.user_id = p.id)),
      'buyers', (select count(distinct owner_id) from period_orders where status <> 'cancelled')),
    'stock_alerts', case when v_stock then jsonb_build_object(
      'count', (select count(*) from alerts),
      'items', (select coalesce(jsonb_agg(to_jsonb(a) order by a.available, a.product_name, a.sku), '[]')
                from (select * from alerts order by available, product_name, sku limit 10) a)) end
  ) into v_result;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_orders(p_status order_status DEFAULT NULL::order_status, p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_shop_id uuid DEFAULT NULL::uuid, p_late boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_search text := nullif(trim(coalesce(p_search, '')), '');
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(status, n), '{}')
               from (select status, count(*) as n from public.orders where p_shop_id is null or shop_id = p_shop_id group by status) c),
    'late', (select count(*) from public.orders o where private.order_is_late(o) and (p_shop_id is null or o.shop_id = p_shop_id)),
    'awaiting', (select count(*) from public.orders o where o.released_at is null and o.status <> 'cancelled'
                 and (p_shop_id is null or o.shop_id = p_shop_id)),
    'items', (select coalesce(jsonb_agg(row_to_json(x)::jsonb order by x.created_at desc), '[]') from (
      select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, private.order_due(o.id) as due_fcfa, o.created_at, o.is_sample_pricing,
             o.released_at is null and o.status <> 'cancelled' as awaiting_payment,
             nullif(trim(concat_ws(' ', p.last_name, p.first_name)), '') as customer_name,
             (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
             exists (select 1 from public.change_requests r where r.order_id = o.id and r.status = 'pending')
               as pending_change,
             o.address ->> 'city' as city, o.handed_by, o.part, o.parts, coalesce(o.group_number, o.number) as group_number,
             (select s.name from public.shops s where s.id = o.shop_id and not s.is_platform) as shop_name, private.order_is_late(o) as late,
             (select coalesce(jsonb_agg(t.path), '[]') from (
                select private.product_thumb(i.product_id) as path from public.order_items i
                where i.order_id = o.id and i.product_id is not null order by i.position limit 3) t
              where t.path is not null) as thumbs,
             (select coalesce(sum(pa.amount_fcfa), 0) from public.payments pa
              where pa.order_id = o.id and pa.voided_at is null) as paid_fcfa,
             coalesce(
               (select pf.method::text from public.payment_proofs pf
                where pf.order_id = o.id and pf.status <> 'rejected' order by pf.created_at desc limit 1),
               (select pa.method::text from public.payments pa
                where pa.order_id = o.id and pa.voided_at is null order by pa.received_at desc limit 1)
             ) as pay_method,
             exists (select 1 from public.payment_proofs pf where pf.order_id = o.id and pf.status = 'pending')
               as proof_pending
      from public.orders o left join public.profiles p on p.id = o.owner_id
      where (p_status is null or o.status = p_status)
        and (p_shop_id is null or o.shop_id = p_shop_id)
        and (not coalesce(p_late, false) or private.order_is_late(o))
        and (v_search is null or o.number ilike '%' || v_search || '%'
             or concat_ws(' ', p.last_name, p.first_name) ilike '%' || v_search || '%'
             or o.contact_phone like '%' || regexp_replace(v_search, '\s', '', 'g') || '%')
      order by o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)
    ) x)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_reviews(p_status text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_contact boolean := private.has_permission('customers.read');
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select r.id, r.rating, r.comment, r.status, r.hidden_reason, r.created_at, r.product_id,
           r.reply, r.replied_at, private.reply_author(r) as reply_by,
           (select coalesce(jsonb_agg(jsonb_build_object('id', ph.id, 'path', ph.path, 'status', ph.status,
                                                         'hidden_reason', ph.hidden_reason) order by ph.position), '[]')
              from public.review_photos ph where ph.review_id = r.id) as photos,
           p.name as product_name, private.review_author(r.user_id) as author, o.number as order_number,
           private.product_thumb(r.product_id) as thumb,
           jsonb_build_object(
             'id', r.user_id,
             'name', private.person_name(r.user_id),
             'since', pr.created_at,
             'city', (select a.city from public.addresses a where a.user_id = r.user_id order by a.is_default desc limit 1),
             'whatsapp', case when v_contact then pr.whatsapp_e164 end,
             'can_open', v_contact,
             'stats', private.customer_stats(r.user_id),
             'reviews_count', (select count(*) from public.product_reviews x where x.user_id = r.user_id)) as customer,
           jsonb_build_object(
             'id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
             'created_at', o.created_at, 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'city', o.address ->> 'city',
             'paid_fcfa', private.order_paid(o.id),
             'pay_method', (select pa.method::text from public.payments pa where pa.order_id = o.id and pa.voided_at is null
                            order by pa.received_at desc limit 1),
             'articles', (select coalesce(sum(q.quantity), 0) from public.order_items q where q.order_id = o.id),
             'thumbs', (select coalesce(jsonb_agg(t.path), '[]') from (
                          select private.product_thumb(q.product_id) as path from public.order_items q
                          where q.order_id = o.id order by q.position limit 3) t where t.path is not null),
             'can_open', private.has_permission('orders.read')) as "order"
    from public.product_reviews r
    join public.products p on p.id = r.product_id
    join public.order_items i on i.id = r.order_item_id
    join public.orders o on o.id = i.order_id
    left join public.profiles pr on pr.id = r.user_id
    where p_status is null
       or (p_status in ('visible', 'hidden') and r.status = p_status)
       or (p_status = 'unanswered' and r.reply is null and r.status = 'visible')
       or (p_status = 'answered' and r.reply is not null)
       or (p_status = 'photos' and exists (select 1 from public.review_photos ph where ph.review_id = r.id))
    order by r.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_marketplace_stats(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_finance boolean := private.has_permission('stats.finance');
begin
  if not private.has_permission('stats.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 3660 then
    raise exception 'Période invalide.' using errcode = '22023';
  end if;
  return (
    with led as (
      -- Ventes des vendeurs : inscrites au grand livre (partie livrée et payée), comme leur commission.
      select l.shop_id, l.order_id, l.kind, l.sales_fcfa, l.commission_fcfa
      from public.shop_ledger l
      where l.kind in ('order', 'return') and not private.is_platform_shop(l.shop_id)
        and private.local_day(l.created_at) between p_from and p_to
    ), plat as (
      -- Boutique BurkiBuy : commandes livrées et payées sur la période (mêmes règles que le gain).
      select o.id, o.items_total_fcfa - o.discount_fcfa as sales
      from public.orders o
      where private.is_platform_shop(o.shop_id) and o.status in ('delivered', 'collected', 'closed')
        and private.order_paid(o.id) >= private.order_due(o.id)
        and private.local_day(coalesce(private.order_handed_at(o.id), o.updated_at)) between p_from and p_to
    ), placed as (
      select o.* from public.orders o where private.local_day(o.created_at) between p_from and p_to
    ), released as (
      select o.* from public.orders o
      where not private.is_platform_shop(o.shop_id) and o.released_at is not null
        and private.local_day(o.released_at) between p_from and p_to
    ), per_shop as (
      select s.id, s.name, s.city,
             coalesce((select sum(l.sales_fcfa) from led l where l.shop_id = s.id), 0) as sales,
             (select count(distinct l.order_id) from led l where l.shop_id = s.id and l.kind = 'order') as orders,
             (select count(*) from released r where r.shop_id = s.id) as released,
             (select count(*) from released r where r.shop_id = s.id and private.cancelled_by_seller(r.id)) as cancelled,
             (select count(*) from public.orders o where o.shop_id = s.id and o.alerted_at is not null
                and private.local_day(o.alerted_at) between p_from and p_to) as late,
             (select count(*) from public.shop_reports r where r.shop_id = s.id and r.status = 'open') as reports
      from public.shops s where not s.is_platform
    ), handed as (
      select o.id, o.received_confirmed_at from public.orders o
      cross join lateral (select private.order_handed_at(o.id) as at) h
      where h.at is not null and private.local_day(h.at) between p_from and p_to
    ), confirm as (
      select extract(epoch from (min(e.created_at) - r.released_at)) / 60 as minutes
      from released r join public.order_events e on e.order_id = r.id and e.from_status = 'received'
        and e.to_status not in ('received', 'cancelled') and e.created_at >= r.released_at
      group by r.id, r.released_at
    ), proofs as (
      select p.created_at, p.reviewed_at from public.payment_proofs p
      where p.status <> 'pending' and p.reviewed_at is not null and private.local_day(p.reviewed_at) between p_from and p_to
    ), payouts as (
      select p.decided_at, p.due_at from public.shop_payouts p
      where p.status = 'paid' and private.local_day(p.decided_at) between p_from and p_to
    ), totals as (
      select coalesce((select sum(sales_fcfa) from led), 0)::bigint as seller_sales,
             coalesce((select sum(commission_fcfa) from led), 0)::bigint as commission,
             coalesce((select sum(sales) from plat), 0)::bigint as platform_sales,
             (select count(distinct order_id) from led where kind = 'order') + (select count(*) from plat) as orders
    )
    select jsonb_build_object(
      'from', p_from, 'to', p_to, 'can_finance', v_finance,
      'sales', (select jsonb_build_object(
                  'total_fcfa', t.seller_sales + t.platform_sales, 'orders', t.orders,
                  'seller_sales_fcfa', t.seller_sales, 'platform_sales_fcfa', t.platform_sales,
                  'platform_share_pct', case when t.seller_sales + t.platform_sales > 0
                                             then round(t.platform_sales * 100.0 / (t.seller_sales + t.platform_sales)) end)
                || case when v_finance then jsonb_build_object(
                     'commission_fcfa', t.commission,
                     'rate_pct', case when t.seller_sales > 0 then round(t.commission * 100.0 / t.seller_sales, 1) end)
                   else '{}'::jsonb end
                from totals t),
      'money', case when v_finance then jsonb_build_object(
                 'cashed_platform_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.payments
                                          where voided_at is null and collected_by = 'platform'
                                            and private.local_day(received_at) between p_from and p_to),
                 'cashed_sellers_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.payments
                                         where voided_at is null and collected_by = 'seller'
                                           and private.local_day(received_at) between p_from and p_to),
                 'for_sellers_fcfa', private.for_sellers_fcfa(),
                 'debt_fcfa', (select coalesce(sum(b.debt), 0) from public.shops s cross join lateral private.shop_balance(s.id) b
                               where not s.is_platform),
                 'debtors', (select count(*) from public.shops s cross join lateral private.shop_balance(s.id) b
                             where not s.is_platform and b.debt > 0)) end,
      'shops', jsonb_build_object(
        'active', (select count(*) from per_shop where orders > 0) + case when exists (select 1 from plat) then 1 else 0 end,
        'new', (select count(*) from public.shops s where not s.is_platform and private.local_day(s.created_at) between p_from and p_to),
        'suspended', (select count(*) from public.shops s where s.status = 'suspended'),
        'top', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'city', x.city, 'orders', x.orders)
                                          || case when v_finance then jsonb_build_object('sales_fcfa', x.sales) else '{}'::jsonb end
                                          order by x.sales desc, x.orders desc), '[]')
                from (select * from per_shop where orders > 0 order by sales desc, orders desc limit 5) x),
        -- À surveiller : annulations par le vendeur, retards, signalements ouverts (décision du 29/12/2026).
        'watch', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'released', x.released,
                                                               'cancelled', x.cancelled, 'late', x.late, 'reports', x.reports)
                                            order by x.score desc, x.name), '[]')
                  from (select *, cancelled * 2 + late + reports * 2 as score from per_shop
                        where cancelled + late + reports > 0 order by cancelled * 2 + late + reports * 2 desc, name limit 5) x)),
      'quality', jsonb_build_object(
        'confirm_minutes', (select round(avg(minutes)) from confirm),
        'confirmed_orders', (select count(*) from confirm),
        'released', (select count(*) from released),
        'cancelled_by_sellers', (select count(*) from released r where private.cancelled_by_seller(r.id)),
        'handed', (select count(*) from handed),
        'receipts_confirmed', (select count(*) from handed where received_confirmed_at is not null),
        'proofs', (select count(*) from proofs),
        'proofs_within_hour', (select count(*) from proofs where reviewed_at - created_at <= interval '1 hour'),
        'payouts', (select count(*) from payouts),
        'payouts_on_time', (select count(*) from payouts where decided_at <= due_at),
        'payout_hours', private.setting_int('payouts.delay_hours', 24)),
      'payment', jsonb_build_object(
        'pay_first', (select count(*) from placed where coalesce(pay_first, false)),
        'on_delivery', (select count(*) from placed where not coalesce(pay_first, false)))
    ));
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_order_group(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_group uuid;
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select group_id into v_group from public.orders where id = p_order_id;
  if v_group is null then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return (select jsonb_build_object(
      'number', max(coalesce(o.group_number, o.number)), 'created_at', min(o.created_at),
      'customer', max(coalesce(nullif(private.person_name(o.owner_id), ''), 'Client')),
      'city', max(o.address ->> 'city'), 'district', max(o.address ->> 'district'),
      'total_fcfa', coalesce(sum(o.total_fcfa) filter (where o.status <> 'cancelled'), 0),
      'alert_hours', private.order_late_hours(),
      'can_manage', private.has_permission('orders.manage'), 'can_cancel', private.has_permission('orders.cancel'),
      'parts', jsonb_agg(jsonb_build_object('id', o.id, 'number', o.number, 'status', o.status, 'fulfillment', o.fulfillment,
          'handed_by', o.handed_by, 'created_at', o.created_at, 'items_total_fcfa', o.items_total_fcfa, 'delivery_fee_fcfa', o.delivery_fee_fcfa,
          'discount_fcfa', o.discount_fcfa, 'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'paid_fcfa', private.order_paid(o.id),
          'late', private.order_is_late(o), 'reminded_at', o.reminded_at,
          'shop', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'logo_path', s.logo_path, 'is_platform', s.is_platform),
          'items', (select coalesce(jsonb_agg(jsonb_build_object('name', i.product_name, 'quantity', i.quantity, 'total_fcfa', i.total_fcfa) order by i.position), '[]')
                    from public.order_items i where i.order_id = o.id),
          'steps', (select coalesce(jsonb_object_agg(e.to_status, e.at), '{}') from (
                      select to_status, max(created_at) as at from public.order_events
                      where order_id = o.id and from_status is distinct from to_status group by to_status) e)) order by o.part))
    from public.orders o join public.shops s on s.id = coalesce(o.shop_id, '00000000-0000-4000-8000-000000000001') where o.group_id = v_group);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_orders_report(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('stats.finance') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if p_to - p_from > 365 then
    raise exception 'Choisissez une période d''un an au plus.' using errcode = '22023';
  end if;

  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'number', o.number,
      'day', private.local_day(o.created_at),
      'customer', coalesce(nullif(trim(concat_ws(' ', p.last_name, p.first_name)), ''), o.contact_phone,
                           'Compte supprimé'),
      'status', o.status,
      'fulfillment', o.fulfillment,
      'total_fcfa', o.total_fcfa,
      'ordered_fcfa', case when o.status = 'cancelled' then 0 else o.total_fcfa - o.delivery_fee_fcfa end,
      'paid_fcfa', x.paid,
      'balance_fcfa', case when o.status = 'cancelled' then 0 else greatest(private.order_due(o.id) - x.paid, 0) end)
      order by o.created_at, o.number), '[]')
    from public.orders o
    left join public.profiles p on p.id = o.owner_id
    cross join lateral (select private.order_paid(o.id) as paid) x
    where private.local_day(o.created_at) between p_from and p_to
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_payment_proofs(p_status text DEFAULT NULL::text, p_limit integer DEFAULT 100, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_status is not null and p_status not in ('pending', 'validated', 'rejected') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select jsonb_build_object(
                 'all', count(*), 'pending', count(*) filter (where status = 'pending'),
                 'validated', count(*) filter (where status = 'validated'),
                 'rejected', count(*) filter (where status = 'rejected'))
               from public.payment_proofs),
    'items', (select coalesce(jsonb_agg(x order by x.status = 'pending' desc, x.created_at desc), '[]') from (
      select p.id, p.order_id, case when p.group_wide then coalesce(o.group_number, o.number) else o.number end as number, p.method, p.amount_fcfa, p.image_path, p.status, p.reject_reason,
             p.created_at, p.reviewed_at, private.person_name(p.reviewed_by) as reviewed_by,
             pa.receipt_number, pa.amount_fcfa as validated_fcfa,
             o.owner_id as customer_id, coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer,
             case when p.group_wide then private.order_group_balance(o.group_id) else greatest(private.order_due(o.id) - private.order_paid(o.id), 0) end as balance_fcfa,
             p.group_wide, case when p.group_wide then (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'number', g.number, 'shop', s.name,
               'due_fcfa', greatest(private.order_due(g.id) - private.order_paid(g.id), 0), 'awaiting_payment', g.released_at is null,
               'cod_enabled', s.cod_enabled,
               -- Pré-cochée : celles que le client a voulu payer, sinon les parties payées d'abord.
               'intended', case when p.part_ids is not null then g.id = any (p.part_ids) else g.released_at is null end) order by g.part), '[]')
             from public.orders g join public.shops s on s.id = g.shop_id where g.group_id = o.group_id and g.status <> 'cancelled')
             else jsonb_build_array(jsonb_build_object('id', o.id, 'number', o.number, 'shop', (select name from public.shops where id = o.shop_id),
               'due_fcfa', greatest(private.order_due(o.id) - private.order_paid(o.id), 0), 'awaiting_payment', o.released_at is null,
               'cod_enabled', coalesce((select s2.cod_enabled from public.shops s2 where s2.id = o.shop_id), false), 'intended', true)) end as parts
      from public.payment_proofs p
      join public.orders o on o.id = p.order_id
      left join public.payments pa on pa.id = p.payment_id
      where p_status is null or p.status = p_status
      order by p.status = 'pending' desc, p.created_at desc
      limit least(greatest(coalesce(p_limit, 100), 1), 300) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_payouts(p_status text DEFAULT 'requested'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform private.require_permission('shops.payouts');
  if p_status is null or p_status not in ('all', 'requested', 'paid', 'refused') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(status, n), '{}') from (select status, count(*) as n from public.shop_payouts group by status) c),
    'due_fcfa', (select coalesce(sum(amount_fcfa), 0) from public.shop_payouts where status = 'requested'),
    'delay_hours', private.setting_int('payouts.delay_hours', 24),
    'debt_limit_fcfa', private.setting_int('payouts.debt_limit', 10000),
    'items', (select coalesce(jsonb_agg(private.payout_json(p) || jsonb_build_object('shop',
                  jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'seller_type', s.seller_type, 'logo_path', s.logo_path))
                  order by case when p.status = 'requested' then p.due_at end, p.decided_at desc), '[]')
              from (select * from public.shop_payouts where status = p_status or (p_status = 'all' and status in ('requested', 'paid', 'refused'))
                    order by case when status = 'requested' then due_at end, decided_at desc limit 200) p
              join public.shops s on s.id = p.shop_id),
    'debtors', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'logo_path', s.logo_path, 'debt_fcfa', b.debt,
                    'blocked', v.debt_blocked_at is not null, 'warned', v.debt_warned_at is not null) order by b.debt desc), '[]')
                from public.shops s join public.shop_private v on v.shop_id = s.id cross join lateral private.shop_balance(s.id) b
                where not s.is_platform and b.debt > 0),
    'settlements', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'shop', jsonb_build_object('id', s.id, 'name', s.name, 'logo_path', s.logo_path),
                        'method', t.method, 'amount_fcfa', t.amount_fcfa, 'image_path', t.image_path, 'created_at', t.created_at) order by t.created_at), '[]')
                    from public.shop_settlements t join public.shops s on s.id = t.shop_id where t.status = 'pending'));
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_print_orders(p_ids uuid[], p_team_notes boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_notes boolean := p_team_notes and (private.has_permission('customers.read') or private.has_permission('orders.read'));
begin
  if not private.has_permission('orders.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_ids is null or cardinality(p_ids) = 0 or cardinality(p_ids) > 200 then
    raise exception 'Choisissez entre 1 et 200 commandes.' using errcode = '22023';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', o.id, 'number', o.number, 'created_at', o.created_at, 'status', o.status,
      'customer', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client sans nom'),
      'phone', o.contact_phone, 'fulfillment', o.fulfillment,
      'city', o.address ->> 'city', 'district', o.address ->> 'district', 'landmark', o.address ->> 'landmark',
      'note', nullif(btrim(coalesce(o.note, '')), ''),
      'team_notes', case when v_notes then coalesce((
          select jsonb_agg(n.body order by n.created_at desc) from (
            select body, created_at from public.customer_notes where customer_id = o.owner_id
            order by created_at desc limit 2) n), '[]') else '[]' end,
      'items', coalesce((
          select jsonb_agg(jsonb_build_object('product', i.product_name, 'color', l.color_name, 'size', l.size,
                                              'quantity', l.quantity) order by i.position, l.color_name, l.size)
          from public.order_items i join public.order_item_lines l on l.order_item_id = i.id
          where i.order_id = o.id), '[]'),
      'total_fcfa', o.total_fcfa, 'due_fcfa', private.order_due(o.id), 'delivery_apart', o.delivery_apart, 'delivery_fee_fcfa', o.delivery_fee_fcfa, 'paid_fcfa', private.order_paid(o.id),
      'balance_fcfa', greatest(private.order_due(o.id) - private.order_paid(o.id), 0),
      'courier', case when o.courier_id is not null then private.person_name(o.courier_id) end
    ) order by x.ord)
    from unnest(p_ids) with ordinality as x(id, ord)
    join public.orders o on o.id = x.id), '[]');
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_remind_order_payment(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  o public.orders;
  v_shop text;
begin
  if not private.has_permission('orders.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into o from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if o.released_at is not null or o.status = 'cancelled' then
    raise exception 'Cette commande n''attend pas le paiement du client.' using errcode = '22023';
  end if;
  if o.owner_id is null then
    raise exception 'Le client n''a plus de compte : appelez-le.' using errcode = '22023';
  end if;
  if o.payment_reminded_at is not null and o.payment_reminded_at > now() - interval '1 hour' then
    raise exception 'Un rappel a déjà été envoyé à %. Prochain rappel possible à %.',
      to_char(o.payment_reminded_at at time zone 'Africa/Ouagadougou', 'HH24:MI'),
      to_char((o.payment_reminded_at + interval '1 hour') at time zone 'Africa/Ouagadougou', 'HH24:MI') using errcode = '22023';
  end if;
  update public.orders set payment_reminded_at = now() where id = o.id;
  select name into v_shop from public.shops where id = o.shop_id;
  perform private.notify(o.owner_id, 'order.payment_reminder', jsonb_build_object('numero', o.number, 'boutique', coalesce(v_shop, 'BurkiBuy'),
    'montant', replace(to_char(greatest(private.order_due(o.id) - private.order_paid(o.id), 0), 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
    jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id), null);
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (o.id, o.status, o.status, auth.uid(), 'Rappel de paiement envoyé au client', false);
  return jsonb_build_object('reminded_at', now());
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_stats(p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date, p_group text DEFAULT 'day'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_today date := private.local_day(now());
  v_to date := coalesce(p_to, v_today);
  v_from date := coalesce(p_from, coalesce(p_to, v_today) - 6);
  v_len integer;
  v_prev_from date;
  v_prev_to date;
  v_finance boolean := private.has_permission('stats.finance');
  v_people boolean := private.has_permission('customers.read');
  v_cur jsonb;
  v_prev jsonb;
  v_result jsonb;
begin
  if not (private.has_permission('stats.read') or private.has_permission('orders.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_from > v_to then
    raise exception 'La date de début doit précéder la date de fin.' using errcode = '22023';
  end if;
  if v_to - v_from > 366 then
    raise exception 'Choisissez une période d''un an au plus.' using errcode = '22023';
  end if;
  if p_group not in ('day', 'week', 'month') then
    raise exception 'Regroupement inconnu.' using errcode = '22023';
  end if;
  v_len := v_to - v_from + 1;
  v_prev_to := v_from - 1;
  v_prev_from := v_from - v_len;
  v_cur := private.stats_summary(v_from, v_to);
  v_prev := private.stats_summary(v_prev_from, v_prev_to);

  with ok as (
    select o.* from public.orders o
    where o.status <> 'cancelled' and private.local_day(o.created_at) between v_from and v_to
  ), ok_prev as (
    select o.* from public.orders o
    where o.status <> 'cancelled' and private.local_day(o.created_at) between v_prev_from and v_prev_to
  ), buckets as (
    select (case p_group when 'day' then d::date
                         when 'week' then date_trunc('week', d)::date
                         else date_trunc('month', d)::date end) as b
    from generate_series(v_from, v_to, interval '1 day') d
    group by 1
  ), series as (
    select b.b,
      (select count(*) from ok where (case p_group when 'day' then private.local_day(ok.created_at)
                                                     when 'week' then date_trunc('week', private.local_day(ok.created_at))::date
                                                     else date_trunc('month', private.local_day(ok.created_at))::date end) = b.b) as orders,
      (select coalesce(sum((ok.total_fcfa - ok.delivery_fee_fcfa)), 0) from ok where (case p_group when 'day' then private.local_day(ok.created_at)
                                                     when 'week' then date_trunc('week', private.local_day(ok.created_at))::date
                                                     else date_trunc('month', private.local_day(ok.created_at))::date end) = b.b) as ordered,
      (select coalesce(sum(p.amount_fcfa), 0) from public.payments p
       where p.voided_at is null and private.local_day(p.received_at) between v_from and v_to
         and (case p_group when 'day' then private.local_day(p.received_at)
                           when 'week' then date_trunc('week', private.local_day(p.received_at))::date
                           else date_trunc('month', private.local_day(p.received_at))::date end) = b.b) as cashed
    from buckets b
  ), items as (
    select i.product_id, coalesce(i.product_name, i.title) as name, c.name as category, i.quantity, i.total_fcfa
    from public.order_items i join ok on ok.id = i.order_id
    left join public.products pr on pr.id = i.product_id
    left join public.categories c on c.id = pr.category_id
  ), items_prev as (
    select i.product_id, i.quantity from public.order_items i join ok_prev on ok_prev.id = i.order_id
  ), open_orders as (
    select o.id, o.number, o.owner_id, o.status, private.order_due(o.id) - coalesce((select sum(p.amount_fcfa) from public.payments p
                                                    where p.order_id = o.id and p.voided_at is null), 0) as balance
    from public.orders o where o.status not in ('cancelled', 'returned', 'closed')
  ), last_orders as (
    select owner_id, max(created_at) as last_at, count(*) as n from public.orders
    where status <> 'cancelled' and owner_id is not null group by owner_id
  ), gaps as (
    select extract(epoch from (created_at - lag(created_at) over (partition by owner_id order by created_at))) / 86400 as gap
    from public.orders where status <> 'cancelled' and owner_id is not null and private.local_day(created_at) <= v_to
  ), firsts as (
    select owner_id, min(created_at) as first_at from public.orders
    where status <> 'cancelled' and owner_id is not null group by owner_id
  )
  select jsonb_build_object(
    'from', v_from, 'to', v_to, 'prev_from', v_prev_from, 'prev_to', v_prev_to, 'group', p_group,
    'can_finance', v_finance, 'can_people', v_people,
    'stock_alerts', case when private.has_permission('stock.read') then (
      select jsonb_build_object('count', count(*), 'out', count(*) filter (where available <= 0))
      from (select coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) as available, coalesce(s.reorder_threshold, 0) as threshold
            from public.products p left join public.product_stock s on s.product_id = p.id
            where p.status <> 'archived') a
      where available <= threshold) end,
    'current', v_cur, 'previous', v_prev,
    'series', (select coalesce(jsonb_agg(jsonb_build_object('at', s.b, 'orders', s.orders,
                 'ordered_fcfa', case when v_finance then s.ordered end, 'cashed_fcfa', case when v_finance then s.cashed end)
                 order by s.b), '[]') from series s),
    'by_method', case when v_finance then (select coalesce(jsonb_object_agg(m, total), '{}') from (
                   select p.method::text as m, sum(p.amount_fcfa) as total from public.payments p
                   where p.voided_at is null and private.local_day(p.received_at) between v_from and v_to group by 1) x) end,
    'outstanding_fcfa', case when v_finance then (select coalesce(sum(balance), 0) from open_orders where balance > 0) end,
    'handed_over_unpaid_fcfa', case when v_finance then (select coalesce(sum(balance), 0) from open_orders
                                                         where balance > 0 and status in ('delivered', 'collected')) end,
    'by_category', (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'quantity', q,
                      'amount_fcfa', case when v_finance then a end) order by a desc), '[]')
                    from (select coalesce(category, 'Sans catégorie') as name, sum(quantity) as q, sum(total_fcfa) as a
                          from items group by 1) x),
    'top_products', (select coalesce(jsonb_agg(jsonb_build_object('product_id', product_id, 'name', name, 'quantity', q,
                       'amount_fcfa', case when v_finance then a end,
                       'previous_quantity', (select coalesce(sum(ip.quantity), 0) from items_prev ip where ip.product_id = x.product_id))
                       order by q desc, a desc), '[]')
                     from (select product_id, min(name) as name, sum(quantity) as q, sum(total_fcfa) as a
                           from items group by product_id order by 3 desc, 4 desc limit 10) x),
    'fulfillment', jsonb_build_object('delivery', (select count(*) from ok where fulfillment = 'delivery'),
                                      'pickup', (select count(*) from ok where fulfillment = 'pickup')),
    'districts', (select coalesce(jsonb_agg(jsonb_build_object('name', d, 'orders', n) order by n desc), '[]')
                  from (select coalesce(nullif(address ->> 'district', ''), address ->> 'city') as d, count(*) as n
                        from ok where fulfillment = 'delivery' and address is not null group by 1
                        having coalesce(nullif(address ->> 'district', ''), address ->> 'city') is not null
                        order by 2 desc limit 6) x),
    'heatmap', (select coalesce(jsonb_agg(jsonb_build_object('dow', dow, 'slot', slot, 'orders', n)), '[]')
                from (select extract(isodow from o.created_at at time zone 'Africa/Ouagadougou')::int as dow,
                             (extract(hour from o.created_at at time zone 'Africa/Ouagadougou')::int / 3) as slot, count(*) as n
                      from ok o group by 1, 2) x),
    'cancel_reason', (select e.comment from public.order_events e
                      where e.to_status = 'cancelled' and nullif(trim(e.comment), '') is not null
                        and private.local_day(e.created_at) between v_from and v_to
                      group by e.comment order by count(*) desc, max(e.created_at) desc limit 1),
    'new_by_week', (select coalesce(jsonb_agg(jsonb_build_object('week', w, 'customers',
                      (select count(*) from firsts f where date_trunc('week', private.local_day(f.first_at))::date = w)) order by w), '[]')
                    from (select date_trunc('week', v_to - 7 * g)::date as w from generate_series(0, 7) g) x),
    'habits', jsonb_build_object(
      'days_between_orders', (select round(avg(gap)::numeric, 0) from gaps where gap is not null),
      'orders_per_customer', (select round((count(*)::numeric / nullif(count(distinct owner_id), 0)), 1) from ok where owner_id is not null),
      'basket_new_fcfa', case when v_finance then (select round(avg((ok.total_fcfa - ok.delivery_fee_fcfa))) from ok join firsts f on f.owner_id = ok.owner_id
                                                   where private.local_day(f.first_at) between v_from and v_to) end,
      'basket_returning_fcfa', case when v_finance then (select round(avg((ok.total_fcfa - ok.delivery_fee_fcfa))) from ok join firsts f on f.owner_id = ok.owner_id
                                                         where private.local_day(f.first_at) < v_from) end),
    'top_customers', case when v_people then (select coalesce(jsonb_agg(jsonb_build_object('id', owner_id, 'name', private.person_name(owner_id),
                       'orders', n, 'amount_fcfa', case when v_finance then a end) order by a desc), '[]')
                     from (select owner_id, count(*) as n, sum(total_fcfa - delivery_fee_fcfa) as a from ok where owner_id is not null
                           group by owner_id order by 3 desc limit 5) x) end,
    'to_relaunch', case when v_people then (select coalesce(jsonb_agg(jsonb_build_object('id', l.owner_id, 'name', private.person_name(l.owner_id),
                       'orders', l.n, 'days', v_today - private.local_day(l.last_at),
                       'whatsapp', coalesce(pf.whatsapp_e164,
                         (select o.contact_phone from public.orders o where o.owner_id = l.owner_id order by o.created_at desc limit 1)))
                       order by l.last_at desc), '[]')
                     from (select * from last_orders where private.local_day(last_at) < v_today - private.setting_int('customers.relaunch_days', 60) order by last_at desc limit 10) l
                     left join public.profiles pf on pf.id = l.owner_id) end,
    'dues', case when v_people and v_finance then (select coalesce(jsonb_agg(jsonb_build_object('order_id', id, 'number', number,
                  'name', private.person_name(owner_id), 'status', status, 'balance_fcfa', balance) order by balance desc), '[]')
                from (select * from open_orders where balance > 0 order by balance desc limit 10) x) end
  ) into v_result;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_unpaid_orders(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not (private.has_permission('stats.finance') or private.has_permission('payments.record')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (
    with u as (
      select o.id, o.number, o.owner_id, o.status, o.created_at, private.order_due(o.id) as total_fcfa, o.fulfillment,
             private.order_paid(o.id) as paid,
             o.status in ('delivered', 'collected', 'closed') as handed_over
      from public.orders o
      -- L'argent d'une commande livrée par le vendeur ne passe par BurkiBuy qu'après la remise (paiement mobile).
      where o.status <> 'cancelled' and (o.handed_by = 'platform' or o.status in ('delivered', 'collected', 'closed'))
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
$function$;

CREATE OR REPLACE FUNCTION public.console_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_orders boolean := private.has_permission('orders.read');
  v_finance boolean := private.has_permission('stats.finance') or private.has_permission('payments.record');
  v_today date := (now() at time zone 'Africa/Ouagadougou')::date;
  v jsonb := '{}';
begin
  if auth.uid() is null or not exists (select 1 from public.user_roles where user_id = auth.uid()) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if v_orders then
    v := v || jsonb_build_object(
      'orders_today', (select count(*) from public.orders
                       where (created_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'to_confirm', (select count(*) from public.orders where status = 'received' and private.is_platform_shop(shop_id)),
      'sellers_to_confirm', (select count(*) from public.orders where status = 'received' and not private.is_platform_shop(shop_id)),
      'late_sellers', (select count(*) from public.orders o where private.order_is_late(o)),
      'awaiting_payment', (select count(*) from public.orders o where o.released_at is null and o.status <> 'cancelled'),
      'to_prepare', (select count(*) from public.orders where status in ('approved', 'production_preparation') and private.is_platform_shop(shop_id)),
      'ready', (select count(*) from public.orders where status in ('ready', 'ready_for_pickup') and handed_by = 'platform'),
      'out_for_delivery', (select count(*) from public.orders where status = 'out_for_delivery' and handed_by = 'platform'),
      'unassigned', (select count(*) from public.orders where fulfillment = 'delivery' and handed_by = 'platform' and courier_id is null
                     and status in ('approved', 'production_preparation', 'ready')),
      'recent', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                   select o.id, o.number, o.status, o.total_fcfa, o.created_at,
                          coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer
                   from public.orders o order by o.created_at desc limit 5) r));
  end if;
  if v_finance then
    v := v || jsonb_build_object(
      'cashed_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and collected_by = 'platform' and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'cashed_sellers_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and collected_by = 'seller' and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'for_sellers', private.for_sellers_fcfa(),
      'to_collect', (select coalesce(sum(greatest(private.order_due(o.id) - private.order_paid(o.id), 0)), 0) from public.orders o
                     where o.status in ('delivered', 'collected')),
      'to_collect_orders', (select count(*) from public.orders o
                            where o.status in ('delivered', 'collected') and private.order_due(o.id) > private.order_paid(o.id)),
      'sales_today', (select coalesce(sum(total_fcfa - delivery_fee_fcfa), 0) from public.orders
                      where status <> 'cancelled' and (created_at at time zone 'Africa/Ouagadougou')::date = v_today));
  end if;
  if private.has_permission('payments.record') then
    v := v || jsonb_build_object('proofs', (select count(*) from public.payment_proofs where status = 'pending'));
  end if;
  if private.has_permission('deliveries.manage') then
    v := v || jsonb_build_object('my_deliveries', (select count(*) from public.orders
      where courier_id = auth.uid() and status in ('approved', 'production_preparation', 'ready', 'out_for_delivery')));
  end if;
  if private.has_permission('stock.read') or private.has_permission('catalog.manage') then
    v := v || jsonb_build_object('low_stock', (select count(*) from private.platform_low_stock()));
  end if;
  if private.has_permission('shops.payouts') then
    v := v || jsonb_build_object('payouts_to_send', (select count(*) from public.shop_payouts where status = 'requested'));
  end if;
  return v;
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_order_group(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_group uuid;
begin
  select group_id into v_group from public.orders where id = p_order_id and owner_id = auth.uid();
  if v_group is null then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  return (select jsonb_build_object(
    'number', max(coalesce(o.group_number, o.number)), 'created_at', min(o.created_at),
    'total_fcfa', coalesce(sum(o.total_fcfa) filter (where o.status <> 'cancelled'), 0),
    'delivery_fcfa', coalesce(sum(o.delivery_fee_fcfa) filter (where o.status <> 'cancelled' and o.delivery_apart), 0),
    'paid_fcfa', coalesce(sum(private.order_paid(o.id)) filter (where o.status <> 'cancelled'), 0),
    'balance_fcfa', private.order_group_balance(v_group),
    'proof_pending', exists (select 1 from public.payment_proofs p join public.orders x on x.id = p.order_id
                             where x.group_id = v_group and p.status = 'pending'),
    'parts', jsonb_agg(public.get_order(o.id) order by o.part))
    from public.orders o where o.group_id = v_group and o.owner_id = auth.uid());
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_orders(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select o.id, o.number, o.status, o.fulfillment, o.total_fcfa, private.order_due(o.id) as due_fcfa, o.created_at, o.is_sample_pricing,
           o.address ->> 'city' as city, coalesce(o.group_number, o.number) as group_number, o.group_id, o.part, o.parts,
           (select s.name from public.shops s where s.id = o.shop_id and not s.is_platform) as shop_name,
           (select coalesce(sum(i.quantity), 0) from public.order_items i where i.order_id = o.id) as articles,
           private.order_paid(o.id) as paid_fcfa,
           exists (select 1 from public.payment_proofs pf join public.orders g on g.id = pf.order_id
                   where pf.status = 'pending' and (g.id = o.id or (pf.group_wide and g.group_id = o.group_id))) as proof_pending,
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
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('method', method, 'phone', phone, 'holder', holder) order by updated_at desc), '[]')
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
               o.number as order_number, p.number as payout_number,
               case when l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() then private.ledger_free_at(l.order_id, l.available_at, l.created_at) end as available_at,
               -- En attente du client : disponible dès qu'il confirme la réception.
               l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() and private.setting_on('payouts.release_on_confirm')
                 and (select o2.received_confirmed_at from public.orders o2 where o2.id = l.order_id) is null as awaiting_client,
               l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r)) as held_by_return
        from public.shop_ledger l left join public.orders o on o.id = l.order_id left join public.shop_payouts p on p.id = l.payout_id
        where l.shop_id = v_shop.id and (l.amount_fcfa <> 0 or l.kind = 'order') order by l.id desc limit 100) x));
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_shop_month(p_month date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop uuid := private.my_shop_id();
  v_from date := date_trunc('month', p_month)::date;
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  if v_from is null then
    raise exception 'Mois inconnu.' using errcode = '22023';
  end if;
  return (
    with l as (select * from public.shop_ledger x where x.shop_id = v_shop
               and private.local_day(x.created_at) >= v_from and private.local_day(x.created_at) < (v_from + interval '1 month')::date)
    select jsonb_build_object(
      'courier', (select jsonb_build_object('fcfa', coalesce(sum(d.delivery_fee_fcfa), 0), 'count', count(*) filter (where d.delivery_fee_fcfa > 0)) from public.orders d where d.id in (select order_id from l where kind = 'order')),
      'month', (select jsonb_build_object('from', v_from, 'sales_fcfa', coalesce(sum(sales_fcfa), 0), 'delivery_fcfa', coalesce(sum(delivery_fcfa), 0),
                  'commission_fcfa', coalesce(sum(commission_fcfa), 0), 'earnings_fcfa', coalesce(sum(sales_fcfa + delivery_fcfa - commission_fcfa), 0)) from l),
      'movements', (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]') from (
        select l.id, l.kind, l.amount_fcfa, l.cash_fcfa, l.commission_fcfa, l.created_at, l.order_id,
               o.number as order_number, p.number as payout_number,
               case when l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() then private.ledger_free_at(l.order_id, l.available_at, l.created_at) end as available_at,
               -- En attente du client : disponible dès qu'il confirme la réception.
               l.amount_fcfa > 0 and private.ledger_free_at(l.order_id, l.available_at, l.created_at) > now() and private.setting_on('payouts.release_on_confirm')
                 and (select o2.received_confirmed_at from public.orders o2 where o2.id = l.order_id) is null as awaiting_client,
               l.amount_fcfa > 0 and exists (select 1 from public.return_requests r where r.order_id = l.order_id and private.return_holds(r)) as held_by_return
        from l left join public.orders o on o.id = l.order_id left join public.shop_payouts p on p.id = l.payout_id
        where l.amount_fcfa <> 0 or l.kind = 'order' order by l.id desc limit 500) x)));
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
    'confirm_before', case when o.status = 'received' then o.released_at + make_interval(hours => private.order_late_hours()) end,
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

CREATE OR REPLACE FUNCTION public.my_shop_order_step(p_order_id uuid, p_action text, p_reason text DEFAULT NULL::text, p_payment text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  o public.orders;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_to public.order_status;
  v_balance integer;
  v_payment public.payments;
begin
  select * into o from public.orders where id = p_order_id and shop_id = private.my_shop_id() and released_at is not null for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if p_action is null or not p_action = any (private.seller_actions(o)) then
    raise exception 'Cette commande a changé entre-temps : rechargez-la.' using errcode = '22023';
  end if;
  if p_action in ('refuse', 'absent') and v_reason is null then
    raise exception 'Indiquez un motif.' using errcode = '22023';
  end if;
  if char_length(coalesce(v_reason, '')) > 300 then
    raise exception 'Motif trop long (300 caractères au plus).' using errcode = '22023';
  end if;
  v_to := (case p_action
    when 'confirm' then 'approved'
    when 'refuse' then 'cancelled'
    when 'ready' then case when o.fulfillment = 'pickup' then 'ready_for_pickup' else 'ready' end
    when 'depart' then 'out_for_delivery'
    when 'absent' then 'delivery_failed'
    when 'deliver' then case when o.fulfillment = 'pickup' then 'collected' else 'delivered' end end)::public.order_status;
  v_balance := greatest(private.order_due(o.id) - private.order_paid(o.id), 0);
  if p_action = 'deliver' and v_balance > 0 and (p_payment is null or p_payment not in ('cash', 'mobile')) then
    raise exception 'Indiquez comment le client a payé.' using errcode = '22023';
  end if;

  -- « Prête » : le stock sort à ce moment-là, par l'étape de préparation.
  if p_action = 'ready' and o.status = 'approved' then
    update public.orders set status = 'production_preparation' where id = o.id;
  end if;
  update public.orders set status = v_to where id = o.id;
  if v_to = 'cancelled' then
    update public.change_requests set status = 'withdrawn' where order_id = o.id and status = 'pending';
  end if;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment)
  values (o.id, o.status, v_to, auth.uid(), case when p_action = 'refuse' then 'Refusée par le vendeur : ' || v_reason else v_reason end);

  if p_action = 'deliver' and v_balance > 0 then
    if p_payment = 'cash' then
      insert into public.payments (order_id, receipt_number, amount_fcfa, method, note, idempotency_key, collected_by)
      values (o.id, 'REC-' || lpad(nextval('public.payment_receipt_seq')::text, 6, '0'), v_balance, 'cash',
              'Espèces reçues par le vendeur', gen_random_uuid(), 'seller')
      returning * into v_payment;
      insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
      values (o.id, v_to, v_to, auth.uid(), 'Encaissement ' || v_payment.receipt_number || ' : ' || v_balance || ' FCFA (vendeur)', false);
      perform private.notify(o.owner_id, 'order.payment_received', jsonb_build_object('numero', o.number, 'recu', v_payment.receipt_number,
        'montant', replace(to_char(v_balance, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
        jsonb_build_object('route', '/commandes/' || o.id, 'order_id', o.id));
    else
      insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
      values (o.id, v_to, v_to, auth.uid(), 'Le vendeur indique un paiement mobile à BurkiBuy : ' || v_balance || ' FCFA, capture attendue du client', false);
    end if;
  end if;
  if p_action = 'deliver' then
    perform private.order_close_if_paid(o.id);
  end if;
  return public.my_shop_order(o.id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_shop_orders(p_filter text DEFAULT 'all'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_search text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop uuid := private.my_shop_id();
  v_search text := nullif(private.fold_text(left(p_search, 80)), '');
begin
  if auth.uid() is null or v_shop is null then
    raise exception 'Vous n''avez pas de boutique.' using errcode = 'P0002';
  end if;
  if p_filter is null or p_filter not in ('all', 'to_confirm', 'to_prepare', 'to_deliver', 'done') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select coalesce(jsonb_object_agg(t, n), '{}') from (
                 select private.seller_order_tab(status) as t, count(*) as n from public.orders where shop_id = v_shop and released_at is not null group by 1) c),
    'oldest_at', (select min(released_at) from public.orders where shop_id = v_shop and status = 'received'),
    'alert_hours', private.order_late_hours(),
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select o.id, o.number, o.status, private.seller_order_tab(o.status) as tab, o.fulfillment, o.handed_by, private.order_due(o.id) as total_fcfa,
             o.items_total_fcfa as items_fcfa, coalesce(o.released_at, o.created_at) as created_at,
             o.address ->> 'city' as city, coalesce(nullif(private.person_name(o.owner_id), ''), 'Client') as customer,
             private.order_paid(o.id) as paid_fcfa, to_jsonb(private.seller_actions(o)) as actions,
             (select string_agg(concat_ws(', ', i.product_name, (select nullif(string_agg(nullif(concat_ws(' ', l.color_name, l.size), ''), ' / '), '')
                                                                from public.order_item_lines l where l.order_item_id = i.id))
                                || case when i.quantity > 1 then ' × ' || i.quantity else '' end, ' ; ' order by i.position)
              from public.order_items i where i.order_id = o.id) as summary,
             (select coalesce(jsonb_agg(t.path), '[]') from (
                select private.product_thumb(i.product_id) as path from public.order_items i where i.order_id = o.id order by i.position limit 3) t
              where t.path is not null) as thumbs
      from public.orders o
      where o.shop_id = v_shop and o.released_at is not null and (p_filter = 'all' or private.seller_order_tab(o.status) = p_filter)
        and (v_search is null
             or strpos(private.fold_text(o.number), v_search) > 0
             or strpos(private.fold_text(private.person_name(o.owner_id)), v_search) > 0
             or exists (select 1 from public.order_items i where i.order_id = o.id and strpos(private.fold_text(i.product_name), v_search) > 0))
      order by case when private.seller_order_tab(o.status) <> 'done' then o.created_at end, o.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$function$;

CREATE OR REPLACE FUNCTION public.pending_payment_proofs()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'order_id', p.order_id, 'number', case when p.group_wide then coalesce(o.group_number, o.number) else o.number end, 'method', p.method, 'amount_fcfa', p.amount_fcfa,
      'image_path', p.image_path, 'created_at', p.created_at, 'customer', coalesce(private.person_name(o.owner_id), 'Compte supprimé'),
      'total_fcfa', o.total_fcfa, 'balance_fcfa', case when p.group_wide then private.order_group_balance(o.group_id) else greatest(private.order_due(o.id) - private.order_paid(o.id), 0) end,
      'group_wide', p.group_wide, 'parts', case when p.group_wide then (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'number', g.number, 'shop', s.name,
               'due_fcfa', greatest(private.order_due(g.id) - private.order_paid(g.id), 0), 'awaiting_payment', g.released_at is null,
               'cod_enabled', s.cod_enabled,
               -- Pré-cochée : celles que le client a voulu payer, sinon les parties payées d'abord.
               'intended', case when p.part_ids is not null then g.id = any (p.part_ids) else g.released_at is null end) order by g.part), '[]')
             from public.orders g join public.shops s on s.id = g.shop_id where g.group_id = o.group_id and g.status <> 'cancelled')
             else jsonb_build_array(jsonb_build_object('id', o.id, 'number', o.number, 'shop', (select name from public.shops where id = o.shop_id),
               'due_fcfa', greatest(private.order_due(o.id) - private.order_paid(o.id), 0), 'awaiting_payment', o.released_at is null,
               'cod_enabled', coalesce((select s2.cod_enabled from public.shops s2 where s2.id = o.shop_id), false), 'intended', true)) end)
      order by p.created_at), '[]')
    from public.payment_proofs p join public.orders o on o.id = p.order_id
    where p.status = 'pending');
end;
$function$;

CREATE OR REPLACE FUNCTION public.record_payment(p_order_id uuid, p_amount_fcfa integer, p_method payment_method, p_idempotency_key uuid, p_reference text DEFAULT NULL::text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
  v_existing public.payments;
  v_payment public.payments;
  v_balance integer;
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_idempotency_key is null then
    raise exception 'Clé d''encaissement manquante.' using errcode = '22023';
  end if;
  select * into v_existing from public.payments where idempotency_key = p_idempotency_key;
  if found then
    return jsonb_build_object('id', v_existing.id, 'receipt_number', v_existing.receipt_number, 'replayed', true);
  end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Commande introuvable.' using errcode = 'P0002';
  end if;
  if v_order.status = 'cancelled' then
    raise exception 'Cette commande est annulée.' using errcode = '22023';
  end if;
  v_balance := private.order_due(v_order.id) - private.order_paid(p_order_id);
  if p_amount_fcfa is null or p_amount_fcfa <= 0 then
    raise exception 'Indiquez le montant reçu.' using errcode = '22023';
  end if;
  if p_amount_fcfa > v_balance then
    raise exception 'Montant supérieur au reste à payer (% FCFA).', greatest(v_balance, 0) using errcode = '22023';
  end if;
  insert into public.payments (order_id, receipt_number, amount_fcfa, method, reference, note, idempotency_key)
  values (p_order_id, 'REC-' || lpad(nextval('public.payment_receipt_seq')::text, 6, '0'), p_amount_fcfa, p_method,
          nullif(btrim(p_reference), ''), nullif(btrim(p_note), ''), p_idempotency_key)
  returning * into v_payment;
  insert into public.order_events (order_id, from_status, to_status, actor_id, comment, client_visible)
  values (p_order_id, v_order.status, v_order.status, auth.uid(),
          'Encaissement ' || v_payment.receipt_number || ' : ' || p_amount_fcfa || ' FCFA', false);
  perform private.notify(v_order.owner_id, 'order.payment_received',
    jsonb_build_object('numero', v_order.number, 'recu', v_payment.receipt_number,
                       'montant', replace(to_char(p_amount_fcfa, 'FM999,999,999'), ',', U&'\202F') || U&'\202FFCFA'),
    jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id));
  perform private.order_close_if_paid(p_order_id);
  return jsonb_build_object('id', v_payment.id, 'receipt_number', v_payment.receipt_number, 'replayed', false,
                            'balance_fcfa', greatest(v_balance - p_amount_fcfa, 0));
end;
$function$;

CREATE OR REPLACE FUNCTION public.review_payment_proof(p_id uuid, p_accept boolean, p_amount_fcfa integer DEFAULT NULL::integer, p_reason text DEFAULT NULL::text, p_parts uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.payment_proofs;
  v_order public.orders;
  v_result jsonb;
  v_rest integer;
  v_part record;
  v_due integer;
  v_one jsonb;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not private.has_permission('payments.record') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into p from public.payment_proofs where id = p_id for update;
  if not found then raise exception 'Capture introuvable.' using errcode = 'P0002'; end if;
  if p.status <> 'pending' then raise exception 'Capture déjà vérifiée.' using errcode = '22023'; end if;
  select * into v_order from public.orders where id = p.order_id;
  if p_accept then
    if p.group_wide then
      v_rest := coalesce(p_amount_fcfa, p.amount_fcfa);
      if v_rest is null or v_rest <= 0 or v_rest > private.order_group_balance(v_order.group_id) then
        raise exception 'Montant supérieur au reste à payer (% FCFA).', private.order_group_balance(v_order.group_id) using errcode = '22023';
      end if;
      -- L'équipe choisit les parties payées : leur reste doit faire exactement le montant lu (réponse du 29/12/2026).
      if p_parts is not null then
        if cardinality(p_parts) = 0 then
          raise exception 'Cochez au moins une partie.' using errcode = '22023';
        end if;
        if exists (select 1 from unnest(p_parts) x(id) where not exists (select 1 from public.orders o where o.id = x.id
                     and o.group_id = v_order.group_id and o.status <> 'cancelled' and private.order_due(o.id) > private.order_paid(o.id))) then
          raise exception 'Une partie cochée est annulée, déjà payée ou d''une autre commande.' using errcode = '22023';
        end if;
        select coalesce(sum(private.order_due(o.id) - private.order_paid(o.id)), 0) into v_due from public.orders o where o.id = any (p_parts);
        if v_due <> v_rest then
          raise exception 'Les parties cochées font % FCFA : cochez les parties qui font exactement %.', v_due, v_rest using errcode = '22023';
        end if;
      end if;
      for v_part in select o.id, o.part, private.order_due(o.id) - private.order_paid(o.id) as due from public.orders o
                    where o.group_id = v_order.group_id and o.status <> 'cancelled' and (p_parts is null or o.id = any (p_parts))
                    order by o.part loop
        continue when v_part.due <= 0 or v_rest <= 0;
        v_one := public.record_payment(v_part.id, least(v_part.due, v_rest), p.method,
          md5(p.id::text || ':' || v_part.part)::uuid, 'Capture vérifiée', null);
        v_rest := v_rest - least(v_part.due, v_rest);
        v_result := coalesce(v_result, v_one);
      end loop;
    else
    v_result := public.record_payment(p.order_id, coalesce(p_amount_fcfa, p.amount_fcfa), p.method, p.id,
                                      'Capture vérifiée', null);
    end if;
    update public.payment_proofs set status = 'validated', payment_id = (v_result ->> 'id')::uuid, part_ids = coalesce(p_parts, part_ids),
      amount_fcfa = coalesce(p_amount_fcfa, p.amount_fcfa), reviewed_by = auth.uid(), reviewed_at = now()
    where id = p_id;
    return v_result;
  end if;
  if v_reason is null then raise exception 'Indiquez le motif du refus.' using errcode = '22023'; end if;
  update public.payment_proofs set status = 'rejected', reject_reason = left(v_reason, 300),
    reviewed_by = auth.uid(), reviewed_at = now()
  where id = p_id;
  perform private.notify(v_order.owner_id, 'payment.proof_rejected',
    jsonb_build_object('numero', case when p.group_wide then coalesce(v_order.group_number, v_order.number) else v_order.number end, 'motif', v_reason),
    jsonb_build_object('route', '/commandes/' || v_order.id, 'order_id', v_order.id));
  return jsonb_build_object('status', 'rejected');
end;
$function$;

CREATE OR REPLACE FUNCTION public.submit_payment_proof(p_order_id uuid, p_method payment_method, p_amount_fcfa integer, p_image_path text, p_group boolean DEFAULT false, p_parts uuid[] DEFAULT NULL::uuid[])
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders;
  v_balance integer;
  v_group_balance integer;
  v_id uuid;
  u uuid;
begin
  select * into v_order from public.orders where id = p_order_id and owner_id = auth.uid();
  if not found then raise exception 'Commande introuvable.' using errcode = 'P0002'; end if;
  if v_order.status = 'cancelled' then raise exception 'Cette commande est annulée.' using errcode = '22023'; end if;
  if not coalesce((select value = 'true'::jsonb from public.app_settings where key = 'payments.proofs_enabled'), true) then
    raise exception 'L''envoi de captures n''est pas proposé par la boutique.' using errcode = '22023';
  end if;
  if p_method not in ('orange_money', 'moov_money') then
    raise exception 'Moyen de paiement mobile inconnu.' using errcode = '22023';
  end if;
  if coalesce(((select value from public.app_settings where key = 'payments.mobile_money') -> p_method::text ->> 'enabled')::boolean, false) is not true then
    raise exception 'Ce moyen de paiement n''est pas proposé par la boutique.' using errcode = '22023';
  end if;
  v_group_balance := private.order_group_balance(v_order.group_id)
    - coalesce((select sum(p.amount_fcfa) from public.payment_proofs p join public.orders g on g.id = p.order_id
                where g.group_id = v_order.group_id and p.status = 'pending'), 0);
  v_balance := case when coalesce(p_group, false) then v_group_balance else least(v_group_balance,
    private.order_due(v_order.id) - private.order_paid(p_order_id)
               - coalesce((select sum(amount_fcfa) from public.payment_proofs
                           where order_id = p_order_id and status = 'pending' and not group_wide), 0)) end;
  if p_amount_fcfa is null or p_amount_fcfa <= 0 then
    raise exception 'Indiquez le montant payé.' using errcode = '22023';
  end if;
  if p_amount_fcfa > v_balance then
    raise exception 'Montant supérieur au reste à payer (% FCFA).', greatest(v_balance, 0) using errcode = '22023';
  end if;
  if p_image_path is null or split_part(p_image_path, '/', 1) <> p_order_id::text then
    raise exception 'Capture manquante.' using errcode = '22023';
  end if;
  if p_parts is not null and exists (select 1 from unnest(p_parts) x(id)
                                     where not exists (select 1 from public.orders g where g.id = x.id and g.group_id = v_order.group_id
                                                         and g.status <> 'cancelled')) then
    raise exception 'Partie inconnue.' using errcode = '22023';
  end if;
  insert into public.payment_proofs (order_id, method, amount_fcfa, image_path, group_wide, part_ids)
  values (p_order_id, p_method, p_amount_fcfa, p_image_path, coalesce(p_group, false) and v_order.parts > 1,
          case when coalesce(p_group, false) and v_order.parts > 1 then nullif(p_parts, '{}') end) returning id into v_id;
  for u in select private.users_with_permission('payments.record') loop
    perform private.notify(u, 'team.payment_proof',
      jsonb_build_object('numero', case when p_group then coalesce(v_order.group_number, v_order.number) else v_order.number end, 'montant', p_amount_fcfa || ' FCFA',
                         'moyen', case p_method when 'orange_money' then 'Orange Money' else 'Moov Money' end),
      jsonb_build_object('route', '/admin/captures'));
  end loop;
  return v_id;
end;
$function$;

-- Statistiques du vendeur : ses commandes passées sur la période (hors annulées), articles seulement, retours déduits.
create or replace function public.my_shop_stats(p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
             o.items_total_fcfa - r.refunded as sales,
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
$$;
revoke all on function public.my_shop_stats(date, date) from public, anon;
grant execute on function public.my_shop_stats(date, date) to authenticated;

-- Soldes : la livraison des commandes terminées sort de l'argent des vendeurs (accord du 30/12/2026), ligne « Correction ».
do $$
declare v uuid;
begin
  for v in select distinct l.order_id from public.shop_ledger l join public.orders o on o.id = l.order_id where o.status = 'closed' and o.delivery_fee_fcfa > 0 loop
    perform private.sync_order_ledger(v, 'correction');
  end loop;
end;
$$;
