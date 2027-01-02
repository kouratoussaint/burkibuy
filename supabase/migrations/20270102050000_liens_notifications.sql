-- Notifications touchées (audit demandé par Toussaint le 02/01/2027 à 12:08) : chacune ouvre l'élément dont elle parle.

-- Écran d'une notification qui n'en avait pas, ou dont l'écran était trop général.
create or replace function private.notice_data(p_code text, p_data jsonb) returns jsonb language sql immutable set search_path to '' as $$
  select coalesce(p_data, '{}') || case
    -- Le retour lui-même, et non la commande.
    when p_code in ('return.decided', 'return.received', 'return.done') and p_data ? 'return_id' then jsonb_build_object('route', '/profil/retours/' || (p_data ->> 'return_id'))
    -- L'article lui-même, et non la liste.
    when p_code in ('shop.low_stock', 'shop.product_withdrawn') and p_data ? 'product_id' then jsonb_build_object('route', '/ma-boutique/article/' || (p_data ->> 'product_id'))
    when p_data ? 'route' then '{}'
    when p_code in ('shop.badge_approved', 'shop.badge_rejected') then '{"route": "/ma-boutique/badge"}'
    when p_code = 'shop.banner_removed' then '{"route": "/ma-boutique/banniere"}'
    when p_code like 'shop.%' then '{"route": "/ma-boutique"}'
    when p_code = 'team.customer.created' then '{"route": "/admin/clients"}'
    when p_code = 'team.invitation' then '{"route": "/accueil?onglet=compte"}'
    else '{}' end::jsonb $$;
revoke all on function private.notice_data(text, jsonb) from public;

do $$
declare f record; d text;
begin
  d := pg_get_functiondef('private.notify(uuid, text, jsonb, jsonb, text)'::regprocedure);
  if position($q$          coalesce(p_data, '{}'))$q$ in d) = 0 then raise exception 'notify : texte attendu absent'; end if;
  execute replace(d, $q$          coalesce(p_data, '{}'))$q$, '          private.notice_data(p_code, p_data))');
  -- Nouveau client : sa fiche.
  for f in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public', 'private') and p.proname in ('on_new_customer', 'on_guest_upgraded') loop
    execute replace(pg_get_functiondef(f.oid), $q$'team.customer.created', '{}', '{}')$q$, $q$'team.customer.created', '{}', jsonb_build_object('route', '/admin/clients/' || new.id))$q$);
  end loop;
  -- Offre du jour : l'article annoncé, même si une autre promo devient meilleure entre-temps. Une seule nouveauté : l'article.
  d := pg_get_functiondef('private.daily_message(text, date, uuid)'::regprocedure);
  d := replace(d, $q$'route', '/offre-du-jour', 'product_id'$q$, $q$'route', '/offre-du-jour?article=' || i.id, 'product_id'$q$);
  d := replace(d, $q$'route', '/decouvrir/nouveautes', 'product_id'$q$, $q$'route', case when n = 1 then '/boutique/produit/' || i.id else '/decouvrir/nouveautes' end, 'product_id'$q$);
  execute d;
  execute replace(pg_get_functiondef('private.send_daily()'::regprocedure), $q$(m ->> 'route') || '?rdv=' || s.id$q$,
    $q$(m ->> 'route') || case when m ->> 'route' like '%?%' then '&' else '?' end || 'rdv=' || s.id$q$);
end $$;

drop function public.daily_offer();
create function public.daily_offer(p_article uuid default null) returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce((select jsonb_build_object('product_id', i.id, 'card', private.site_card(i), 'ends_at', i.ends_at,
      'others', (select count(*) from private.site_items() x where x.on_promo and x.in_stock and x.id <> i.id))
    from (select 1 as rang, a.* from private.site_items(null, array[p_article]) a where p_article is not null and a.on_promo and a.in_stock
          union all select 2, d.* from private.daily_deal(private.faso_day()) d) z
    cross join lateral (select s.* from private.site_items(null, array[z.id]) s) i order by z.rang limit 1), '{"product_id": null, "others": 0}');
$$;
revoke all on function public.daily_offer(uuid) from public;
grant execute on function public.daily_offer(uuid) to anon, authenticated;

-- Notifications déjà reçues : même correction dans la liste de l'application.
update public.notifications set data = private.notice_data(template_code, data) where data is distinct from private.notice_data(template_code, data);
