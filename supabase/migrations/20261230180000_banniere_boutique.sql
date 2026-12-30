-- Page d'une boutique épurée et bannière de boutique (B97, maquettes B5 validées le 30/12/2026 à 10:42).
--  * shops.banner_path : une image large par boutique, posée par son vendeur, en ligne tout de suite (comme les articles).
--  * Réglages : afficher les bannières ; réserver les bannières aux boutiques vérifiées. Coupé : gardées, plus visibles.
--  * L'équipe (shops.manage) retire une bannière avec un motif envoyé au vendeur ; c'est noté dans l'historique.
--  * La colonne n'est pas lisible directement : les réglages décident dans site_shop, my_shop et admin_shops.
alter table public.shops add column banner_path text check (banner_path ~ '^boutiques/[0-9a-f-]{36}/[A-Za-z0-9._-]+$');
comment on column public.shops.banner_path is 'Bannière de la boutique (3 pour 1). Lue par site_shop, selon les réglages.';

insert into private.setting_specs (key, kind, is_public, label) values
  ('marketplace.banners_enabled', 'boolean', true, 'Bannières des boutiques'),
  ('marketplace.banners_verified_only', 'boolean', true, 'Bannières réservées aux boutiques vérifiées');
insert into public.app_settings (key, value, is_public) values
  ('marketplace.banners_enabled', 'true', true), ('marketplace.banners_verified_only', 'false', true);

insert into public.notification_templates (code, category, audience, title_tpl, body_tpl, push_body_tpl, description) values
  ('shop.banner_removed', 'account', 'client', 'Votre bannière a été retirée', '{{boutique}} : bannière retirée par BurkiBuy. Motif : {{motif}} Vous pouvez en ajouter une autre.',
   'La bannière de votre boutique a été retirée.', 'Vendeur : bannière retirée, avec le motif (B97)');

