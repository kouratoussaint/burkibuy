-- Modifier un article depuis la console (B96, signalé le 30/12/2026 à 09:49).
-- Un membre de l'équipe qui ouvrait dans la console l'article d'une boutique voyait « Produit enregistré » alors que rien
-- n'était changé : la règle RLS écartait la ligne sans erreur. Désormais il peut le modifier si l'article est « de test »,
-- si la boutique est la sienne, ou si « L'équipe modifie leurs articles » est activé (réglage inchangé, coupé).
create or replace function private.can_edit_product(p_product_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case when p.id is null then private.has_permission('catalog.manage')
              else (private.has_permission('catalog.manage') and (p.is_test or private.staff_edits_shop(p.shop_id))) or private.owns_shop(p.shop_id) end
  from (select 1) one left join public.products p on p.id = p_product_id;
$$;

drop policy "products: modification catalog.manage" on public.products;
create policy "products: modification catalog.manage" on public.products for update to authenticated
  using ((select private.has_permission('catalog.manage'))
         and (is_test or private.staff_edits_shop(shop_id) or shop_id in (select private.my_shop_ids())))
  with check ((select private.has_permission('catalog.manage'))
         and (is_test or private.staff_edits_shop(shop_id) or shop_id in (select private.my_shop_ids())));

-- Aperçu : « Ouvrir l'article » seulement si la personne peut le modifier.
CREATE OR REPLACE FUNCTION public.peek(p_kind text, p_id uuid, p_side text DEFAULT 'client'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_team boolean := p_side = 'team';
  v_mine uuid := case when p_side = 'shop' then private.my_shop_id() end;
  v_id uuid := p_id;
  o public.orders;
  v jsonb;
begin
  if coalesce(p_side, '') not in ('team', 'shop', 'client') or coalesce(p_kind, '') not in ('product', 'shop', 'order', 'customer') then
    raise exception 'Aperçu inconnu.' using errcode = '22023';
  end if;
  if v_team and not (private.has_permission('orders.read') or private.has_permission('customers.read') or private.has_permission('catalog.manage')
      or private.has_permission('stock.read') or private.has_permission('payments.record') or private.has_permission('deliveries.manage')
      or private.has_permission('stats.read') or private.has_permission('shops.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;

  if p_kind = 'product' then
    select jsonb_build_object('id', p.id, 'slug', p.slug, 'name', p.name, 'thumb', private.product_thumb(p.id),
             'price_fcfa', coalesce(i.price, p.price_fcfa), 'regular_fcfa', coalesce(i.regular, p.price_fcfa), 'varies', coalesce(i.varies, false),
             'rating', i.rating, 'reviews', coalesce(i.reviews, 0), 'in_stock', coalesce(i.in_stock, false), 'online', i.id is not null,
             'shop', s.name, 'shop_id', s.id, 'verified', s.verified_at is not null, 'city', s.city)
           || case when v_team or p.shop_id = v_mine then jsonb_build_object('sold', coalesce(i.sold, 0), 'status', p.status,
                'stock', (select k.on_hand - k.reserved from public.product_stock k where k.product_id = p.id),
                'can_open', private.can_edit_product(p.id)) else '{}'::jsonb end
      into v
    from public.products p join public.shops s on s.id = coalesce(p.shop_id, '00000000-0000-4000-8000-000000000001')
    left join private.site_items(null, array[p_id]) i on i.id = p.id
    where p.id = p_id and (v_team or p.shop_id = v_mine or i.id is not null);
    return v;
  end if;

  if p_kind = 'order' then
    select * into o from public.orders x where x.id = p_id
      and (v_team or (x.shop_id = v_mine and x.released_at is not null) or (p_side = 'client' and x.owner_id = v_uid));
    if not found then return null; end if;
    if v_team then return public.admin_order_peek(p_id); end if;
    v := private.order_peek_json(p_id) - 'customer_id' || jsonb_build_object('can_open', true);
    if p_side = 'shop' then  -- l'argent des articles, sans la livraison
      v := v || jsonb_build_object('total_fcfa', private.order_due(p_id), 'customer', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client'));
    end if;
    return v;
  end if;

  if p_kind = 'customer' then
    if v_team then
      if exists (select 1 from public.profiles where id = p_id) then return public.admin_customer_peek(p_id, null); end if;
      return public.admin_customer_peek(null, p_id);
    end if;
    -- Vendeur : ce client dans sa boutique seulement, sans téléphone (les coordonnées restent sur la commande en cours).
    select * into o from public.orders x where x.id = p_id and x.shop_id = v_mine and x.released_at is not null;
    if not found then return null; end if;
    return (select jsonb_build_object('name', coalesce(nullif(private.person_name(o.owner_id), ''), 'Client'), 'city', o.address ->> 'city',
              'since', min(x.created_at), 'can_open', false,
              'stats', jsonb_build_object('orders_count', count(*),
                'ordered_fcfa', coalesce(sum(x.items_total_fcfa) filter (where x.status <> 'cancelled'), 0)),
              'reviews_count', (select count(*) from public.product_reviews r join public.products p on p.id = r.product_id
                                where p.shop_id = v_mine and r.user_id = o.owner_id and not r.anonymous))
            from public.orders x where x.shop_id = v_mine and x.owner_id = o.owner_id and x.released_at is not null);
  end if;

  if not exists (select 1 from public.shops where id = v_id) then
    select x.shop_id into v_id from public.orders x where x.id = p_id
      and (v_team or x.shop_id = v_mine or (p_side = 'client' and x.owner_id = v_uid));
  end if;
  select c.card || case when v_team then jsonb_build_object('status', s.status, 'can_open', private.has_permission('shops.read')) else '{}'::jsonb end
    into v from public.shops s join private.site_shops(array[v_id]) c on c.id = s.id where s.id = v_id;
  if v is null and v_team then  -- boutique suspendue ou fermée
    select jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'logo_path', s.logo_path, 'verified', s.verified_at is not null,
             'products', (select count(*) from public.products p where p.shop_id = s.id and p.status = 'published'), 'status', s.status,
             'created_at', s.created_at, 'can_open', private.has_permission('shops.read')) into v
    from public.shops s where s.id = v_id;
  end if;
  return v;
end;
$function$;
