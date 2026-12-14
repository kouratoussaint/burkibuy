-- =============================================================================
-- Jalon 3 · Lot 3.4 — Stock des articles vierges (décision D9, règles S1 à S5)
--   S1 : stock des articles vierges, par variante (pas de consommables).
--   S2 : réservation à la confirmation de commande, sortie au lancement en production.
--   S3 : stock insuffisant → commande acceptée avec un délai plus long ; l'atelier est
--        alerté (le « disponible » peut devenir négatif : c'est le manque à commander).
--   S4 : un seul lieu de stockage (pas de notion d'entrepôt).
--   S5 : alerte de réapprovisionnement par variante (seuil configurable).
-- Écritures uniquement par fonctions serveur transactionnelles (verrou par variante),
-- chaque mouvement est journalisé en ajout seul. Les fonctions de réservation, de
-- libération et de sortie sont internes : les commandes (jalon 6) les appelleront.
-- =============================================================================

create type public.stock_movement_kind as enum (
  'receipt',      -- entrée (réception d'articles)
  'adjustment',   -- inventaire (écart entre le compté et le théorique)
  'reservation',  -- réservation à la confirmation d'une commande
  'release',      -- libération (commande annulée ou modifiée)
  'consumption'   -- sortie au lancement en production
);

create table public.stock_levels (
  variant_id        uuid primary key references public.product_variants (id) on delete cascade,
  on_hand           integer not null default 0 check (on_hand >= 0),
  reserved          integer not null default 0 check (reserved >= 0),
  reorder_threshold integer not null default 0 check (reorder_threshold >= 0),
  updated_at        timestamptz not null default now()
);
comment on table public.stock_levels is
  'Stock physique (on_hand) et réservé par variante. Disponible = on_hand - reserved, négatif en cas de manque (S3).';

create table public.stock_movements (
  id             uuid primary key default gen_random_uuid(),
  variant_id     uuid not null references public.product_variants (id) on delete cascade,
  kind           public.stock_movement_kind not null,
  -- Variation signée de la grandeur concernée : on_hand (entrée, inventaire, sortie) ou reserved.
  quantity       integer not null,
  on_hand_after  integer not null,
  reserved_after integer not null,
  note           text check (char_length(note) <= 300),
  -- Commande à l'origine du mouvement (clé étrangère ajoutée avec les commandes, jalon 6).
  order_id       uuid,
  actor_id       uuid default auth.uid() references auth.users (id) on delete set null,
  created_at     timestamptz not null default now()
);
create index stock_movements_variant_idx on public.stock_movements (variant_id, created_at desc);
create index stock_movements_order_idx on public.stock_movements (order_id) where order_id is not null;

create trigger stock_movements_append_only
  before update or delete on public.stock_movements
  for each row execute function private.forbid_change();
create trigger stock_levels_updated_at before update on public.stock_levels
  for each row execute function private.set_updated_at();
-- Les quantités sont tracées par les mouvements ; l'audit garde aussi les changements de seuil.
create trigger audit_stock_levels after update of reorder_threshold on public.stock_levels
  for each row execute function private.audit_row();

alter table public.stock_levels enable row level security;
alter table public.stock_movements enable row level security;
create policy "stock_levels: lecture stock.read" on public.stock_levels
  for select to authenticated using ((select private.has_permission('stock.read')));
create policy "stock_movements: lecture stock.read" on public.stock_movements
  for select to authenticated using ((select private.has_permission('stock.read')));
-- Aucune politique d'écriture : uniquement par les fonctions ci-dessous.

-- -----------------------------------------------------------------------------
-- Cœur transactionnel (interne)
-- -----------------------------------------------------------------------------
-- Verrouille la ligne de stock d'une variante active (la crée à zéro si besoin).
create or replace function private.stock_lock(p_variant_id uuid)
returns public.stock_levels
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.stock_levels;
begin
  if not exists (select 1 from public.product_variants where id = p_variant_id and archived_at is null) then
    raise exception 'Variante introuvable ou retirée.' using errcode = 'P0002';
  end if;
  insert into public.stock_levels (variant_id) values (p_variant_id) on conflict (variant_id) do nothing;
  select * into v_row from public.stock_levels where variant_id = p_variant_id for update;
  return v_row;
end;
$$;

-- Applique un mouvement et le journalise ; renvoie le nouvel état.
create or replace function private.stock_apply(
  p_variant_id uuid,
  p_kind public.stock_movement_kind,
  p_on_hand_delta integer,
  p_reserved_delta integer,
  p_note text,
  p_order_id uuid
)
returns public.stock_levels
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.stock_levels;
begin
  v_row := private.stock_lock(p_variant_id);
  if v_row.on_hand + p_on_hand_delta < 0 then
    raise exception 'Stock insuffisant : % article(s) en stock.', v_row.on_hand using errcode = '22023';
  end if;
  if v_row.reserved + p_reserved_delta < 0 then
    raise exception 'Impossible de libérer plus que la quantité réservée (%).', v_row.reserved using errcode = '22023';
  end if;
  update public.stock_levels
     set on_hand = on_hand + p_on_hand_delta, reserved = reserved + p_reserved_delta
   where variant_id = p_variant_id
  returning * into v_row;
  insert into public.stock_movements (variant_id, kind, quantity, on_hand_after, reserved_after, note, order_id)
  values (
    p_variant_id, p_kind,
    case when p_kind in ('reservation', 'release') then p_reserved_delta else p_on_hand_delta end,
    v_row.on_hand, v_row.reserved, nullif(btrim(p_note), ''), p_order_id
  );
  return v_row;
end;
$$;

-- S2 + S3 : réserve même si le stock manque ; renvoie le manque (0 si tout est couvert).
create or replace function private.stock_reserve(p_variant_id uuid, p_quantity integer, p_order_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.stock_levels;
begin
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Quantité à réserver invalide.' using errcode = '22023';
  end if;
  v_row := private.stock_apply(p_variant_id, 'reservation', 0, p_quantity, null, p_order_id);
  return greatest(0, v_row.reserved - v_row.on_hand);
end;
$$;

create or replace function private.stock_release(p_variant_id uuid, p_quantity integer, p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Quantité à libérer invalide.' using errcode = '22023';
  end if;
  perform private.stock_apply(p_variant_id, 'release', 0, -p_quantity, null, p_order_id);
end;
$$;

-- S2 : au lancement en production, les articles réservés sortent du stock physique.
create or replace function private.stock_consume(p_variant_id uuid, p_quantity integer, p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Quantité à sortir invalide.' using errcode = '22023';
  end if;
  perform private.stock_apply(p_variant_id, 'consumption', -p_quantity, -p_quantity, null, p_order_id);
end;
$$;

revoke all on function private.stock_lock(uuid) from public;
revoke all on function private.stock_apply(uuid, public.stock_movement_kind, integer, integer, text, uuid) from public;
revoke all on function private.stock_reserve(uuid, integer, uuid) from public;
revoke all on function private.stock_release(uuid, integer, uuid) from public;
revoke all on function private.stock_consume(uuid, integer, uuid) from public;

-- -----------------------------------------------------------------------------
-- Fonctions de l'équipe (permission stock.manage / stock.read)
-- -----------------------------------------------------------------------------
create or replace function public.stock_receive(p_variant_id uuid, p_quantity integer, p_note text default null)
returns public.stock_levels
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('stock.manage') then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if p_quantity is null or p_quantity <= 0 or p_quantity > 100000 then
    raise exception 'Indiquez une quantité reçue entre 1 et 100 000.' using errcode = '22023';
  end if;
  return private.stock_apply(p_variant_id, 'receipt', p_quantity, 0, p_note, null);
end;
$$;

-- Inventaire : le stock compté remplace le stock théorique ; l'écart est journalisé.
create or replace function public.stock_count(p_variant_id uuid, p_counted integer, p_note text default null)
returns public.stock_levels
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.stock_levels;
begin
  if not private.has_permission('stock.manage') then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if p_counted is null or p_counted < 0 or p_counted > 1000000 then
    raise exception 'Indiquez la quantité comptée (0 ou plus).' using errcode = '22023';
  end if;
  v_row := private.stock_lock(p_variant_id);
  return private.stock_apply(p_variant_id, 'adjustment', p_counted - v_row.on_hand, 0, p_note, null);
end;
$$;

create or replace function public.stock_set_threshold(p_variant_id uuid, p_threshold integer)
returns public.stock_levels
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.stock_levels;
begin
  if not private.has_permission('stock.manage') then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if p_threshold is null or p_threshold < 0 or p_threshold > 100000 then
    raise exception 'Indiquez un seuil d''alerte de 0 ou plus.' using errcode = '22023';
  end if;
  perform private.stock_lock(p_variant_id);
  update public.stock_levels set reorder_threshold = p_threshold where variant_id = p_variant_id
  returning * into v_row;
  return v_row;
end;
$$;

-- Vue d'ensemble : toutes les variantes actives (sans ligne de stock = 0), état d'alerte (S5).
create or replace function public.stock_overview(p_search text default null, p_alert_only boolean default false)
returns table (
  variant_id uuid,
  product_id uuid,
  product_name text,
  sku text,
  size text,
  color_name text,
  color_hex text,
  on_hand integer,
  reserved integer,
  available integer,
  reorder_threshold integer,
  alert text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('stock.read') then
    raise exception 'Permission stock.read requise.' using errcode = '42501';
  end if;
  return query
  with rows as (
    select
      v.id as variant_id, p.id as product_id, p.name as product_name, v.sku, v.size, v.color_name, v.color_hex,
      coalesce(s.on_hand, 0) as on_hand,
      coalesce(s.reserved, 0) as reserved,
      coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) as available,
      coalesce(s.reorder_threshold, 0) as reorder_threshold
    from public.product_variants v
    join public.products p on p.id = v.product_id
    left join public.stock_levels s on s.variant_id = v.id
    where v.archived_at is null
      and p.status <> 'archived'
      and (
        p_search is null or btrim(p_search) = ''
        or p.name ilike '%' || btrim(p_search) || '%'
        or v.sku ilike '%' || btrim(p_search) || '%'
      )
  )
  select r.variant_id, r.product_id, r.product_name, r.sku, r.size, r.color_name, r.color_hex,
         r.on_hand, r.reserved, r.available, r.reorder_threshold,
         case
           when r.available < 0 then 'shortage'          -- commandes en attente d'articles (S3)
           when r.available = 0 then 'out'               -- rupture
           when r.available <= r.reorder_threshold then 'reorder'  -- sous le seuil (S5)
           else 'ok'
         end as alert
  from rows r
  where not p_alert_only or r.available <= r.reorder_threshold
  order by
    case when r.available < 0 then 0 when r.available = 0 then 1 when r.available <= r.reorder_threshold then 2 else 3 end,
    r.product_name, r.sku;
end;
$$;

-- Stock disponible par produit (colonne « Stock » de la liste du catalogue).
create or replace function public.stock_by_product()
returns table (product_id uuid, available integer, alerts integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('stock.read') then
    raise exception 'Permission stock.read requise.' using errcode = '42501';
  end if;
  return query
  select v.product_id,
         sum(coalesce(s.on_hand, 0) - coalesce(s.reserved, 0))::integer,
         count(*) filter (where coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) <= coalesce(s.reorder_threshold, 0))::integer
  from public.product_variants v
  left join public.stock_levels s on s.variant_id = v.id
  where v.archived_at is null
  group by v.product_id;
end;
$$;

-- Historique des mouvements d'une variante (le plus récent d'abord).
create or replace function public.stock_history(p_variant_id uuid, p_limit integer default 50)
returns table (
  id uuid, kind public.stock_movement_kind, quantity integer, on_hand_after integer, reserved_after integer,
  note text, order_id uuid, actor_name text, created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('stock.read') then
    raise exception 'Permission stock.read requise.' using errcode = '42501';
  end if;
  return query
  select m.id, m.kind, m.quantity, m.on_hand_after, m.reserved_after, m.note, m.order_id,
         nullif(btrim(concat_ws(' ', pr.first_name, pr.last_name)), '') as actor_name,
         m.created_at
  from public.stock_movements m
  left join public.profiles pr on pr.id = m.actor_id
  where m.variant_id = p_variant_id
  order by m.created_at desc, m.id
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;

revoke all on function public.stock_receive(uuid, integer, text) from public, anon;
revoke all on function public.stock_count(uuid, integer, text) from public, anon;
revoke all on function public.stock_set_threshold(uuid, integer) from public, anon;
revoke all on function public.stock_overview(text, boolean) from public, anon;
revoke all on function public.stock_by_product() from public, anon;
revoke all on function public.stock_history(uuid, integer) from public, anon;
grant execute on function public.stock_receive(uuid, integer, text) to authenticated;
grant execute on function public.stock_count(uuid, integer, text) to authenticated;
grant execute on function public.stock_set_threshold(uuid, integer) to authenticated;
grant execute on function public.stock_overview(text, boolean) to authenticated;
grant execute on function public.stock_by_product() to authenticated;
grant execute on function public.stock_history(uuid, integer) to authenticated;