create function private.shop_banner_allowed(p_verified_at timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.setting_on('marketplace.banners_enabled')
         and (p_verified_at is not null or not private.setting_on('marketplace.banners_verified_only'));
$$;
revoke all on function private.shop_banner_allowed(timestamptz) from public, anon, authenticated;

-- Anciens fichiers effacés : logo et bannière.
create or replace function private.shop_logo_erased()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.logo_path is not null and old.logo_path is distinct from new.logo_path then
    insert into private.pending_file_erasure (bucket, path) values ('catalog-public', old.logo_path) on conflict do nothing;
  end if;
  if old.banner_path is not null and old.banner_path is distinct from new.banner_path then
    insert into private.pending_file_erasure (bucket, path) values ('catalog-public', old.banner_path) on conflict do nothing;
  end if;
  return new;
end;
$$;
drop trigger shops_logo_erased on public.shops;
create trigger shops_logo_erased after update of logo_path, banner_path on public.shops
  for each row execute function private.shop_logo_erased();

create function public.admin_remove_shop_banner(p_shop_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reason text := nullif(btrim(p_reason), '');
  v_shop public.shops;
begin
  perform private.require_permission('shops.manage');
  if v_reason is null or char_length(v_reason) > 300 then
    raise exception 'Indiquez le motif (300 caractères au plus).' using errcode = '22023';
  end if;
  if v_reason !~ '[.!?]$' then v_reason := v_reason || '.'; end if;
  select * into v_shop from public.shops where id = p_shop_id for update;
  if v_shop.banner_path is null then
    raise exception 'Cette boutique n''a pas de bannière.' using errcode = '22023';
  end if;
  update public.shops set banner_path = null where id = p_shop_id;
  perform private.log_shop('banner_removed', p_shop_id, jsonb_build_object('reason', v_reason));
  if v_shop.owner_id is not null then
    perform private.notify(v_shop.owner_id, 'shop.banner_removed', jsonb_build_object('boutique', v_shop.name, 'motif', v_reason),
      jsonb_build_object('shop_id', p_shop_id));
  end if;
end;
$$;
revoke all on function public.admin_remove_shop_banner(uuid, text) from public, anon;
grant execute on function public.admin_remove_shop_banner(uuid, text) to authenticated;

CREATE OR REPLACE FUNCTION public.update_shop(p_shop_id uuid, p_changes jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop public.shops;
  v_min integer := private.setting_int('returns.window_days', 7);
  v_max integer := least(greatest(private.setting_int('marketplace.return_days_max', 90), v_min), 365);
  v_days integer;
  v_logo text;
  v_banner text;
begin
  perform private.require_shop(p_shop_id);
  if p_changes is null or jsonb_typeof(p_changes) <> 'object'
     or exists (select 1 from jsonb_object_keys(p_changes) k
                where k not in ('name', 'description', 'city', 'district', 'pickup_enabled', 'return_days', 'logo_path', 'banner_path', 'whatsapp')) then
    raise exception 'Modification inconnue.' using errcode = '22023';
  end if;
  select * into v_shop from public.shops where id = p_shop_id for update;
  if p_changes ? 'name' then
    v_shop.name := private.check_shop_name(p_changes ->> 'name');
    if exists (select 1 from public.shops where lower(name) = lower(v_shop.name) and status <> 'closed' and id <> p_shop_id) then
      raise exception 'Une boutique porte déjà ce nom.' using errcode = '22023';
    end if;
  end if;
  if p_changes ? 'city' then
    if coalesce(btrim(p_changes ->> 'city'), '') = '' then
      raise exception 'Indiquez votre ville.' using errcode = '22023';
    end if;
    v_shop.city := btrim(p_changes ->> 'city');
  end if;
  if p_changes ? 'return_days' then
    v_days := (p_changes ->> 'return_days')::integer;
    if v_days is not null and (v_days < v_min or v_days > v_max) then
      raise exception 'Le délai de retour doit être compris entre % et % jours.', v_min, v_max using errcode = '22023';
    end if;
    v_shop.return_days := v_days;
  end if;
  if coalesce((p_changes ->> 'pickup_enabled')::boolean, false) and not private.setting_on('marketplace.pickup_enabled') then
    raise exception 'Le retrait chez le vendeur n''est pas proposé pour le moment.' using errcode = '22023';
  end if;
  if p_changes ? 'logo_path' then
    v_logo := p_changes ->> 'logo_path';
    if v_logo is not null and (v_logo !~ ('^boutiques/' || p_shop_id::text || '/[A-Za-z0-9._-]+$')
       or not exists (select 1 from storage.objects o where o.bucket_id = 'catalog-public' and o.name = v_logo)) then
      raise exception 'Logo introuvable : envoyez-le de nouveau.' using errcode = '22023';
    end if;
    v_shop.logo_path := v_logo;
  end if;
  if p_changes ? 'banner_path' then
    v_banner := p_changes ->> 'banner_path';
    if v_banner is not null then
      if not private.setting_on('marketplace.banners_enabled') then
        raise exception 'Les bannières ne sont pas proposées pour le moment.' using errcode = '22023';
      end if;
      if not private.shop_banner_allowed(v_shop.verified_at) then
        raise exception 'Les bannières sont réservées aux boutiques vérifiées. Demandez votre badge.' using errcode = '22023';
      end if;
      if v_banner !~ ('^boutiques/' || p_shop_id::text || '/[A-Za-z0-9._-]+$')
         or not exists (select 1 from storage.objects o where o.bucket_id = 'catalog-public' and o.name = v_banner) then
        raise exception 'Bannière introuvable : envoyez-la de nouveau.' using errcode = '22023';
      end if;
    end if;
    v_shop.banner_path := v_banner;
  end if;
  if p_changes ? 'whatsapp' then
    if coalesce(p_changes ->> 'whatsapp', '') !~ '^\+[1-9][0-9]{7,14}$' then
      raise exception 'Numéro WhatsApp invalide.' using errcode = '22023';
    end if;
    update public.shop_private set whatsapp_e164 = p_changes ->> 'whatsapp' where shop_id = p_shop_id;
  end if;
  update public.shops
  set name = v_shop.name,
      city = v_shop.city,
      return_days = v_shop.return_days,
      logo_path = v_shop.logo_path,
      banner_path = v_shop.banner_path,
      description = case when p_changes ? 'description' then nullif(btrim(p_changes ->> 'description'), '') else description end,
      district = case when p_changes ? 'district' then nullif(btrim(p_changes ->> 'district'), '') else district end,
      pickup_enabled = case when p_changes ? 'pickup_enabled' then coalesce((p_changes ->> 'pickup_enabled')::boolean, false)
                            else pickup_enabled end
  where id = p_shop_id;
end;
$function$;

CREATE OR REPLACE FUNCTION private.close_shop(p_shop_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if exists (select 1 from public.order_items i
             join public.products p on p.id = i.product_id
             join public.orders o on o.id = i.order_id
             where p.shop_id = p_shop_id and private.order_is_open(o.status)) then
    raise exception 'Il reste des commandes en cours dans votre boutique : terminez-les avant de la fermer.'
      using errcode = '22023';
  end if;
  if exists (select 1 from public.shop_payouts where shop_id = p_shop_id and status = 'requested')
     or (select b.available + b.pending from private.shop_balance(p_shop_id) b) > 0 then
    raise exception 'Il vous reste de l''argent à recevoir : masquez vos articles et faites votre demande de retrait avant de fermer la boutique.' using errcode = '22023';
  end if;
  if (select b.debt from private.shop_balance(p_shop_id) b) > 0 then
    raise exception 'Réglez d''abord la somme due à BurkiBuy.' using errcode = '22023';
  end if;
  delete from public.shop_documents where shop_id = p_shop_id;
  delete from public.shop_payout_accounts where shop_id = p_shop_id;
  update public.products set status = 'archived', hidden_by_shop = false where shop_id = p_shop_id and status <> 'archived';
  delete from public.shop_badge_requests where shop_id = p_shop_id;
  update public.shop_private set whatsapp_e164 = null where shop_id = p_shop_id;
  update public.shops set status = 'closed', logo_path = null, banner_path = null, verified_at = null where id = p_shop_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_shop()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'id', s.id, 'name', s.name, 'description', s.description, 'seller_type', s.seller_type, 'city', s.city,
    'district', s.district, 'logo_path', s.logo_path, 'banner_path', s.banner_path,
    'banner_state', case when private.shop_banner_allowed(s.verified_at) then 'on'
                         when private.setting_on('marketplace.banners_enabled') then 'verified_only' else 'off' end, 'pickup_enabled', s.pickup_enabled, 'cod_enabled', s.cod_enabled, 'return_days', s.return_days,
    'return_days_common', private.setting_int('returns.window_days', 7),
    'return_days_max', private.setting_int('marketplace.return_days_max', 90),
    'status', s.status, 'verified', s.verified_at is not null, 'created_at', s.created_at,
    'suspended_reason', case when s.status = 'suspended' then v.suspended_reason end,
    'whatsapp', v.whatsapp_e164, 'debt_blocked', v.debt_blocked_at is not null,
    'commission_rate', private.shop_commission_rate(s.id),
    'badge', (select jsonb_build_object('status', b.status, 'reason', b.reason, 'created_at', b.created_at)
              from public.shop_badge_requests b where b.shop_id = s.id order by b.created_at desc limit 1))
  from public.shops s
  join public.shop_private v on v.shop_id = s.id
  where s.owner_id = (select auth.uid()) and s.status <> 'closed';
$function$;

CREATE OR REPLACE FUNCTION public.admin_shops(p_search text DEFAULT NULL::text, p_filter text DEFAULT 'all'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_search text := nullif(btrim(p_search), '');
begin
  perform private.require_permission('shops.read');
  if p_filter is null or p_filter not in ('all', 'open', 'badge_pending', 'suspended', 'closed') then
    raise exception 'Filtre inconnu.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'counts', (select jsonb_build_object('all', count(*) filter (where s.status <> 'closed'),
                 'open', count(*) filter (where s.status = 'open'), 'suspended', count(*) filter (where s.status = 'suspended'),
                 'closed', count(*) filter (where s.status = 'closed'),
                 'badge_pending', count(*) filter (where exists (select 1 from public.shop_badge_requests b
                                                                 where b.shop_id = s.id and b.status = 'pending')))
               from public.shops s),
    'general_rate', (select commission_rate from private.marketplace),
    'cod_count', (select count(*) from public.shops where cod_enabled and status <> 'closed'),
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select s.id, s.name, s.seller_type, s.city, s.district, s.status, s.is_platform, s.pickup_enabled, s.cod_enabled, s.logo_path, s.banner_path, s.created_at,
             s.verified_at is not null as verified,
             exists (select 1 from public.shop_badge_requests b where b.shop_id = s.id and b.status = 'pending') as badge_pending,
             nullif(concat_ws(' ', p.last_name, p.first_name), '') as owner_name, v.whatsapp_e164 as whatsapp,
             v.commission_rate as own_rate, v.suspended_reason, v.carrier, v.debt_blocked_at is not null as debt_blocked,
             (select b.debt from private.shop_balance(s.id) b) as debt_fcfa,
             (select count(*) from public.products pr where pr.shop_id = s.id and pr.status = 'published') as products_online,
             (select count(*) from public.shop_reports r where r.shop_id = s.id and r.status = 'open') as open_reports
      from public.shops s
      join public.shop_private v on v.shop_id = s.id
      left join public.profiles p on p.id = s.owner_id
      where case p_filter when 'all' then s.status <> 'closed'
                          when 'badge_pending' then exists (select 1 from public.shop_badge_requests b
                                                            where b.shop_id = s.id and b.status = 'pending')
                          else s.status = p_filter end
        and (v_search is null or strpos(lower(concat_ws(' ', s.name, s.city, p.last_name, p.first_name, v.whatsapp_e164, s.id)),
                                        lower(v_search)) > 0)
      order by s.is_platform desc, s.created_at desc
      limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0)) x));
