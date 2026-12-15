-- =============================================================================
-- Jalon 7 · Lot 7.2 — Meilleures ventes (accueil façon AliExpress, D20)
-- Quantités commandées par article publié sur une période (90 jours par défaut), commandes annulées
-- exclues. Seuls des totaux par article sont exposés (aucune donnée de client) : lecture publique.
-- =============================================================================
create or replace function public.shop_best_sellers(p_days integer default 90, p_limit integer default 20)
returns table (product_id uuid, quantity bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select i.product_id, sum(i.quantity)::bigint
  from public.order_items i
  join public.orders o on o.id = i.order_id
  where o.status <> 'cancelled'
    and o.created_at >= now() - make_interval(days => least(greatest(coalesce(p_days, 90), 1), 365))
    and private.product_is_public(i.product_id)
  group by i.product_id
  order by 2 desc, 1
  limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;
revoke all on function public.shop_best_sellers(integer, integer) from public;
grant execute on function public.shop_best_sellers(integer, integer) to anon, authenticated;
