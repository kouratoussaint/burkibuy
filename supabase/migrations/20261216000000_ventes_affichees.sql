-- Lot 10.1 (Q2 du plan du jalon 10) : nombre de ventes affiché sur les cartes, à partir de 10 pièces vendues.
-- Quantités des commandes non annulées, articles publics seulement ; aucune donnée de client (lecture publique).
create or replace function public.product_sales_counts()
returns table (product_id uuid, sold bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select i.product_id, sum(i.quantity)::bigint
  from public.order_items i
  join public.orders o on o.id = i.order_id
  where o.status <> 'cancelled' and private.product_is_public(i.product_id)
  group by i.product_id
  having sum(i.quantity) >= 10;
$$;
revoke all on function public.product_sales_counts() from public;
grant execute on function public.product_sales_counts() to anon, authenticated;