end;
$function$;

CREATE OR REPLACE FUNCTION private.shop_history(p_shop_id uuid, p_limit integer)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(to_jsonb(h) order by h.at desc), '[]') from (
    select * from (
      select s.created_at as at, 'opened'::text as kind, null::jsonb as data, s.owner_id as actor
      from public.shops s where s.id = p_shop_id
      union all
      select a.created_at, case a.action when 'update' then 'status' else a.action end,
             case a.action when 'update' then jsonb_build_object('from', a.before ->> 'status', 'to', a.after ->> 'status')
                           else a.after end,
             a.actor_id
      from private.audit_logs a
      where a.entity = 'public.shops' and a.entity_id = p_shop_id::text
        and (a.action in ('commission', 'cod', 'carrier', 'debt_blocked', 'debt_reopened', 'badge_approved',
                          'badge_rejected', 'badge_request', 'banner_removed')
             or (a.action = 'update' and a.before ->> 'status' is distinct from a.after ->> 'status'))
      union all
      select p.decided_at, 'payout_paid', jsonb_build_object('amount_fcfa', p.amount_fcfa, 'number', p.number), p.decided_by
      from public.shop_payouts p where p.shop_id = p_shop_id and p.status = 'paid'
      union all
      select t.decided_at, 'settlement', jsonb_build_object('amount_fcfa', t.amount_fcfa), t.decided_by
      from public.shop_settlements t where t.shop_id = p_shop_id and t.status = 'accepted'
    ) e
    order by e.at desc
    limit greatest(coalesce(p_limit, 50), 1)
  ) x
  cross join lateral (
    select x.at, x.kind, x.data, nullif(concat_ws(' ', pr.last_name, pr.first_name), '') as by
    from (select 1) one left join public.profiles pr on pr.id = x.actor
  ) h
