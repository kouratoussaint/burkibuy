-- Effacement des données de test (B93, accord du 30/12/2026 à 08:11).
--   * L'argent des commandes de test quitte le grand livre de la boutique (l'effacement était refusé par shop_ledger).
--   * Une commande est « de test » si tous les articles de l'achat, boutiques comprises, sont de test : une vraie vente
--     n'est plus jamais effacée. L'article de test qu'elle contient est gardé, retiré de la vente (archivé).
--   * Refus si la boutique a déjà demandé ou reçu cet argent : elle se retrouverait débitrice.
--   * Points de fidélité de ces commandes repris, points utilisés rendus.
create or replace function private.test_order_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select o.id from public.orders o
  where exists (select 1 from public.order_items i join public.products p on p.id = i.product_id where i.order_id = o.id and p.is_test)
    and not exists (select 1 from public.orders g join public.order_items i on i.order_id = g.id join public.products p on p.id = i.product_id
                    where g.group_id = o.group_id and not p.is_test)
$$;
revoke all on function private.test_order_ids() from public, anon, authenticated;

-- Le grand livre reste en ajout seul, sauf les lignes des commandes de test pendant leur effacement.
create or replace function private.ledger_is_append_only()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' and current_setting('burkibuy.test_purge', true) = 'on' and old.order_id in (select private.test_order_ids()) then
    return old;
  end if;
  raise exception 'Le grand livre ne se modifie pas : ajoutez une ligne de correction.' using errcode = '42501';
end;
$$;
revoke all on function private.ledger_is_append_only() from public, anon, authenticated;

create or replace function public.admin_purge_test_data(p_orders boolean default false, p_reviews boolean default false,
                                                        p_products boolean default false, p_categories boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[];
  v_shops uuid[] := '{}';
  v_orders integer := 0;
  v_reviews integer := 0;
  v_products integer := 0;
  v_kept_products integer := 0;
  v_categories integer := 0;
  v_skipped integer := 0;
  v_paths jsonb := '[]';
  v_order uuid;
  v_shop uuid;
  v_points integer;
  r record;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not (coalesce(p_orders, false) or coalesce(p_reviews, false) or coalesce(p_products, false)
          or coalesce(p_categories, false)) then
    raise exception 'Choisissez au moins une donnée à effacer.' using errcode = '22023';
  end if;
  if p_products and not p_orders and exists (select 1 from private.test_order_ids()) then
    raise exception 'Des commandes contiennent ces articles : cochez aussi « Commandes ».' using errcode = '22023';
  end if;

  if p_orders then
    -- Boutiques verrouillées : aucune demande de retrait ne passe pendant l'effacement.
    perform 1 from public.shops s
    where s.id in (select o.shop_id from public.orders o where o.id in (select private.test_order_ids())) order by s.id for update;
    select coalesce(array_agg(id), '{}') into v_ids from private.test_order_ids() id;
    for r in
      select s.id, s.name, x.total, x.test, x.n
      from (select l.shop_id, sum(l.amount_fcfa)::integer as total,
                   coalesce(sum(l.amount_fcfa) filter (where l.order_id = any (v_ids)), 0)::integer as test,
                   count(distinct l.order_id) filter (where l.order_id = any (v_ids)) as n
            from public.shop_ledger l group by l.shop_id) x
      join public.shops s on s.id = x.shop_id
      where x.n > 0
      order by s.name
    loop
      if r.test > 0 and r.total - r.test < 0 then
        raise exception '% a déjà demandé ou reçu l''argent de ces commandes : il lui manquerait %. Rien n''est effacé.',
          r.name, private.fcfa(r.test - r.total) using errcode = '22023';
      end if;
      v_shops := v_shops || r.id;
      perform private.log_shop('test_purge', r.id, jsonb_build_object('orders', r.n, 'amount_fcfa', r.test));
    end loop;
    -- Réservations encore actives rendues au stock avant l'effacement.
    foreach v_order in array v_ids loop
      for r in select * from private.order_reserved(v_order) loop
        perform private.stock_release(r.variant_id, r.quantity, v_order);
      end loop;
    end loop;
    -- Fidélité : points gagnés repris, points utilisés rendus.
    for r in select o.id, o.number, o.owner_id from public.orders o where o.id = any (v_ids) and o.owner_id is not null loop
      select coalesce(sum(points), 0) into v_points from public.loyalty_ledger where order_id = r.id and kind in ('earned', 'removed');
      if v_points > 0 then
        insert into public.loyalty_ledger (user_id, kind, points, order_id, label)
        values (r.owner_id, 'removed', -v_points, r.id, 'Points retirés : commande de test ' || r.number || ' effacée');
      end if;
      v_points := private.loyalty_order_net_used(r.id);
      if v_points > 0 then
        insert into public.loyalty_ledger (user_id, kind, points, order_id, label)
        values (r.owner_id, 'refunded', v_points, r.id, 'Points rendus : commande de test ' || r.number || ' effacée');
      end if;
    end loop;
    perform set_config('burkibuy.test_purge', 'on', true);
    delete from public.shop_ledger where order_id = any (v_ids);
    perform set_config('burkibuy.test_purge', 'off', true);
    delete from public.notifications where data ->> 'order_id' = any (select x::text from unnest(v_ids) x);
    delete from public.orders where id = any (v_ids);
    get diagnostics v_orders = row_count;
  end if;

  if p_reviews then
    delete from public.product_reviews rv using public.products p where p.id = rv.product_id and p.is_test;
    get diagnostics v_reviews = row_count;
  end if;

  if p_products then
    -- Vendu avec un vrai article : gardé pour l'historique de cette vente, mais plus en vente.
    update public.products p set status = 'archived'
    where p.is_test and p.status <> 'archived' and exists (select 1 from public.order_items i where i.product_id = p.id);
    select count(*) into v_kept_products from public.products p
    where p.is_test and exists (select 1 from public.order_items i where i.product_id = p.id);
    select coalesce(jsonb_agg(m.path), '[]') into v_paths
    from public.product_media m join public.products p on p.id = m.product_id
    where p.is_test and not exists (select 1 from public.order_items i where i.product_id = p.id);
    perform set_config('burkibuy.test_purge', 'on', true);
    delete from public.products p where p.is_test and not exists (select 1 from public.order_items i where i.product_id = p.id);
    get diagnostics v_products = row_count;
    perform set_config('burkibuy.test_purge', 'off', true);
  end if;

  if p_categories then
    -- Des sous-catégories vers les catégories mères ; une catégorie qui contient encore des articles est gardée.
    loop
      delete from public.categories c
      where c.is_test
        and not exists (select 1 from public.products x where x.category_id = c.id)
        and not exists (select 1 from public.categories k where k.parent_id = c.id);
      get diagnostics v_skipped = row_count;
      exit when v_skipped = 0;
      v_categories := v_categories + v_skipped;
    end loop;
    select count(*) into v_skipped from public.categories where is_test;
  end if;

  -- Une boutique bloquée par des ventes de test rouvre.
  foreach v_shop in array v_shops loop
    perform private.check_shop_debt(v_shop);
  end loop;

  return jsonb_build_object('orders', v_orders, 'reviews', v_reviews, 'products', v_products, 'kept_products', v_kept_products,
                            'categories', v_categories, 'kept_categories', v_skipped, 'media_paths', v_paths);
end;
$$;
revoke all on function public.admin_purge_test_data(boolean, boolean, boolean, boolean) from public, anon;
grant execute on function public.admin_purge_test_data(boolean, boolean, boolean, boolean) to authenticated;
