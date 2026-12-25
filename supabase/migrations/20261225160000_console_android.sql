-- Place de marché dans la console Android (maquettes V1-A validées le 25/12/2026 à 12:37), et invitation obligatoire (B20).

-- Un vendeur se retrouve aussi par son identifiant (ouverture depuis un signalement).
create or replace function public.admin_shops(p_search text default null, p_filter text default 'all', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
    'items', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select s.id, s.name, s.seller_type, s.city, s.district, s.status, s.is_platform, s.pickup_enabled, s.logo_path, s.created_at,
             s.verified_at is not null as verified,
             exists (select 1 from public.shop_badge_requests b where b.shop_id = s.id and b.status = 'pending') as badge_pending,
             nullif(concat_ws(' ', p.last_name, p.first_name), '') as owner_name, v.whatsapp_e164 as whatsapp,
             v.commission_rate as own_rate, v.suspended_reason,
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
$$;

-- Tous les signalements : les plus récents d'abord ; à traiter : les plus anciens d'abord.
create or replace function public.admin_shop_reports(p_open_only boolean default true)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_permission('shops.read');
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select r.id, r.reason, r.details, r.status, r.created_at, r.handled_at,
           s.id as shop_id, s.name as shop_name, s.status as shop_status, s.verified_at is not null as shop_verified,
           s.is_platform as shop_is_platform, private.product_thumb(p.id) as product_thumb,
           p.id as product_id, p.name as product_name, p.price_fcfa as product_price, p.status as product_status
    from public.shop_reports r
    join public.shops s on s.id = r.shop_id
    left join public.products p on p.id = r.product_id
    where not coalesce(p_open_only, true) or r.status = 'open'
    order by case when coalesce(p_open_only, true) then r.created_at end, r.created_at desc limit 500) x);
end;
$$;

-- La durée de lecture d'une pièce est montrée à la personne qui contrôle.
create or replace function public.admin_badge_requests()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_permission('shops.verify');
  return (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'shop_id', s.id, 'shop_name', s.name, 'city', s.city,
      'seller_type', b.seller_type, 'legal_name', b.legal_name, 'rccm', b.rccm, 'ifu', b.ifu, 'created_at', b.created_at,
      'document_minutes', greatest(private.setting_int('marketplace.document_minutes', 10), 1),
      'owner_name', nullif(concat_ws(' ', p.last_name, p.first_name), ''), 'whatsapp', v.whatsapp_e164,
      'documents', (select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind) order by d.kind)
                    from public.shop_documents d where d.request_id = b.id)) order by b.created_at), '[]')
    from public.shop_badge_requests b
    join public.shops s on s.id = b.shop_id
    join public.shop_private v on v.shop_id = s.id
    left join public.profiles p on p.id = s.owner_id
    where b.status = 'pending');
end;
$$;

-- Un premier rôle ne se donne plus directement : la personne accepte d'abord son invitation.
CREATE OR REPLACE FUNCTION public.set_user_roles(p_user_id uuid, p_role_codes text[])
 RETURNS SETOF text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_actor      uuid := auth.uid();
  v_codes      text[] := coalesce(p_role_codes, '{}');
  v_unknown    text;
  v_super_id   uuid;
  v_had_super  boolean;
  v_gets_super boolean;
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;

  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Utilisateur inconnu.' using errcode = 'P0002';
  end if;

  -- B20 : on entre dans l'équipe par une invitation acceptée, jamais d'office.
  if cardinality(v_codes) > 0 and not exists (select 1 from public.user_roles where user_id = p_user_id) then
    raise exception 'Cette personne ne fait pas partie de l''équipe : envoyez-lui une invitation.' using errcode = '22023';
  end if;

  select c into v_unknown
  from unnest(v_codes) as c
  where c not in (select code from public.roles)
  limit 1;
  if v_unknown is not null then
    raise exception 'Rôle inconnu : %', v_unknown using errcode = '22023';
  end if;

  select id into v_super_id from public.roles where code = 'super_admin';
  v_had_super  := exists (select 1 from public.user_roles where user_id = p_user_id and role_id = v_super_id);
  v_gets_super := 'super_admin' = any (v_codes);

  -- Seul un super administrateur peut accorder ou retirer le rôle super_admin.
  if v_had_super is distinct from v_gets_super then
    if not exists (select 1 from public.user_roles where user_id = v_actor and role_id = v_super_id) then
      raise exception 'Seul un super administrateur peut modifier ce rôle.' using errcode = '42501';
    end if;
  end if;

  -- S1 (F2) : hors super administrateur, un rôle ne se donne ou ne se retire que si l'on a toutes ses permissions.
  if not private.is_super_admin() then
    select r.code into v_unknown
    from public.roles r
    where (r.code = any (v_codes)) is distinct from
          exists (select 1 from public.user_roles x where x.user_id = p_user_id and x.role_id = r.id)
      and exists (select 1 from public.role_permissions rp
                  where rp.role_id = r.id and not private.has_permission(rp.permission_code))
    order by r.code
    limit 1;
    if v_unknown is not null then
      raise exception 'Le rôle « % » a des permissions que vous n''avez pas : seul un super administrateur peut le donner ou le retirer.', v_unknown
        using errcode = '42501';
    end if;
  end if;

  -- La plateforme garde toujours au moins un super administrateur actif.
  if v_had_super and not v_gets_super and not exists (
    select 1
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where ur.role_id = v_super_id and ur.user_id <> p_user_id and p.status = 'active'
  ) then
    raise exception 'Impossible de retirer le dernier super administrateur.' using errcode = '22023';
  end if;

  delete from public.user_roles ur
  using public.roles r
  where ur.role_id = r.id and ur.user_id = p_user_id and r.code <> all (v_codes);

  insert into public.user_roles (user_id, role_id, granted_by)
  select p_user_id, r.id, v_actor
  from public.roles r
  where r.code = any (v_codes)
  on conflict (user_id, role_id) do nothing;

  return query
    select r.code from public.user_roles ur join public.roles r on r.id = ur.role_id
    where ur.user_id = p_user_id order by r.code;
end;
$$;