$function$;

CREATE OR REPLACE FUNCTION public.site_shop(p_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select x.card || jsonb_build_object(
    'banner', case when private.shop_banner_allowed(s.verified_at) then s.banner_path end,
    'description', s.description, 'is_platform', s.is_platform,
    'return_days', greatest(private.setting_int('returns.window_days', 7), coalesce(s.return_days, 0)),
    'rayons', (select coalesce(jsonb_agg(private.site_category(c.id) || jsonb_build_object('count', c.n, 'parent', c.parent) order by c.n desc), '[]')
               from (select i.category_id as id, count(*) as n, max(pc.slug) as parent
                     from private.site_items(null, null, array[p_id]) i
                     join public.categories cc on cc.id = i.category_id left join public.categories pc on pc.id = cc.parent_id
                     where i.category_id is not null group by i.category_id) c),
    'groups', (select coalesce(jsonb_agg(private.site_category(g.id) || jsonb_build_object('count', g.n) order by g.position, g.name), '[]')
               from (select r.id, r.position, r.name, count(*) as n from private.site_items(null, null, array[p_id]) i
                     join public.categories c on c.id = i.category_id join public.categories r on r.id = coalesce(c.parent_id, c.id)
                     group by r.id) g),
    'avis', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
               select r.id, r.rating, r.comment, r.created_at, r.reply, private.reply_author(r) as reply_by, private.review_author(r.user_id, r.anonymous) as author, private.review_initials(r.user_id) as initials, private.review_avatar(r) as avatar, p.name as product, p.slug
               from public.product_reviews r join public.products p on p.id = r.product_id
               where p.shop_id = p_id and r.status = 'visible' and private.product_is_public(p.id)
               order by r.created_at desc limit 30) r))
  from private.site_shops(array[p_id]) x join public.shops s on s.id = x.id;
$function$;
